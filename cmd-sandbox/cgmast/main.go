// The C export of go/gmast, written by hand, built with `go build -buildmode=c-archive` into a static library, libgmast.a, with its header, libgmast.h, which go:rfront:run links into the Rust program src/rgmast.rs.
//
// A Go pointer may not be kept on the C side, so a document is handed out as a handle of runtime/cgo, an integer, which gmast_free_doc releases. Each function that can fail returns NULL, or an error message to be released with gmast_free_string.
package main

/*
#include <stdint.h>
#include <stdlib.h>

// The callback of gmast_walk, called with the kind of each node, and with the data given to gmast_walk.
typedef void (*gmast_kind_cb)(const char *kind, void *data);

// Go cannot call a C function pointer by itself.
static inline void gmast_call_kind_cb(gmast_kind_cb cb, const char *kind, void *data) {
	cb(kind, data);
}
*/
import "C"

import (
	"runtime/cgo"
	"unsafe"

	"github.com/knaka/src/go/gmast"
)

func cError(err error) *C.char {
	if err == nil {
		return nil
	}
	return C.CString(err.Error())
}

// gmast_new parses the Markdown file at path, and stores the handle of the document in *doc.
//
//export gmast_new
func gmast_new(path *C.char, doc *C.uintptr_t) *C.char {
	parsed, err := gmast.New(C.GoString(path))
	if err != nil {
		return cError(err)
	}
	*doc = C.uintptr_t(cgo.NewHandle(&parsed))
	return nil
}

// gmast_walk calls cb with the kind of each node of the document, in document order. The kind is valid only during the call.
//
//export gmast_walk
func gmast_walk(doc C.uintptr_t, cb C.gmast_kind_cb, data unsafe.Pointer) *C.char {
	parsed := cgo.Handle(doc).Value().(*gmast.Document)
	return cError(parsed.Walk(func(kind string) {
		cKind := C.CString(kind)
		defer (func() { C.free(unsafe.Pointer(cKind)) })()
		C.gmast_call_kind_cb(cb, cKind, data)
	}))
}

// gmast_count returns the number of nodes in the document, counted when it was parsed. The result is a Go type, which the header declares as GoInt64, an int64_t.
//
//export gmast_count
func gmast_count(doc C.uintptr_t) int64 {
	return int64(cgo.Handle(doc).Value().(*gmast.Document).Count)
}

// gmast_free_doc releases the document.
//
//export gmast_free_doc
func gmast_free_doc(doc C.uintptr_t) {
	cgo.Handle(doc).Delete()
}

// gmast_free_string releases an error message returned by the functions above.
//
//export gmast_free_string
func gmast_free_string(str *C.char) {
	C.free(unsafe.Pointer(str))
}

// A c-archive is built from a main package, whose main is not called.
func main() {}
