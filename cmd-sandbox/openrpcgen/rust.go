package main

import (
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"sort"
	"strings"
	"unicode"
)

func runRustClient(args []string) error {
	fs := flag.NewFlagSet("rust-client", flag.ContinueOnError)
	schemaPath := fs.String("schema", "openrpc.json", "the OpenRPC document")
	out := fs.String("o", "client_gen.rs", "the file to write the client to")
	rpcPath := fs.String("rpc-path", "src::rpc", "the path of the Rust module of the JSON-RPC client, which has Client, ClientError and Stream")
	if err := fs.Parse(args); err != nil {
		return err
	}
	data, err := os.ReadFile(*schemaPath)
	if err != nil {
		return err
	}
	var doc document
	if err := json.Unmarshal(data, &doc); err != nil {
		return fmt.Errorf("reading %s: %w", *schemaPath, err)
	}
	g := &rustGenerator{doc: &doc, buf: &bytes.Buffer{}}
	src, err := g.generate(*schemaPath, *rpcPath)
	if err != nil {
		return err
	}
	if err := os.WriteFile(*out, src, 0o644); err != nil {
		return err
	}
	// The code is written close to how rustfmt lays it out, but long lines are left as they are. rustfmt finishes it where it is at hand, as go/format does for Go.
	if _, err := exec.LookPath("rustfmt"); err != nil {
		return nil
	}
	cmd := exec.Command("rustfmt", "--edition", "2021", *out)
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("formatting %s with rustfmt: %w", *out, err)
	}
	return nil
}

type rustGenerator struct {
	doc *document
	buf *bytes.Buffer
	// structs are the definitions of the structs for objects defined inline, which have no names of their own in the document, written after the type that holds them.
	structs []string
	defined map[string]bool
}

func (g *rustGenerator) printf(format string, args ...any) {
	fmt.Fprintf(g.buf, format, args...)
}

// rustKeywords are the keywords that cannot be identifiers, and are written as raw identifiers instead.
var rustKeywords = map[string]bool{
	"as": true, "async": true, "await": true, "break": true, "const": true, "continue": true, "crate": true, "dyn": true, "else": true, "enum": true, "extern": true, "false": true, "fn": true, "for": true, "gen": true, "if": true, "impl": true, "in": true, "let": true, "loop": true, "match": true, "mod": true, "move": true, "mut": true, "pub": true, "ref": true, "return": true, "static": true, "struct": true, "trait": true, "true": true, "type": true, "unsafe": true, "use": true, "where": true, "while": true,
	"abstract": true, "become": true, "box": true, "do": true, "final": true, "macro": true, "override": true, "priv": true, "try": true, "typeof": true, "unsized": true, "virtual": true, "yield": true,
}

// snakeName turns a name such as "greetEach", "rpc.discover" or "GreetResult" into a snake_case Rust identifier.
func snakeName(name string) string {
	var b strings.Builder
	var prev rune
	for _, r := range name {
		if !unicode.IsLetter(r) && !unicode.IsDigit(r) {
			if b.Len() > 0 && prev != '_' {
				b.WriteRune('_')
				prev = '_'
			}
			continue
		}
		if unicode.IsUpper(r) && (unicode.IsLower(prev) || unicode.IsDigit(prev)) {
			b.WriteRune('_')
		}
		b.WriteRune(unicode.ToLower(r))
		prev = r
	}
	s := strings.TrimSuffix(b.String(), "_")
	switch {
	case s == "" || unicode.IsDigit(rune(s[0])):
		s = "x" + s
	case s == "self" || s == "super" || s == "crate" || s == "Self":
		s += "_"
	case rustKeywords[s]:
		s = "r#" + s
	}
	return s
}

// screamingName turns a name into a SCREAMING_SNAKE_CASE Rust identifier, for a constant.
func screamingName(name string) string {
	return strings.ToUpper(strings.TrimPrefix(snakeName(name), "r#"))
}

// docComment writes text as a Rust doc comment, one line for each of its lines.
func (g *rustGenerator) docComment(indent, text string) {
	for _, line := range strings.Split(strings.TrimSpace(text), "\n") {
		line = strings.TrimRightFunc(line, unicode.IsSpace)
		if line == "" {
			g.printf("%s///\n", indent)
		} else {
			g.printf("%s/// %s\n", indent, line)
		}
	}
}

