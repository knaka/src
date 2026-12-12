package main

import (
	"bytes"
	_ "embed"
	"fmt"
	"strings"
	"unicode"
)

// The binding, in Rust, written with templates/binding.rs.tmpl from a bindingFile.

//go:embed templates/binding.rs.tmpl
var bindingTemplateText string

var bindingTemplate = newTemplate("binding.rs.tmpl", bindingTemplateText)

// bindingFile is what templates/binding.rs.tmpl writes.
type bindingFile struct {
	PkgPath, Prefix, Link string
	// FFI is the declarations of the C functions of the C export, other than <prefix>_free.
	FFI     []string
	Funcs   []bindingFunction
	Handles []bindingHandle
}

type bindingHandle struct {
	Name, Doc string
	// CPrefix is the prefix of the C functions of the type.
	CPrefix string
	// Methods are the getters of the fields, then the methods.
	Methods []bindingFunction
}

type bindingFunction struct {
	Doc, Name string
	// Generics is the type parameters, with the angle brackets, if there are any.
	Generics string
	Params   []string
	// Ret is the type of the result, empty for ().
	Ret         string
	Trampolines []bindingTrampoline
	// Locals are the statements that declare the variables that the call stores the results in.
	Locals []string
	Call   string
	HasErr bool
	// Value is the expression of the result, empty for ().
	Value string
}

type bindingTrampoline struct {
	Name                          string
	ArgTypes, Params, Convs, Args []string
}

var rustKeywords = map[string]bool{
	"as": true, "async": true, "await": true, "break": true, "const": true, "continue": true, "crate": true, "dyn": true, "else": true, "enum": true, "extern": true, "false": true, "fn": true, "for": true, "gen": true, "if": true, "impl": true, "in": true, "let": true, "loop": true, "match": true, "mod": true, "move": true, "mut": true, "pub": true, "ref": true, "return": true, "static": true, "struct": true, "trait": true, "true": true, "type": true, "unsafe": true, "use": true, "where": true, "while": true,
	"abstract": true, "become": true, "box": true, "do": true, "final": true, "macro": true, "override": true, "priv": true, "try": true, "typeof": true, "unsized": true, "virtual": true, "yield": true,
}

// rustName turns a Go identifier such as "New", "Walk" or "HTTPServer" into a snake_case Rust one, "new", "walk" or "http_server".
func rustName(name string) string {
	rs := []rune(name)
	var b strings.Builder
	for i, r := range rs {
		if unicode.IsUpper(r) && i > 0 {
			prev := rs[i-1]
			nextLower := i+1 < len(rs) && unicode.IsLower(rs[i+1])
			if unicode.IsLower(prev) || unicode.IsDigit(prev) || (unicode.IsUpper(prev) && nextLower) {
				b.WriteRune('_')
			}
		}
		b.WriteRune(unicode.ToLower(r))
	}
	s := b.String()
	switch {
	case s == "self" || s == "super" || s == "crate":
		s += "_"
	case rustKeywords[s]:
		s = "r#" + s
	}
	return s
}

// ffiParams is the parameters of the extern declaration for an argument of type t, as goParams has them.
func ffiParams(t valueType, name, cbSig string) []string {
	switch t.kind {
	case kindString:
		return []string{name + ": *const c_char", name + "_len: usize"}
	case kindBytes:
		return []string{name + ": *const c_void", name + "_len: usize"}
	case kindHandle:
		return []string{name + ": usize"}
	case kindCallback:
		return []string{name + ": " + cbSig, name + "_data: *mut c_void"}
	default:
		return []string{name + ": " + t.scalar.rustType}
	}
}

func ffiOuts(t valueType, name string) []string {
	switch t.kind {
	case kindString:
		return []string{name + ": *mut *mut c_char", name + "_len: *mut usize"}
	case kindBytes:
		return []string{name + ": *mut *mut c_void", name + "_len: *mut usize"}
	case kindHandle:
		return []string{name + ": *mut usize"}
	default:
		return []string{name + ": *mut " + t.scalar.rustType}
	}
}

// cbFFIParams is the parameters of a callback for a value of type t, as cbParams has them.
func cbFFIParams(t valueType, name string) []string {
	switch t.kind {
	case kindString:
		return []string{name + ": *const c_char", name + "_len: usize"}
	case kindBytes:
		return []string{name + ": *const c_void", name + "_len: usize"}
	default:
		return []string{name + ": " + t.scalar.rustType}
	}
}

