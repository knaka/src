//! Serve JSON-RPC 2.0 over a pair of byte streams, such as stdin and stdout, with each message framed as in LSP: a `Content-Length` header, an empty line, and the JSON body of that many bytes.
//!
//! Requests are handled concurrently by a pool of threads, and each response is written as soon as it is ready, so responses may come in another order than their requests: the caller tells them apart by their IDs. The writer carries nothing but responses, so a method must not print to stdout: log to stderr instead.

use std::io::{self, BufRead, Write};
use std::num::NonZeroUsize;
use std::panic::{self, AssertUnwindSafe};
use std::sync::mpsc::{self, Receiver};
use std::sync::Mutex;
use std::thread;

use serde_json::{json, Value};

use super::RpcError;

/// The method that every worker answers with its OpenRPC document, as the OpenRPC specification defines it.
pub const DISCOVER_METHOD: &str = "rpc.discover";

/// The number of requests handled at once by default: one for each CPU.
pub fn default_concurrency() -> usize {
    thread::available_parallelism().map(NonZeroUsize::get).unwrap_or(4)
}

/// Serve as `serve_concurrently` does, handling as many requests at once as `default_concurrency` tells.
pub fn serve<R, W, D>(reader: R, writer: W, dispatch: D, document: &Value) -> io::Result<()>
where
    R: BufRead,
    W: Write + Send,
    D: Fn(&str, Value) -> Result<Value, RpcError> + Sync,
{
    serve_concurrently(reader, writer, dispatch, document, default_concurrency())
}

/// Read requests from `reader` until it ends, call `dispatch` for each on one of `concurrency` threads, and write the responses to `writer` as they are ready. `rpc.discover` is answered with `document`.
///
/// When all the threads are busy and as many requests wait for them, reading stops until one is free, which holds the caller back through the pipe. When the input ends, the requests read so far are handled and their responses written before this returns.
///
/// Returns an error if the input ends in the middle of a message or its headers cannot be read, as the stream cannot be resynchronized then, or if writing fails. A body that is not a valid request is answered with a JSON-RPC error, and serving goes on.
pub fn serve_concurrently<R, W, D>(mut reader: R, writer: W, dispatch: D, document: &Value, concurrency: usize) -> io::Result<()>
where
    R: BufRead,
    W: Write + Send,
    D: Fn(&str, Value) -> Result<Value, RpcError> + Sync,
{
    let concurrency = concurrency.max(1);
    // Created outside the scope, which the threads borrow it for. Up to `concurrency` requests wait for a thread.
    let (request_tx, request_rx) = mpsc::sync_channel::<Value>(concurrency);
    let request_rx = Mutex::new(request_rx);
    thread::scope(|scope| {
        let (response_tx, response_rx) = mpsc::channel::<Value>();
        let writer_thread = scope.spawn(move || write_loop(writer, response_rx));

        for _ in 0..concurrency {
            let response_tx = response_tx.clone();
            let (request_rx, dispatch) = (&request_rx, &dispatch);
            scope.spawn(move || loop {
                // The lock is held only while waiting for the next request, not while handling it.
                let next = request_rx.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).recv();
                let Ok(message) = next else { break };
                if let Some(response) = handle_message(message, dispatch, document) {
                    // The writer keeps receiving even after it failed, so this does not fail while it runs.
                    let _ = response_tx.send(response);
                }
            });
        }

        let read_result = (|| {
            while let Some(body) = read_message(&mut reader)? {
                match serde_json::from_slice::<Value>(&body) {
                    Ok(message) => request_tx.send(message).expect("the pool stops only when the requests end"),
                    Err(err) => {
                        let _ = response_tx.send(error_response(Value::Null, RpcError::parse_error(err)));
                    }
                }
            }
            Ok(())
        })();
        // Let the pool finish the requests read so far, and the writer the responses, then stop.
        drop(request_tx);
        drop(response_tx);
        let write_result = writer_thread.join().unwrap_or_else(|payload| panic::resume_unwind(payload));
        read_result.and(write_result)
    })
}

