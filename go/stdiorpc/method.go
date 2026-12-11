package stdiorpc

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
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
	// params and result are the Go types of the params struct and the result.
	params, result reflect.Type
	call           func(ctx context.Context, params json.RawMessage) (any, error)
}

// NewMethod returns the method name, which takes the fields of the struct P as its params by name, and returns R. Omitted params are taken as an empty object, and unknown fields are refused.
//
// A *Error the handler returns is sent as it is, and should be one of errors. Any other error is sent as an internal error.
func NewMethod[P, R any](name, summary string, handler func(context.Context, P) (R, error), errors ...ErrorSpec) Method {
	// The params the schema requires, which encoding/json would fill with zero values if missing.
	var required []string
	if pt := reflect.TypeFor[P](); pt.Kind() == reflect.Struct {
		for _, f := range (&SchemaGenerator{}).Fields(pt) {
			if f.Required {
				required = append(required, f.Name)
			}
		}
	}
	return Method{
		Name:    name,
		Summary: summary,
		Errors:  errors,
		params:  reflect.TypeFor[P](),
		result:  reflect.TypeFor[R](),
		call: func(ctx context.Context, raw json.RawMessage) (any, error) {
			if len(raw) == 0 || string(raw) == "null" {
				raw = json.RawMessage("{}")
			}
			var present map[string]json.RawMessage
			if json.Unmarshal(raw, &present) == nil {
				for _, name := range required {
					if _, ok := present[name]; !ok {
						return nil, newError(CodeInvalidParams, "Invalid params", fmt.Sprintf("missing field %q", name))
					}
				}
			}
			var params P
			dec := json.NewDecoder(bytes.NewReader(raw))
			dec.DisallowUnknownFields()
			if err := dec.Decode(&params); err != nil {
				return nil, newError(CodeInvalidParams, "Invalid params", err.Error())
			}
			return handler(ctx, params)
		},
	}
}

// callMethod calls m and turns its error into a *Error.
func callMethod(ctx context.Context, m *Method, params json.RawMessage) (result any, err *Error) {
	result, callErr := m.call(ctx, params)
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
