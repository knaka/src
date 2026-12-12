// Main package. crossbind-go is the crossbind tool for a callee of Go. The crossbind tools, one for the language of each callee, let a caller of one language link in a callee of another as a static library and call its functions as its own, by generating two pieces of code: the C export, in the language of the callee, which exports the functions that the callee exports in its own language again as C functions, and the binding, in the language of the caller, which calls them. The calls go through the C ABI, which the C export and the binding hide, as go/crosscall hides the JSON-RPC messages of the calls it makes.
//
// Here the callee is a Go package, whose C export is a main package of Go to be built with `go build -buildmode=c-archive`. For now, the caller is of Rust.
//
// Usage:
//
//	crossbind-go --callee-package <pattern> [--cexport-prefix <prefix>] --cexport-main-file <file> --rust-binding-file <file> [--rust-binding-link <name>]
//
// The package is read from its source and type-checked, without being built or run: the C export has to exist when the archive is built, and reflection cannot list the functions of a package anyway.
//
// The exported functions of the package, the exported methods of its exported struct types, and the exported fields of those types, read only, are bound if all their types are supported, and the others are skipped with a warning:
//
//   - bool, the integer types and the floating-point types, the integers as wide as they are on a 64-bit platform.
//   - string and []byte, copied each way, except to a callback, which borrows them for the call.
//   - An exported struct type of the package, T or *T, which the caller holds as a handle (runtime/cgo.Handle) that it releases. A handle of T holds a copy of the value.
//   - A function with no results and parameters of the types above other than handles, as a callback, which the caller gives as a C function with a pointer to its data.
//   - An error as the last result, which becomes the message of the error that the binding returns. A panic of such a function is returned as an error too.
//
// Each C function takes its results through pointers after its arguments, and returns the error message, to be released with <prefix>_free, or NULL, if the Go function returns an error. Named types other than the struct types, maps, other slices, interfaces, channels, generics, and variadic functions are not supported yet.
package main

import (
	"errors"
	"flag"
	"fmt"
	"go/ast"
	"go/types"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"

	"golang.org/x/tools/go/packages"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "crossbind-go: %v\n", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	fs := flag.NewFlagSet("crossbind-go", flag.ContinueOnError)
	var pattern string
	// The flag package has no aliases, so --callee-pkg is another flag with the same variable.
	fs.StringVar(&pattern, "callee-package", "", "the package of the callee, a `pattern` as go build takes it")
	fs.StringVar(&pattern, "callee-pkg", "", "the same as --callee-package")
	prefix := fs.String("cexport-prefix", "", "the prefix of the C functions of the C export, the package name by default")
	cexportMainFile := fs.String("cexport-main-file", "", "the file to write the C export to, the main.go of a package of its own")
	rustBindingFile := fs.String("rust-binding-file", "", "the file to write the binding of Rust to")
	link := fs.String("rust-binding-link", "", "the `name` of the static library, lib<name>.a, that the C export is built into and the binding of Rust links, as #[link(name = ...)] takes it; the name of the directory of the C export by default")
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return nil
		}
		return err
	}
	if pattern == "" || *cexportMainFile == "" || *rustBindingFile == "" {
		return errors.New("--callee-package, --cexport-main-file and --rust-binding-file are required")
	}
	api, err := load(pattern, *prefix, func(format string, args ...any) {
		fmt.Fprintf(os.Stderr, "crossbind-go: "+format+"\n", args...)
	})
	if err != nil {
		return err
	}
	if *link == "" {
		dir, err := filepath.Abs(filepath.Dir(*cexportMainFile))
		if err != nil {
			return err
		}
		*link = filepath.Base(dir)
	}
	goSrc, err := generateGo(api)
	if err != nil {
		return err
	}
	if err := writeFile(*cexportMainFile, goSrc); err != nil {
		return err
	}
	if err := writeFile(*rustBindingFile, generateRust(api, *link)); err != nil {
		return err
	}
	// As openrpcgen does: the Rust code is laid out close to rustfmt's, and finished by it where it is at hand.
	if _, err := exec.LookPath("rustfmt"); err == nil {
		cmd := exec.Command("rustfmt", "--edition", "2021", *rustBindingFile)
		cmd.Stderr = os.Stderr
		if err := cmd.Run(); err != nil {
			return fmt.Errorf("formatting %s with rustfmt: %w", *rustBindingFile, err)
		}
	}
	return nil
}

// writeFile writes data to the file at path, making the directories it is in if they are not there.
func writeFile(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644)
}

// The API of the package, as far as it can be bound.

type api struct {
	pkgPath string
	prefix  string
	funcs   []*function
	handles []*handleType
}

type handleType struct {
	obj     *types.TypeName
	name    string
	doc     string
	fields  []*field
	methods []*function
}

type field struct {
	name string
	doc  string
	t    valueType
}

