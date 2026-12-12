//go:build clib

// The C interface of the worker, for a frontend that links it in as a static library, built with `go build -buildmode=c-archive -tags clib`, rather than running it as a process. Behind the tag, so that the worker itself is built without cgo.
//
// The frontend hands each JSON-RPC message to gworker_call, which returns the response. The notifications of the call, such as the items of a streaming method, are passed to the callback before it returns. The messages are NUL-terminated strings of JSON, which has no NUL in it. src/rpc/linked.rs is the frontend's side.

package main

/*
#include <stdlib.h>

// The callback of gworker_call, called with each notification of the call, and with the data given to gworker_call.
typedef void (*gworker_notify_cb)(void *data, const char *message);

// Go cannot call a C function pointer by itself.
static inline void gworker_call_notify_cb(gworker_notify_cb cb, void *data, const char *message) {
	cb(data, message);
}
*/
import "C"

import (
	"context"
	"sync"
	"unsafe"
)

var clibServer = sync.OnceValues(newServer)

// gworker_call handles the JSON-RPC message request, calling notify with data for each notification of the call before it returns, and returns the response, or NULL if there is none, as for a notification. The response is to be released with gworker_free. Calls can be made from several threads at once.
//
//export gworker_call
func gworker_call(request *C.char, notify C.gworker_notify_cb, data unsafe.Pointer) *C.char {
	server, err := clibServer()
	if err != nil {
		// The methods are fixed, so this is a bug of the worker, not of the call.
		panic(err)
	}
	response := server.Handle(context.Background(), []byte(C.GoString(request)), func(message []byte) {
		cMessage := C.CString(string(message))
		defer (func() { C.free(unsafe.Pointer(cMessage)) })()
		C.gworker_call_notify_cb(notify, data, cMessage)
	})
	if response == nil {
		return nil
	}
	return C.CString(string(response))
}

// gworker_free releases a response that gworker_call returned.
//
//export gworker_free
func gworker_free(response *C.char) {
	C.free(unsafe.Pointer(response))
}
