// Main package. crossbind-go is the crossbind tool for a callee of Go. The crossbind tools, one for the language of each callee, let a caller of one language link in a callee of another as a static library and call its functions as its own, by generating two pieces of code: the C export, in the language of the callee, which exports the functions that the callee exports in its own language again as C functions, and the binding, in the language of the caller, which calls them. The calls go through the C ABI, which the C export and the binding hide, as go/crosscall hides the JSON-RPC messages of the calls it makes.
//
// Here the callee is a Go package, whose C export is a main package of Go to be built with `go build -buildmode=c-archive`. The caller is of Rust or of Lean 4, whose binding is a .lean file of declarations with a .c file of C glue, as Lean calls C only through functions that take its own objects.
//
// Usage:
//
//	crossbind-go --callee-package <pattern> [--cexport-prefix <prefix>] --cexport-main-file <file>
//	    [--rust-binding-file <file> [--rust-binding-link <name>]]
//	    [--lean-binding-file <file> [--lean-binding-c-file <file>] [--lean-binding-namespace <namespace>]]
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
	"unicode"

	"golang.org/x/tools/go/packages"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "crossbind-go: %v\n", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	flags := flag.NewFlagSet("crossbind-go", flag.ContinueOnError)
	var calleePkgPattern string
	flags.StringVar(&calleePkgPattern, "callee-package", "", "the package of the callee, a `pattern` as go build takes it")
	// flags.StringVar(&calleePkgPattern, "callee-pkg", "", "the same as --callee-package")
	cexportPrefix := flags.String("cexport-prefix", "", "the prefix of the C functions of the C export, the package name by default")
	cexportMainFile := flags.String("cexport-main-file", "", "the file to write the C export to, the main.go of a package of its own")
	rustBindingFile := flags.String("rust-binding-file", "", "the file to write the binding of Rust to")
	rustBindingLink := flags.String("rust-binding-link", "", "the `name` of the static library, lib<name>.a, that the C export is built into and the binding of Rust links, as #[link(name = ...)] takes it; the name of the directory of the C export by default")
	leanBindingFile := flags.String("lean-binding-file", "", "the file to write the binding of Lean 4 to, a .lean file; its C glue is written next to it, to the same path with the extension .c, unless --lean-binding-c-file is given")
	leanBindingCFile := flags.String("lean-binding-c-file", "", "the file to write the C glue of the binding of Lean 4 to; by default the path of --lean-binding-file with its extension .lean replaced by .c")
	leanBindingNamespace := flags.String("lean-binding-namespace", "", "the Lean `namespace` of the binding of Lean 4; the package name, capitalized, by default")
	if err := flags.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return nil
		}
		return err
	}
	if calleePkgPattern == "" || *cexportMainFile == "" {
		return errors.New("--callee-package and --cexport-main-file are required")
	}
	if *rustBindingFile == "" && *leanBindingFile == "" {
		return errors.New("--rust-binding-file or --lean-binding-file, or both, are required")
	}
	pkgAPI, err := load(calleePkgPattern, *cexportPrefix, func(format string, args ...any) {
		fmt.Fprintf(os.Stderr, "crossbind-go: "+format+"\n", args...)
	})
	if err != nil {
		return err
	}
	cexportSrc, err := generateCExport(pkgAPI)
	if err != nil {
		return err
	}
	if err := writeFile(*cexportMainFile, cexportSrc); err != nil {
		return err
	}
	if *rustBindingFile != "" {
		if *rustBindingLink == "" {
			cexportDir, err := filepath.Abs(filepath.Dir(*cexportMainFile))
			if err != nil {
				return err
			}
			*rustBindingLink = filepath.Base(cexportDir)
		}
		if err := writeFile(*rustBindingFile, generateRustBinding(pkgAPI, *rustBindingLink)); err != nil {
			return err
		}
		// As openrpcgen does: the Rust code is laid out close to rustfmt's, and finished by it where it is at hand.
		if _, err := exec.LookPath("rustfmt"); err == nil {
			rustfmt := exec.Command("rustfmt", "--edition", "2021", *rustBindingFile)
			rustfmt.Stderr = os.Stderr
			if err := rustfmt.Run(); err != nil {
				return fmt.Errorf("formatting %s with rustfmt: %w", *rustBindingFile, err)
			}
		}
	}
	if *leanBindingFile != "" {
		if *leanBindingCFile == "" {
			*leanBindingCFile = strings.TrimSuffix(*leanBindingFile, filepath.Ext(*leanBindingFile)) + ".c"
		}
		if *leanBindingNamespace == "" {
			*leanBindingNamespace = capitalize(pkgAPI.pkgName)
		}
		leanSrc, glueSrc := generateLeanBinding(pkgAPI, *leanBindingNamespace)
		if err := writeFile(*leanBindingFile, leanSrc); err != nil {
			return err
		}
		if err := writeFile(*leanBindingCFile, glueSrc); err != nil {
			return err
		}
	}
	return nil
}

