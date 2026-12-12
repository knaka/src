//! The frontend's side: a connection to a worker, a child process that serves JSON-RPC 2.0 over its stdin and stdout, framed with Content-Length headers, as `serve` does, or a worker linked into the program, which handles each message in a function call.
//!
//! Calls can be made from several threads at once over the one connection, as they are told apart by their request IDs. The items of a streaming method come before its response as notifications of `ITEM_METHOD`, carrying the ID of the request, and `call_stream` yields them.

use std::collections::HashMap;
use std::fmt;
use std::io::{self, BufReader, Read, Write};
use std::marker::PhantomData;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::server::{read_message, write_message};
use super::RpcError;

/// The method of the notifications that carry the items of a streaming method.
pub const ITEM_METHOD: &str = "$/item";

/// Why a call failed.
#[derive(Debug)]
pub enum ClientError {
    /// The request could not be written.
    Io(io::Error),
    /// The connection to the worker had ended, or ended before the response came.
    Closed,
    /// The worker returned an error.
    Rpc(RpcError),
    /// The result or an item did not match the type it was read into.
    Decode(serde_json::Error),
    /// A streaming method told it had sent another number of items than came.
    CountMismatch {
        method: String,
        came: usize,
        told: usize,
    },
}

impl fmt::Display for ClientError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ClientError::Io(err) => write!(f, "writing the request: {err}"),
            ClientError::Closed => write!(f, "the connection to the worker has ended"),
            ClientError::Rpc(err) => err.fmt(f),
            ClientError::Decode(err) => write!(f, "reading the result: {err}"),
            ClientError::CountMismatch { method, came, told } => {
                write!(
                    f,
                    "{came} items of {method} have come, but the worker tells it has sent {told}"
                )
            }
        }
    }
}

impl std::error::Error for ClientError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            ClientError::Io(err) => Some(err),
            ClientError::Rpc(err) => Some(err),
            ClientError::Decode(err) => Some(err),
            _ => None,
        }
    }
}

/// What the reading thread hands to a call: an item of a streaming method, or the response, which ends the call.
enum Event {
    Item(Value),
    Response(Result<Value, RpcError>),
}

/// A function that handles a JSON-RPC message for a worker linked into the program, passing each message of the worker, the notifications of the call and then its response, to the function it is given, before it returns.
pub type Handler = dyn Fn(&[u8], &mut dyn FnMut(&[u8])) + Send + Sync;

/// Where the requests go.
enum Link {
    /// To the worker's stdin, which is taken away when the client is closed. A thread reads the messages of the worker from its stdout.
    Pipe(Mutex<Option<Box<dyn Write + Send>>>),
    /// To a worker linked in, each request on a thread of its own, so that the items of a streaming method can be taken while it runs.
    Linked(Arc<Handler>),
}

/// The state shared by the client, its streams and its threads.
struct Shared {
    link: Link,
    calls: Mutex<Calls>,
}

struct Calls {
    next_id: u64,
    /// The calls waiting for their responses. A call's sender is dropped when the connection ends, which tells it so.
    pending: HashMap<u64, Sender<Event>>,
    closed: bool,
}

impl Shared {
    fn new(link: Link) -> Arc<Self> {
        Arc::new(Shared {
            link,
            calls: Mutex::new(Calls {
                next_id: 0,
                pending: HashMap::new(),
                closed: false,
            }),
        })
    }

