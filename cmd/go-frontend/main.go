// Main package. go-frontend greets each name given through rs-worker, the Rust worker, which it runs as a child process and calls over JSON-RPC on its stdin and stdout, with the client generated from the worker's OpenRPC document. The calls are made concurrently over the one connection.
//
// Usage: go-frontend [--worker=<path>] [names...]
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"sync"

	"github.com/knaka/src/cmd/go-frontend/rsworker"
	"github.com/knaka/src/go/stdiorpc"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "go-frontend: %v\n", err)
		os.Exit(1)
	}
}

func run(args []string) (err error) {
	fs := flag.NewFlagSet("go-frontend", flag.ContinueOnError)
	workerPath := fs.String("worker", rsworker.WorkerPath, "the rs-worker binary to run")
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
	rpc, err := stdiorpc.Start(*workerPath, "rpc")
	if err != nil {
		return err
	}
	defer (func() {
		if closeErr := rpc.Close(); closeErr != nil && err == nil {
			err = closeErr
		}
	})()
	client := rsworker.NewClient(rpc)

	ctx := context.Background()
	results := make([]rsworker.GreetResult, len(names))
	errs := make([]error, len(names))
	var wg sync.WaitGroup
	for i, name := range names {
		wg.Go(func() {
			results[i], errs[i] = client.Greet(ctx, rsworker.GreetParams{Name: name})
		})
	}
	wg.Wait()

	failed := false
	for i, name := range names {
		var rpcErr *stdiorpc.Error
		switch {
		case errs[i] == nil:
			fmt.Println(results[i].Message)
		case errors.As(errs[i], &rpcErr) && rpcErr.Code == rsworker.GreetErrorNotAcceptedAsAName:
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
