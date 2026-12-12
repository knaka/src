package main

import (
	"bytes"
	"fmt"
	"strings"
	"unicode"
)

// The wrapper of Rust.

type rustGen struct {
	api *api
	buf bytes.Buffer
	ffi bytes.Buffer
}

func (g *rustGen) printf(format string, args ...any) {
	fmt.Fprintf(&g.buf, format, args...)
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

// rustArgType is the type of a parameter of the wrapper, and of a callback.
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

func (g *rustGen) docComment(indent, text string) {
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimRight(line, " \t")
		if line == "" {
			g.printf("%s///\n", indent)
		} else {
			g.printf("%s/// %s\n", indent, line)
		}
	}
}

func generateRust(a *api, link string) []byte {
	g := &rustGen{api: a}
	prefix := a.prefix
	fmt.Fprintf(&g.ffi, "    pub fn %s_free(p: *mut c_void);\n", prefix)
	for _, f := range a.funcs {
		g.function(f, "")
	}
	for _, h := range a.handles {
		if h.doc != "" {
			g.docComment("", h.doc)
			g.printf("///\n")
		}
		g.printf("/// A handle of the Go value %s, released when it is dropped. Neither Send nor Sync, as the Go value is not known to be safe to share.\n", h.name)
		g.printf("pub struct %s {\n    handle: usize,\n    _not_send_sync: PhantomData<*const ()>,\n}\n\n", h.name)
		g.printf("impl %s {\n", h.name)
		g.printf("    fn from_handle(handle: usize) -> Self {\n        %s {\n            handle,\n            _not_send_sync: PhantomData,\n        }\n    }\n", h.name)
		for _, fl := range h.fields {
			g.field(h, fl)
		}
		for _, m := range h.methods {
			g.function(m, "    ")
		}
		g.printf("}\n\n")
		fmt.Fprintf(&g.ffi, "    pub fn %s_%s_free(recv: usize);\n", prefix, h.name)
		g.printf("impl Drop for %s {\n    fn drop(&mut self) {\n        unsafe { ffi::%s_%s_free(self.handle) };\n    }\n}\n\n", h.name, prefix, h.name)
	}

	var out bytes.Buffer
	fmt.Fprintf(&out, "// Code generated by crossbind from %s; DO NOT EDIT.\n\n", a.pkgPath)
	fmt.Fprintf(&out, "//! The wrapper of %s, linked in as the static library lib%s.a, built from the C interface that crossbind generates with it.\n\n", a.pkgPath, link)
	fmt.Fprintf(&out, "#![allow(dead_code, clippy::too_many_arguments)]\n\n")
	fmt.Fprintf(&out, "use std::borrow::Cow;\nuse std::ffi::{c_char, c_void, CStr};\nuse std::marker::PhantomData;\n\n")
	fmt.Fprintf(&out, "#[allow(non_snake_case)]\nmod ffi {\n    use std::ffi::{c_char, c_void};\n\n    #[link(name = %q, kind = \"static\")]\n    extern \"C\" {\n", link)
	for _, line := range strings.SplitAfter(strings.TrimRight(g.ffi.String(), "\n"), "\n") {
		out.WriteString("    " + line)
	}
	out.WriteString("\n    }\n}\n\n")
	fmt.Fprintf(&out, `/// An error that a function of the Go package returned, or a panic of it, as its message.
#[derive(Debug, Clone)]
pub struct Error(pub String);

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for Error {}

/// The bytes at p, borrowed.
///
/// # Safety
///
/// p must point to len bytes valid for 'a, or len be zero.
unsafe fn borrow_bytes<'a>(p: *const c_void, len: usize) -> &'a [u8] {
    if len == 0 {
        &[]
    } else {
        unsafe { std::slice::from_raw_parts(p.cast(), len) }
    }
}

/// The string at p, borrowed, with any bytes that are not UTF-8 replaced, as a Go string may hold them.
///
/// # Safety
///
/// As for borrow_bytes.
unsafe fn borrow_str<'a>(p: *const c_char, len: usize) -> Cow<'a, str> {
    String::from_utf8_lossy(unsafe { borrow_bytes(p.cast(), len) })
}

/// The bytes that a function of the library returned, released after they are copied.
///
/// # Safety
///
/// p must be bytes of the library, not released yet, or len be zero.
unsafe fn take_bytes(p: *mut c_void, len: usize) -> Vec<u8> {
    let bytes = unsafe { borrow_bytes(p, len) }.to_vec();
    if !p.is_null() {
        unsafe { ffi::%s_free(p) };
    }
    bytes
}

/// The string that a function of the library returned, as take_bytes takes it.
///
/// # Safety
///
/// As for take_bytes.
unsafe fn take_string(p: *mut c_char, len: usize) -> String {
    let bytes = unsafe { take_bytes(p.cast(), len) };
    String::from_utf8(bytes).unwrap_or_else(|err| String::from_utf8_lossy(err.as_bytes()).into_owned())
}

/// The error whose message a function of the library returned, if any, released after it is read.
///
/// # Safety
///
/// p must be NULL or an error message of the library, not released yet.
unsafe fn take_error(p: *mut c_char) -> Result<(), Error> {
    if p.is_null() {
        return Ok(());
    }
    let message = unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
    unsafe { ffi::%s_free(p.cast()) };
    Err(Error(message))
}

`, prefix, prefix)
	out.Write(g.buf.Bytes())
	return append(bytes.TrimRight(out.Bytes(), "\n"), '\n')
}