type function struct {
	name    string
	doc     string
	recv    *handleType
	params  []param
	results []valueType
	hasErr  bool
}

// cName is the name of the C function that calls f.
func (f *function) cName(prefix string) string {
	if f.recv != nil {
		return prefix + "_" + f.recv.name + "_" + f.name
	}
	return prefix + "_" + f.name
}

type param struct {
	name string
	t    valueType
}

type kind int

const (
	kindScalar kind = iota
	kindString
	kindBytes
	kindHandle
	kindCallback
)

// scalar is how a basic type of Go goes across: as cexportType in the C export, whose C functions cgo declares with its own names, cType in the callbacks, and rustType in Rust.
type scalar struct {
	goType, cexportType, cType, rustType string
}

var scalars = map[types.BasicKind]scalar{
	types.Bool:    {"bool", "bool", "bool", "bool"},
	types.Int:     {"int", "int64", "int64_t", "i64"},
	types.Int8:    {"int8", "int8", "int8_t", "i8"},
	types.Int16:   {"int16", "int16", "int16_t", "i16"},
	types.Int32:   {"int32", "int32", "int32_t", "i32"},
	types.Int64:   {"int64", "int64", "int64_t", "i64"},
	types.Uint:    {"uint", "uint64", "uint64_t", "u64"},
	types.Uint8:   {"uint8", "uint8", "uint8_t", "u8"},
	types.Uint16:  {"uint16", "uint16", "uint16_t", "u16"},
	types.Uint32:  {"uint32", "uint32", "uint32_t", "u32"},
	types.Uint64:  {"uint64", "uint64", "uint64_t", "u64"},
	types.Uintptr: {"uintptr", "uint64", "uint64_t", "u64"},
	types.Float32: {"float32", "float32", "float", "f32"},
	types.Float64: {"float64", "float64", "double", "f64"},
}

type valueType struct {
	kind   kind
	scalar scalar
	handle *handleType
	// pointer tells a handle of *T from one of T.
	pointer bool
	// callback is the parameters of a callback.
	callback []valueType
}

// load reads the package from its source and collects what can be bound, warning of what cannot.
func load(pattern, prefix string, warn func(format string, args ...any)) (*api, error) {
	cfg := &packages.Config{Mode: packages.NeedName | packages.NeedTypes | packages.NeedSyntax | packages.NeedTypesInfo}
	pkgs, err := packages.Load(cfg, pattern)
	if err != nil {
		return nil, err
	}
	if packages.PrintErrors(pkgs) > 0 {
		return nil, fmt.Errorf("%s has errors", pattern)
	}
	if len(pkgs) != 1 {
		return nil, fmt.Errorf("%s matches %d packages, not one", pattern, len(pkgs))
	}
	pkg := pkgs[0]
	if prefix == "" {
		prefix = pkg.Name
	}
	a := &api{pkgPath: pkg.PkgPath, prefix: prefix}
	docs := collectDocs(pkg)
	scope := pkg.Types.Scope()
	names := scope.Names()
	sort.Strings(names)

	handles := map[*types.TypeName]*handleType{}
	for _, name := range names {
		tn, ok := scope.Lookup(name).(*types.TypeName)
		if !ok || !tn.Exported() || tn.IsAlias() {
			continue
		}
		named, ok := tn.Type().(*types.Named)
		if !ok || named.TypeParams().Len() > 0 {
			continue
		}
		if _, ok := named.Underlying().(*types.Struct); !ok {
			warn("skipping type %s: only struct types are bound", name)
			continue
		}
		h := &handleType{obj: tn, name: name, doc: docs[tn]}
		handles[tn] = h
		a.handles = append(a.handles, h)
	}

	c := &classifier{pkg: pkg.Types, handles: handles}
	for _, name := range names {
		fn, ok := scope.Lookup(name).(*types.Func)
		if !ok || !fn.Exported() {
			continue
		}
		f, err := c.function(fn, nil, docs[fn])
		if err != nil {
			warn("skipping func %s: %v", name, err)
			continue
		}
		a.funcs = append(a.funcs, f)
	}
	for _, h := range a.handles {
		named := h.obj.Type().(*types.Named)
		st := named.Underlying().(*types.Struct)
		for i := range st.NumFields() {
			v := st.Field(i)
			if !v.Exported() || v.Embedded() {
				continue
			}
			t, err := c.classify(v.Type(), false)
			if err == nil && t.kind == kindHandle {
				err = errors.New("a field of a struct type is not bound yet")
			}
			if err != nil {
				warn("skipping field %s.%s: %v", h.name, v.Name(), err)
				continue
			}
			h.fields = append(h.fields, &field{name: v.Name(), doc: docs[v], t: t})
		}
		mset := types.NewMethodSet(types.NewPointer(named))
		for i := range mset.Len() {
			fn := mset.At(i).Obj().(*types.Func)
			if !fn.Exported() {
				continue
			}
			f, err := c.function(fn, h, docs[fn])
			if err != nil {
				warn("skipping method %s.%s: %v", h.name, fn.Name(), err)
				continue
			}
			h.methods = append(h.methods, f)
		}
		sort.Slice(h.methods, func(i, j int) bool { return h.methods[i].name < h.methods[j].name })
	}
	return a, nil
}

