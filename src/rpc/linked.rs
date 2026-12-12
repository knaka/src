//! A worker linked into the program as a static library, which exports a function of C that handles a JSON-RPC message, as cmd/gworker/clib.go does: the frontend's side.

use std::ffi::{c_char, c_void, CStr, CString};

use super::Client;

/// The callback that `CallFn` passes each notification of a call to, a NUL-terminated string valid during the callback, with the data it was given.
pub type NotifyFn = unsafe extern "C" fn(data: *mut c_void, message: *const c_char);

/// The function of a worker that handles a JSON-RPC message, a NUL-terminated string. It passes each notification of the call to `notify` with `data` before it returns, and returns the response, or NULL if there is none, to be released with the worker's `FreeFn`.
pub type CallFn = unsafe extern "C" fn(
    request: *const c_char,
    notify: NotifyFn,
    data: *mut c_void,
) -> *mut c_char;

/// The function of a worker that releases a response of its `CallFn`.
pub type FreeFn = unsafe extern "C" fn(response: *mut c_char);

/// The type of the data that `notify` is given: the function of the client that takes the messages of the worker.
type Deliver<'a> = &'a mut dyn FnMut(&[u8]);

unsafe extern "C" fn notify(data: *mut c_void, message: *const c_char) {
    // SAFETY: data points to the Deliver of the call, which lasts until the call returns, and message is valid during the callback, as CallFn promises.
    let deliver = unsafe { &mut *data.cast::<Deliver>() };
    deliver(unsafe { CStr::from_ptr(message) }.to_bytes());
}

impl Client {
    /// A client of a worker linked in, which exports `call` and `free`.
    ///
    /// # Safety
    ///
    /// `call` and `free` must behave as `CallFn` and `FreeFn` tell, and `call` must allow calls from several threads at once.
    pub unsafe fn linked_c(call: CallFn, free: FreeFn) -> Self {
        Client::linked(move |request, mut deliver: Deliver| {
            let request = CString::new(request).expect("JSON has no NUL in it");
            let data = (&mut deliver as *mut Deliver).cast::<c_void>();
            // SAFETY: As the caller of linked_c promises, and data lasts as long as the call.
            let response = unsafe { call(request.as_ptr(), notify, data) };
            if response.is_null() {
                return;
            }
            // SAFETY: A response is a NUL-terminated string, released here only once, after it is read.
            deliver(unsafe { CStr::from_ptr(response) }.to_bytes());
            unsafe { free(response) };
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};
    use std::ffi::CString;

    /// A worker of C in Rust, which answers any request with the items 1 and 2 and the result of a stream of them.
    unsafe extern "C" fn counting_call(
        request: *const c_char,
        notify: NotifyFn,
        data: *mut c_void,
    ) -> *mut c_char {
        let request: Value =
            serde_json::from_slice(unsafe { CStr::from_ptr(request) }.to_bytes()).unwrap();
        let id = request["id"].clone();
        for item in [1, 2] {
            let message = json!({ "jsonrpc": "2.0", "method": "$/item", "params": { "id": id, "item": item } });
            let message = CString::new(message.to_string()).unwrap();
            unsafe { notify(data, message.as_ptr()) };
        }
        let response = json!({ "jsonrpc": "2.0", "id": id, "result": { "count": 2 } });
        CString::new(response.to_string()).unwrap().into_raw()
    }

    unsafe extern "C" fn counting_free(response: *mut c_char) {
        drop(unsafe { CString::from_raw(response) });
    }

    #[test]
    fn items_and_the_result_come_through_the_functions() {
        // SAFETY: The functions above keep to the convention.
        let client = unsafe { Client::linked_c(counting_call, counting_free) };
        let items: Vec<i64> = client
            .call_stream("count", &json!({}))
            .collect::<Result<_, _>>()
            .unwrap();
        assert_eq!(items, [1, 2]);
        let result: Value = client.call("count", &json!({})).unwrap();
        assert_eq!(result, json!({ "count": 2 }));
    }
}
