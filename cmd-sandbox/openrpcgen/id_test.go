package main

import (
	"strings"
	"testing"
)

const baseDoc = `{
  "openrpc": "1.3.2",
  "info": {"title": "rworker", "version": "0.1.0"},
  "methods": [{
    "name": "greet",
    "summary": "Greet someone.",
    "paramStructure": "by-name",
    "params": [{"name": "name", "description": "The name.", "required": true,
      "schema": {"type": "string", "pattern": "^[A-Z][a-z]+$", "description": "The name."}}],
    "result": {"name": "result", "schema": {"$ref": "#/components/schemas/GreetResult"}},
    "errors": [{"code": 1, "message": "Not accepted as a name", "data": "\"x\" is not accepted"}]
  }],
  "components": {"schemas": {"GreetResult": {
    "type": "object", "description": "The result of greet.",
    "properties": {
      "message": {"type": "string", "description": "The greeting."},
      "description": {"type": "string", "enum": [{"description": "data"}]}
    },
    "required": ["message"]
  }}}
}`

func mustCanonical(t *testing.T, doc string) string {
	t.Helper()
	form, err := canonicalProtocol([]byte(doc))
	if err != nil {
		t.Fatal(err)
	}
	return string(form)
}

func TestIDIgnoresDocumentation(t *testing.T) {
	base := mustCanonical(t, baseDoc)
	for _, change := range [][2]string{
		{`"title": "rworker", "version": "0.1.0"`, `"title": "gworker", "version": "0.2.0"`},
		{`"summary": "Greet someone."`, `"summary": "Say hello."`},
		{`"description": "The greeting."`, `"description": "A greeting.", "title": "Message", "examples": ["Hello"]`},
		{`"description": "The result of greet."`, `"$comment": "x"`},
		{`"data": "\"x\" is not accepted"`, `"data": "other"`},
		{`"code": 1,`, `"code": 1.0,`},
		// The order of the members does not matter.
		{`"type": "string", "pattern": "^[A-Z][a-z]+$"`, `"pattern": "^[A-Z][a-z]+$", "type": "string"`},
	} {
		if !strings.Contains(baseDoc, change[0]) {
			t.Fatalf("not in the document: %s", change[0])
		}
		if got := mustCanonical(t, strings.Replace(baseDoc, change[0], change[1], 1)); got != base {
			t.Errorf("%s -> %s changed the canonical form:\n%s\n%s", change[0], change[1], base, got)
		}
	}
}

func TestIDFollowsTheProtocol(t *testing.T) {
	base := mustCanonical(t, baseDoc)
	for _, change := range [][2]string{
		{`"name": "greet"`, `"name": "hello"`},
		{`"required": true`, `"required": false`},
		{`"pattern": "^[A-Z][a-z]+$"`, `"pattern": "^[A-Za-z]+$"`},
		{`"code": 1,`, `"code": 2,`},
		{`"message": "Not accepted as a name"`, `"message": "Bad name"`},
		{`"required": ["message"]`, `"required": []`},
		{`"GreetResult": {`, `"Result": {`},
		// A property named description is not an annotation, and data in enum is kept.
		{`"description": {"type": "string"`, `"summary": {"type": "string"`},
		{`"enum": [{"description": "data"}]`, `"enum": [{"description": "other"}]`},
	} {
		if !strings.Contains(baseDoc, change[0]) {
			t.Fatalf("not in the document: %s", change[0])
		}
		if got := mustCanonical(t, strings.Replace(baseDoc, change[0], change[1], 1)); got == base {
			t.Errorf("%s -> %s left the canonical form as it was", change[0], change[1])
		}
	}
}

func TestIDFollowsTheItemsOfAStream(t *testing.T) {
	base := mustCanonical(t, baseDoc)
	withItem := func(schema string) string {
		return strings.Replace(baseDoc, `"errors": [`, `"x-item": {"name": "item", "description": "A greeting.", "schema": `+schema+`}, "errors": [`, 1)
	}
	stream := mustCanonical(t, withItem(`{"type": "string"}`))
	if stream == base {
		t.Error("x-item left the canonical form as it was")
	}
	if mustCanonical(t, withItem(`{"type": "integer"}`)) == stream {
		t.Error("the schema of x-item left the canonical form as it was")
	}
	if mustCanonical(t, strings.Replace(withItem(`{"type": "string"}`), `"description": "A greeting."`, `"description": "Other."`, 1)) != stream {
		t.Error("the description of x-item changed the canonical form")
	}
}

func TestCanonicalForm(t *testing.T) {
	got := mustCanonical(t, baseDoc)
	want := `{"components":{"schemas":{"GreetResult":{"properties":{"description":{"enum":[{"description":"data"}],"type":"string"},"message":{"type":"string"}},"required":["message"],"type":"object"}}},"methods":[{"errors":[{"code":1,"message":"Not accepted as a name"}],"name":"greet","paramStructure":"by-name","params":[{"name":"name","required":true,"schema":{"pattern":"^[A-Z][a-z]+$","type":"string"}}],"result":{"name":"result","schema":{"$ref":"#/components/schemas/GreetResult"}}}]}`
	if got != want {
		t.Errorf("got\n%s\nwant\n%s", got, want)
	}
}
