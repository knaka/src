package crosscall

import (
	"context"
	"errors"
	"io"
	"reflect"
	"sync"
	"testing"
)

// connect returns a client of s, which serves it in this process over a pair of pipes, until the client is closed.
func connect(t *testing.T, s *Server) *Client {
	t.Helper()
	requestR, requestW := io.Pipe()
	responseR, responseW := io.Pipe()
	served := make(chan error, 1)
	go (func() {
		err := s.Serve(context.Background(), requestR, responseW)
		// Ends the reading of the client, as a worker that exits would.
		_ = responseW.Close()
		served <- err
	})()
	c := newClient(responseR, requestW, func() error { return <-served })
	t.Cleanup(func() {
		if err := c.Close(); err != nil {
			t.Error(err)
		}
	})
	return c
}

// collectStream returns the items of count up to n, failing at failAt if it is not 0, and the error that ends them.
func collectStream(c *Client, n, failAt int) ([]int, error) {
	var got []int
	for item, err := range CallStream[int](context.Background(), c, "count", countParams{N: n, FailAt: failAt}) {
		if err != nil {
			return got, err
		}
		got = append(got, item)
	}
	return got, nil
}

func TestCall(t *testing.T) {
	c := connect(t, testServer(t, 0))
	var result echoParams
	if err := c.Call(context.Background(), "echo", echoParams{A: 42}, &result); err != nil || result.A != 42 {
		t.Errorf("Call(echo) = %v, %v", result, err)
	}
	var rpcErr *Error
	if err := c.Call(context.Background(), "nosuch", nil, nil); !errors.As(err, &rpcErr) || rpcErr.Code != CodeMethodNotFound {
		t.Errorf("Call(nosuch) = %v, want method not found", err)
	}
}

func TestCallStream(t *testing.T) {
	c := connect(t, streamServer(t))
	got, err := collectStream(c, 3, 0)
	if err != nil || !reflect.DeepEqual(got, []int{1, 2, 3}) {
		t.Errorf("CallStream(count 3) = %v, %v", got, err)
	}
	if got, err := collectStream(c, 0, 0); err != nil || len(got) != 0 {
		t.Errorf("CallStream(count 0) = %v, %v, want nothing", got, err)
	}
}

func TestCallStreamEndsWithTheErrorOfTheWorker(t *testing.T) {
	c := connect(t, streamServer(t))
	got, err := collectStream(c, 5, 3)
	var rpcErr *Error
	if !reflect.DeepEqual(got, []int{1, 2}) || !errors.As(err, &rpcErr) || rpcErr.Code != 7 {
		t.Errorf("CallStream(count 5, fail at 3) = %v, %v, want 1, 2 and the error of code 7", got, err)
	}
}

func TestCallStreamCanBeLeft(t *testing.T) {
	c := connect(t, streamServer(t))
	for range CallStream[int](context.Background(), c, "count", countParams{N: 100}) {
		break
	}
	// The items left behind must not get in the way of the next call.
	if got, err := collectStream(c, 2, 0); err != nil || !reflect.DeepEqual(got, []int{1, 2}) {
		t.Errorf("CallStream after leaving one = %v, %v", got, err)
	}
}

func TestCallsInsideAStream(t *testing.T) {
	c := connect(t, streamServer(t))
	var inner []int
	for item, err := range CallStream[int](context.Background(), c, "count", countParams{N: 2}) {
		if err != nil {
			t.Fatal(err)
		}
		// Another call while the items of the first are being taken, which waits for its response before the first goes on.
		got, err := collectStream(c, item, 0)
		if err != nil {
			t.Fatal(err)
		}
		inner = append(inner, len(got))
	}
	if !reflect.DeepEqual(inner, []int{1, 2}) {
		t.Errorf("inner calls got %v items, want 1 and 2", inner)
	}
}

func TestStreamsAtOnce(t *testing.T) {
	s := streamServer(t)
	s.Concurrency = 4
	c := connect(t, s)
	var wg sync.WaitGroup
	for n := 1; n <= 8; n++ {
		wg.Go(func() {
			got, err := collectStream(c, n*10, 0)
			if err != nil || len(got) != n*10 || got[len(got)-1] != n*10 {
				t.Errorf("CallStream(count %d) got %d items, %v", n*10, len(got), err)
			}
		})
	}
	wg.Wait()
}

func TestCallStreamAfterTheConnectionHasEnded(t *testing.T) {
	c := connect(t, streamServer(t))
	_ = c.stdin.Close()
	<-c.readDone
	if _, err := collectStream(c, 1, 0); !errors.Is(err, ErrClosed) {
		t.Errorf("CallStream after the end = %v, want ErrClosed", err)
	}
}