// rustType is the Rust type for s. A schema that admits null becomes an Option. An object with properties defined inline becomes a struct named hint.
func (g *rustGenerator) rustType(s *schema, hint string) string {
	if s == nil {
		return "serde_json::Value"
	}
	if s.Ref != "" {
		name, ok := strings.CutPrefix(s.Ref, refPrefix)
		if !ok {
			return "serde_json::Value"
		}
		return goName(name)
	}
	// Option<T> of a named type: anyOf [T, null].
	if alts := append(append([]*schema{}, s.AnyOf...), s.OneOf...); len(alts) > 0 {
		var nonNull []*schema
		for _, alt := range alts {
			if !(len(alt.Type) == 1 && alt.Type[0] == "null") {
				nonNull = append(nonNull, alt)
			}
		}
		if len(nonNull) == 1 {
			return rustOption(g.rustType(nonNull[0], hint), len(nonNull) < len(alts))
		}
		return "serde_json::Value"
	}
	var types []string
	null := false
	for _, t := range s.Type {
		if t == "null" {
			null = true
		} else {
			types = append(types, t)
		}
	}
	if len(types) != 1 {
		return "serde_json::Value"
	}
	var t string
	switch types[0] {
	case "string":
		t = "String"
	case "boolean":
		t = "bool"
	case "number":
		t = "f64"
		if s.Format == "float" {
			t = "f32"
		}
	case "integer":
		switch s.Format {
		case "int8", "int16", "int32", "int64":
			t = "i" + strings.TrimPrefix(s.Format, "int")
		case "uint8", "uint16", "uint32", "uint64":
			t = "u" + strings.TrimPrefix(s.Format, "uint")
		case "uint":
			t = "u64"
		default:
			t = "i64"
		}
	case "array":
		t = "Vec<" + g.rustType(s.Items, hint+"Item") + ">"
	case "object":
		t = g.objectType(s, hint)
	default:
		t = "serde_json::Value"
	}
	return rustOption(t, null)
}

func rustOption(t string, null bool) string {
	if !null || t == "serde_json::Value" || strings.HasPrefix(t, "Option<") {
		return t
	}
	return "Option<" + t + ">"
}

// objectType is a struct for an object with properties, and a map for one without.
func (g *rustGenerator) objectType(s *schema, hint string) string {
	if len(s.Properties.names) == 0 {
		value := "serde_json::Value"
		if s.AdditionalProperties != nil {
			var sub schema
			if json.Unmarshal(*s.AdditionalProperties, &sub) == nil {
				value = g.rustType(&sub, hint+"Value")
			}
		}
		return "std::collections::HashMap<String, " + value + ">"
	}
	name := hint
	for i := 2; g.defined[name]; i++ {
		name = fmt.Sprintf("%s%d", hint, i)
	}
	g.defined[name] = true
	saved := g.buf
	g.buf = &bytes.Buffer{}
	g.structDef(name, s.Description, s)
	g.structs = append(g.structs, g.buf.String())
	g.buf = saved
	return name
}

// structDef writes a struct for an object schema.
func (g *rustGenerator) structDef(name, description string, s *schema) {
	required := map[string]bool{}
	for _, prop := range s.Required {
		required[prop] = true
	}
	var fields []rustField
	for _, prop := range s.Properties.names {
		ps := s.Properties.schemas[prop]
		fields = append(fields, rustField{name: prop, description: ps.Description, pattern: ps.Pattern, required: required[prop], schema: ps})
	}
	g.structWithFields(name, description, fields)
}

type rustField struct {
	name, description, pattern string
	required                   bool
	schema                     *schema
}

// structWithFields writes a struct whose fields are JSON properties. An optional property is an Option, omitted when it is None.
func (g *rustGenerator) structWithFields(name, description string, fields []rustField) {
	if description != "" {
		g.docComment("", description)
	}
	g.printf("#[derive(Debug, Clone, Serialize, Deserialize)]\n")
	if len(fields) == 0 {
		g.printf("pub struct %s {}\n\n", name)
		return
	}
	g.printf("pub struct %s {\n", name)
	for _, f := range fields {
		if doc := strings.TrimSpace(f.description); doc != "" {
			g.docComment("    ", doc)
			if f.pattern != "" {
				g.printf("    ///\n")
			}
		}
		if f.pattern != "" {
			g.printf("    /// Pattern: `%s`\n", f.pattern)
		}
		fieldName := snakeName(f.name)
		var attrs []string
		if strings.TrimPrefix(fieldName, "r#") != f.name {
			attrs = append(attrs, fmt.Sprintf("rename = %q", f.name))
		}
		t := g.rustType(f.schema, name+goName(f.name))
		if !f.required {
			t = rustOption(t, true)
			if strings.HasPrefix(t, "Option<") {
				attrs = append(attrs, "default", `skip_serializing_if = "Option::is_none"`)
			} else {
				attrs = append(attrs, "default")
			}
		}
		if len(attrs) > 0 {
			g.printf("    #[serde(%s)]\n", strings.Join(attrs, ", "))
		}
		g.printf("    pub %s: %s,\n", fieldName, t)
	}
	g.printf("}\n\n")
}

// flushStructs writes the structs for the objects defined inline so far.
func (g *rustGenerator) flushStructs() {
	for _, def := range g.structs {
		g.buf.WriteString(def)
	}
	g.structs = nil
}