// cbSig is the type of the C function for a callback of type t.
func cbSig(t valueType) string {
	params := []string{"*mut c_void"}
	for i, p := range t.callback {
		for _, fp := range cbFFIParams(p, fmt.Sprintf("x%d", i)) {
			params = append(params, fp[strings.Index(fp, ": ")+2:])
		}
	}
	return "unsafe extern \"C\" fn(" + strings.Join(params, ", ") + ")"
}

// rustArgType is the type of a parameter of the binding, and of a callback.
func rustArgType(t valueType) string {
	switch t.kind {
	case kindString:
		return "&str"
	case kindBytes:
		return "&[u8]"
	case kindHandle:
		return "&" + t.handle.name
	default:
		return t.scalar.rustType
	}
}

func rustResultType(t valueType) string {
	switch t.kind {
	case kindString:
		return "String"
	case kindBytes:
		return "Vec<u8>"
	case kindHandle:
		return t.handle.name
	default:
		return t.scalar.rustType
	}
}

func generateRustBinding(pkgAPI *api, link string) []byte {
	file := &bindingFile{PkgPath: pkgAPI.pkgPath, Prefix: pkgAPI.prefix, Link: link}
	for _, f := range pkgAPI.funcs {
		file.Funcs = append(file.Funcs, file.function(f))
	}
	for _, h := range pkgAPI.handles {
		bh := bindingHandle{Name: h.name, Doc: h.doc, CPrefix: pkgAPI.prefix + "_" + h.name}
		for _, fl := range h.fields {
			bh.Methods = append(bh.Methods, file.field(&bh, fl))
		}
		for _, m := range h.methods {
			bh.Methods = append(bh.Methods, file.function(m))
		}
		file.FFI = append(file.FFI, fmt.Sprintf("pub fn %s_free(recv: usize);", bh.CPrefix))
		file.Handles = append(file.Handles, bh)
	}
	var out bytes.Buffer
	// The data is made here and the template parsed when the program starts, so an error would be a bug of either.
	if err := bindingTemplate.Execute(&out, file); err != nil {
		panic(err)
	}
	return append(bytes.TrimRight(out.Bytes(), "\n"), '\n')
}

func (file *bindingFile) function(f *function) bindingFunction {
	cName := f.cName(file.Prefix)
	bf := bindingFunction{Doc: f.doc, Name: rustName(f.name), HasErr: f.hasErr}
	if bf.Doc == "" {
		bf.Doc = "Call " + f.name + "."
	}
	var ffiParamList, generics, args []string
	if f.recv != nil {
		ffiParamList = append(ffiParamList, "recv: usize")
		bf.Params = append(bf.Params, "&self")
		args = append(args, "self.handle")
	}
	for i, p := range f.params {
		name := rustName(p.name)
		ffiParamList = append(ffiParamList, ffiParams(p.t, "arg_"+p.name, cbSig(p.t))...)
		switch p.t.kind {
		case kindString, kindBytes:
			bf.Params = append(bf.Params, name+": "+rustArgType(p.t))
			args = append(args, name+".as_ptr().cast()", name+".len()")
		case kindHandle:
			bf.Params = append(bf.Params, name+": "+rustArgType(p.t))
			args = append(args, name+".handle")
		case kindCallback:
			typeParam := fmt.Sprintf("F%d", i)
			var argTypes []string
			for _, cp := range p.t.callback {
				argTypes = append(argTypes, rustArgType(cp))
			}
			generics = append(generics, fmt.Sprintf("%s: FnMut(%s)", typeParam, strings.Join(argTypes, ", ")))
			bf.Params = append(bf.Params, "mut "+name+": "+typeParam)
			tramp := trampoline(p.t, "trampoline_"+strings.TrimPrefix(name, "r#"))
			bf.Trampolines = append(bf.Trampolines, tramp)
			args = append(args, tramp.Name+"::<"+typeParam+">", "(&raw mut "+name+").cast()")
		default:
			bf.Params = append(bf.Params, name+": "+rustArgType(p.t))
			args = append(args, name)
		}
	}
	if len(generics) > 0 {
		bf.Generics = "<" + strings.Join(generics, ", ") + ">"
	}
	var resultTypes, values []string
	for i, r := range f.results {
		out := fmt.Sprintf("out%d", i)
		ffiParamList = append(ffiParamList, ffiOuts(r, out)...)
		resultTypes = append(resultTypes, rustResultType(r))
		locals, outArgs, value := rustOut(r, out)
		bf.Locals = append(bf.Locals, locals...)
		args = append(args, outArgs...)
		values = append(values, value)
	}
	bf.Ret = rustTuple(resultTypes)
	bf.Value = rustTuple(values)
	bf.Call = fmt.Sprintf("ffi::%s(%s)", cName, strings.Join(args, ", "))
	decl := fmt.Sprintf("pub fn %s(%s)", cName, strings.Join(ffiParamList, ", "))
	if f.hasErr {
		decl += " -> *mut c_char"
		if bf.Ret == "" {
			bf.Ret = "Result<(), Error>"
		} else {
			bf.Ret = "Result<" + bf.Ret + ", Error>"
		}
	}
	file.FFI = append(file.FFI, decl+";")
	return bf
}

