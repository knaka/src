# crossbind

crossbind lets a program written in one language call a library written in another as if it were a native library of its own. The library is linked into the program as a static library. There is no separate process, no serialization, and no hand-written FFI.

crossbind is a family of tools, one for each language that a library can be written in. Each tool reads the library's source and generates two pieces of code:

- **The C export**, in the library's language. It exports the library's functions again, as C functions.
- **The binding**, in the program's language. It calls those C functions and offers them as ordinary functions and types of that language.

Calls go through the C ABI, but neither the library nor the program sees it: the C export and the binding hide it between them.

| Tool | Library (callee) | Programs (callers) | Status |
|---|---|---|---|
| `crossbind-go` | Go | Rust | Experimental |
| `crossbind-rust` | Rust | — | Planned |
| `crossbind-lean` | Lean 4 | — | Planned |

Each tool is written in the language it reads, so that it can use that language's own parser and type checker.

## Terms

- **Callee**: the library being called.
- **Caller**: the program that calls it.
- **C export**: the code generated in the callee's language that exports the callee's functions as C functions. It is called the *C export* to keep it apart from what the callee already exports in its own language: Go's exported identifiers, Rust's `pub` items, Lean's `export`.
- **Binding**: the code generated in the caller's language that calls the C export.

## crossbind-go

`crossbind-go` reads a Go package and generates its C export, a `main` package to be built with `go build -buildmode=c-archive`, and its binding in Rust.

The package is read from source and type-checked with `golang.org/x/tools/go/packages`. It is never built or run by the tool. This is required, not merely convenient: the C export has to exist before the archive can be built, and reflection cannot list a package's functions.

### Requirements

- Go, which `crossbind-go` uses to load the package, and to build the C export into a static library.
- Rust 1.82 or later for the caller.
- `rustfmt`, optional. If it is on `PATH`, the binding is formatted with it. Otherwise the binding is laid out like rustfmt output, except for long lines.

### Install

```sh
go install github.com/knaka/crossbind/cmd/crossbind-go@latest
```

### Example

Take a Go package:

```go
// Package counter counts.
package counter

import "errors"

// Counter counts.
type Counter struct {
	Name  string
	Total int
}

// New returns a counter named name.
func New(name string) *Counter {
	return &Counter{Name: name}
}

// Add adds n, and fails for a negative n.
func (c *Counter) Add(n int) (int, error) {
	if n < 0 {
		return 0, errors.New("negative")
	}
	c.Total += n
	return c.Total, nil
}

// Each calls cb times times, with the index and the name.
func (c *Counter) Each(times int, cb func(i int, name string)) {
	for i := range times {
		cb(i, c.Name)
	}
}
```

Generate the C export and the binding, then build the C export into a static library:

```sh
crossbind-go \
  --callee-package ./counter \
  --cexport-main-file ./cexport/counter/main.go \
  --rust-binding-file ./src/counter.rs

go build -buildmode=c-archive -o ./build/libcounter.a ./cexport/counter
```

The program in Rust then uses the package as a module of its own:

```rust
mod counter;

fn main() -> Result<(), counter::Error> {
    let c = counter::new("apples");
    c.add(3)?;
    assert_eq!(c.total(), 3);
    assert_eq!(c.add(-1).unwrap_err().to_string(), "negative");
    c.each(2, |i, name| println!("{i}: {name}"));
    Ok(())
}
```

Link it against the library. With rustc:

```sh
rustc --edition 2021 -L native=./build src/main.rs
```

With Cargo, add a build script:

```rust
// build.rs
fn main() {
    println!("cargo:rustc-link-search=native=build");
    println!("cargo:rerun-if-changed=build/libcounter.a");
}
```

The binding declares the library with `#[link(name = "counter", kind = "static")]`, so nothing else is needed.

### Options

| Option | Meaning |
|---|---|
| `--callee-package <pattern>` | The package to bind, as `go build` takes it. `--callee-pkg` is an alias. Required. |
| `--cexport-main-file <file>` | Where to write the C export: the `main.go` of a package of its own. Required. |
| `--rust-binding-file <file>` | Where to write the binding in Rust. Required. |
| `--cexport-prefix <prefix>` | The prefix of the C functions. Defaults to the package name. |
| `--rust-binding-link <name>` | The name of the static library, `lib<name>.a`, that the binding links. Defaults to the name of the C export's directory, so set it only if you name the library differently when you build it. |

Missing directories of the output files are created.

### What is bound

The package's exported functions, the exported methods of its exported struct types, and the exported fields of those types are bound, as long as all their types are supported. The fields are bound as read-only getters. Everything else is skipped with a warning.

| Go | Rust | Notes |
|---|---|---|
| `bool`, integer and floating-point types | `bool`, `i8` … `u64`, `f32`, `f64` | `int`, `uint` and `uintptr` are 64-bit. |
| `string` | `&str` in, `String` out | Copied each way. Bytes that are not UTF-8 are replaced. |
| `[]byte` | `&[u8]` in, `Vec<u8>` out | Copied each way. |
| An exported struct type `T` or `*T` | A handle type `T` | A handle of `T` holds its own copy of the value. A handle of `*T` shares the pointer. Released when the Rust value is dropped. |
| `func(...)` with supported parameters, other than handles, and no results | `impl FnMut(...)` | A callback. Strings and bytes passed to it are borrowed for the call, not copied. |
| A last result of type `error` | `Result<_, Error>` | The error message becomes `Error`. A panic in such a function is recovered and returned as an error. |

A function with several results returns a tuple.

Not supported yet: named types other than the struct types, maps, other slices, interfaces, channels, generics, and variadic functions.

### Safety and threads

- Handle types are neither `Send` nor `Sync`, because nothing tells the tool that the Go value behind them is safe to share. Wrap them yourself if you know that it is.
- A panic in a function that does not return an error is not recovered, and aborts the program, as an unrecovered panic in Go does.
- Only one Go runtime can live in a process. A program can therefore link at most one archive built by `go build -buildmode=c-archive`, and a Go program cannot be the caller. Binding several packages into one C export is not supported yet.

### How it works

Each Go function becomes a C function named `<prefix>_<Function>`, and each method becomes `<prefix>_<Type>_<Method>`. Arguments come first. Results are written through pointers that follow the arguments. A function that can fail returns its error message as a C string, or `NULL` on success.

- **Strings and bytes** cross as a pointer and a length, so a NUL in the middle survives. Results are allocated with `C.malloc` and released by the binding with `<prefix>_free`.
- **Struct values** stay in Go. They cross as `runtime/cgo.Handle`, an integer that the binding releases with `<prefix>_<Type>_free`.
- **Callbacks** cross as a C function pointer plus a pointer to the closure's data. The binding generates the C function as a trampoline, generic over the closure type.

The generated code is meant to be kept in your repository, and generated again when the callee changes.

## crosscall

crosscall, a planned sibling of crossbind, is for when the callee runs as a child process instead of being linked in. Like crossbind, it is to be a family of tools and libraries, one for each language: `crosscall-go`, `crosscall-rust`, `crosscall-lean` and so on. It will call the callee's functions over JSON-RPC 2.0 on standard input and output, through clients generated from an OpenRPC schema that the callee describes itself with.

crosscall will also be able to link a callee in, by passing the same messages through a C function instead of a pipe. crossbind is the alternative to that: it binds the callee's API directly, with no messages and no schema.
