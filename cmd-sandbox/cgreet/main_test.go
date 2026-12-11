package main

import "testing"

func TestGreet(t *testing.T) {
	for name, want := range map[string]string{
		"Alice": "Hello, Alice!",
		"alice": "Hello, alice!",
		"":      "Hello, !",
	} {
		got, err := greet(name)
		if err != nil || got != want {
			t.Errorf("greet(%q) = %q, %v; want %q", name, got, err, want)
		}
	}
	// A C string cannot hold a NUL, and the library takes the name as cut there, so the error comes from an invalid UTF-8 name instead.
	if _, err := greet("\xff"); err == nil {
		t.Error("greet of an invalid UTF-8 name succeeded")
	}
}

func TestIsValidName(t *testing.T) {
	for name, want := range map[string]bool{
		"Alice":  true,
		"Al":     true,
		"alice":  false,
		"A":      false,
		"Ali ce": false,
		"\xff":   false,
	} {
		if got := isValidName(name); got != want {
			t.Errorf("isValidName(%q) = %v; want %v", name, got, want)
		}
	}
}

func TestRun(t *testing.T) {
	for _, args := range [][]string{{}, {"Alice"}, {"--unchecked", "alice"}} {
		if err := run(args); err != nil {
			t.Errorf("run(%q): %v", args, err)
		}
	}
	for _, args := range [][]string{{"alice"}, {"A", "B"}} {
		if err := run(args); err == nil {
			t.Errorf("run(%q) succeeded", args)
		}
	}
}