    /// Send a request for `method` with `params`, and return its ID and where its events come.
    ///
    /// The events are queued without limit, so that reading never waits for a caller, who may make other calls while it goes through the items of a stream.
    fn send(
        self: &Arc<Self>,
        method: &str,
        params: Value,
    ) -> Result<(u64, Receiver<Event>), ClientError> {
        let (tx, rx) = mpsc::channel();
        let id = {
            let mut calls = self.calls.lock().unwrap();
            if calls.closed {
                return Err(ClientError::Closed);
            }
            calls.next_id += 1;
            let id = calls.next_id;
            calls.pending.insert(id, tx);
            id
        };
        let request = json!({ "jsonrpc": "2.0", "id": id, "method": method, "params": params });
        let written = match &self.link {
            Link::Pipe(writer) => match writer.lock().unwrap().as_mut() {
                Some(writer) => write_message(writer, &request).map_err(ClientError::Io),
                None => Err(ClientError::Closed),
            },
            Link::Linked(handler) => {
                let handler = Arc::clone(handler);
                let shared = Arc::clone(self);
                let request = request.to_string();
                thread::spawn(move || {
                    handler(request.as_bytes(), &mut |message| shared.deliver(message));
                    // Should the worker not respond, the call is told that no response will come.
                    shared.forget(id);
                });
                Ok(())
            }
        };
        if let Err(err) = written {
            self.forget(id);
            return Err(err);
        }
        Ok((id, rx))
    }

    fn forget(&self, id: u64) {
        self.calls.lock().unwrap().pending.remove(&id);
    }

    /// Read the messages of the worker until its stdout ends, and deliver each. Then fail the calls still waiting.
    fn read_loop(&self, reader: impl Read) {
        let mut reader = BufReader::new(reader);
        while let Ok(Some(body)) = read_message(&mut reader) {
            self.deliver(&body);
        }
        self.close();
    }

    /// Fail the calls still waiting, and any made from now on.
    fn close(&self) {
        let mut calls = self.calls.lock().unwrap();
        calls.closed = true;
        calls.pending.clear();
    }

    /// Hand a message of the worker to the call it belongs to: a response to the call waiting for it, and an item of a streaming method to the call of the method.
    fn deliver(&self, body: &[u8]) {
        let Ok(message) = serde_json::from_slice::<Value>(body) else {
            return;
        };
        if let Some(method) = message.get("method") {
            // Notifications other than the items are not expected, and dropped.
            if method != ITEM_METHOD {
                return;
            }
            let params = &message["params"];
            let Some(id) = params["id"].as_u64() else {
                return;
            };
            if let Some(tx) = self.calls.lock().unwrap().pending.get(&id) {
                let _ = tx.send(Event::Item(params["item"].clone()));
            }
            return;
        }
        // A response without an ID answers a request the worker could not read, which this client does not send. Batches are not sent either.
        let Some(id) = message["id"].as_u64() else {
            return;
        };
        let Some(tx) = self.calls.lock().unwrap().pending.remove(&id) else {
            return;
        };
        let response = match message.get("error") {
            Some(error) => {
                Err(
                    serde_json::from_value(error.clone()).unwrap_or_else(|err| RpcError {
                        code: RpcError::INTERNAL_ERROR,
                        message: "Malformed error".to_string(),
                        data: Some(Value::String(err.to_string())),
                    }),
                )
            }
            None => Ok(message.get("result").cloned().unwrap_or(Value::Null)),
        };
        let _ = tx.send(Event::Response(response));
    }
}

/// A connection to a worker, a process or one linked in.
pub struct Client {
    shared: Arc<Shared>,
    child: Option<Child>,
    reading: Option<JoinHandle<()>>,
}

impl Client {
    /// Run the worker at `path` with `args`, which must make it serve JSON-RPC over its stdin and stdout. Its stderr goes to ours.
    pub fn start(path: &str, args: &[&str]) -> io::Result<Self> {
        let mut child = Command::new(path)
            .args(args)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let stdin: ChildStdin = child.stdin.take().expect("piped");
        let stdout = child.stdout.take().expect("piped");
        let mut client = Self::over(stdout, stdin);
        client.child = Some(child);
        Ok(client)
    }

    /// A client that reads the messages of the worker from `reader` and writes its requests to `writer`.
    pub fn over(reader: impl Read + Send + 'static, writer: impl Write + Send + 'static) -> Self {
        let shared = Shared::new(Link::Pipe(Mutex::new(Some(Box::new(writer)))));
        let reading = {
            let shared = Arc::clone(&shared);
            thread::spawn(move || shared.read_loop(reader))
        };
        Client {
            shared,
            child: None,
            reading: Some(reading),
        }
    }

