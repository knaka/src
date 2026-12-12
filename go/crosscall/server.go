package crosscall

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"runtime"
	"sync"
)

// DiscoverMethod is the method that every worker answers with its OpenRPC document, as the OpenRPC specification defines it.
const DiscoverMethod = "rpc.discover"

// Server serves methods over JSON-RPC 2.0, the worker's side of a Client.
type Server struct {
	methods  map[string]*Method
	document Object
	// Concurrency is the number of requests handled at once. Zero means the number of CPUs.
	Concurrency int
}

// NewServer returns a server of methods, which describes them in its OpenRPC document with title and version.
func NewServer(title, version string, methods ...Method) (*Server, error) {
	document, err := OpenRPCDocument(title, version, methods)
	if err != nil {
		return nil, err
	}
	s := &Server{methods: map[string]*Method{}, document: document}
	for i := range methods {
		m := &methods[i]
		if _, dup := s.methods[m.Name]; dup || m.Name == DiscoverMethod {
			return nil, fmt.Errorf("crosscall: method %q is defined twice", m.Name)
		}
		s.methods[m.Name] = m
	}
	return s, nil
}

// Document returns the OpenRPC document of the methods.
func (s *Server) Document() Object {
	return s.document
}

// Serve reads requests from r until it ends, handles each on a goroutine of its own, up to Concurrency at once, and writes each response to w as soon as it is ready, so that responses may come in another order than their requests.
//
// When Concurrency requests are running, reading waits for one of them to finish, which holds the caller back through the pipe. When the input ends, the requests read so far are handled and their responses written before Serve returns.
//
// Serve returns an error if the input ends in the middle of a message or its headers cannot be read, as the stream cannot be resynchronized then, or if writing fails. A body that is not a valid request is answered with a JSON-RPC error, and serving goes on.
func (s *Server) Serve(ctx context.Context, r io.Reader, w io.Writer) error {
	concurrency := s.Concurrency
	if concurrency <= 0 {
		concurrency = runtime.NumCPU()
	}
	var (
		writeMu  sync.Mutex
		writeErr error
		wg       sync.WaitGroup
	)
	// respond writes a message, a response or a notification, and returns why writing failed, if it has.
	respond := func(response any) error {
		body := marshalMessage(response)
		// The header and the body in one write, so that the message is not split up even if w is unbuffered.
		framed := append(fmt.Appendf(nil, "Content-Length: %d\r\n\r\n", len(body)), body...)
		writeMu.Lock()
		defer (func() { writeMu.Unlock() })()
		if writeErr == nil {
			_, writeErr = w.Write(framed)
		}
		return writeErr
	}
	slots := make(chan struct{}, concurrency)

	br := bufio.NewReader(r)
	var readErr error
	for {
		body, err := readMessage(br)
		if err != nil {
			if !errors.Is(err, io.EOF) {
				readErr = err
			}
			break
		}
		var message json.RawMessage
		if err := json.Unmarshal(body, &message); err != nil {
			_ = respond(errorResponse(nil, newError(CodeParseError, "Parse error", err.Error())))
			continue
		}
		slots <- struct{}{}
		wg.Go(func() {
			defer (func() { <-slots })()
			if response, ok := s.handleMessage(ctx, message, respond); ok {
				_ = respond(response)
			}
		})
	}
	wg.Wait()
	return errors.Join(readErr, writeErr)
}

// Handle handles a single message, a request or a batch of them, in the caller's goroutine, for a worker that is linked into its frontend as a library rather than run as a process. It returns the response, or nil if there is none, as for a notification.
//
// Each notification that the methods send, such as the items of a streaming method, is passed to notify before Handle returns, in the caller's goroutine too. Calls of Handle can be made concurrently, as Serve handles requests.
func (s *Server) Handle(ctx context.Context, message []byte, notify func(message []byte)) []byte {
	var raw json.RawMessage
	if err := json.Unmarshal(message, &raw); err != nil {
		return marshalMessage(errorResponse(nil, newError(CodeParseError, "Parse error", err.Error())))
	}
	response, ok := s.handleMessage(ctx, raw, func(notification any) error {
		notify(marshalMessage(notification))
		return nil
	})
	if !ok {
		return nil
	}
	return marshalMessage(response)
}

// marshalMessage marshals a message to send, or an internal error in its place if it cannot be.
func marshalMessage(message any) []byte {
	body, err := json.Marshal(message)
	if err != nil {
		body, _ = json.Marshal(errorResponse(nil, newError(CodeInternalError, "Internal error", err.Error())))
	}
	return body
}

type responseMessage struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id"`
	Result  any             `json:"result,omitempty"`
	Error   *Error          `json:"error,omitempty"`
}

var nullID = json.RawMessage("null")

