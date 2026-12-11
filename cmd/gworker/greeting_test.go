package main

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/knaka/src/go/stdiorpc"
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
		var rpcErr *stdiorpc.Error
		if !errors.As(err, &rpcErr) || rpcErr.Code != errInvalidName.Code {
			t.Errorf("greetChecked(%q) = %v, want the invalid name error", name, err)
		}
	}
}