    /// A client of a worker linked into the program, whose messages `handler` handles, as `Handler` tells. Calls can be made from several threads at once, and `handler` is called from them.
    pub fn linked(handler: impl Fn(&[u8], &mut dyn FnMut(&[u8])) + Send + Sync + 'static) -> Self {
        Client {
            shared: Shared::new(Link::Linked(Arc::new(handler))),
            child: None,
            reading: None,
        }
    }

    /// Call `method` with `params`, and read its result into `R`. The items of a streaming method are dropped; `call_stream` takes them.
    pub fn call<P: Serialize, R: DeserializeOwned>(
        &self,
        method: &str,
        params: &P,
    ) -> Result<R, ClientError> {
        let params = serde_json::to_value(params).map_err(ClientError::Decode)?;
        let (_, rx) = self.shared.send(method, params)?;
        loop {
            match rx.recv() {
                Ok(Event::Item(_)) => continue,
                Ok(Event::Response(Ok(result))) => {
                    return serde_json::from_value(result).map_err(ClientError::Decode)
                }
                Ok(Event::Response(Err(err))) => return Err(ClientError::Rpc(err)),
                Err(_) => return Err(ClientError::Closed),
            }
        }
    }

    /// Call the streaming `method` with `params`, and return the iterator of its items, each read into `I` as it comes. The iterator ends with the error the worker returns, after the items before it.
    ///
    /// Dropping the iterator before its end leaves the rest of the items to be dropped as they come.
    pub fn call_stream<P: Serialize, I: DeserializeOwned>(
        &self,
        method: &str,
        params: &P,
    ) -> Stream<I> {
        let sent = serde_json::to_value(params)
            .map_err(ClientError::Decode)
            .and_then(|params| self.shared.send(method, params));
        let (id, rx, failure) = match sent {
            Ok((id, rx)) => (Some(id), Some(rx), None),
            Err(err) => (None, None, Some(err)),
        };
        Stream {
            shared: Arc::clone(&self.shared),
            method: method.to_string(),
            id,
            rx,
            failure,
            count: 0,
            done: false,
            _item: PhantomData,
        }
    }

    /// End the worker's stdin, which tells it to exit, and wait for it. A worker linked in is left as it is, and the calls still waiting fail.
    pub fn close(mut self) -> io::Result<()> {
        self.shut()
    }

    fn shut(&mut self) -> io::Result<()> {
        match &self.shared.link {
            Link::Pipe(writer) => drop(writer.lock().unwrap().take()),
            // The calls still running go on, and their results are dropped.
            Link::Linked(_) => self.shared.close(),
        }
        if let Some(reading) = self.reading.take() {
            let _ = reading.join();
        }
        if let Some(mut child) = self.child.take() {
            let status = child.wait()?;
            if !status.success() {
                return Err(io::Error::other(format!("the worker exited with {status}")));
            }
        }
        Ok(())
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let _ = self.shut();
    }
}

/// The items of a streaming method, as `Client::call_stream` returns them.
pub struct Stream<I> {
    shared: Arc<Shared>,
    method: String,
    id: Option<u64>,
    rx: Option<Receiver<Event>>,
    /// Why the request could not be sent, to be yielded first.
    failure: Option<ClientError>,
    count: usize,
    done: bool,
    _item: PhantomData<fn() -> I>,
}

/// The result of a streaming method, sent after all its items.
#[derive(Deserialize)]
struct StreamResult {
    count: usize,
}

impl<I: DeserializeOwned> Iterator for Stream<I> {
    type Item = Result<I, ClientError>;

    fn next(&mut self) -> Option<Self::Item> {
        if self.done {
            return None;
        }
        if let Some(err) = self.failure.take() {
            self.done = true;
            return Some(Err(err));
        }
        let event = self.rx.as_ref()?.recv();
        let outcome = match event {
            Ok(Event::Item(item)) => {
                self.count += 1;
                return Some(serde_json::from_value(item).map_err(ClientError::Decode));
            }
            Ok(Event::Response(Ok(result))) => match serde_json::from_value::<StreamResult>(result)
            {
                Ok(result) if result.count == self.count => None,
                Ok(result) => Some(Err(ClientError::CountMismatch {
                    method: self.method.clone(),
                    came: self.count,
                    told: result.count,
                })),
                Err(err) => Some(Err(ClientError::Decode(err))),
            },
            Ok(Event::Response(Err(err))) => Some(Err(ClientError::Rpc(err))),
            Err(_) => Some(Err(ClientError::Closed)),
        };
        self.done = true;
        outcome
    }
}

