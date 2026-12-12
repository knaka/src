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

func loadFixture(t *testing.T) (*api, []string) {
	t.Helper()
	var warnings []string
	a, err := load("./testdata/fixture", "", func(format string, args ...any) {
		warnings = append(warnings, fmt.Sprintf(format, args...))
	})
	if err != nil {
		t.Fatal(err)
	}
	return a, warnings
}

func TestLoadBindsWhatItSupportsAndSkipsTheRest(t *testing.T) {
	a, warnings := loadFixture(t)
	var bound []string
	for _, f := range a.funcs {
		bound = append(bound, f.name)
	}
	for _, h := range a.handles {
		for _, fl := range h.fields {
			bound = append(bound, h.name+"."+fl.name)
		}
		for _, m := range h.methods {
			bound = append(bound, h.name+"."+m.name+"()")
		}
	}
	want := []string{"Merge", "NewCounter", "Panics", "Reverse", "Upper", "Counter.Name", "Counter.Total", "Counter.Ratio", "Counter.Raw", "Counter.Flag", "Counter.Add()", "Counter.Copy()", "Counter.Describe()", "Counter.Each()"}
	if !slices.Equal(bound, want) {
		t.Errorf("bound %v\nwant  %v", bound, want)
	}
	for _, skipped := range []string{"type Kind", "func Identity", "func KindOf", "func Keys", "func Sum", "field Counter.Peer", "field Counter.Tags"} {
		if !slices.ContainsFunc(warnings, func(w string) bool { return strings.HasPrefix(w, "skipping "+skipped+":") }) {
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
	a, _ := loadFixture(t)
	// Inside the module, so that the C export can import the fixture.
	cexportDir, err := os.MkdirTemp("testdata", "cexport-")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { os.RemoveAll(cexportDir) })
	cexportSrc, err := generateCExport(a)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(cexportDir, "main.go"), cexportSrc, 0o644); err != nil {
		t.Fatal(err)
	}
	out := t.TempDir()
	run := func(name string, args ...string) {
		t.Helper()
		cmd := exec.Command(name, args...)
		if output, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s", strings.Join(cmd.Args, " "), err, output)
		}
	}
	run("go", "build", "-buildmode=c-archive", "-o", filepath.Join(out, "libfixture.a"), "./"+filepath.ToSlash(cexportDir))
	if err := os.WriteFile(filepath.Join(out, "fixture_gen.rs"), generateRustBinding(a, "fixture"), 0o644); err != nil {
		t.Fatal(err)
	}
	mainRS, err := os.ReadFile(filepath.Join("testdata", "main.rs"))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(out, "main.rs"), mainRS, 0o644); err != nil {
		t.Fatal(err)
	}
	bin := filepath.Join(out, "main")
	run(rustc, "--edition", "2021", "-L", "native="+out, "-o", bin, filepath.Join(out, "main.rs"))
	output, err := exec.Command(bin).CombinedOutput()
	if err != nil || strings.TrimSpace(string(output)) != "ok" {
		t.Fatalf("%v\n%s", err, output)
	}
}
