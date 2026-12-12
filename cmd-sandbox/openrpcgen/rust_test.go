package main

import (
	"bytes"
	"encoding/json"
	"strings"
	"testing"
)

// generateRustFrom returns the Rust client generated from doc, unformatted.
func generateRustFrom(t *testing.T, doc string) string {
	t.Helper()
	var d document
	if err := json.Unmarshal([]byte(doc), &d); err != nil {
		t.Fatal(err)
	}
	g := &rustGenerator{doc: &d, buf: &bytes.Buffer{}}
	src, err := g.generate("openrpc.json", "example::rpc")
	if err != nil {
		t.Fatal(err)
	}
	return string(src)
}

func assertContains(t *testing.T, src string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(src, want) {
			t.Errorf("the client lacks %q:\n%s", want, src)
		}
	}
}

func TestSnakeName(t *testing.T) {
	for name, want := range map[string]string{
		"greet":        "greet",
		"greetEach":    "greet_each",
		"rpc.discover": "rpc_discover",
		"GreetResult":  "greet_result",
		"user_id":      "user_id",
		"HTTPServer":   "httpserver",
		"type":         "r#type",
		"self":         "self_",
		"2fa":          "x2fa",
	} {
		if got := snakeName(name); got != want {
			t.Errorf("snakeName(%q) = %q, want %q", name, got, want)
		}
	}
}

func TestGenerateRustWithoutStreams(t *testing.T) {
	src := generateRustFrom(t, baseDoc)
	assertContains(t, src,
		"use example::rpc::{self as rpc, ClientError};\n",
		"pub struct GreetResult {\n    /// The greeting.\n    pub message: String,\n",
		// An optional property, named as a Rust keyword would not be: still an Option omitted when None.
		"    #[serde(default, skip_serializing_if = \"Option::is_none\")]\n    pub description: Option<String>,\n",
		"pub struct GreetParams {\n",
		"    /// Pattern: `^[A-Z][a-z]+$`\n    pub name: String,\n",
		"pub const GREET_ERROR_NOT_ACCEPTED_AS_A_NAME: i64 = 1;\n",
		"    pub fn greet(&self, params: &GreetParams) -> Result<GreetResult, ClientError> {\n        self.rpc.call(\"greet\", params)\n",
	)
	if strings.Contains(src, "Stream") {
		t.Errorf("Stream is used with no streaming method:\n%s", src)
	}
}

func TestGenerateRustStreamingMethod(t *testing.T) {
	doc := strings.Replace(baseDoc, `"errors": [`, `"x-item": {"name": "item", "schema": {"$ref": "#/components/schemas/GreetResult"}}, "errors": [`, 1)
	src := generateRustFrom(t, doc)
	assertContains(t, src,
		"use example::rpc::{self as rpc, ClientError, Stream};\n",
		"    pub fn greet(&self, params: &GreetParams) -> Stream<GreetResult> {\n        self.rpc.call_stream(\"greet\", params)\n",
	)
}

func TestGenerateRustNamesInlineObjectsAndRenamesFields(t *testing.T) {
	doc := strings.Replace(baseDoc, `"message": {"type": "string", "description": "The greeting."},`,
		`"message": {"type": "string", "description": "The greeting."},
		 "sentAt": {"type": ["integer", "null"], "format": "uint32"},
		 "type": {"type": "string"},
		 "sender": {"type": "object", "properties": {"name": {"type": "string"}}, "required": ["name"]},
		 "tags": {"type": "object", "additionalProperties": {"type": "boolean"}},`, 1)
	doc = strings.Replace(doc, `"required": ["message"]`, `"required": ["message", "sentAt", "type", "sender", "tags"]`, 1)
	src := generateRustFrom(t, doc)
	assertContains(t, src,
		// Nullable but required: an Option that is sent as null.
		"    #[serde(rename = \"sentAt\")]\n    pub sent_at: Option<u32>,\n",
		"    pub r#type: String,\n",
		"    pub sender: GreetResultSender,\n",
		"pub struct GreetResultSender {\n    pub name: String,\n}\n",
		"    pub tags: std::collections::HashMap<String, bool>,\n",
	)
}