/// Write the responses as they come, until all their senders are gone. After a failure, keep receiving them, but drop them.
fn write_loop(mut writer: impl Write, responses: Receiver<Value>) -> io::Result<()> {
    let mut result = Ok(());
    for response in responses {
        if result.is_ok() {
            result = write_message(&mut writer, &response);
        }
    }
    result
}

fn invalid_data(message: String) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message)
}

/// Read the body of the next message, or `None` if the input ends before it starts.
pub(super) fn read_message(reader: &mut impl BufRead) -> io::Result<Option<Vec<u8>>> {
    let mut content_length: Option<usize> = None;
    let mut line = String::new();
    let mut at_start = true;
    loop {
        line.clear();
        if reader.read_line(&mut line)? == 0 {
            if at_start {
                return Ok(None);
            }
            return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "the input ended in the headers"));
        }
        at_start = false;
        let header = line.trim_end_matches(['\r', '\n']);
        if header.is_empty() {
            break;
        }
        let (name, value) = header
            .split_once(':')
            .ok_or_else(|| invalid_data(format!("malformed header: {:?}", header)))?;
        // Other headers, such as Content-Type, are ignored: the body is always JSON in UTF-8.
        if name.trim().eq_ignore_ascii_case("Content-Length") {
            let length = value.trim().parse().map_err(|_| invalid_data(format!("invalid Content-Length: {:?}", value.trim())))?;
            content_length = Some(length);
        }
    }
    let length = content_length.ok_or_else(|| invalid_data("no Content-Length header".to_string()))?;
    let mut body = vec![0; length];
    reader.read_exact(&mut body).map_err(|err| match err.kind() {
        io::ErrorKind::UnexpectedEof => io::Error::new(
            io::ErrorKind::UnexpectedEof,
            format!("the input ended in the body, short of the {} bytes of its Content-Length", length),
        ),
        _ => err,
    })?;
    Ok(Some(body))
}

/// Write a message with its header in one write, so that it is not split up even if the writer is unbuffered.
pub(super) fn write_message(writer: &mut impl Write, message: &Value) -> io::Result<()> {
    let body = serde_json::to_vec(message)?;
    let mut framed = format!("Content-Length: {}\r\n\r\n", body.len()).into_bytes();
    framed.extend_from_slice(&body);
    writer.write_all(&framed)?;
    writer.flush()
}

fn error_response(id: Value, error: RpcError) -> Value {
    json!({ "jsonrpc": "2.0", "id": id, "error": error })
}

/// Handle a message, a single request or a batch of them, and return the response to write, if any: notifications get none.
fn handle_message<D>(message: Value, dispatch: &D, document: &Value) -> Option<Value>
where
    D: Fn(&str, Value) -> Result<Value, RpcError>,
{
    // The requests of a batch are handled in turn on one thread, as their responses go out together in one array.
    match message {
        Value::Array(requests) => {
            if requests.is_empty() {
                return Some(error_response(Value::Null, RpcError::invalid_request("empty batch")));
            }
            let responses: Vec<Value> = requests
                .into_iter()
                .filter_map(|request| handle_request(request, dispatch, document))
                .collect();
            if responses.is_empty() {
                None
            } else {
                Some(Value::Array(responses))
            }
        }
        request => handle_request(request, dispatch, document),
    }
}

/// The message of a panic, as far as it can be told.
fn panic_message(payload: &(dyn std::any::Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "the method panicked".to_string())
}