func (g *rustGen) function(f *function, indent string) {
	cName := f.cName(g.api.prefix)
	var ffiParamList, generics, params, args []string
	var body []string
	if f.recv != nil {
		ffiParamList = append(ffiParamList, "recv: usize")
		params = append(params, "&self")
		args = append(args, "self.handle")
	}
	for i, p := range f.params {
		name := rustName(p.name)
		ffiName := "arg_" + p.name
		sig := cbSig(p.t)
		ffiParamList = append(ffiParamList, ffiParams(p.t, ffiName, sig)...)
		switch p.t.kind {
		case kindString, kindBytes:
			params = append(params, name+": "+rustArgType(p.t))
			args = append(args, name+".as_ptr().cast()", name+".len()")
		case kindHandle:
			params = append(params, name+": "+rustArgType(p.t))
			args = append(args, name+".handle")
		case kindCallback:
			typeParam := fmt.Sprintf("F%d", i)
			var argTypes []string
			for _, cp := range p.t.callback {
				argTypes = append(argTypes, rustArgType(cp))
			}
			generics = append(generics, fmt.Sprintf("%s: FnMut(%s)", typeParam, strings.Join(argTypes, ", ")))
			params = append(params, "mut "+name+": "+typeParam)
			tramp := "trampoline_" + strings.TrimPrefix(name, "r#")
			body = append(body, g.trampoline(p.t, tramp)...)
			args = append(args, tramp+"::<"+typeParam+">", "(&raw mut "+name+").cast()")
		default:
			params = append(params, name+": "+rustArgType(p.t))
			args = append(args, name)
		}
	}
	var resultTypes, values []string
	for i, r := range f.results {
		out := fmt.Sprintf("out%d", i)
		ffiParamList = append(ffiParamList, ffiOuts(r, out)...)
		resultTypes = append(resultTypes, rustResultType(r))
		switch r.kind {
		case kindString:
			body = append(body, fmt.Sprintf("let mut %s: *mut c_char = std::ptr::null_mut();", out), fmt.Sprintf("let mut %s_len = 0usize;", out))
			args = append(args, "&mut "+out, "&mut "+out+"_len")
			values = append(values, fmt.Sprintf("unsafe { take_string(%s, %s_len) }", out, out))
		case kindBytes:
			body = append(body, fmt.Sprintf("let mut %s: *mut c_void = std::ptr::null_mut();", out), fmt.Sprintf("let mut %s_len = 0usize;", out))
			args = append(args, "&mut "+out, "&mut "+out+"_len")
			values = append(values, fmt.Sprintf("unsafe { take_bytes(%s, %s_len) }", out, out))
		case kindHandle:
			body = append(body, fmt.Sprintf("let mut %s = 0usize;", out))
			args = append(args, "&mut "+out)
			values = append(values, fmt.Sprintf("%s::from_handle(%s)", r.handle.name, out))
		default:
			body = append(body, fmt.Sprintf("let mut %s: %s = Default::default();", out, r.scalar.rustType))
			args = append(args, "&mut "+out)
			values = append(values, out)
		}
	}
	ret := ""
	switch len(resultTypes) {
	case 0:
		ret = "()"
	case 1:
		ret = resultTypes[0]
	default:
		ret = "(" + strings.Join(resultTypes, ", ") + ")"
	}
	value := "()"
	switch len(values) {
	case 0:
	case 1:
		value = values[0]
	default:
		value = "(" + strings.Join(values, ", ") + ")"
	}
	call := fmt.Sprintf("ffi::%s(%s)", cName, strings.Join(args, ", "))
	if f.hasErr {
		fmt.Fprintf(&g.ffi, "    pub fn %s(%s) -> *mut c_char;\n", cName, strings.Join(ffiParamList, ", "))
		body = append(body, fmt.Sprintf("let err = unsafe { %s };", call), "unsafe { take_error(err) }?;", "Ok("+value+")")
		ret = "Result<" + ret + ", Error>"
	} else {
		fmt.Fprintf(&g.ffi, "    pub fn %s(%s);\n", cName, strings.Join(ffiParamList, ", "))
		body = append(body, fmt.Sprintf("unsafe { %s };", call))
		if value != "()" {
			body = append(body, value)
		}
	}

	g.printf("\n")
	if f.doc != "" {
		g.docComment(indent, f.doc)
	} else {
		g.printf("%s/// Call %s.\n", indent, f.name)
	}
	gen := ""
	if len(generics) > 0 {
		gen = "<" + strings.Join(generics, ", ") + ">"
	}
	sig := fmt.Sprintf("%spub fn %s%s(%s)", indent, rustName(f.name), gen, strings.Join(params, ", "))
	if ret != "()" {
		sig += " -> " + ret
	}
	g.printf("%s {\n", sig)
	for _, line := range body {
		g.printf("%s    %s\n", indent, line)
	}
	g.printf("%s}\n", indent)
}

