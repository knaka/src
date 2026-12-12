// Main package. gworker is the Go worker, the counterpart of src/bin/rworker/ and lean/bin/lworker.lean.
//
// Usage:
//
//	gworker greet [<name>...]
//	    Greet the given name, World by default.
//	    Given more than one, greet each in turn, one per line, as the method greetEach streams them, and stop at the first name that is not accepted.
//	gworker schema
//	    Print the OpenRPC document of the methods this worker exports.
//	gworker rpc [--concurrency=<n>]
//	    Serve the methods as JSON-RPC 2.0 over stdin and stdout, framed with Content-Length headers, until stdin ends.
//	    Requests are handled concurrently, up to <n> at once, the number of CPUs by default, and responses may come in another order.
//
// Built with the tag clib as a c-archive, it is a static library that serves the methods to the program it is linked into, through functions of C instead of a pipe (clib.go).
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"

	"github.com/knaka/src/go/rpcworker"
)

const version = "0.1.0"

// methods are the methods this worker exports over RPC.
var methods = []rpcworker.Method{
	rpcworker.NewMethod("greet", "Greet the given name.", greetChecked, errInvalidName),
	rpcworker.NewStreamMethod("greetEach", "Greet each of the given names, sending the greetings one by one as they are made.", greetEach, errInvalidName),
}

// newServer returns the server of the methods, for `gworker rpc` and for the frontends that link the worker in as a library, through clib.go.
func newServer() (*rpcworker.Server, error) {
	return rpcworker.NewServer("gworker", version, methods...)
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "Error: %v\n", err)
		os.Exit(1)
	}
}

const usage = "usage: gworker greet [<name>...] | gworker schema | gworker rpc [--concurrency=<n>]"

// cliError turns err into the error to show on the command line: the detail of a *rpcworker.Error, if it has one.
func cliError(err error) error {
	var rpcErr *rpcworker.Error
	if errors.As(err, &rpcErr) {
		var detail string
		if json.Unmarshal(rpcErr.Data, &detail) == nil {
			return errors.New(detail)
		}
	}
	return err
}

func run(args []string) error {
	if len(args) == 0 {
		return errors.New(usage)
	}
	server, err := newServer()
	if err != nil {
		return err
	}
	switch args[0] {
	case "greet":
		if len(args) > 2 {
			fmt.Println("Greeting by iteration.")
			for result, err := range greetEach(context.Background(), GreetEachParams{Names: args[1:]}) {
				if err != nil {
					return cliError(err)
				}
				fmt.Println(result.Message)
			}
			return nil
		}
		name := "World"
		if len(args) == 2 {
			name = args[1]
		}
		result, err := greetChecked(context.Background(), GreetParams{Name: name})
		if err != nil {
			return cliError(err)
		}
		fmt.Println(result.Message)
		return nil
	case "schema":
		doc, err := json.MarshalIndent(server.Document(), "", "  ")
		if err != nil {
			return err
		}
		fmt.Println(string(doc))
		return nil
	case "rpc":
		fs := flag.NewFlagSet("gworker rpc", flag.ContinueOnError)
		fs.IntVar(&server.Concurrency, "concurrency", 0, "the number of requests to handle at once (default: the number of CPUs)")
		if err := fs.Parse(args[1:]); err != nil {
			return err
		}
		if fs.NArg() > 0 {
			return errors.New(usage)
		}
		return server.Serve(context.Background(), os.Stdin, os.Stdout)
	default:
		return errors.New(usage)
	}
}
