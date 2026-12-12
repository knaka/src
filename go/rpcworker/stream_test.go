package rpcworker

import (
	"context"
	"encoding/json"
	"iter"
	"reflect"
	"testing"
)

type countParams struct {
	N      int `json:"n"`
	FailAt int `json:"failAt,omitempty"`
}

// streamServer serves "count", which yields 1 to n, and fails at failAt if it is given.
func streamServer(t *testing.T) *Server {
	t.Helper()
	count := func(_ context.Context, p countParams) iter.Seq2[int, error] {
		return func(yield func(int, error) bool) {
			for i := 1; i <= p.N; i++ {
				if i == p.FailAt {
					yield(0, &Error{Code: 7, Message: "Failed"})
					return
				}
				if !yield(i, nil) {
					return
				}
			}
		}
	}
	s, err := NewServer("test", "0.0.0", NewStreamMethod("count", "Count up to n.", count, ErrorSpec{Code: 7, Message: "Failed"}))
	if err != nil {
		t.Fatal(err)
	}
	// One at a time, so that the messages of the requests do not interleave.
	s.Concurrency = 1
	return s
}

// items returns the items of the notifications in messages for the request id, and the messages that are not such notifications.
func items(t *testing.T, messages []map[string]any, id float64) (found []any, others []map[string]any) {
	t.Helper()
	for _, m := range messages {
		if m["method"] != ItemMethod {
			others = append(others, m)
			continue
		}
		if _, hasID := m["id"]; hasID {
			t.Errorf("a notification has an id: %v", m)
		}
		params, _ := m["params"].(map[string]any)
		if params["id"] == id {
			found = append(found, params["item"])
		}
	}
	return found, others
}

func TestStreamSendsItemsBeforeTheResult(t *testing.T) {
	messages := run(t, streamServer(t), requestFrame(1, "count", map[string]any{"n": 3}))
	if len(messages) != 4 {
		t.Fatalf("got %d messages, want 4: %v", len(messages), messages)
	}
	got, others := items(t, messages[:3], 1)
	if want := []any{1.0, 2.0, 3.0}; !reflect.DeepEqual(got, want) || len(others) != 0 {
		t.Errorf("items = %v, others = %v, want %v first", got, others, want)
	}
	if result := messages[3]["result"]; !reflect.DeepEqual(result, map[string]any{"count": 3.0}) {
		t.Errorf("last message = %v, want the result {count: 3}", messages[3])
	}
}

func TestStreamOfNoItems(t *testing.T) {
	messages := run(t, streamServer(t), requestFrame(1, "count", map[string]any{"n": 0}))
	if len(messages) != 1 || !reflect.DeepEqual(messages[0]["result"], map[string]any{"count": 0.0}) {
		t.Errorf("messages = %v, want only the result {count: 0}", messages)
	}
}

func TestStreamEndsWithAnErrorYielded(t *testing.T) {
	messages := run(t, streamServer(t), requestFrame(1, "count", map[string]any{"n": 5, "failAt": 3}))
	got, others := items(t, messages, 1)
	if want := []any{1.0, 2.0}; !reflect.DeepEqual(got, want) {
		t.Errorf("items = %v, want %v", got, want)
	}
	if len(others) != 1 || code(others[0]) != 7 {
		t.Errorf("responses = %v, want one error of code 7", others)
	}
}

func TestStreamRefusesBadParams(t *testing.T) {
	messages := run(t, streamServer(t), requestFrame(1, "count", map[string]any{}))
	if len(messages) != 1 || code(messages[0]) != float64(CodeInvalidParams) {
		t.Errorf("messages = %v, want one invalid params error", messages)
	}
}

func TestStreamDropsTheItemsOfANotification(t *testing.T) {
	body, _ := json.Marshal(map[string]any{"jsonrpc": "2.0", "method": "count", "params": map[string]any{"n": 3}})
	if messages := run(t, streamServer(t), frame(string(body))); len(messages) != 0 {
		t.Errorf("messages = %v, want none", messages)
	}
}

func TestStreamsKeepTheirItemsApart(t *testing.T) {
	input := requestFrame(1, "count", map[string]any{"n": 2}) + requestFrame("b", "count", map[string]any{"n": 1})
	messages := run(t, streamServer(t), input)
	first, _ := items(t, messages, 1)
	var second []any
	for _, m := range messages {
		if params, _ := m["params"].(map[string]any); m["method"] == ItemMethod && params["id"] == "b" {
			second = append(second, params["item"])
		}
	}
	if !reflect.DeepEqual(first, []any{1.0, 2.0}) || !reflect.DeepEqual(second, []any{1.0}) {
		t.Errorf("items of 1 = %v, of b = %v", first, second)
	}
}

func TestStreamSchema(t *testing.T) {
	methods, _ := streamServer(t).Document()[2].Value.([]Object)
	body, err := json.Marshal(methods[0])
	if err != nil {
		t.Fatal(err)
	}
	var method map[string]any
	if err := json.Unmarshal(body, &method); err != nil {
		t.Fatal(err)
	}
	want := map[string]any{"name": "item", "schema": map[string]any{"type": "integer", "format": "int"}}
	if !reflect.DeepEqual(method["x-item"], want) {
		t.Errorf("x-item = %v, want %v", method["x-item"], want)
	}
	result, _ := method["result"].(map[string]any)
	schema, _ := result["schema"].(map[string]any)
	if schema["$ref"] == nil && schema["type"] != "object" {
		t.Errorf("result schema = %v, want that of StreamResult", schema)
	}
}
