package main

import (
	"bytes"
	_ "embed"
	"fmt"
	"go/format"
	"strings"
)

// The C export, in Go, written with templates/cexport.go.tmpl from a cexportFile.

//go:embed templates/cexport.go.tmpl
var cexportTemplateText string

var cexportTemplate = newTemplate("cexport.go.tmpl", cexportTemplateText)

// cexportFile is what templates/cexport.go.tmpl writes.
type cexportFile struct {
	PkgPath, Prefix string
	// Callbacks are declared in the preamble, as Go cannot call a C function pointer by itself.
	Callbacks []cexportCallback
	Funcs     []cexportFunction
	Handles   []cexportHandle
}

// cexportCallback is the C type of a callback, with the C function that calls it.
type cexportCallback struct {
	Type string
	// Params are the C parameters of the callback, and Args the arguments that pass them on.
	Params, Args []string
}

type cexportHandle struct {
	Name string
	// CPrefix is the prefix of the C functions of the type.
	CPrefix string
	Fields  []cexportField
	Methods []cexportFunction
}

type cexportFunction struct {
	CName string
	// Callee is the Go function or method that it calls, for its doc comment.
	Callee, Doc string
	Params      []string
	// Closures are the Go functions that call the callbacks, to be passed for them.
	Closures []cexportClosure
	// Results are the variables that the call assigns, err among them if HasErr.
	Results []string
	Call    string
	HasErr  bool
	// Stores are the statements that store the results through the out parameters.
	Stores []string
}

type cexportClosure struct {
	Name, CType  string
	Params, Args []string
}

type cexportField struct {
	CName, Name, Handle, Doc string
	Outs, Stores             []string
}

func generateCExport(pkgAPI *api) ([]byte, error) {
	file := &cexportFile{PkgPath: pkgAPI.pkgPath, Prefix: pkgAPI.prefix}
	for _, f := range pkgAPI.funcs {
		file.Funcs = append(file.Funcs, file.function(f))
	}
	for _, h := range pkgAPI.handles {
		ch := cexportHandle{Name: h.name, CPrefix: pkgAPI.prefix + "_" + h.name}
		for _, fl := range h.fields {
			ch.Fields = append(ch.Fields, cexportField{
				CName:  ch.CPrefix + "_" + fl.name,
				Name:   fl.name,
				Handle: h.name,
				Doc:    fl.doc,
				Outs:   goOuts(fl.t, "out0"),
				Stores: goStore(fl.t, "out0", "v"),
			})
		}
		for _, m := range h.methods {
			ch.Methods = append(ch.Methods, file.function(m))
		}
		file.Handles = append(file.Handles, ch)
	}
	var out bytes.Buffer
	if err := cexportTemplate.Execute(&out, file); err != nil {
		return nil, err
	}
	src, err := format.Source(out.Bytes())
	if err != nil {
		return nil, fmt.Errorf("formatting the generated Go: %w\n%s", err, out.Bytes())
	}
	return src, nil
}

// goParams is the parameters of a C function for an argument of type t.
func goParams(t valueType, name, cbType string) []string {
	switch t.kind {
	case kindString:
		return []string{name + " *C.char", name + "_len C.size_t"}
	case kindBytes:
		return []string{name + " unsafe.Pointer", name + "_len C.size_t"}
	case kindHandle:
		return []string{name + " uintptr"}
	case kindCallback:
		return []string{name + " C." + cbType, name + "_data unsafe.Pointer"}
	default:
		return []string{name + " " + t.scalar.cexportType}
	}
}

// goOuts is the parameters of a C function that take a result of type t.
func goOuts(t valueType, name string) []string {
	switch t.kind {
	case kindString:
		return []string{name + " **C.char", name + "_len *C.size_t"}
	case kindBytes:
		return []string{name + " *unsafe.Pointer", name + "_len *C.size_t"}
	case kindHandle:
		return []string{name + " *uintptr"}
	default:
		return []string{name + " *" + t.scalar.cexportType}
	}
}

// goStore is the statements that store the result val through the parameters name.
func goStore(t valueType, name, val string) []string {
	switch t.kind {
	case kindString:
		return []string{fmt.Sprintf("*%s = (*C.char)(C.CBytes([]byte(%s)))", name, val), fmt.Sprintf("*%s_len = C.size_t(len(%s))", name, val)}
	case kindBytes:
		return []string{fmt.Sprintf("*%s = C.CBytes(%s)", name, val), fmt.Sprintf("*%s_len = C.size_t(len(%s))", name, val)}
	case kindHandle:
		if t.pointer {
			return []string{fmt.Sprintf("*%s = uintptr(cgo.NewHandle(%s))", name, val)}
		}
		return []string{fmt.Sprintf("*%s = uintptr(cgo.NewHandle(&%s))", name, val)}
	default:
		if t.scalar.cexportType != t.scalar.goType {
			return []string{fmt.Sprintf("*%s = %s(%s)", name, t.scalar.cexportType, val)}
		}
		return []string{fmt.Sprintf("*%s = %s", name, val)}
	}
}

