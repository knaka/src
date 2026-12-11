//! Serve JSON-RPC 2.0 over a pair of byte streams, such as stdin and stdout, with each message framed as in LSP: a `Content-Length` header, an empty line, and the JSON body of that many bytes.
//!
//! Requests are handled one at a time, in the order they come. The writer carries nothing but responses, so a method must not print to stdout: log to stderr instead.

use std::io::{self, BufRead, Write};
use std::panic::{self, AssertUnwindSafe};

use serde_json::{json, Value};

use super::RpcError;

/// The method that every worker answers with its OpenRPC document, as the OpenRPC specification defines it.
pub const DISCOVER_METHOD: &str = "rpc.discover";

/// Read requests from `reader` until it ends, call `dispatch` for each, and write the responses to `writer`. `rpc.discover` is answered with `document`.
///
/// Returns an error if the input ends in the middle of a message or its headers cannot be read, as the stream cannot be resynchronized then. A body that is not a valid request is answered with a JSON-RPC error, and serving goes on.
pub fn serve<R, W, D>(mut reader: R, mut writer: W, dispatch: D, document: &Value) -> io::Result<()>
where
    R: BufRead,
    W: Write,
    D: Fn(&str, Value) -> Result<Value, RpcError>,
{
    while let Some(body) = read_message(&mut reader)? {
        if let Some(response) = handle_message(&body, &dispatch, document) {
            write_message(&mut writer, &response)?;
        }
    }
    Ok(())
}

fn invalid_data(message: String) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message)
}

/// Read the body of the next message, or `None` if the input ends before it starts.
fn read_message(reader: &mut impl BufRead) -> io::Result<Option<Vec<u8>>> {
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

fn write_message(writer: &mut impl Write, message: &Value) -> io::Result<()> {
    let body = serde_json::to_vec(message)?;
    write!(writer, "Content-Length: {}\r\n\r\n", body.len())?;
    writer.write_all(&body)?;
    writer.flush()
}

fn error_response(id: Value, error: RpcError) -> Value {
    json!({ "jsonrpc": "2.0", "id": id, "error": error })
}

/// Handle a message, a single request or a batch of them, and return the response to write, if any: notifications get none.
fn handle_message<D>(body: &[u8], dispatch: &D, document: &Value) -> Option<Value>
where
    D: Fn(&str, Value) -> Result<Value, RpcError>,
{
    let message: Value = match serde_json::from_slice(body) {
        Ok(message) => message,
        Err(err) => return Some(error_response(Value::Null, RpcError::parse_error(err))),
    };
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
    use std::io::Cursor;

    fn frame(body: &str) -> String {
        format!("Content-Length: {}\r\n\r\n{}", body.len(), body)
    }

    fn dispatch(method: &str, params: Value) -> Result<Value, RpcError> {
        match method {
            "echo" => Ok(params),
            "boom" => panic!("boom"),
            _ => Err(RpcError::method_not_found(method)),
        }
    }

    /// Serve `input` and return the responses written.
    fn run(input: &str) -> Vec<Value> {
        let mut output = Vec::new();
        serve(Cursor::new(input.as_bytes()), &mut output, dispatch, &json!({ "openrpc": "1.3.2" })).unwrap();
        let mut reader = Cursor::new(output);
        let mut responses = Vec::new();
        while let Some(body) = read_message(&mut reader).unwrap() {
            responses.push(serde_json::from_slice(&body).unwrap());
        }
        responses
    }

    #[test]
    fn requests_in_order() {
        let input = frame(r#"{"jsonrpc":"2.0","id":1,"method":"echo","params":{"a":1}}"#)
            + &frame(r#"{"jsonrpc":"2.0","id":"x","method":"nope"}"#)
            + &frame(r#"{"jsonrpc":"2.0","id":2,"method":"rpc.discover"}"#);
        let responses = run(&input);
        assert_eq!(responses[0], json!({ "jsonrpc": "2.0", "id": 1, "result": { "a": 1 } }));
        assert_eq!(responses[1]["id"], json!("x"));
        assert_eq!(responses[1]["error"]["code"], json!(RpcError::METHOD_NOT_FOUND));
        assert_eq!(responses[2]["result"], json!({ "openrpc": "1.3.2" }));
        assert_eq!(responses.len(), 3);
    }

    #[test]
    fn notifications_get_no_response() {
        let input = frame(r#"{"jsonrpc":"2.0","method":"echo"}"#) + &frame(r#"[{"jsonrpc":"2.0","method":"echo"}]"#);
        assert_eq!(run(&input), Vec::<Value>::new());
    }

    #[test]
    fn invalid_messages() {
        let input = frame("{")
            + &frame("[]")
            + &frame(r#"{"jsonrpc":"1.0","id":1,"method":"echo"}"#)
            + &frame(r#"{"jsonrpc":"2.0","id":2,"method":"echo","params":"x"}"#)
            + &frame(r#"{"jsonrpc":"2.0","id":3,"method":"boom"}"#);
        let codes: Vec<(Value, Value)> = run(&input).iter().map(|r| (r["id"].clone(), r["error"]["code"].clone())).collect();
        assert_eq!(
            codes,
            vec![
                (Value::Null, json!(RpcError::PARSE_ERROR)),
                (Value::Null, json!(RpcError::INVALID_REQUEST)),
                (json!(1), json!(RpcError::INVALID_REQUEST)),
                (json!(2), json!(RpcError::INVALID_REQUEST)),
                (json!(3), json!(RpcError::INTERNAL_ERROR)),
            ]
        );
    }

    #[test]
    fn batch() {
        let input = frame(
            r#"[{"jsonrpc":"2.0","id":1,"method":"echo","params":[1]},{"jsonrpc":"2.0","method":"echo"},{"jsonrpc":"2.0","id":2,"method":"nope"}]"#,
        );
        let responses = run(&input);
        assert_eq!(responses.len(), 1);
        let batch = responses[0].as_array().unwrap();
        assert_eq!(batch.len(), 2);
        assert_eq!(batch[0]["result"], json!([1]));
        assert_eq!(batch[1]["error"]["code"], json!(RpcError::METHOD_NOT_FOUND));
    }

    #[test]
    fn broken_framing_is_an_error() {
        let serve_str = |input: &str| serve(Cursor::new(input.as_bytes()), Vec::new(), dispatch, &Value::Null);
        assert!(serve_str("Content-Length: 10\r\n").is_err());
        assert!(serve_str("Content-Length: 10\r\n\r\n{}").is_err());
        assert!(serve_str("Content-Type: application/json\r\n\r\n{}").is_err());
        assert!(serve_str("Content-Length: x\r\n\r\n").is_err());
    }
}