// capitalize puts the first letter of name in upper case, as gmast becomes Gmast.
func capitalize(name string) string {
	runes := []rune(name)
	if len(runes) > 0 {
		runes[0] = unicode.ToUpper(runes[0])
	}
	return string(runes)
}

// writeFile writes data to the file at path, making the directories it is in if they are not there.
func writeFile(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644)
}

// The API of the package, as far as it can be bound: what load finds, and what the generators write the C export and the binding of.

// api is all that is bound of the package.
type api struct {
	// pkgPath is the import path of the package, which the C export imports.
	pkgPath string
	// pkgName is the name of the package.
	pkgName string
	// prefix is put before the name of each C function of the C export, so that the names of several packages do not clash.
	prefix  string
	funcs   []*function
	handles []*handleType
}

// handleType is an exported struct type of the package, whose values the caller holds as handles.
type handleType struct {
	typeName *types.TypeName
	name     string
	doc      string
	// fields are bound as getters, read only.
	fields  []*field
	methods []*function
}

// field is an exported field of a handle type.
type field struct {
	name      string
	doc       string
	valueType valueType
}

// function is an exported function of the package, or a method of a handle type.
type function struct {
	name string
	doc  string
	// receiver is the handle type of a method, nil for a function.
	receiver *handleType
	params   []param
	// results are the results other than an error.
	results []valueType
	// returnsError tells that the last result is an error.
	returnsError bool
}

// cName is the name of the C function that calls boundFunc: <prefix>_<Function>, or <prefix>_<Type>_<Method> for a method.
func (boundFunc *function) cName(prefix string) string {
	if boundFunc.receiver != nil {
		return prefix + "_" + boundFunc.receiver.name + "_" + boundFunc.name
	}
	return prefix + "_" + boundFunc.name
}

type param struct {
	name      string
	valueType valueType
}

// kind is the way that a value crosses to the caller.
type kind int