// goHandle is the expression of the value that the handle h holds, as T or as *T.
func goHandle(t valueType, h string) string {
	value := fmt.Sprintf("cgo.Handle(%s).Value().(*lib.%s)", h, t.handle.name)
	if t.pointer {
		return value
	}
	return "*" + value
}

// cbParams is the C parameters of a callback for a value of type t.
func cbParams(t valueType, name string) []string {
	switch t.kind {
	case kindString:
		return []string{"const char *" + name, "size_t " + name + "_len"}
	case kindBytes:
		return []string{"const void *" + name, "size_t " + name + "_len"}
	default:
		return []string{t.scalar.cType + " " + name}
	}
}

// cbArgs is the arguments of the call of a callback for the Go value name. A string or bytes is lent to the callback for the call, which cgo allows as its memory holds no Go pointers.
func cbArgs(t valueType, name string) []string {
	switch t.kind {
	case kindString:
		return []string{"(*C.char)(unsafe.Pointer(unsafe.StringData(" + name + ")))", "C.size_t(len(" + name + "))"}
	case kindBytes:
		return []string{"unsafe.Pointer(unsafe.SliceData(" + name + "))", "C.size_t(len(" + name + "))"}
	default:
		return []string{"C." + t.scalar.cType + "(" + name + ")"}
	}
}

// callback declares the C type cbType of a callback of type t, and returns the Go function that calls the callback that the parameters name and name_data give.
func (file *cexportFile) callback(t valueType, cbType, name string) cexportClosure {
	cb := cexportCallback{Type: cbType, Params: []string{"void *data"}, Args: []string{"data"}}
	closure := cexportClosure{Name: name + "_go", CType: cbType, Args: []string{name, name + "_data"}}
	for i, p := range t.callback {
		pname := fmt.Sprintf("x%d", i)
		for _, cp := range cbParams(p, pname) {
			cb.Params = append(cb.Params, cp)
			cb.Args = append(cb.Args, cp[strings.LastIndexAny(cp, " *")+1:])
		}
		goType := p.scalar.goType
		switch p.kind {
		case kindString:
			goType = "string"
		case kindBytes:
			goType = "[]byte"
		}
		closure.Params = append(closure.Params, pname+" "+goType)
		closure.Args = append(closure.Args, cbArgs(p, pname)...)
	}
	file.Callbacks = append(file.Callbacks, cb)
	return closure
}

func (file *cexportFile) function(f *function) cexportFunction {
	cf := cexportFunction{CName: f.cName(file.Prefix), Doc: f.doc, HasErr: f.hasErr}
	target := "lib." + f.name
	cf.Callee = target
	if f.recv != nil {
		cf.Params = append(cf.Params, "recv uintptr")
		cf.Callee = fmt.Sprintf("(*lib.%s).%s", f.recv.name, f.name)
		target = "cgo.Handle(recv).Value()." + cf.Callee
	}
	var args []string
	for _, p := range f.params {
		name := "arg_" + p.name
		cbType := cf.CName + "_" + p.name + "_fn"
		cf.Params = append(cf.Params, goParams(p.t, name, cbType)...)
		switch p.t.kind {
		case kindString:
			args = append(args, fmt.Sprintf("C.GoStringN(%s, C.int(%s_len))", name, name))
		case kindBytes:
			args = append(args, fmt.Sprintf("C.GoBytes(%s, C.int(%s_len))", name, name))
		case kindHandle:
			args = append(args, goHandle(p.t, name))
		case kindCallback:
			closure := file.callback(p.t, cbType, name)
			cf.Closures = append(cf.Closures, closure)
			args = append(args, closure.Name)
		default:
			if p.t.scalar.cexportType != p.t.scalar.goType {
				args = append(args, fmt.Sprintf("%s(%s)", p.t.scalar.goType, name))
			} else {
				args = append(args, name)
			}
		}
	}
	for i, r := range f.results {
		out := fmt.Sprintf("out%d", i)
		cf.Params = append(cf.Params, goOuts(r, out)...)
		cf.Results = append(cf.Results, fmt.Sprintf("r%d", i))
		cf.Stores = append(cf.Stores, goStore(r, out, fmt.Sprintf("r%d", i))...)
	}
	if f.hasErr {
		cf.Results = append(cf.Results, "err")
	}
	cf.Call = fmt.Sprintf("%s(%s)", target, strings.Join(args, ", "))
	return cf
}