fn handle_request<D>(request: Value, dispatch: &D, document: &Value) -> Option<Value>
where
    D: Fn(&str, Value) -> Result<Value, RpcError>,
{
    let Value::Object(mut request) = request else {
        return Some(error_response(Value::Null, RpcError::invalid_request("a request must be an object")));
    };
    // A request without an id is a notification, which gets no response.
    let id = request.remove("id");
    let response_id = match &id {
        None => Value::Null,
        Some(id @ (Value::String(_) | Value::Number(_) | Value::Null)) => id.clone(),
        Some(_) => {
            return Some(error_response(Value::Null, RpcError::invalid_request("id must be a string, a number or null")))
        }
    };
    if request.get("jsonrpc") != Some(&json!("2.0")) {
        return Some(error_response(response_id, RpcError::invalid_request("jsonrpc must be \"2.0\"")));
    }
    let Some(Value::String(method)) = request.remove("method") else {
        return Some(error_response(response_id, RpcError::invalid_request("method must be a string")));
    };
    let params = request.remove("params").unwrap_or(Value::Null);
    if !(params.is_object() || params.is_array() || params.is_null()) {
        return Some(error_response(response_id, RpcError::invalid_request("params must be an object or an array")));
    }

    let result = if method == DISCOVER_METHOD {
        Ok(document.clone())
    } else {
        // A panicking method fails its request, not the worker. The panic hook has already reported it on stderr.
        panic::catch_unwind(AssertUnwindSafe(|| dispatch(&method, params)))
            .unwrap_or_else(|payload| Err(RpcError::internal_error(panic_message(payload.as_ref()))))
    };
    id.as_ref()?;
    Some(match result {
        Ok(result) => json!({ "jsonrpc": "2.0", "id": response_id, "result": result }),
        Err(error) => error_response(response_id, error),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;
    use std::io::Cursor;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::time::{Duration, Instant};

    fn frame(body: &str) -> String {
        format!("Content-Length: {}\r\n\r\n{}", body.len(), body)
    }

    fn request(id: impl serde::Serialize, method: &str, params: Value) -> String {
        frame(&json!({ "jsonrpc": "2.0", "id": id, "method": method, "params": params }).to_string())
    }

    fn dispatch(method: &str, params: Value) -> Result<Value, RpcError> {
        match method {
            "echo" => Ok(params),
            // Sleep for params.ms milliseconds.
            "sleep" => {
                thread::sleep(Duration::from_millis(params["ms"].as_u64().unwrap_or(0)));
                Ok(params)
            }
            "boom" => panic!("boom"),
            _ => Err(RpcError::method_not_found(method)),
        }
    }

    /// Read the messages written to `output`, in the order they were written.
    fn read_all(output: Vec<u8>) -> Vec<Value> {
        let mut reader = Cursor::new(output);
        let mut messages = Vec::new();
        while let Some(body) = read_message(&mut reader).unwrap() {
            messages.push(serde_json::from_slice(&body).unwrap());
        }
        messages
    }

    /// Serve `input` with `concurrency` threads and return the responses, in the order they were written.
    fn run_with(input: &str, concurrency: usize) -> Vec<Value> {
        let mut output = Vec::new();
        serve_concurrently(Cursor::new(input.as_bytes()), &mut output, dispatch, &json!({ "openrpc": "1.3.2" }), concurrency)
            .unwrap();
        read_all(output)
    }

    /// The responses by their IDs, as text, as they may come in any order.
    fn by_id(responses: Vec<Value>) -> BTreeMap<String, Value> {
        responses.into_iter().map(|r| (r["id"].to_string(), r)).collect()
    }

    #[test]
    fn requests() {
        let input = request(1, "echo", json!({ "a": 1 })) + &request("x", "nope", json!({})) + &request(2, "rpc.discover", Value::Null);
        let responses = by_id(run_with(&input, 4));
        assert_eq!(responses.len(), 3);
        assert_eq!(responses["1"], json!({ "jsonrpc": "2.0", "id": 1, "result": { "a": 1 } }));
        assert_eq!(responses["\"x\""]["error"]["code"], json!(RpcError::METHOD_NOT_FOUND));
        assert_eq!(responses["2"]["result"], json!({ "openrpc": "1.3.2" }));
    }

    #[test]
    fn notifications_get_no_response() {
        let input = frame(r#"{"jsonrpc":"2.0","method":"echo"}"#) + &frame(r#"[{"jsonrpc":"2.0","method":"echo"}]"#);
        assert_eq!(run_with(&input, 4), Vec::<Value>::new());
    }

    #[test]
    fn invalid_messages() {
        let input = frame("{")
            + &frame("[]")
            + &frame(r#"{"jsonrpc":"1.0","id":1,"method":"echo"}"#)
            + &frame(r#"{"jsonrpc":"2.0","id":2,"method":"echo","params":"x"}"#)
            + &frame(r#"{"jsonrpc":"2.0","id":3,"method":"boom"}"#);
        let mut codes: Vec<(String, i64)> = run_with(&input, 4)
            .iter()
            .map(|r| (r["id"].to_string(), r["error"]["code"].as_i64().unwrap()))
            .collect();
        codes.sort();
        assert_eq!(
            codes,
            vec![
                ("1".to_string(), RpcError::INVALID_REQUEST),
                ("2".to_string(), RpcError::INVALID_REQUEST),
                ("3".to_string(), RpcError::INTERNAL_ERROR),
                ("null".to_string(), RpcError::PARSE_ERROR),
                ("null".to_string(), RpcError::INVALID_REQUEST),
            ]
        );
    }

    #[test]
    fn batch() {
        let input = frame(
            r#"[{"jsonrpc":"2.0","id":1,"method":"echo","params":[1]},{"jsonrpc":"2.0","method":"echo"},{"jsonrpc":"2.0","id":2,"method":"nope"}]"#,
        );
        let responses = run_with(&input, 4);
        assert_eq!(responses.len(), 1);
        let batch = responses[0].as_array().unwrap();
        assert_eq!(batch.len(), 2);
        assert_eq!(batch[0]["result"], json!([1]));
        assert_eq!(batch[1]["error"]["code"], json!(RpcError::METHOD_NOT_FOUND));
    }

    #[test]
    fn a_fast_request_overtakes_a_slow_one() {
        let input = request(1, "sleep", json!({ "ms": 300 })) + &request(2, "echo", json!({}));
        let ids: Vec<Value> = run_with(&input, 2).iter().map(|r| r["id"].clone()).collect();
        assert_eq!(ids, vec![json!(2), json!(1)]);
    }

    #[test]
    fn one_thread_keeps_the_order() {
        let input = request(1, "sleep", json!({ "ms": 100 })) + &request(2, "echo", json!({}));
        let ids: Vec<Value> = run_with(&input, 1).iter().map(|r| r["id"].clone()).collect();
        assert_eq!(ids, vec![json!(1), json!(2)]);
    }

    #[test]
    fn requests_run_at_once_up_to_the_concurrency() {
        let running = AtomicUsize::new(0);
        let peak = AtomicUsize::new(0);
        let dispatch = |_: &str, _: Value| -> Result<Value, RpcError> {
            let now = running.fetch_add(1, Ordering::SeqCst) + 1;
            peak.fetch_max(now, Ordering::SeqCst);
            thread::sleep(Duration::from_millis(100));
            running.fetch_sub(1, Ordering::SeqCst);
            Ok(Value::Null)
        };
        let input: String = (0..8).map(|id| request(id, "any", json!({}))).collect();
        let started = Instant::now();
        let mut output = Vec::new();
        serve_concurrently(Cursor::new(input.as_bytes()), &mut output, dispatch, &Value::Null, 4).unwrap();
        let elapsed = started.elapsed();
        assert_eq!(read_all(output).len(), 8);
        assert_eq!(peak.load(Ordering::SeqCst), 4);
        // Two rounds of four, not eight in turn.
        assert!(elapsed < Duration::from_millis(400), "took {:?}", elapsed);
    }

    #[test]
    fn broken_framing_is_an_error() {
        let serve_str = |input: &str| serve(Cursor::new(input.as_bytes()), Vec::new(), dispatch, &Value::Null);
        assert!(serve_str("Content-Length: 10\r\n").is_err());
        assert!(serve_str("Content-Length: 10\r\n\r\n{}").is_err());
        assert!(serve_str("Content-Type: application/json\r\n\r\n{}").is_err());
        assert!(serve_str("Content-Length: x\r\n\r\n").is_err());
    }

    #[test]
    fn requests_before_broken_framing_are_answered() {
        let input = request(1, "sleep", json!({ "ms": 100 })) + "Content-Length: x\r\n\r\n";
        let mut output = Vec::new();
        assert!(serve_concurrently(Cursor::new(input.as_bytes()), &mut output, dispatch, &Value::Null, 2).is_err());
        assert_eq!(read_all(output)[0]["id"], json!(1));
    }
}
