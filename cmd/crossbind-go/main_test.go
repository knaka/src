package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// TestRustName checks how Go names become Rust names: snake_case, with acronyms kept as words, and keywords made raw or, where they cannot be, suffixed.
func TestRustName(t *testing.T) {
	for name, want := range map[string]string{
		"New":        "new",
		"Walk":       "walk",
		"NewCounter": "new_counter",
		"HTTPServer": "http_server",
		"ID":         "id",
		"Type":       "r#type",
		"Self":       "self_",
		"arg0":       "arg0",
	} {
		if got := rustName(name); got != want {
			t.Errorf("rustName(%q) = %q, want %q", name, got, want)
		}
	}
}

// loadFixture loads testdata/fixture, with the warnings that it gives.
func loadFixture(t *testing.T) (*api, []string) {
	t.Helper()
	var warnings []string
	pkgAPI, err := load("./testdata/fixture", "", func(format string, args ...any) {
		warnings = append(warnings, fmt.Sprintf(format, args...))
	})
	if err != nil {
		t.Fatal(err)
	}
	return pkgAPI, warnings
}

// TestLoadBindsWhatItSupportsAndSkipsTheRest checks what is bound of the fixture, functions in the order of their names, then each type with its fields in the order of their declarations and its methods in the order of their names, and that each of the rest is warned of.
func TestLoadBindsWhatItSupportsAndSkipsTheRest(t *testing.T) {
	pkgAPI, warnings := loadFixture(t)
	var bound []string
	for _, boundFunc := range pkgAPI.funcs {
		bound = append(bound, boundFunc.name)
	}
	for _, handle := range pkgAPI.handles {
		for _, boundField := range handle.fields {
			bound = append(bound, handle.name+"."+boundField.name)
		}
		for _, method := range handle.methods {
			bound = append(bound, handle.name+"."+method.name+"()")
		}
	}
	want := []string{"Merge", "NewCounter", "Panics", "Reverse", "Upper", "Counter.Name", "Counter.Total", "Counter.Ratio", "Counter.Raw", "Counter.Flag", "Counter.Add()", "Counter.Copy()", "Counter.Describe()", "Counter.Each()"}
	if !slices.Equal(bound, want) {
		t.Errorf("bound %v\nwant  %v", bound, want)
	}
	for _, skipped := range []string{"type Kind", "func Identity", "func KindOf", "func Keys", "func Sum", "field Counter.Peer", "field Counter.Tags"} {
		if !slices.ContainsFunc(warnings, func(warning string) bool { return strings.HasPrefix(warning, "skipping "+skipped+":") }) {
			t.Errorf("no warning of %s in %q", skipped, warnings)
		}
	}
}

// TestCExportAndBindingWork builds the C export of testdata/fixture into a static library, links it with testdata/main.rs, a caller that calls each function of the fixture through the binding, and runs it.
func TestCExportAndBindingWork(t *testing.T) {
	if testing.Short() {
		t.Skip("builds a c-archive and a caller of Rust")
	}
	rustc, err := exec.LookPath("rustc")
	if err != nil {
		t.Skip("no rustc")
	}
	pkgAPI, _ := loadFixture(t)
	// Inside the module, so that the C export can import the fixture.
	cexportDir, err := os.MkdirTemp("testdata", "cexport-")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { os.RemoveAll(cexportDir) })
	cexportSrc, err := generateCExport(pkgAPI)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(cexportDir, "main.go"), cexportSrc, 0o644); err != nil {
		t.Fatal(err)
	}
	// The static library, the binding and the caller, built here.
	out := t.TempDir()
	run := func(name string, args ...string) {
		t.Helper()
		command := exec.Command(name, args...)
		if output, err := command.CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s", strings.Join(command.Args, " "), err, output)
		}
	}
	run("go", "build", "-buildmode=c-archive", "-o", filepath.Join(out, "libfixture.a"), "./"+filepath.ToSlash(cexportDir))
	if err := os.WriteFile(filepath.Join(out, "fixture_gen.rs"), generateRustBinding(pkgAPI, "fixture"), 0o644); err != nil {
		t.Fatal(err)
	}
	mainRS, err := os.ReadFile(filepath.Join("testdata", "main.rs"))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(out, "main.rs"), mainRS, 0o644); err != nil {
		t.Fatal(err)
	}
	callerBin := filepath.Join(out, "main")
	run(rustc, "--edition", "2021", "-L", "native="+out, "-o", callerBin, filepath.Join(out, "main.rs"))
	output, err := exec.Command(callerBin).CombinedOutput()
	if err != nil || strings.TrimSpace(string(output)) != "ok" {
		t.Fatalf("%v\n%s", err, output)
	}
}
