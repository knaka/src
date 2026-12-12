// Main package. go-rfrontend greets each name given through rworker, the Rust worker, which it runs as a child process and calls over JSON-RPC on its stdin and stdout, with the client generated from the worker's OpenRPC document. The calls are made concurrently over the one connection.
//
// Usage: go-rfrontend [--worker=<path>] [names...]
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"sync"

	"github.com/knaka/src/cmd/go-rfrontend/rworker"
	"github.com/knaka/src/go/crosscall"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "go-rfrontend: %v\n", err)
		os.Exit(1)
	}
}

func run(args []string) (err error) {
	fs := flag.NewFlagSet("go-rfrontend", flag.ContinueOnError)
	workerPath := fs.String("worker", rworker.WorkerPath, "the rworker binary to run")
	if err = fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return nil
		}
		return
	}
	names := fs.Args()
	if len(names) == 0 {
		names = []string{"World"}
	}
	rpc, err := crosscall.Start(*workerPath, "rpc")
	if err != nil {
		return err
	}
	defer (func() {
		if closeErr := rpc.Close(); closeErr != nil && err == nil {
			err = closeErr
		}
	})()
	client := rworker.NewClient(rpc)

	ctx := context.Background()
	results := make([]rworker.GreetResult, len(names))
	errs := make([]error, len(names))
	var wg sync.WaitGroup
	for i, name := range names {
		wg.Go(func() {
			results[i], errs[i] = client.Greet(ctx, rworker.GreetParams{Name: name})
		})
	}
	wg.Wait()

	failed := false
	for i, name := range names {
		var rpcErr *crosscall.Error
		switch {
		case errs[i] == nil:
			fmt.Println(results[i].Message)
		// rworker refuses a name it does not accept as it reads the params, as the pattern in the schema says.
		case errors.As(errs[i], &rpcErr) && rpcErr.Code == crosscall.CodeInvalidParams:
			failed = true
			fmt.Fprintf(os.Stderr, "%q is not accepted as a name.\n", name)
		default:
			return errs[i]
		}
	}
	if failed {
		return errors.New("some names were not accepted")
	}
	return nil
}