func (g *rustGenerator) generate(schemaPath, rpcPath string) ([]byte, error) {
	doc := g.doc
	title := doc.Info.Title
	g.defined = map[string]bool{"Client": true}
	streams := false
	for _, m := range doc.Methods {
		if m.Item != nil {
			streams = true
		}
	}
	g.printf("// Code generated by openrpcgen from %s; DO NOT EDIT.\n\n", schemaPath)
	g.printf("//! A client of %s, generated from its OpenRPC document.\n\n", title)
	// A frontend seldom uses every type and error code of a worker.
	g.printf("#![allow(dead_code)]\n\n")
	g.printf("use serde::{Deserialize, Serialize};\n")
	if streams {
		g.printf("use %s::{self as rpc, ClientError, Stream};\n\n", rpcPath)
	} else {
		g.printf("use %s::{self as rpc, ClientError};\n\n", rpcPath)
	}

	for _, name := range doc.Components.Schemas.names {
		typeName := goName(name)
		if g.defined[typeName] {
			return nil, fmt.Errorf("the schema %s is named %s, which is taken", name, typeName)
		}
		g.defined[typeName] = true
	}
	for _, name := range doc.Components.Schemas.names {
		s := doc.Components.Schemas.schemas[name]
		typeName := goName(name)
		if len(s.Type) == 1 && s.Type[0] == "object" && len(s.Properties.names) > 0 {
			g.structDef(typeName, s.Description, s)
		} else {
			if s.Description != "" {
				g.docComment("", s.Description)
			}
			g.printf("pub type %s = %s;\n\n", typeName, g.rustType(s, typeName+"Value"))
		}
		g.flushStructs()
	}

	methods := append([]method{}, doc.Methods...)
	sort.SliceStable(methods, func(i, j int) bool { return methods[i].Name < methods[j].Name })
	for _, m := range methods {
		if m.ParamStructure == "by-position" {
			return nil, fmt.Errorf("%s: params by position are not supported", m.Name)
		}
		paramsType := goName(m.Name) + "Params"
		if g.defined[paramsType] {
			return nil, fmt.Errorf("%s: %s is already defined by the schemas", m.Name, paramsType)
		}
		g.defined[paramsType] = true
		var fields []rustField
		for _, p := range m.Params {
			pattern := ""
			if p.Schema != nil {
				pattern = p.Schema.Pattern
			}
			fields = append(fields, rustField{name: p.Name, description: p.Description, pattern: pattern, required: p.Required, schema: p.Schema})
		}
		g.structWithFields(paramsType, fmt.Sprintf("The params of %s.", m.Name), fields)
		g.flushStructs()
		if len(m.Errors) > 0 {
			g.printf("// The codes of the errors that %s returns, as ClientError::Rpc.\n\n", m.Name)
			for _, e := range m.Errors {
				g.docComment("", e.Message+".")
				g.printf("pub const %s_ERROR_%s: i64 = %d;\n\n", screamingName(m.Name), screamingName(e.Message), e.Code)
			}
		}
	}

	g.printf("/// Calls the methods of %s.\n", title)
	g.printf("pub struct Client {\n    pub rpc: rpc::Client,\n}\n\n")
	g.printf("impl Client {\n")
	g.printf("    /// Return a client that calls the methods over `rpc`.\n")
	g.printf("    pub fn new(rpc: rpc::Client) -> Self {\n        Client { rpc }\n    }\n")
	// The functions are put together apart, as the types they need for objects defined inline are written after the impl.
	var bodies []string
	for _, m := range methods {
		bodies = append(bodies, g.method(m))
	}
	for _, body := range bodies {
		g.printf("\n%s", body)
	}
	g.printf("}\n")
	if len(g.structs) > 0 {
		g.printf("\n")
		g.flushStructs()
	}
	return append(bytes.TrimRight(g.buf.Bytes(), "\n"), '\n'), nil
}

// method returns the function of Client that calls m.
func (g *rustGenerator) method(m method) string {
	saved := g.buf
	g.buf = &bytes.Buffer{}
	defer (func() { g.buf = saved })()
	name := snakeName(m.Name)
	paramsType := goName(m.Name) + "Params"
	doc := strings.TrimSpace(m.Summary + "\n\n" + m.Description)
	if m.Item != nil {
		itemType := g.rustType(m.Item.Schema, goName(m.Name)+"Item")
		g.printf("    /// Call %s, a streaming method, and return the iterator of its items, each as it comes, then the error that ends them, if any.\n", m.Name)
		if doc != "" {
			g.printf("    ///\n")
			g.docComment("    ", doc)
		}
		g.printf("    pub fn %s(&self, params: &%s) -> Stream<%s> {\n", name, paramsType, itemType)
		g.printf("        self.rpc.call_stream(%q, params)\n    }\n", m.Name)
		return g.buf.String()
	}
	resultType := "serde_json::Value"
	if m.Result != nil {
		resultType = g.rustType(m.Result.Schema, goName(m.Name)+"Result")
	}
	g.printf("    /// Call %s.\n", m.Name)
	if doc != "" {
		g.printf("    ///\n")
		g.docComment("    ", doc)
	}
	g.printf("    pub fn %s(&self, params: &%s) -> Result<%s, ClientError> {\n", name, paramsType, resultType)
	g.printf("        self.rpc.call(%q, params)\n    }\n", m.Name)
	return g.buf.String()
}
