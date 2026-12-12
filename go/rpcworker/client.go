// Package rpcworker speaks JSON-RPC 2.0 between a frontend and a worker, a child process that serves it over its stdin and stdout, with each message framed as in LSP: a Content-Length header, an empty line, and the JSON body of that many bytes.
//
// Client is the frontend's side: calls can be made concurrently, as they are told apart by their request IDs, so the worker may answer them in any order. Server is the worker's side: it handles requests concurrently and describes its methods, declared with NewMethod, in an OpenRPC document generated from their Go types.
package rpcworker

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
)

// Error is a JSON-RPC error that the worker returned.
type Error struct {
	Code    int64           `json:"code"`
	Message string          `json:"message"`
	Data    json.RawMessage `json:"data,omitempty"`
}

func (e *Error) Error() string {
	if len(e.Data) > 0 {
		return fmt.Sprintf("JSON-RPC error %d: %s: %s", e.Code, e.Message, e.Data)
	}
	return fmt.Sprintf("JSON-RPC error %d: %s", e.Code, e.Message)
}

// ErrClosed is returned by calls made after the connection to the worker has ended.
var ErrClosed = errors.New("rpcworker: the connection to the worker has ended")

type request struct {
	JSONRPC string `json:"jsonrpc"`
	ID      int64  `json:"id"`
	Method  string `json:"method"`
	Params  any    `json:"params,omitempty"`
}

type response struct {
	ID     *int64          `json:"id"`
	Result json.RawMessage `json:"result"`
	Error  *Error          `json:"error"`
}

// Client is a connection to a worker process.
type Client struct {
	cmd   *exec.Cmd
	stdin io.WriteCloser

	writeMu sync.Mutex

	mu      sync.Mutex
	nextID  int64
	pending map[int64]chan response
	// err is why the connection ended, once it has.
	err error

	// readDone is closed when the worker's stdout has been read to its end.
	readDone chan struct{}
}

// Start runs the worker at path with args, which must make it serve JSON-RPC over its stdin and stdout. The worker's stderr goes to ours.
func Start(path string, args ...string) (*Client, error) {
	cmd := exec.Command(path, args...)
	cmd.Stderr = os.Stderr
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	c := &Client{
		cmd:      cmd,
		stdin:    stdin,
		pending:  map[int64]chan response{},
		readDone: make(chan struct{}),
	}
	go c.readLoop(bufio.NewReader(stdout))
	return c, nil
}

// Close ends the worker's stdin, which tells it to exit, and waits for it.
func (c *Client) Close() error {
	c.writeMu.Lock()
	err := c.stdin.Close()
	c.writeMu.Unlock()
	<-c.readDone
	if waitErr := c.cmd.Wait(); waitErr != nil {
		return waitErr
	}
	return err
}

// Call calls method with params, which are marshaled to JSON and omitted if nil, and unmarshals the result into result, unless it is nil. An error the worker returns is an *Error.
func (c *Client) Call(ctx context.Context, method string, params any, result any) error {
	c.mu.Lock()
	if c.err != nil {
		c.mu.Unlock()
		return c.err
	}
	c.nextID++
	id := c.nextID
	ch := make(chan response, 1)
	c.pending[id] = ch
	c.mu.Unlock()

	body, err := json.Marshal(request{JSONRPC: "2.0", ID: id, Method: method, Params: params})
	if err == nil {
		err = c.write(body)
	}
	if err != nil {
		c.forget(id)
		return err
	}

	select {
	case <-ctx.Done():
		c.forget(id)
		return ctx.Err()
	case resp, ok := <-ch:
		if !ok {
			return c.closedErr()
		}
		if resp.Error != nil {
			return resp.Error
		}
		if result == nil {
			return nil
		}
		return json.Unmarshal(resp.Result, result)
	}
}

func (c *Client) forget(id int64) {
	c.mu.Lock()
	delete(c.pending, id)
	c.mu.Unlock()
}

func (c *Client) closedErr() error {
	c.mu.Lock()
	defer (func() { c.mu.Unlock() })()
	return c.err
}

func (c *Client) write(body []byte) error {
	c.writeMu.Lock()
	defer (func() { c.writeMu.Unlock() })()
	if _, err := fmt.Fprintf(c.stdin, "Content-Length: %d\r\n\r\n", len(body)); err != nil {
		return err
	}
	_, err := c.stdin.Write(body)
	return err
}

// readLoop reads the responses and hands each to the call waiting for it, until the worker's stdout ends. Then it fails the calls still waiting.
func (c *Client) readLoop(r *bufio.Reader) {
	defer (func() { close(c.readDone) })()
	var err error
	for {
		var body []byte
		body, err = readMessage(r)
		if err != nil {
			break
		}
		var resp response
		// A response without an ID answers a request the worker could not read, which this client does not send. Batches are not sent either.
		if json.Unmarshal(body, &resp) != nil || resp.ID == nil {
			continue
		}
		c.mu.Lock()
		ch, ok := c.pending[*resp.ID]
		delete(c.pending, *resp.ID)
		c.mu.Unlock()
		if ok {
			ch <- resp
		}
	}
	if errors.Is(err, io.EOF) {
		err = ErrClosed
	} else {
		err = fmt.Errorf("%w: %w", ErrClosed, err)
	}
	c.mu.Lock()
	c.err = err
	for id, ch := range c.pending {
		close(ch)
		delete(c.pending, id)
	}
	c.mu.Unlock()
}

// readMessage reads the body of the next message. It returns io.EOF if the input ends before the message starts.
func readMessage(r *bufio.Reader) ([]byte, error) {
	length := -1
	atStart := true
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			if errors.Is(err, io.EOF) {
				if atStart && line == "" {
					return nil, io.EOF
				}
				// Not io.EOF, which would be taken for the input ending between messages.
				err = io.ErrUnexpectedEOF
			}
			return nil, fmt.Errorf("reading the headers: %w", err)
		}
		atStart = false
		header := strings.TrimRight(line, "\r\n")
		if header == "" {
			break
		}
		name, value, ok := strings.Cut(header, ":")
		if !ok {
			return nil, fmt.Errorf("malformed header: %q", header)
		}
		if strings.EqualFold(strings.TrimSpace(name), "Content-Length") {
			length, err = strconv.Atoi(strings.TrimSpace(value))
			if err != nil || length < 0 {
				return nil, fmt.Errorf("invalid Content-Length: %q", value)
			}
		}
	}
	if length < 0 {
		return nil, errors.New("no Content-Length header")
	}
	body := make([]byte, length)
	if _, err := io.ReadFull(r, body); err != nil {
		if errors.Is(err, io.EOF) {
			// ReadFull tells io.EOF when no byte was read, but the message has started.
			err = io.ErrUnexpectedEOF
		}
		return nil, fmt.Errorf("reading the body: %w", err)
	}
	return body, nil
}
