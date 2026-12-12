package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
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

// TestLeanName checks how Go names become Lean names: lowerCamelCase, with a leading acronym put in lower case as a word, and keywords put in guillemets.
func TestLeanName(t *testing.T) {
	for name, want := range map[string]string{
		"New":        "new",
		"Walk":       "walk",
		"NewCounter": "newCounter",
		"HTTPServer": "httpServer",
		"ID":         "id",
		"Fun":        "«fun»",
		"arg0":       "arg0",
	} {
		if got := leanName(name); got != want {
			t.Errorf("leanName(%q) = %q, want %q", name, got, want)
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
	want := []string{"Invalid", "Merge", "NewCounter", "Panics", "Reverse", "Upper", "Counter.Name", "Counter.Total", "Counter.Ratio", "Counter.Raw", "Counter.Flag", "Counter.Add()", "Counter.Copy()", "Counter.Describe()", "Counter.Each()"}
	if !slices.Equal(bound, want) {
		t.Errorf("bound %v\nwant  %v", bound, want)
	}
	for _, skipped := range []string{"type Kind", "func Identity", "func KindOf", "func Keys", "func Sum", "field Counter.Peer", "field Counter.Tags"} {
		if !slices.ContainsFunc(warnings, func(warning string) bool { return strings.HasPrefix(warning, "skipping "+skipped+":") }) {
			t.Errorf("no warning of %s in %q", skipped, warnings)
		}
	}
}

// buildFixtureCExport generates the C export of testdata/fixture and builds it into the static library libfixture.a in the directory out, returning what is bound of the fixture.
func buildFixtureCExport(t *testing.T, out string) *api {
	t.Helper()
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
	writeTestFile(t, filepath.Join(cexportDir, "main.go"), cexportSrc)
	runCommand(t, "", "go", "build", "-buildmode=c-archive", "-o", filepath.Join(out, "libfixture.a"), "./"+filepath.ToSlash(cexportDir))
	return pkgAPI
}

// writeTestFile writes data to the file at path, or fails the test.
func writeTestFile(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.WriteFile(path, data, 0o644); err != nil {
		t.Fatal(err)
	}
}

// copyTestdata copies the file name in testdata to the directory out.
func copyTestdata(t *testing.T, name, out string) {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", name))
	if err != nil {
		t.Fatal(err)
	}
	writeTestFile(t, filepath.Join(out, name), data)
}

// runCommand runs the command name with args in the directory dir, the current one if empty, and fails the test with its output if it fails.
func runCommand(t *testing.T, dir, name string, args ...string) {
	t.Helper()
	command := exec.Command(name, args...)
	command.Dir = dir
	if output, err := command.CombinedOutput(); err != nil {
		t.Fatalf("%s: %v\n%s", strings.Join(command.Args, " "), err, output)
	}
}

// checkCaller runs the caller callerBin, which prints ok if all its checks pass.
func checkCaller(t *testing.T, callerBin string) {
	t.Helper()
	output, err := exec.Command(callerBin).CombinedOutput()
	if err != nil || strings.TrimSpace(string(output)) != "ok" {
		t.Fatalf("%v\n%s", err, output)
	}
}

// TestCExportAndRustBindingWork builds the C export of testdata/fixture into a static library, links it with testdata/main.rs, a caller that calls each function of the fixture through the binding of Rust, and runs it.
func TestCExportAndRustBindingWork(t *testing.T) {
	if testing.Short() {
		t.Skip("builds a c-archive and a caller of Rust")
	}
	rustc, err := exec.LookPath("rustc")
	if err != nil {
		t.Skip("no rustc")
	}
	// The static library, the binding and the caller, built here.
	out := t.TempDir()
	pkgAPI := buildFixtureCExport(t, out)
	writeTestFile(t, filepath.Join(out, "fixture_gen.rs"), generateRustBinding(pkgAPI, "fixture"))
	copyTestdata(t, "main.rs", out)
	callerBin := filepath.Join(out, "main")
	runCommand(t, "", rustc, "--edition", "2021", "-L", "native="+out, "-o", callerBin, filepath.Join(out, "main.rs"))
	checkCaller(t, callerBin)
}

// TestCExportAndLeanBindingWork builds the C export of testdata/fixture into a static library, and builds with Lake the package testdata/lakefile.lean, which links it and the C glue of the binding of Lean with testdata/Main.lean, a caller that calls each function of the fixture through the binding, and runs it.
func TestCExportAndLeanBindingWork(t *testing.T) {
	if testing.Short() {
		t.Skip("builds a c-archive and a caller of Lean")
	}
	lake, err := exec.LookPath("lake")
	if err != nil {
		t.Skip("no lake")
	}
	// The package of the caller, with the static library, the binding and its C glue, built here.
	out := t.TempDir()
	pkgAPI := buildFixtureCExport(t, out)
	leanSrc, glueSrc := generateLeanBinding(pkgAPI, "Fixture")
	writeTestFile(t, filepath.Join(out, "Fixture.lean"), leanSrc)
	writeTestFile(t, filepath.Join(out, "Fixture.c"), glueSrc)
	for _, name := range []string{"lakefile.lean", "lean-toolchain", "Main.lean"} {
		copyTestdata(t, name, out)
	}
	runCommand(t, out, lake, "build")
	checkCaller(t, filepath.Join(out, ".lake", "build", "bin", "caller"+exeSuffix()))
}

// exeSuffix is the extension of the executables of the platform.
func exeSuffix() string {
	if runtime.GOOS == "windows" {
		return ".exe"
	}
	return ""
}
