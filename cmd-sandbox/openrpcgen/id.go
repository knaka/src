package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strconv"
)

// runID prints the protocol ID of the OpenRPC document in -schema: a hash of what goes over the wire, so that a client and a worker that agree on it speak the same protocol.
func runID(args []string) error {
	fs := flag.NewFlagSet("id", flag.ContinueOnError)
	schemaPath := fs.String("schema", "openrpc.json", `the OpenRPC document, or "-" for the standard input`)
	length := fs.Int("length", 7, "the number of hex digits to print, up to 64")
	canonical := fs.Bool("canonical", false, "print the canonical form that is hashed instead of the ID")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *length < 1 || *length > sha256.Size*2 {
		return fmt.Errorf("id: -length must be from 1 to %d", sha256.Size*2)
	}
	var data []byte
	var err error
	if *schemaPath == "-" {
		data, err = io.ReadAll(os.Stdin)
	} else {
		data, err = os.ReadFile(*schemaPath)
	}
	if err != nil {
		return err
	}
	form, err := canonicalProtocol(data)
	if err != nil {
		return fmt.Errorf("reading %s: %w", *schemaPath, err)
	}
	if *canonical {
		_, err = fmt.Printf("%s\n", form)
		return err
	}
	_, err = fmt.Println(protocolID(form)[:*length])
	return err
}

// protocolID is the SHA-256 of the canonical form in hex.
func protocolID(form []byte) string {
	sum := sha256.Sum256(form)
	return hex.EncodeToString(sum[:])
}

// canonicalProtocol returns the part of an OpenRPC document that affects the messages, as JSON with sorted keys and no spaces.
//
// Kept: the methods with their names, params, results, errors and param structures, and the schemas they refer to.
// Dropped: info (the title and version of the worker), descriptions, summaries, titles, examples and the like, which document the protocol but do not change it.
func canonicalProtocol(data []byte) ([]byte, error) {
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.UseNumber()
	var doc map[string]any
	if err := dec.Decode(&doc); err != nil {
		return nil, err
	}
	if dec.More() {
		return nil, errors.New("trailing data after the document")
	}
	out := map[string]any{}
	if methods, ok := doc["methods"].([]any); ok {
		list := make([]any, 0, len(methods))
		for _, m := range methods {
			list = append(list, protocolMethod(m))
		}
		out["methods"] = list
	} else {
		return nil, errors.New("no methods")
	}
	if components, ok := doc["components"].(map[string]any); ok {
		if schemas, ok := components["schemas"].(map[string]any); ok {
			out["components"] = map[string]any{"schemas": schemaMap(schemas)}
		}
	}
	normalizeNumbers(out)
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	// Keep "<", ">" and "&" in patterns as they are.
	enc.SetEscapeHTML(false)
	if err := enc.Encode(out); err != nil {
		return nil, err
	}
	return bytes.TrimSuffix(buf.Bytes(), []byte("\n")), nil
}

// pick returns the members of v named in keys, each passed through f.
func pick(v any, f func(key string, value any) any, keys ...string) map[string]any {
	obj, ok := v.(map[string]any)
	if !ok {
		return nil
	}
	out := map[string]any{}
	for _, key := range keys {
		if value, ok := obj[key]; ok {
			out[key] = f(key, value)
		}
	}
	return out
}

func protocolMethod(m any) any {
	return pick(m, func(key string, value any) any {
		switch key {
		case "params":
			list, _ := value.([]any)
			out := make([]any, 0, len(list))
			for _, p := range list {
				out = append(out, protocolDescriptor(p))
			}
			return out
		case "result", "x-item":
			return protocolDescriptor(value)
		case "errors":
			list, _ := value.([]any)
			out := make([]any, 0, len(list))
			for _, e := range list {
				// The message goes over the wire. Data in the document is only a sample.
				out = append(out, pick(e, keep, "code", "message"))
			}
			return out
		}
		return value
		// x-item describes the items of a streaming method, which go over the wire as its result does.
	}, "name", "params", "result", "x-item", "errors", "paramStructure")
}

func protocolDescriptor(d any) any {
	return pick(d, func(key string, value any) any {
		if key == "schema" {
			return protocolSchema(value)
		}
		return value
	}, "name", "required", "schema")
}

func keep(_ string, value any) any { return value }

// annotations are the JSON Schema keywords that do not change which values are valid.
var annotations = map[string]bool{
	"title":       true,
	"description": true,
	"$comment":    true,
	"examples":    true,
}

// The keywords whose values are subschemas, alone, in arrays, or in objects by name. The other keywords hold data, such as enum and const, and are kept as they are.
var (
	schemaKeywords = map[string]bool{
		"items": true, "additionalItems": true, "additionalProperties": true, "contains": true,
		"propertyNames": true, "if": true, "then": true, "else": true, "not": true,
	}
	schemaListKeywords = map[string]bool{"allOf": true, "anyOf": true, "oneOf": true}
	schemaMapKeywords  = map[string]bool{
		"properties": true, "patternProperties": true, "definitions": true, "$defs": true, "dependencies": true,
	}
)

// protocolSchema drops the annotations from a JSON Schema and from its subschemas.
func protocolSchema(s any) any {
	obj, ok := s.(map[string]any)
	if !ok {
		// A boolean schema, or a list of schemas for items.
		if list, ok := s.([]any); ok {
			return schemaList(list)
		}
		return s
	}
	out := map[string]any{}
	for key, value := range obj {
		switch {
		case annotations[key]:
		case schemaKeywords[key]:
			out[key] = protocolSchema(value)
		case schemaListKeywords[key]:
			list, _ := value.([]any)
			out[key] = schemaList(list)
		case schemaMapKeywords[key]:
			if m, ok := value.(map[string]any); ok {
				out[key] = schemaMap(m)
			} else {
				out[key] = value
			}
		default:
			out[key] = value
		}
	}
	return out
}

func schemaList(list []any) []any {
	out := make([]any, 0, len(list))
	for _, s := range list {
		out = append(out, protocolSchema(s))
	}
	return out
}

// schemaMap passes each schema of an object of schemas by name. A list in it, as dependencies may have, is a list of property names, and is kept.
func schemaMap(m map[string]any) map[string]any {
	out := map[string]any{}
	for name, s := range m {
		if _, ok := s.([]any); ok {
			out[name] = s
			continue
		}
		out[name] = protocolSchema(s)
	}
	return out
}

// normalizeNumbers writes numbers in one form, whichever language printed them: integers without a fraction or an exponent, and the others as Go formats a float64.
func normalizeNumbers(v any) any {
	switch v := v.(type) {
	case map[string]any:
		for key, value := range v {
			v[key] = normalizeNumbers(value)
		}
		return v
	case []any:
		for i, value := range v {
			v[i] = normalizeNumbers(value)
		}
		return v
	case json.Number:
		if i, err := strconv.ParseInt(string(v), 10, 64); err == nil {
			return json.Number(strconv.FormatInt(i, 10))
		}
		if f, err := strconv.ParseFloat(string(v), 64); err == nil {
			if f == float64(int64(f)) && f >= -(1<<53) && f <= 1<<53 {
				return json.Number(strconv.FormatInt(int64(f), 10))
			}
			return json.Number(strconv.FormatFloat(f, 'g', -1, 64))
		}
		return v
	}
	return v
}