func errorResponse(id json.RawMessage, err *Error) responseMessage {
	if id == nil {
		id = nullID
	}
	return responseMessage{JSONRPC: "2.0", ID: id, Error: err}
}

// handleMessage handles a single request or a batch of them, whose requests are handled in turn, as their responses go out together in one array. It returns false if there is no response, as for notifications.
//
// notify writes a notification at once, as for the items of a streaming method, which go out before the response, even in a batch.
func (s *Server) handleMessage(ctx context.Context, message json.RawMessage, notify func(any) error) (any, bool) {
	trimmed := bytesTrimSpace(message)
	if len(trimmed) > 0 && trimmed[0] == '[' {
		var requests []json.RawMessage
		if err := json.Unmarshal(message, &requests); err != nil {
			return errorResponse(nil, newError(CodeInvalidRequest, "Invalid Request", err.Error())), true
		}
		if len(requests) == 0 {
			return errorResponse(nil, newError(CodeInvalidRequest, "Invalid Request", "empty batch")), true
		}
		var responses []any
		for _, request := range requests {
			if r, ok := s.handleRequest(ctx, request, notify); ok {
				responses = append(responses, r)
			}
		}
		if len(responses) == 0 {
			return nil, false
		}
		return responses, true
	}
	return s.handleRequest(ctx, message, notify)
}

func bytesTrimSpace(b []byte) []byte {
	for len(b) > 0 && (b[0] == ' ' || b[0] == '\t' || b[0] == '\r' || b[0] == '\n') {
		b = b[1:]
	}
	return b
}

type notificationMessage struct {
	JSONRPC string `json:"jsonrpc"`
	Method  string `json:"method"`
	Params  any    `json:"params"`
}

func (s *Server) handleRequest(ctx context.Context, raw json.RawMessage, notify func(any) error) (resp any, ok bool) {
	var request map[string]json.RawMessage
	if err := json.Unmarshal(raw, &request); err != nil || request == nil {
		return errorResponse(nil, newError(CodeInvalidRequest, "Invalid Request", "a request must be an object")), true
	}
	// A request without an id is a notification, which gets no response.
	id, hasID := request["id"]
	if hasID {
		switch t := bytesTrimSpace(id); {
		case len(t) > 0 && (t[0] == '"' || t[0] == '-' || (t[0] >= '0' && t[0] <= '9') || string(t) == "null"):
		default:
			return errorResponse(nil, newError(CodeInvalidRequest, "Invalid Request", "id must be a string, a number or null")), true
		}
	}
	var version string
	if json.Unmarshal(request["jsonrpc"], &version) != nil || version != "2.0" {
		return errorResponse(id, newError(CodeInvalidRequest, "Invalid Request", `jsonrpc must be "2.0"`)), true
	}
	var methodName string
	if json.Unmarshal(request["method"], &methodName) != nil {
		return errorResponse(id, newError(CodeInvalidRequest, "Invalid Request", "method must be a string")), true
	}
	params := request["params"]
	if t := bytesTrimSpace(params); len(t) > 0 && t[0] != '{' && t[0] != '[' && string(t) != "null" {
		return errorResponse(id, newError(CodeInvalidRequest, "Invalid Request", "params must be an object or an array")), true
	}

	var result any
	var rpcErr *Error
	switch m, found := s.methods[methodName]; {
	case methodName == DiscoverMethod:
		result = s.document
	case !found:
		rpcErr = newError(CodeMethodNotFound, "Method not found", methodName)
	default:
		emit := func(item any) error {
			if !hasID {
				return nil
			}
			return notify(notificationMessage{JSONRPC: "2.0", Method: ItemMethod, Params: ItemParams{ID: id, Item: item}})
		}
		result, rpcErr = s.call(ctx, m, params, emit)
	}
	if !hasID {
		return nil, false
	}
	if rpcErr != nil {
		return errorResponse(id, rpcErr), true
	}
	return responseMessage{JSONRPC: "2.0", ID: id, Result: resultOrNull(result)}, true
}

// call calls m, and fails the request, not the worker, if it panics.
func (s *Server) call(ctx context.Context, m *Method, params json.RawMessage, emit func(any) error) (result any, rpcErr *Error) {
	defer (func() {
		if r := recover(); r != nil {
			result, rpcErr = nil, newError(CodeInternalError, "Internal error", fmt.Sprint(r))
		}
	})()
	return callMethod(ctx, m, params, emit)
}

// resultOrNull keeps a nil result as null, which omitempty would drop.
func resultOrNull(result any) any {
	if result == nil {
		return nullResult{}
	}
	return result
}

type nullResult struct{}

func (nullResult) MarshalJSON() ([]byte, error) { return []byte("null"), nil }
