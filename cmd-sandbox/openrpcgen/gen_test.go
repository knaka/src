package main

import (
	"bytes"
	"encoding/json"
	"go/format"
	"strings"
	"testing"
)

// generateFrom returns the formatted client generated from doc.
func generateFrom(t *testing.T, doc string) string {
	t.Helper()
	var d document
	if err := json.Unmarshal([]byte(doc), &d); err != nil {
		t.Fatal(err)
	}
	g := &generator{doc: &d, buf: &bytes.Buffer{}}
	src, err := g.generate("openrpc.json", "client", "example.com/rpcworker")
	if err != nil {
		t.Fatal(err)
	}
	formatted, err := format.Source(src)
	if err != nil {
		t.Fatalf("%v\n%s", err, src)
	}
	return string(formatted)
}

func TestGenerateAStreamingMethod(t *testing.T) {
	doc := strings.Replace(baseDoc, `"errors": [`, `"x-item": {"name": "item", "schema": {"$ref": "#/components/schemas/GreetResult"}}, "errors": [`, 1)
	src := generateFrom(t, doc)
	for _, want := range []string{
		"\t\"iter\"\n",
		"func (c *Client) Greet(ctx context.Context, params GreetParams) iter.Seq2[GreetResult, error] {",
		`return rpcworker.CallStream[GreetResult](ctx, c.RPC, "greet", params)`,
	} {
		if !strings.Contains(src, want) {
			t.Errorf("the client lacks %q:\n%s", want, src)
		}
	}
}

func TestGenerateWithoutStreams(t *testing.T) {
	src := generateFrom(t, baseDoc)
	if strings.Contains(src, `"iter"`) {
		t.Errorf("iter is imported with no streaming method:\n%s", src)
	}
	if want := "func (c *Client) Greet(ctx context.Context, params GreetParams) (GreetResult, error) {"; !strings.Contains(src, want) {
		t.Errorf("the client lacks %q:\n%s", want, src)
	}
}
