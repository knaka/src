package main

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/knaka/src/go/rpcworker"
)

func TestNamePatternTagAgrees(t *testing.T) {
	field, _ := reflect.TypeFor[GreetParams]().FieldByName("Name")
	if got := field.Tag.Get("pattern"); got != namePattern {
		t.Errorf("the pattern tag of GreetParams.Name is %q, but namePattern is %q", got, namePattern)
	}
}

func TestGreetChecked(t *testing.T) {
	result, err := greetChecked(context.Background(), GreetParams{Name: "Alice"})
	if err != nil || result.Message != "Hello, Alice!" {
		t.Errorf("greetChecked(Alice) = %v, %v", result, err)
	}
	for _, name := range []string{"alice", "A", "ALICE", "Al1ce", "Élise", "xAlice", ""} {
		_, err := greetChecked(context.Background(), GreetParams{Name: name})
		var rpcErr *rpcworker.Error
		if !errors.As(err, &rpcErr) || rpcErr.Code != errInvalidName.Code {
			t.Errorf("greetChecked(%q) = %v, want the invalid name error", name, err)
		}
	}
}

// collect returns the messages that greetEach yields, up to the first error, and the error.
func collect(names ...string) ([]string, error) {
	var messages []string
	for result, err := range greetEach(context.Background(), GreetEachParams{Names: names}) {
		if err != nil {
			return messages, err
		}
		messages = append(messages, result.Message)
	}
	return messages, nil
}

func TestGreetEach(t *testing.T) {
	messages, err := collect("Alice", "Bob")
	if err != nil || !reflect.DeepEqual(messages, []string{"Hello, Alice!", "Hello, Bob!"}) {
		t.Errorf("greetEach(Alice, Bob) = %q, %v", messages, err)
	}
	if messages, err := collect(); err != nil || len(messages) != 0 {
		t.Errorf("greetEach() = %q, %v, want nothing", messages, err)
	}
}

func TestGreetEachStopsAtAnInvalidName(t *testing.T) {
	messages, err := collect("Alice", "bob", "Carol")
	var rpcErr *rpcworker.Error
	if !reflect.DeepEqual(messages, []string{"Hello, Alice!"}) || !errors.As(err, &rpcErr) || rpcErr.Code != errInvalidName.Code {
		t.Errorf("greetEach(Alice, bob, Carol) = %q, %v, want one greeting and the invalid name error", messages, err)
	}
}

func TestGreetEachStopsWhenTheCallerDoes(t *testing.T) {
	count := 0
	for range greetEach(context.Background(), GreetEachParams{Names: []string{"Alice", "Bob", "Carol"}}) {
		count++
		break
	}
	if count != 1 {
		t.Errorf("greetEach went on after the caller stopped: %d items", count)
	}
}
