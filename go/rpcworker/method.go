package rpcworker

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"iter"
	"reflect"
)

// The codes of the errors that JSON-RPC 2.0 defines.
const (
	CodeParseError     int64 = -32700
	CodeInvalidRequest int64 = -32600
	CodeMethodNotFound int64 = -32601
	CodeInvalidParams  int64 = -32602
	CodeInternalError  int64 = -32603
)

func newError(code int64, message, detail string) *Error {
	data, _ := json.Marshal(detail)
	return &Error{Code: code, Message: message, Data: data}
}

// ErrorSpec is an application-defined error a method can return, as the OpenRPC document lists it.
type ErrorSpec struct {
	Code    int64
	Message string
}

// Method is a method that a worker exports, with its description and its handler.
type Method struct {
	Name    string
	Summary string
	Errors  []ErrorSpec
	// params and result are the Go types of the params struct and the result, and item that of the items a streaming method sends, or nil.
	params, result, item reflect.Type
	// call calls the handler, which hands each item of a streaming method to emit, and stops if emit fails.
	call func(ctx context.Context, params json.RawMessage, emit func(item any) error) (any, error)
}

// ItemMethod is the method of the notifications that carry the items of a streaming method, as $/ marks the methods of the protocol itself in the manner of LSP.
const ItemMethod = "$/item"

// ItemParams are the params of an ItemMethod notification: the id of the request the item belongs to, and the item.
type ItemParams struct {
	ID   json.RawMessage `json:"id"`
	Item any             `json:"item"`
}

// StreamResult is the result of a streaming method, sent after all its items.
type StreamResult struct {
	Count int `json:"count" description:"The number of items sent before this result."`
}

// SchemaDescription describes StreamResult in its JSON Schema.
func (StreamResult) SchemaDescription() string {
	return "The result of a streaming method, whose items come before it as notifications of " + ItemMethod + "."
}

// requiredFields returns the params of P that the schema requires, which encoding/json would fill with zero values if missing.
func requiredFields[P any]() []string {
	var required []string
	if pt := reflect.TypeFor[P](); pt.Kind() == reflect.Struct {
		for _, f := range (&SchemaGenerator{}).Fields(pt) {
			if f.Required {
				required = append(required, f.Name)
			}
		}
	}
	return required
}

// decodeParams decodes raw into P by name. Omitted params are taken as an empty object, and unknown fields are refused.
func decodeParams[P any](raw json.RawMessage, required []string) (P, error) {
	var params P
	if len(raw) == 0 || string(raw) == "null" {
		raw = json.RawMessage("{}")
	}
	var present map[string]json.RawMessage
	if json.Unmarshal(raw, &present) == nil {
		for _, name := range required {
			if _, ok := present[name]; !ok {
				return params, newError(CodeInvalidParams, "Invalid params", fmt.Sprintf("missing field %q", name))
			}
		}
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&params); err != nil {
		return params, newError(CodeInvalidParams, "Invalid params", err.Error())
	}
	return params, nil
}

// NewMethod returns the method name, which takes the fields of the struct P as its params by name, and returns R. Omitted params are taken as an empty object, and unknown fields are refused.
//
// A *Error the handler returns is sent as it is, and should be one of errors. Any other error is sent as an internal error.
func NewMethod[P, R any](name, summary string, handler func(context.Context, P) (R, error), errors ...ErrorSpec) Method {
	required := requiredFields[P]()
	return Method{
		Name:    name,
		Summary: summary,
		Errors:  errors,
		params:  reflect.TypeFor[P](),
		result:  reflect.TypeFor[R](),
		call: func(ctx context.Context, raw json.RawMessage, _ func(any) error) (any, error) {
			params, err := decodeParams[P](raw, required)
			if err != nil {
				return nil, err
			}
			return handler(ctx, params)
		},
	}
}

// NewStreamMethod returns the streaming method name, which takes its params as NewMethod does, and sends each item that the iterator of the handler yields as a notification of ItemMethod, then a StreamResult with their number. An error yielded ends the stream, and is sent as the response in its place, as NewMethod sends one; the items sent before it stand.
//
// The items of a request without an id, which gets no response, are dropped.
func NewStreamMethod[P, I any](name, summary string, handler func(context.Context, P) iter.Seq2[I, error], errors ...ErrorSpec) Method {
	required := requiredFields[P]()
	return Method{
		Name:    name,
		Summary: summary,
		Errors:  errors,
		params:  reflect.TypeFor[P](),
		result:  reflect.TypeFor[StreamResult](),
		item:    reflect.TypeFor[I](),
		call: func(ctx context.Context, raw json.RawMessage, emit func(any) error) (any, error) {
			params, err := decodeParams[P](raw, required)
			if err != nil {
				return nil, err
			}
			count := 0
			for item, err := range handler(ctx, params) {
				if err != nil {
					return nil, err
				}
				if err := emit(item); err != nil {
					return nil, err
				}
				count++
			}
			return StreamResult{Count: count}, nil
		},
	}
}

// callMethod calls m and turns its error into a *Error.
func callMethod(ctx context.Context, m *Method, params json.RawMessage, emit func(any) error) (result any, err *Error) {
	result, callErr := m.call(ctx, params, emit)
	if callErr == nil {
		return result, nil
	}
	var rpcErr *Error
	if errors.As(callErr, &rpcErr) {
		return nil, rpcErr
	}
	return nil, newError(CodeInternalError, "Internal error", callErr.Error())
}

// OpenRPCVersion is the version of the OpenRPC specification the document follows.
const OpenRPCVersion = "1.3.2"

// OpenRPCDocument returns the OpenRPC document of methods. It fails if the params of a method are not a struct.
func OpenRPCDocument(title, version string, methods []Method) (Object, error) {
	g := &SchemaGenerator{}
	var docs []Object
	for _, m := range methods {
		fields, err := g.ParamsFields(m.params)
		if err != nil {
			return nil, err
		}
		params := []Object{}
		for _, f := range fields {
			param := Object{{"name", f.Name}}
			if f.Description != "" {
				param = append(param, Member{"description", f.Description})
			}
			param = append(param, Member{"required", f.Required}, Member{"schema", f.Schema})
			params = append(params, param)
		}
		doc := Object{
			{"name", m.Name},
			{"paramStructure", "by-name"},
			{"params", params},
			{"result", Object{{"name", "result"}, {"schema", g.Schema(m.result)}}},
		}
		if m.item != nil {
			// OpenRPC has no word for the items of a stream, so an extension describes them, as a content descriptor.
			doc = append(doc, Member{"x-item", Object{{"name", "item"}, {"schema", g.Schema(m.item)}}})
		}
		if m.Summary != "" {
			doc = append(doc, Member{"summary", m.Summary})
		}
		if len(m.Errors) > 0 {
			errs := []Object{}
			for _, e := range m.Errors {
				errs = append(errs, Object{{"code", e.Code}, {"message", e.Message}})
			}
			doc = append(doc, Member{"errors", errs})
		}
		docs = append(docs, doc)
	}
	document := Object{
		{"openrpc", OpenRPCVersion},
		{"info", Object{{"title", title}, {"version", version}}},
		{"methods", docs},
	}
	if len(g.Defs) > 0 {
		document = append(document, Member{"components", Object{{"schemas", g.Defs}}})
	}
	return document, nil
}