// rustOut is how the binding takes a result of type t from the C function through the out parameters name: the statements that declare the variables, the arguments that point to them, and the expression of the result.
func rustOut(t valueType, name string) (locals, args []string, value string) {
	switch t.kind {
	case kindString:
		return []string{fmt.Sprintf("let mut %s: *mut c_char = std::ptr::null_mut();", name), fmt.Sprintf("let mut %s_len = 0usize;", name)},
			[]string{"&mut " + name, "&mut " + name + "_len"},
			fmt.Sprintf("unsafe { take_string(%s, %s_len) }", name, name)
	case kindBytes:
		return []string{fmt.Sprintf("let mut %s: *mut c_void = std::ptr::null_mut();", name), fmt.Sprintf("let mut %s_len = 0usize;", name)},
			[]string{"&mut " + name, "&mut " + name + "_len"},
			fmt.Sprintf("unsafe { take_bytes(%s, %s_len) }", name, name)
	case kindHandle:
		return []string{fmt.Sprintf("let mut %s = 0usize;", name)},
			[]string{"&mut " + name},
			fmt.Sprintf("%s::from_handle(%s)", t.handle.name, name)
	default:
		return []string{fmt.Sprintf("let mut %s: %s = Default::default();", name, t.scalar.rustType)},
			[]string{"&mut " + name},
			name
	}
}

// rustTuple is the tuple of items, the item itself if there is one, or empty for () if there are none.
func rustTuple(items []string) string {
	switch len(items) {
	case 0:
		return ""
	case 1:
		return items[0]
	default:
		return "(" + strings.Join(items, ", ") + ")"
	}
}

// trampoline is the C function that the callee calls for a callback of type t.
func trampoline(t valueType, name string) bindingTrampoline {
	tr := bindingTrampoline{Name: name, Params: []string{"data: *mut c_void"}}
	for i, p := range t.callback {
		x := fmt.Sprintf("x%d", i)
		tr.Params = append(tr.Params, cbFFIParams(p, x)...)
		tr.ArgTypes = append(tr.ArgTypes, rustArgType(p))
		switch p.kind {
		case kindString:
			tr.Convs = append(tr.Convs, fmt.Sprintf("let %s = unsafe { borrow_str(%s, %s_len) };", x, x, x))
			tr.Args = append(tr.Args, "&"+x)
		case kindBytes:
			tr.Convs = append(tr.Convs, fmt.Sprintf("let %s = unsafe { borrow_bytes(%s, %s_len) };", x, x, x))
			tr.Args = append(tr.Args, x)
		default:
			tr.Args = append(tr.Args, x)
		}
	}
	return tr
}

// field is the getter of the field f of the type h.
func (file *bindingFile) field(h *bindingHandle, f *field) bindingFunction {
	cName := h.CPrefix + "_" + f.name
	file.FFI = append(file.FFI, fmt.Sprintf("pub fn %s(recv: usize, %s);", cName, strings.Join(ffiOuts(f.t, "out0"), ", ")))
	bf := bindingFunction{Doc: f.doc, Name: rustName(f.name), Params: []string{"&self"}, Ret: rustResultType(f.t)}
	if bf.Doc == "" {
		bf.Doc = "The field " + f.name + "."
	}
	locals, outArgs, value := rustOut(f.t, "out0")
	bf.Locals = locals
	bf.Value = value
	bf.Call = fmt.Sprintf("ffi::%s(%s)", cName, strings.Join(append([]string{"self.handle"}, outArgs...), ", "))
	return bf
}