// collectDocs maps the declared objects of the package to their doc comments.
func collectDocs(pkg *packages.Package) map[types.Object]string {
	docs := map[types.Object]string{}
	def := func(id *ast.Ident, groups ...*ast.CommentGroup) {
		for _, g := range groups {
			if g != nil {
				if obj := pkg.TypesInfo.Defs[id]; obj != nil {
					docs[obj] = strings.TrimSpace(g.Text())
				}
				return
			}
		}
	}
	for _, file := range pkg.Syntax {
		for _, decl := range file.Decls {
			switch decl := decl.(type) {
			case *ast.FuncDecl:
				def(decl.Name, decl.Doc)
			case *ast.GenDecl:
				for _, spec := range decl.Specs {
					ts, ok := spec.(*ast.TypeSpec)
					if !ok {
						continue
					}
					def(ts.Name, ts.Doc, decl.Doc)
					st, ok := ts.Type.(*ast.StructType)
					if !ok {
						continue
					}
					for _, f := range st.Fields.List {
						for _, name := range f.Names {
							def(name, f.Doc, f.Comment)
						}
					}
				}
			}
		}
	}
	return docs
}

type classifier struct {
	pkg     *types.Package
	handles map[*types.TypeName]*handleType
}

var errorType = types.Universe.Lookup("error").Type()

func (c *classifier) function(fn *types.Func, recv *handleType, doc string) (*function, error) {
	sig := fn.Signature()
	if sig.TypeParams().Len() > 0 || sig.RecvTypeParams().Len() > 0 {
		return nil, errors.New("generic functions are not bound")
	}
	if sig.Variadic() {
		return nil, errors.New("variadic functions are not bound")
	}
	f := &function{name: fn.Name(), doc: doc, recv: recv}
	for i := range sig.Params().Len() {
		p := sig.Params().At(i)
		t, err := c.classify(p.Type(), true)
		if err != nil {
			return nil, fmt.Errorf("parameter %d: %w", i, err)
		}
		name := p.Name()
		if name == "" || name == "_" {
			name = fmt.Sprintf("arg%d", i)
		}
		f.params = append(f.params, param{name: name, t: t})
	}
	results := sig.Results()
	for i := range results.Len() {
		rt := results.At(i).Type()
		if types.Identical(rt, errorType) {
			if i != results.Len()-1 {
				return nil, errors.New("an error is bound only as the last result")
			}
			f.hasErr = true
			continue
		}
		t, err := c.classify(rt, false)
		if err != nil {
			return nil, fmt.Errorf("result %d: %w", i, err)
		}
		f.results = append(f.results, t)
	}
	return f, nil
}

// classify tells how t goes across, if it can.
func (c *classifier) classify(t types.Type, callbackOK bool) (valueType, error) {
	t = types.Unalias(t)
	switch t := t.(type) {
	case *types.Basic:
		if t.Kind() == types.String {
			return valueType{kind: kindString}, nil
		}
		if s, ok := scalars[t.Kind()]; ok {
			return valueType{kind: kindScalar, scalar: s}, nil
		}
	case *types.Slice:
		if b, ok := types.Unalias(t.Elem()).(*types.Basic); ok && b.Kind() == types.Uint8 {
			return valueType{kind: kindBytes}, nil
		}
	case *types.Named:
		if h, ok := c.handles[t.Obj()]; ok {
			return valueType{kind: kindHandle, handle: h}, nil
		}
	case *types.Pointer:
		if named, ok := types.Unalias(t.Elem()).(*types.Named); ok {
			if h, ok := c.handles[named.Obj()]; ok {
				return valueType{kind: kindHandle, handle: h, pointer: true}, nil
			}
		}
	case *types.Signature:
		if !callbackOK {
			return valueType{}, errors.New("a function is bound only as a parameter")
		}
		if t.Results().Len() > 0 || t.Variadic() {
			return valueType{}, errors.New("a callback with results or variadic is not bound")
		}
		cb := valueType{kind: kindCallback}
		for i := range t.Params().Len() {
			p, err := c.classify(t.Params().At(i).Type(), false)
			if err != nil {
				return valueType{}, fmt.Errorf("callback parameter %d: %w", i, err)
			}
			if p.kind == kindHandle {
				return valueType{}, errors.New("a handle is not passed to a callback yet")
			}
			cb.callback = append(cb.callback, p)
		}
		return cb, nil
	}
	return valueType{}, fmt.Errorf("the type %s is not supported", types.TypeString(t, types.RelativeTo(c.pkg)))
}
