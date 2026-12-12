package crosscall

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"reflect"
	"sort"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func frame(body string) string {
	return fmt.Sprintf("Content-Length: %d\r\n\r\n%s", len(body), body)
}

func requestFrame(id any, method string, params any) string {
	body, _ := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": id, "method": method, "params": params})
	return frame(string(body))
}

type echoParams struct {
	A  int `json:"a,omitempty"`
	MS int `json:"ms,omitempty"`
}

func testServer(t *testing.T, concurrency int) *Server {
	t.Helper()
	echo := func(_ context.Context, p echoParams) (echoParams, error) { return p, nil }
	sleep := func(_ context.Context, p echoParams) (echoParams, error) {
		time.Sleep(time.Duration(p.MS) * time.Millisecond)
		return p, nil
	}
	boom := func(context.Context, echoParams) (echoParams, error) { panic("boom") }
	fail := func(context.Context, echoParams) (echoParams, error) { return echoParams{}, errors.New("plain error") }
	s, err := NewServer("test", "0.0.0",
		NewMethod("echo", "", echo),
		NewMethod("sleep", "", sleep),
		NewMethod("boom", "", boom),
		NewMethod("fail", "", fail),
		NewMethod("need", "", func(_ context.Context, p struct {
			Name string `json:"name"`
		}) (string, error) {
			return p.Name, nil
		}),
	)
	if err != nil {
		t.Fatal(err)
	}
	s.Concurrency = concurrency
	return s
}

// readAll reads the messages written to output, in the order they were written.
func readAll(t *testing.T, output []byte) []map[string]any {
	t.Helper()
	r := bufio.NewReader(bytes.NewReader(output))
	var messages []map[string]any
	for {
		body, err := readMessage(r)
		if errors.Is(err, io.EOF) {
			return messages
		}
		if err != nil {
			t.Fatal(err)
		}
		var m map[string]any
		if err := json.Unmarshal(body, &m); err != nil {
			// A batch response.
			var batch []map[string]any
			if err := json.Unmarshal(body, &batch); err != nil {
				t.Fatal(err)
			}
			m = map[string]any{"batch": batch}
		}
		messages = append(messages, m)
	}
}

func run(t *testing.T, s *Server, input string) []map[string]any {
	t.Helper()
	var out bytes.Buffer
	if err := s.Serve(context.Background(), strings.NewReader(input), &out); err != nil {
		t.Fatal(err)
	}
	return readAll(t, out.Bytes())
}

func code(m map[string]any) float64 {
	e, _ := m["error"].(map[string]any)
	c, _ := e["code"].(float64)
	return c
}

func TestRequests(t *testing.T) {
	s := testServer(t, 4)
	input := requestFrame(1, "echo", map[string]any{"a": 1}) + requestFrame("x", "nope", map[string]any{}) + requestFrame(2, "rpc.discover", nil)
	byID := map[string]map[string]any{}
	for _, r := range run(t, s, input) {
		byID[fmt.Sprint(r["id"])] = r
	}
	if len(byID) != 3 {
		t.Fatalf("responses: %v", byID)
	}
	if got := byID["1"]["result"]; fmt.Sprint(got) != "map[a:1]" {
		t.Errorf("echo: %v", got)
	}
	if code(byID["x"]) != float64(CodeMethodNotFound) {
		t.Errorf("nope: %v", byID["x"])
	}
	if doc, _ := byID["2"]["result"].(map[string]any); doc["openrpc"] != OpenRPCVersion {
		t.Errorf("rpc.discover: %v", byID["2"])
	}
}

func TestNotificationsGetNoResponse(t *testing.T) {
	s := testServer(t, 4)
	input := frame(`{"jsonrpc":"2.0","method":"echo"}`) + frame(`[{"jsonrpc":"2.0","method":"echo"}]`)
	if got := run(t, s, input); len(got) != 0 {
		t.Errorf("responses: %v", got)
	}
}