// trampoline is the lines of the C function that the library calls for a callback, which calls the closure that data points to.
func (g *rustGen) trampoline(t valueType, name string) []string {
	var params, convs, args, argTypes []string
	params = append(params, "data: *mut c_void")
	for i, p := range t.callback {
		x := fmt.Sprintf("x%d", i)
		params = append(params, cbFFIParams(p, x)...)
		argTypes = append(argTypes, rustArgType(p))
		switch p.kind {
		case kindString:
			convs = append(convs, fmt.Sprintf("    let %s = unsafe { borrow_str(%s, %s_len) };", x, x, x))
			args = append(args, "&"+x)
		case kindBytes:
			convs = append(convs, fmt.Sprintf("    let %s = unsafe { borrow_bytes(%s, %s_len) };", x, x, x))
			args = append(args, x)
		default:
			args = append(args, x)
		}
	}
	lines := []string{
		fmt.Sprintf("unsafe extern \"C\" fn %s<F: FnMut(%s)>(%s) {", name, strings.Join(argTypes, ", "), strings.Join(params, ", ")),
		"    // SAFETY: data is the closure that the call below lends, alive during the call, and the strings and bytes are lent by the library for this call.",
		"    let f = unsafe { &mut *data.cast::<F>() };",
	}
	lines = append(lines, convs...)
	lines = append(lines, fmt.Sprintf("    f(%s);", strings.Join(args, ", ")), "}")
	return lines
}

func (g *rustGen) field(h *handleType, f *field) {
	cName := g.api.prefix + "_" + h.name + "_" + f.name
	fmt.Fprintf(&g.ffi, "    pub fn %s(recv: usize, %s);\n", cName, strings.Join(ffiOuts(f.t, "out0"), ", "))
	g.printf("\n")
	if f.doc != "" {
		g.docComment("    ", f.doc)
	} else {
		g.printf("    /// The field %s.\n", f.name)
	}
	g.printf("    pub fn %s(&self) -> %s {\n", rustName(f.name), rustResultType(f.t))
	switch f.t.kind {
	case kindString:
		g.printf("        let mut out0: *mut c_char = std::ptr::null_mut();\n        let mut out0_len = 0usize;\n")
		g.printf("        unsafe { ffi::%s(self.handle, &mut out0, &mut out0_len) };\n        unsafe { take_string(out0, out0_len) }\n", cName)
	case kindBytes:
		g.printf("        let mut out0: *mut c_void = std::ptr::null_mut();\n        let mut out0_len = 0usize;\n")
		g.printf("        unsafe { ffi::%s(self.handle, &mut out0, &mut out0_len) };\n        unsafe { take_bytes(out0, out0_len) }\n", cName)
	default:
		g.printf("        let mut out0: %s = Default::default();\n", f.t.scalar.rustType)
		g.printf("        unsafe { ffi::%s(self.handle, &mut out0) };\n        out0\n", cName)
	}
	g.printf("    }\n")
}
