// Main package. gworker is the Go worker, the counterpart of src/bin/rworker.rs and lean/bin/lworker.lean.
//
// Usage:
//
//	gworker greet [<name>]
//	    Greet the given name, World by default.
//	gworker schema
//	    Print the OpenRPC document of the methods this worker exports.
//	gworker rpc [--concurrency=<n>]
//	    Serve the methods as JSON-RPC 2.0 over stdin and stdout, framed with Content-Length headers, until stdin ends.
//	    Requests are handled concurrently, up to <n> at once, the number of CPUs by default, and responses may come in another order.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"

	"github.com/knaka/src/go/stdiorpc"
)

const version = "0.1.0"

// methods are the methods this worker exports over RPC.
var methods = []stdiorpc.Method{
	stdiorpc.NewMethod("greet", "Greet the given name.", greetChecked, errInvalidName),
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "Error: %v\n", err)
		os.Exit(1)
	}
}

const usage = "usage: gworker greet [<name>] | gworker schema | gworker rpc [--concurrency=<n>]"

func run(args []string) error {
	if len(args) == 0 {
		return errors.New(usage)
	}
	server, err := stdiorpc.NewServer("gworker", version, methods...)
	if err != nil {
		return err
	}
	switch args[0] {
	case "greet":
		if len(args) > 2 {
			return errors.New(usage)
		}
		name := "World"
		if len(args) == 2 {
			name = args[1]
		}
		result, err := greetChecked(context.Background(), GreetParams{Name: name})
		if err != nil {
			var rpcErr *stdiorpc.Error
			if errors.As(err, &rpcErr) {
				var detail string
				if json.Unmarshal(rpcErr.Data, &detail) == nil {
					return errors.New(detail)
				}
			}
			return err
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