impl<I> Drop for Stream<I> {
    fn drop(&mut self) {
        // Harmless once the response has come, as reading has forgotten the call then.
        if let Some(id) = self.id {
            self.shared.forget(id);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rpc::serve_concurrently;
    use std::io::pipe;

    /// A worker in this process, which serves "count", yielding 1 to n as items and failing at failAt if it is given, and "echo".
    fn connect() -> Client {
        let (request_r, request_w) = pipe().unwrap();
        let (response_r, response_w) = pipe().unwrap();
        thread::spawn(move || {
            let dispatch = |method: &str, params: Value| -> Result<Value, RpcError> {
                match method {
                    "echo" => Ok(params),
                    _ => Err(RpcError::method_not_found(method)),
                }
            };
            let _ = serve_concurrently(
                BufReader::new(request_r),
                response_w,
                dispatch,
                &json!({}),
                2,
            );
        });
        Client::over(response_r, request_w)
    }

    /// A worker that streams by hand, as the Rust server does not have streaming methods: it answers each request with the items and the result written in `script`.
    fn scripted(script: impl Fn(u64, &Value) -> Vec<Value> + Send + 'static) -> Client {
        let (request_r, request_w) = pipe().unwrap();
        let (response_r, mut response_w) = pipe().unwrap();
        thread::spawn(move || {
            let mut reader = BufReader::new(request_r);
            while let Ok(Some(body)) = read_message(&mut reader) {
                let request: Value = serde_json::from_slice(&body).unwrap();
                let id = request["id"].as_u64().unwrap();
                for message in script(id, &request["params"]) {
                    write_message(&mut response_w, &message).unwrap();
                }
            }
        });
        Client::over(response_r, request_w)
    }

    fn item(id: u64, item: Value) -> Value {
        json!({ "jsonrpc": "2.0", "method": ITEM_METHOD, "params": { "id": id, "item": item } })
    }

    fn counting(id: u64, params: &Value) -> Vec<Value> {
        let n = params["n"].as_u64().unwrap();
        let mut messages: Vec<Value> = (1..=n).map(|i| item(id, json!(i))).collect();
        match params["failAt"].as_u64() {
            Some(at) => {
                messages.truncate(at as usize - 1);
                messages.push(json!({ "jsonrpc": "2.0", "id": id, "error": { "code": 7, "message": "Failed" } }));
            }
            None => messages.push(json!({ "jsonrpc": "2.0", "id": id, "result": { "count": params["told"].as_u64().unwrap_or(n) } })),
        }
        messages
    }

    #[test]
    fn calls() {
        let client = connect();
        let result: Value = client.call("echo", &json!({ "a": 1 })).unwrap();
        assert_eq!(result, json!({ "a": 1 }));
        match client.call::<_, Value>("nosuch", &json!({})) {
            Err(ClientError::Rpc(err)) => assert_eq!(err.code, RpcError::METHOD_NOT_FOUND),
            other => panic!("{other:?}"),
        }
        client.close().unwrap();
    }

    #[test]
    fn streams_items_before_the_result() {
        let client = scripted(counting);
        let items: Result<Vec<u64>, _> = client.call_stream("count", &json!({ "n": 3 })).collect();
        assert_eq!(items.unwrap(), vec![1, 2, 3]);
        let none: Result<Vec<u64>, _> = client.call_stream("count", &json!({ "n": 0 })).collect();
        assert_eq!(none.unwrap(), Vec::<u64>::new());
    }

    #[test]
    fn a_stream_ends_with_the_error_of_the_worker() {
        let client = scripted(counting);
        let mut stream = client.call_stream::<_, u64>("count", &json!({ "n": 5, "failAt": 3 }));
        assert_eq!(stream.next().unwrap().unwrap(), 1);
        assert_eq!(stream.next().unwrap().unwrap(), 2);
        match stream.next() {
            Some(Err(ClientError::Rpc(err))) => assert_eq!(err.code, 7),
            other => panic!("{other:?}"),
        }
        assert!(stream.next().is_none());
    }

    #[test]
    fn a_stream_checks_the_number_of_its_items() {
        let client = scripted(counting);
        let items: Result<Vec<u64>, _> = client
            .call_stream("count", &json!({ "n": 2, "told": 3 }))
            .collect();
        assert!(matches!(
            items,
            Err(ClientError::CountMismatch {
                came: 2,
                told: 3,
                ..
            })
        ));
    }

    #[test]
    fn a_stream_can_be_left() {
        let client = scripted(counting);
        let first = client
            .call_stream::<_, u64>("count", &json!({ "n": 100 }))
            .next();
        assert_eq!(first.unwrap().unwrap(), 1);
        let items: Result<Vec<u64>, _> = client.call_stream("count", &json!({ "n": 2 })).collect();
        assert_eq!(items.unwrap(), vec![1, 2]);
    }

    #[test]
    fn calls_inside_a_stream() {
        let client = scripted(counting);
        let mut lengths = Vec::new();
        for item in client.call_stream::<_, u64>("count", &json!({ "n": 2 })) {
            let inner: Vec<u64> = client
                .call_stream("count", &json!({ "n": item.unwrap() }))
                .collect::<Result<_, _>>()
                .unwrap();
            lengths.push(inner.len());
        }
        assert_eq!(lengths, vec![1, 2]);
    }

    #[test]
    fn calls_after_the_connection_has_ended() {
        let client = connect();
        let Link::Pipe(writer) = &client.shared.link else {
            unreachable!()
        };
        writer.lock().unwrap().take();
        // Reading ends as the worker sees its input end.
        while !client.shared.calls.lock().unwrap().closed {
            thread::yield_now();
        }
        assert!(matches!(
            client.call::<_, Value>("echo", &json!({})),
            Err(ClientError::Closed)
        ));
        let mut stream = client.call_stream::<_, Value>("count", &json!({}));
        assert!(matches!(stream.next(), Some(Err(ClientError::Closed))));
        assert!(stream.next().is_none());
    }

    /// A worker linked in, which echoes the params of each request as its result, after sending them as an item, and does not respond to "silent".
    fn linked_echo() -> Client {
        Client::linked(|request, deliver| {
            let request: Value = serde_json::from_slice(request).unwrap();
            if request["method"] == "silent" {
                return;
            }
            let (id, params) = (&request["id"], &request["params"]);
            let item = json!({ "jsonrpc": "2.0", "method": ITEM_METHOD, "params": { "id": id, "item": params } });
            deliver(item.to_string().as_bytes());
            deliver(
                json!({ "jsonrpc": "2.0", "id": id, "result": params })
                    .to_string()
                    .as_bytes(),
            );
        })
    }

    #[test]
    fn linked_calls_run_concurrently() {
        let client = linked_echo();
        thread::scope(|scope| {
            for n in 0..8 {
                let client = &client;
                scope.spawn(move || {
                    let result: i64 = client.call("echo", &n).unwrap();
                    assert_eq!(result, n);
                });
            }
        });
    }

    #[test]
    fn a_linked_call_without_a_response_fails() {
        let client = linked_echo();
        let result = client.call::<_, Value>("silent", &json!({}));
        assert!(matches!(result, Err(ClientError::Closed)));
    }

    #[test]
    fn closing_a_linked_client_leaves_no_stream_waiting() {
        let client = linked_echo();
        let stream = client.call_stream::<_, Value>("echo", &json!({}));
        let shared = Arc::clone(&client.shared);
        client.close().unwrap();
        assert!(shared.calls.lock().unwrap().closed);
        // The items that came before the close are kept, and the stream ends, with Closed unless its response came first.
        for item in stream {
            if let Err(err) = item {
                assert!(matches!(err, ClientError::Closed));
            }
        }
    }
}
