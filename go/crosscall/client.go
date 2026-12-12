// Package crosscall calls functions across the boundary of a process or a language, between a frontend and a worker it owns, as if they were its own: the calls go as JSON-RPC 2.0 messages, which the frontend's client, generated from the worker's OpenRPC document, hides.
//
// The worker is a child process that serves the calls over its stdin and stdout, with each message framed as in LSP: a Content-Length header, an empty line, and the JSON body of that many bytes. Or it is linked into the frontend as a library, and handles each message in a function call (Server.Handle).
//
// Client is the frontend's side: calls can be made concurrently, as they are told apart by their request IDs, so the worker may answer them in any order. CallStream takes the items of a streaming method, which come before its response as notifications. Server is the worker's side: it handles requests concurrently and describes its methods, declared with NewMethod and NewStreamMethod, in an OpenRPC document generated from their Go types.
package crosscall

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"iter"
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
var ErrClosed = errors.New("crosscall: the connection to the worker has ended")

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

// incoming is a message from the worker: a response, or a notification, which has a method and no id.
type incoming struct {
	response
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

// itemParams are the params of an ItemMethod notification, as this client reads them: its requests have integer IDs.
type itemParams struct {
	ID   int64           `json:"id"`
	Item json.RawMessage `json:"item"`
}

// pendingCall is a call waiting for its response, which gathers the items of a streaming method that come before it.
//
// The items are queued without limit rather than handed over one by one, so that reading never waits for the caller, who may make other calls while it goes through the items.
type pendingCall struct {
	mu    sync.Mutex
	items []json.RawMessage
	// done is set when the response has come, in resp, or the connection has ended, with resp nil.
	done bool
	resp *response
	// signal is sent to, without blocking, when there is something new to take.
	signal chan struct{}
}

func newPendingCall() *pendingCall {
	return &pendingCall{signal: make(chan struct{}, 1)}
}

func (p *pendingCall) wake() {
	select {
	case p.signal <- struct{}{}:
	default:
	}
}

func (p *pendingCall) addItem(item json.RawMessage) {
	p.mu.Lock()
	p.items = append(p.items, item)
	p.mu.Unlock()
	p.wake()
}

// finish ends the call with resp, or with nil if the connection has ended.
func (p *pendingCall) finish(resp *response) {
	p.mu.Lock()
	p.done, p.resp = true, resp
	p.mu.Unlock()
	p.wake()
}

// take returns the items that have come since it was last called, and whether the call has ended, with its response.
func (p *pendingCall) take() (items []json.RawMessage, done bool, resp *response) {
	p.mu.Lock()
	defer (func() { p.mu.Unlock() })()
	items, p.items = p.items, nil
	return items, p.done, p.resp
}

// Client is a connection to a worker process.
type Client struct {
	stdin io.WriteCloser
	// wait waits for the worker to exit, if there is a process to wait for.
	wait func() error

	writeMu sync.Mutex

	mu      sync.Mutex
	nextID  int64
	pending map[int64]*pendingCall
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
	return newClient(stdout, stdin, cmd.Wait), nil
}

// newClient returns a client that reads the messages of the worker from r and writes its requests to w, which Close closes before calling wait, if it is not nil.
func newClient(r io.Reader, w io.WriteCloser, wait func() error) *Client {
	c := &Client{
		stdin:    w,
		wait:     wait,
		pending:  map[int64]*pendingCall{},
		readDone: make(chan struct{}),
	}
	go c.readLoop(bufio.NewReader(r))
	return c
}

// Close ends the worker's stdin, which tells it to exit, and waits for it.
func (c *Client) Close() error {
	c.writeMu.Lock()
	err := c.stdin.Close()
	c.writeMu.Unlock()
	<-c.readDone
	if c.wait != nil {
		if waitErr := c.wait(); waitErr != nil {
			return waitErr
		}
	}
	return err
}

// send sends a request for method with params, and returns its ID and the call that waits for its response.
func (c *Client) send(method string, params any) (int64, *pendingCall, error) {
	c.mu.Lock()
	if c.err != nil {
		c.mu.Unlock()
		return 0, nil, c.err
	}
	c.nextID++
	id := c.nextID
	p := newPendingCall()
	c.pending[id] = p
	c.mu.Unlock()

	body, err := json.Marshal(request{JSONRPC: "2.0", ID: id, Method: method, Params: params})
	if err == nil {
		err = c.write(body)
	}
	if err != nil {
		c.forget(id)
		return 0, nil, err
	}
	return id, p, nil
}

// Call calls method with params, which are marshaled to JSON and omitted if nil, and unmarshals the result into result, unless it is nil. An error the worker returns is an *Error. The items of a streaming method are dropped; CallStream takes them.
func (c *Client) Call(ctx context.Context, method string, params any, result any) error {
	id, p, err := c.send(method, params)
	if err != nil {
		return err
	}
	for {
		select {
		case <-ctx.Done():
			c.forget(id)
			return ctx.Err()
		case <-p.signal:
		}
		_, done, resp := p.take()
		if !done {
			continue
		}
		if resp == nil {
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

// CallStream calls the streaming method with params, as Call does, and yields each of its items, unmarshaled into I, as it comes. It ends with the error the worker returns, after the items before it, or with an error if the worker has sent another number of items than its result tells.
//
// Stopping the iteration leaves the rest of the items to be dropped as they come.
func CallStream[I any](ctx context.Context, c *Client, method string, params any) iter.Seq2[I, error] {
	return func(yield func(I, error) bool) {
		var zero I
		id, p, err := c.send(method, params)
		if err != nil {
			yield(zero, err)
			return
		}
		// Harmless once the response has come, as reading has forgotten the call then.
		defer (func() { c.forget(id) })()
		count := 0
		for {
			select {
			case <-ctx.Done():
				yield(zero, ctx.Err())
				return
			case <-p.signal:
			}
			items, done, resp := p.take()
			for _, raw := range items {
				var item I
				if err := json.Unmarshal(raw, &item); err != nil {
					yield(zero, fmt.Errorf("crosscall: an item of %s: %w", method, err))
					return
				}
				count++
				if !yield(item, nil) {
					return
				}
			}
			if !done {
				continue
			}
			switch {
			case resp == nil:
				yield(zero, c.closedErr())
				return
			case resp.Error != nil:
				yield(zero, resp.Error)
				return
			}
			var result StreamResult
			if err := json.Unmarshal(resp.Result, &result); err != nil {
				yield(zero, fmt.Errorf("crosscall: the result of %s: %w", method, err))
				return
			}
			if result.Count != count {
				yield(zero, fmt.Errorf("crosscall: %d items of %s have come, but the worker tells it has sent %d", count, method, result.Count))
			}
			return
		}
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

// readLoop reads the messages of the worker until its stdout ends: it hands each response to the call waiting for it, and each item of a streaming method to the call it belongs to. Then it fails the calls still waiting.
func (c *Client) readLoop(r *bufio.Reader) {
	defer (func() { close(c.readDone) })()
	var err error
	for {
		var body []byte
		body, err = readMessage(r)
		if err != nil {
			break
		}
		var msg incoming
		if json.Unmarshal(body, &msg) != nil {
			continue
		}
		if msg.Method != "" {
			// Notifications other than the items are not expected, and dropped.
			var params itemParams
			if msg.Method != ItemMethod || json.Unmarshal(msg.Params, &params) != nil {
				continue
			}
			c.mu.Lock()
			p := c.pending[params.ID]
			c.mu.Unlock()
			if p != nil {
				p.addItem(params.Item)
			}
			continue
		}
		// A response without an ID answers a request the worker could not read, which this client does not send. Batches are not sent either.
		if msg.ID == nil {
			continue
		}
		c.mu.Lock()
		p := c.pending[*msg.ID]
		delete(c.pending, *msg.ID)
		c.mu.Unlock()
		if p != nil {
			p.finish(&msg.response)
		}
	}
	if errors.Is(err, io.EOF) {
		err = ErrClosed
	} else {
		err = fmt.Errorf("%w: %w", ErrClosed, err)
	}
	c.mu.Lock()
	c.err = err
	for id, p := range c.pending {
		p.finish(nil)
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
