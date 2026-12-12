package crosscall

import (
	"context"
	"encoding/json"
	"testing"
)

func TestHandleNotifiesTheItemsBeforeReturningTheResponse(t *testing.T) {
	s := streamServer(t)
	var notified []map[string]any
	response := s.Handle(context.Background(), []byte(`{"jsonrpc":"2.0","id":3,"method":"count","params":{"n":2}}`), func(message []byte) {
		var m map[string]any
		if err := json.Unmarshal(message, &m); err != nil {
			t.Fatal(err)
		}
		notified = append(notified, m)
	})
	found, others := items(t, notified, 3)
	if len(others) != 0 || len(found) != 2 || found[0] != 1.0 || found[1] != 2.0 {
		t.Errorf("notified %v", notified)
	}
	var r map[string]any
	if err := json.Unmarshal(response, &r); err != nil {
		t.Fatal(err)
	}
	if result, _ := r["result"].(map[string]any); r["id"] != 3.0 || result["count"] != 2.0 {
		t.Errorf("response %s", response)
	}
}

func TestHandleAnswersAMessageThatIsNotJSON(t *testing.T) {
	response := streamServer(t).Handle(context.Background(), []byte(`{`), func([]byte) { t.Error("notified") })
	var r struct {
		ID    any `json:"id"`
		Error struct {
			Code int64 `json:"code"`
		} `json:"error"`
	}
	if err := json.Unmarshal(response, &r); err != nil {
		t.Fatal(err)
	}
	if r.ID != nil || r.Error.Code != CodeParseError {
		t.Errorf("response %s", response)
	}
}

func TestHandleReturnsNothingForANotification(t *testing.T) {
	var notified int
	response := streamServer(t).Handle(context.Background(), []byte(`{"jsonrpc":"2.0","method":"count","params":{"n":2}}`), func([]byte) { notified++ })
	if response != nil || notified != 0 {
		t.Errorf("response %s, %d notifications", response, notified)
	}
}