const (
	// kindScalar is a bool or a number, passed as it is.
	kindScalar kind = iota
	// kindString is a string, passed as a pointer and a length.
	kindString
	// kindBytes is a []byte, passed as a pointer and a length.
	kindBytes
	// kindHandle is a value of a handle type, passed as a handle of runtime/cgo.
	kindHandle
	// kindCallback is a function, passed as a C function and a pointer to its data.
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

// valueType is how a value of a Go type crosses to the caller: its kind, and what the kind needs to know.
type valueType struct {
	kind kind
	// scalar is the types of a kindScalar.
	scalar scalar
	// handle is the handle type of a kindHandle.
	handle *handleType
	// pointer tells a handle of *T from one of T.
	pointer bool
	// callbackParams are the parameters of a kindCallback.
	callbackParams []valueType
}

// load reads the package from its source and collects what can be bound, warning of what cannot.
func load(pattern, prefix string, warn func(format string, args ...any)) (*api, error) {
	config := &packages.Config{Mode: packages.NeedName | packages.NeedTypes | packages.NeedSyntax | packages.NeedTypesInfo}
	pkgs, err := packages.Load(config, pattern)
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
	pkgAPI := &api{pkgPath: pkg.PkgPath, pkgName: pkg.Name, prefix: prefix}
	docs := collectDocs(pkg)
	// The scope of the package, which holds the objects declared at its top level.
	scope := pkg.Types.Scope()
	// The names of those objects, which Scope.Names returns already sorted, so that the output follows the names rather than the order of the declarations.
	names := scope.Names()

	// The exported struct types of the package, whose values cross to the caller as handles of runtime/cgo, each of which the binding wraps in a type of its own.
	handles := map[*types.TypeName]*handleType{}
	// Look for them among the declared names: of the names of types, skip those unexported, aliases and generic types, which are not bound and are passed over silently, and warn of the rest that are not struct types, such as type Kind int. The struct types left become handle types, before the types of the functions are mapped, so that their parameters and results can refer to them.
	for _, name := range names {
		// Only the names of types; the names of functions, variables and constants are looked at later or not at all.
		typeName, ok := scope.Lookup(name).(*types.TypeName)
		if !ok || !typeName.Exported() || typeName.IsAlias() {
			continue
		}
		// Named because it is not an alias; asserted, rather than assumed, in case go/types names other kinds of types one day. Generic types are skipped, as their type arguments are not known here.
		named, ok := typeName.Type().(*types.Named)
		if !ok || named.TypeParams().Len() > 0 {
			continue
		}
		// What the named type is defined as: only struct types are bound.
		if _, ok := named.Underlying().(*types.Struct); !ok {
			warn("skipping type %s: only struct types are bound", name)
			continue
		}
		handle := &handleType{typeName: typeName, name: name, doc: docs[typeName]}
		handles[typeName] = handle
		pkgAPI.handles = append(pkgAPI.handles, handle)
	}

	// The type mapper tells how each Go type crosses to the caller, now that the handle types are known.
	mapper := &typeMapper{pkg: pkg.Types, handles: handles}
	// The exported functions of the package. Methods are not in the scope of the package, so they are collected with their types below. A function whose signature has a type that is not supported is skipped with a warning.
	for _, name := range names {
		goFunc, ok := scope.Lookup(name).(*types.Func)
		if !ok || !goFunc.Exported() {
			continue
		}
		// nil for the receiver: a function in the scope of the package never has one, as methods belong to their types rather than to the scope.
		boundFunc, err := mapper.mapFunc(goFunc, nil, docs[goFunc])
		if err != nil {
			warn("skipping func %s: %v", name, err)
			continue
		}
		pkgAPI.funcs = append(pkgAPI.funcs, boundFunc)
	}
	// The fields and the methods of each handle type.
	for _, handle := range pkgAPI.handles {
		// Both assertions hold, as the loop above made handle types only of named struct types.
		named := handle.typeName.Type().(*types.Named)
		structType := named.Underlying().(*types.Struct)
		// The exported fields, which are bound as getters. Embedded fields are passed over, as are those of types that are not supported.
		for structField := range structType.Fields() {
			if !structField.Exported() || structField.Embedded() {
				continue
			}
			// A field cannot be a callback, which only a parameter can be.
			fieldType, err := mapper.mapType(structField.Type(), false)
			// A getter of a handle would have to hand out a handle of a value inside another one, which is not done yet.
			if err == nil && fieldType.kind == kindHandle {
				err = errors.New("a field of a struct type is not bound yet")
			}
			if err != nil {
				warn("skipping field %s.%s: %v", handle.name, structField.Name(), err)
				continue
			}
			handle.fields = append(handle.fields, &field{name: structField.Name(), doc: docs[structField], valueType: fieldType})
		}
		// The exported methods. The method set of *T holds the methods of both T and *T, as a handle holds a pointer either way, and the methods promoted from embedded fields too.
		methodSet := types.NewMethodSet(types.NewPointer(named))
		for selection := range methodSet.Methods() {
			goMethod := selection.Obj().(*types.Func)
			if !goMethod.Exported() {
				continue
			}
			boundMethod, err := mapper.mapFunc(goMethod, handle, docs[goMethod])
			if err != nil {
				warn("skipping method %s.%s: %v", handle.name, goMethod.Name(), err)
				continue
			}
			handle.methods = append(handle.methods, boundMethod)
		}
		// In the order of their names, as the functions are.
		sort.Slice(handle.methods, func(i, j int) bool { return handle.methods[i].name < handle.methods[j].name })
	}
	return pkgAPI, nil
}

// collectDocs maps the declared objects of the package to their doc comments.
func collectDocs(pkg *packages.Package) map[types.Object]string {
	docs := map[types.Object]string{}
	// recordDoc records the doc comment of the object that ident declares: the first of groups that is there, as where go/ast puts the comment depends on how the declaration is written.
	recordDoc := func(ident *ast.Ident, groups ...*ast.CommentGroup) {
		for _, group := range groups {
			if group != nil {
				if object := pkg.TypesInfo.Defs[ident]; object != nil {
					docs[object] = strings.TrimSpace(group.Text())
				}
				return
			}
		}
	}
	// The syntax trees of the package, one for each of its files.
	for _, file := range pkg.Syntax {
		// The top-level declarations of the file.
		for _, decl := range file.Decls {
			switch decl := decl.(type) {
			// A function, or a method, which has a receiver.
			case *ast.FuncDecl:
				recordDoc(decl.Name, decl.Doc)
			// A generic declaration: one with import, const, var or type, of one spec or of several in parentheses; only the type specs are of interest. The doc comment of an unparenthesized type declaration goes to the GenDecl, not to its TypeSpec, so both are tried.
			case *ast.GenDecl:
				for _, spec := range decl.Specs {
					typeSpec, ok := spec.(*ast.TypeSpec)
					if !ok {
						continue
					}
					// The doc comment of the type, whatever kind of type it is.
					recordDoc(typeSpec.Name, typeSpec.Doc, decl.Doc)
					structType, ok := typeSpec.Type.(*ast.StructType)
					if !ok {
						continue
					}
					// The doc comments of the fields of a struct type: the comment above a field, or else the one at the end of its line. A field of several names, such as X, Y int, gives its comment to each of them, and an embedded field, which has no names, is passed over.
					for _, astField := range structType.Fields.List {
						for _, name := range astField.Names {
							recordDoc(name, astField.Doc, astField.Comment)
						}
					}
				}
			}
		}
	}
	return docs
}

// typeMapper maps the Go types of the package to how they cross to the caller, valueType, and the functions and methods whose types all cross to what is bound of them.
type typeMapper struct {
	// pkg is the package, against which the names of types in warnings are written.
	pkg     *types.Package
	handles map[*types.TypeName]*handleType
}

// errorType is the predeclared type error, which a last result may be.
var errorType = types.Universe.Lookup("error").Type()

// mapFunc maps the Go function or method goFunc, of the handle type receiver if it is a method, to the function that is bound of it, if all the types of its signature can go across.
func (mapper *typeMapper) mapFunc(goFunc *types.Func, receiver *handleType, doc string) (*function, error) {
	signature := goFunc.Signature()
	if signature.TypeParams().Len() > 0 || signature.RecvTypeParams().Len() > 0 {
		return nil, errors.New("generic functions are not bound")
	}
	if signature.Variadic() {
		return nil, errors.New("variadic functions are not bound")
	}
	boundFunc := &function{name: goFunc.Name(), doc: doc, receiver: receiver}
	for i := range signature.Params().Len() {
		goParam := signature.Params().At(i)
		// A parameter may be a callback.
		paramType, err := mapper.mapType(goParam.Type(), true)
		if err != nil {
			return nil, fmt.Errorf("parameter %d: %w", i, err)
		}
		// A parameter without a name, or with the blank one, gets one, as the C export and the binding need to name it.
		name := goParam.Name()
		if name == "" || name == "_" {
			name = fmt.Sprintf("arg%d", i)
		}
		boundFunc.params = append(boundFunc.params, param{name: name, valueType: paramType})
	}
	goResults := signature.Results()
	for i := range goResults.Len() {
		goResultType := goResults.At(i).Type()
		if types.Identical(goResultType, errorType) {
			if i != goResults.Len()-1 {
				return nil, errors.New("an error is bound only as the last result")
			}
			boundFunc.returnsError = true
			continue
		}
		resultType, err := mapper.mapType(goResultType, false)
		if err != nil {
			return nil, fmt.Errorf("result %d: %w", i, err)
		}
		boundFunc.results = append(boundFunc.results, resultType)
	}
	return boundFunc, nil
}

// mapType tells how goType goes across, if it can. callbackOK tells whether it may be a function, which only a parameter may be.
func (mapper *typeMapper) mapType(goType types.Type, callbackOK bool) (valueType, error) {
	goType = types.Unalias(goType)
	switch goType := goType.(type) {
	case *types.Basic:
		if goType.Kind() == types.String {
			return valueType{kind: kindString}, nil
		}
		if scalarTypes, ok := scalars[goType.Kind()]; ok {
			return valueType{kind: kindScalar, scalar: scalarTypes}, nil
		}
	case *types.Slice:
		// Only []byte, of the slices.
		if elemType, ok := types.Unalias(goType.Elem()).(*types.Basic); ok && elemType.Kind() == types.Uint8 {
			return valueType{kind: kindBytes}, nil
		}
	case *types.Named:
		if handle, ok := mapper.handles[goType.Obj()]; ok {
			return valueType{kind: kindHandle, handle: handle}, nil
		}
	case *types.Pointer:
		if named, ok := types.Unalias(goType.Elem()).(*types.Named); ok {
			if handle, ok := mapper.handles[named.Obj()]; ok {
				return valueType{kind: kindHandle, handle: handle, pointer: true}, nil
			}
		}
	case *types.Signature:
		if !callbackOK {
			return valueType{}, errors.New("a function is bound only as a parameter")
		}
		if goType.Results().Len() > 0 || goType.Variadic() {
			return valueType{}, errors.New("a callback with results or variadic is not bound")
		}
		callback := valueType{kind: kindCallback}
		for i := range goType.Params().Len() {
			// A callback does not take a callback.
			callbackParam, err := mapper.mapType(goType.Params().At(i).Type(), false)
			if err != nil {
				return valueType{}, fmt.Errorf("callback parameter %d: %w", i, err)
			}
			if callbackParam.kind == kindHandle {
				return valueType{}, errors.New("a handle is not passed to a callback yet")
			}
			callback.callbackParams = append(callback.callbackParams, callbackParam)
		}
		return callback, nil
	}
	return valueType{}, fmt.Errorf("the type %s is not supported", types.TypeString(goType, types.RelativeTo(mapper.pkg)))
}
