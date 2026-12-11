// Main package. cgreet greets a name by calling the Rust library, through the C interface in src/cgreet.rs, linked in statically with cgo.
//
// Usage:
//
//	cgreet [--unchecked] [<name>]
//	    Greet the given name, World by default. A name that is not accepted is an error, unless --unchecked is given.
//
// The library is .target/cgo/debug/libsrc.a, which the task go:rslib builds, writing its header greeting.h here too. The task go:cgreet builds it and runs cgreet.
package main

/*
// go build passes the flags below to the linker, with ${SRCDIR} as the directory of this file, so the package itself tells where the library is.
// To tell it from outside instead, drop the line of libsrc.a and either:
// - set CGO_LDFLAGS for go build, as CGO_LDFLAGS="$PWD/.target/cgo/debug/libsrc.a" go build ./cmd-sandbox/cgreet, or
// - write a pkg-config file for the library and `#cgo pkg-config: <name>` here, finding it on PKG_CONFIG_PATH.
#cgo LDFLAGS: ${SRCDIR}/../../.target/cgo/debug/libsrc.a
// The native libraries the Rust standard library needs, as `cargo rustc -- --print native-static-libs` tells them.
#cgo darwin LDFLAGS: -lSystem -lc -lm
#cgo linux LDFLAGS: -lgcc_s -lutil -lrt -lpthread -lm -ldl -lc

#include <stdlib.h>

// The declarations of the functions, which cbindgen writes from src/cgreet.rs, so that they cannot drift from the library.
#include "greeting.h"
*/
import "C"

import (
	"errors"
	"flag"
	"fmt"
	"os"
	"unsafe"
)

// greet returns a greeting to name, whatever it is.
func greet(name string) (string, error) {
	cName := C.CString(name)
	defer (func() { C.free(unsafe.Pointer(cName)) })()
	cGreeting := C.greeting_greet(cName)
	if cGreeting == nil {
		return "", fmt.Errorf("%q cannot be greeted: it has a NUL or is not UTF-8", name)
	}
	defer (func() { C.greeting_free(cGreeting) })()
	return C.GoString(cGreeting), nil
}

// isValidName tells whether name is accepted as a name.
func isValidName(name string) bool {
	cName := C.CString(name)
	defer (func() { C.free(unsafe.Pointer(cName)) })()
	return bool(C.greeting_is_valid_name(cName))
}

func run(args []string) error {
	fs := flag.NewFlagSet("cgreet", flag.ContinueOnError)
	unchecked := fs.Bool("unchecked", false, "greet the name even if it is not accepted as a name")
	if err := fs.Parse(args); err != nil {
		return err
	}
	name := "World"
	switch fs.NArg() {
	case 0:
	case 1:
		name = fs.Arg(0)
	default:
		return errors.New("usage: cgreet [--unchecked] [<name>]")
	}
	if !*unchecked && !isValidName(name) {
		return fmt.Errorf("%q is not accepted as a name", name)
	}
	greeting, err := greet(name)
	if err != nil {
		return err
	}
	fmt.Println(greeting)
	return nil
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "cgreet: %v\n", err)
		os.Exit(1)
	}
}