func TestInvalidMessages(t *testing.T) {
	s := testServer(t, 4)
	input := frame("{") +
		frame("[]") +
		frame(`{"jsonrpc":"1.0","id":1,"method":"echo"}`) +
		frame(`{"jsonrpc":"2.0","id":2,"method":"echo","params":"x"}`) +
		frame(`{"jsonrpc":"2.0","id":3,"method":"boom"}`) +
		frame(`{"jsonrpc":"2.0","id":4,"method":"echo","params":{"unknown":1}}`) +
		frame(`{"jsonrpc":"2.0","id":5,"method":"fail"}`) +
		frame(`{"jsonrpc":"2.0","id":6,"method":"need"}`)
	var got []string
	for _, r := range run(t, s, input) {
		got = append(got, fmt.Sprintf("%v:%v", r["id"], code(r)))
	}
	sort.Strings(got)
	want := []string{"1:-32600", "2:-32600", "3:-32603", "4:-32602", "5:-32603", "6:-32602", "<nil>:-32600", "<nil>:-32700"}
	if fmt.Sprint(got) != fmt.Sprint(want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

func TestBatch(t *testing.T) {
	s := testServer(t, 4)
	input := frame(`[{"jsonrpc":"2.0","id":1,"method":"echo","params":{"a":1}},{"jsonrpc":"2.0","method":"echo"},{"jsonrpc":"2.0","id":2,"method":"nope"}]`)
	got := run(t, s, input)
	if len(got) != 1 {
		t.Fatalf("responses: %v", got)
	}
	batch := got[0]["batch"].([]map[string]any)
	if len(batch) != 2 || fmt.Sprint(batch[0]["result"]) != "map[a:1]" || code(batch[1]) != float64(CodeMethodNotFound) {
		t.Errorf("batch: %v", batch)
	}
}

func ids(responses []map[string]any) string {
	var s []string
	for _, r := range responses {
		s = append(s, fmt.Sprint(r["id"]))
	}
	return strings.Join(s, ",")
}

func TestAFastRequestOvertakesASlowOne(t *testing.T) {
	s := testServer(t, 2)
	input := requestFrame(1, "sleep", map[string]any{"ms": 300}) + requestFrame(2, "echo", map[string]any{})
	if got := ids(run(t, s, input)); got != "2,1" {
		t.Errorf("order: %s", got)
	}
}

func TestOneGoroutineKeepsTheOrder(t *testing.T) {
	s := testServer(t, 1)
	input := requestFrame(1, "sleep", map[string]any{"ms": 100}) + requestFrame(2, "echo", map[string]any{})
	if got := ids(run(t, s, input)); got != "1,2" {
		t.Errorf("order: %s", got)
	}
}

func TestRequestsRunAtOnceUpToTheConcurrency(t *testing.T) {
	var running, peak atomic.Int64
	work := func(context.Context, echoParams) (echoParams, error) {
		now := running.Add(1)
		for {
			p := peak.Load()
			if now <= p || peak.CompareAndSwap(p, now) {
				break
			}
		}
		time.Sleep(100 * time.Millisecond)
		running.Add(-1)
		return echoParams{}, nil
	}
	s, err := NewServer("test", "0.0.0", NewMethod("work", "", work))
	if err != nil {
		t.Fatal(err)
	}
	s.Concurrency = 4
	var input strings.Builder
	for id := range 8 {
		input.WriteString(requestFrame(id, "work", map[string]any{}))
	}
	started := time.Now()
	got := run(t, s, input.String())
	elapsed := time.Since(started)
	if len(got) != 8 || peak.Load() != 4 {
		t.Errorf("responses: %d, peak: %d", len(got), peak.Load())
	}
	// Two rounds of four, not eight in turn.
	if elapsed >= 400*time.Millisecond {
		t.Errorf("took %v", elapsed)
	}
}

func TestBrokenFraming(t *testing.T) {
	for _, input := range []string{
		"Content-Length: 10\r\n",
		"Content-Length: 10\r\n\r\n{}",
		"Content-Type: application/json\r\n\r\n{}",
		"Content-Length: x\r\n\r\n",
	} {
		s := testServer(t, 2)
		if err := s.Serve(context.Background(), strings.NewReader(input), io.Discard); err == nil {
			t.Errorf("no error for %q", input)
		}
	}
	// The requests before are still answered.
	s := testServer(t, 2)
	var out bytes.Buffer
	input := requestFrame(1, "sleep", map[string]any{"ms": 100}) + "Content-Length: x\r\n\r\n"
	if err := s.Serve(context.Background(), strings.NewReader(input), &out); err == nil {
		t.Error("no error for broken framing")
	}
	if got := ids(readAll(t, out.Bytes())); got != "1" {
		t.Errorf("responses: %s", got)
	}
}

type inner struct {
	When time.Time `json:"when"`
}

func (inner) SchemaDescription() string { return "Inner." }

type outer struct {
	Name     string         `json:"name" description:"A name." pattern:"^x$"`
	Count    uint32         `json:"count,omitempty"`
	Ratio    *float64       `json:"ratio"`
	Tags     []string       `json:"tags"`
	Inner    inner          `json:"inner" description:"Dropped, as siblings of $ref are ignored."`
	Inners   []inner        `json:"inners"`
	Extra    map[string]int `json:"extra,omitempty"`
	Skipped  string         `json:"-"`
	internal string
	inner2
}

type inner2 struct {
	Promoted bool `json:"promoted"`
}

func TestSchema(t *testing.T) {
	g := &SchemaGenerator{}
	ref := g.Schema(reflect.TypeFor[outer]())
	got, _ := json.Marshal(Object{{"ref", ref}, {"defs", g.Defs}})
	want := `{"ref":{"$ref":"#/components/schemas/outer"},"defs":{` +
		`"inner":{"type":"object","properties":{"when":{"type":"string","format":"date-time"}},"required":["when"],"description":"Inner."},` +
		`"outer":{"type":"object","properties":{` +
		`"name":{"type":"string","pattern":"^x$","description":"A name."},` +
		`"count":{"type":"integer","format":"uint32","minimum":0},` +
		`"ratio":{"anyOf":[{"type":"number","format":"double"},{"type":"null"}]},` +
		`"tags":{"type":"array","items":{"type":"string"}},` +
		`"inner":{"$ref":"#/components/schemas/inner"},` +
		`"inners":{"type":"array","items":{"$ref":"#/components/schemas/inner"}},` +
		`"extra":{"type":"object","additionalProperties":{"type":"integer","format":"int"}},` +
		`"promoted":{"type":"boolean"}},` +
		`"required":["name","tags","inner","inners","promoted"]}}}`
	if string(got) != want {
		t.Errorf("got\n%s\nwant\n%s", got, want)
	}
}
