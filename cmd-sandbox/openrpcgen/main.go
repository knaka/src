// Main package. openrpcgen generates a typed Go or Rust client for a worker from the OpenRPC document that describes it, for `go generate`.
//
// Usage:
//
//	openrpcgen schema -worker <path> -o <file>
//	    Run the worker with its `schema` subcommand and write the OpenRPC document it prints to <file>.
//	openrpcgen client -schema <file> -package <name> -o <file>
//	    Generate the client from the OpenRPC document in -schema.
//	openrpcgen rust-client -schema <file> [-rpc-path <path>] -o <file>
//	    Generate a Rust client from the OpenRPC document in -schema: a module with the types and a Client that wraps the rpc::Client of -rpc-path, src::rpc by default. It is formatted with rustfmt if rustfmt is found.
//	openrpcgen id -schema <file> [-length <n>] [-canonical]
//	    Print the protocol ID of the OpenRPC document in -schema ("-" for the standard input): a hash of the methods and schemas without descriptions and other annotations, and without info. Workers that speak the same protocol have the same ID, whatever their titles and versions are.
//
// A method with the extension "x-item", a content descriptor of the items it streams before its result, becomes a function that returns an iterator of them.
//
// Only the part of JSON Schema that the workers' generators emit is turned into types: objects, scalars, arrays, $ref, and nullable types. Anything else becomes json.RawMessage in Go and serde_json::Value in Rust.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"go/format"
	"os"
	"os/exec"
	"sort"
	"strings"
	"unicode"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintf(os.Stderr, "openrpcgen: %v\n", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) == 0 {
		return errors.New("usage: openrpcgen schema|client|rust-client|id [flags]")
	}
	switch args[0] {
	case "schema":
		return runSchema(args[1:])
	case "client":
		return runClient(args[1:])
	case "rust-client":
		return runRustClient(args[1:])
	case "id":
		return runID(args[1:])
	default:
		return fmt.Errorf("unknown subcommand: %s", args[0])
	}
}

func runSchema(args []string) error {
	fs := flag.NewFlagSet("schema", flag.ContinueOnError)
	worker := fs.String("worker", "", "the worker to run")
	out := fs.String("o", "openrpc.json", "the file to write the document to")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *worker == "" {
		return errors.New("schema: -worker is required")
	}
	cmd := exec.Command(*worker, "schema")
	cmd.Stderr = os.Stderr
	doc, err := cmd.Output()
	if err != nil {
		return fmt.Errorf("running %s schema: %w", *worker, err)
	}
	if !json.Valid(doc) {
		return fmt.Errorf("%s schema printed something other than JSON", *worker)
	}
	return os.WriteFile(*out, doc, 0o644)
}

func runClient(args []string) error {
	fs := flag.NewFlagSet("client", flag.ContinueOnError)
	schemaPath := fs.String("schema", "openrpc.json", "the OpenRPC document")
	pkg := fs.String("package", "", "the package name of the generated file")
	out := fs.String("o", "client_gen.go", "the file to write the client to")
	rpcImport := fs.String("rpc-import", "github.com/knaka/src/go/rpcworker", "the import path of the rpcworker package")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *pkg == "" {
		return errors.New("client: -package is required")
	}
	data, err := os.ReadFile(*schemaPath)
	if err != nil {
		return err
	}
	var doc document
	if err := json.Unmarshal(data, &doc); err != nil {
		return fmt.Errorf("reading %s: %w", *schemaPath, err)
	}
	g := &generator{doc: &doc, buf: &bytes.Buffer{}}
	src, err := g.generate(*schemaPath, *pkg, *rpcImport)
	if err != nil {
		return err
	}
	formatted, err := format.Source(src)
	if err != nil {
		return fmt.Errorf("formatting the generated code: %w\n%s", err, src)
	}
	return os.WriteFile(*out, formatted, 0o644)
}

// The part of an OpenRPC document that the generator reads.

type document struct {
	Info struct {
		Title string `json:"title"`
	} `json:"info"`
	Methods    []method `json:"methods"`
	Components struct {
		Schemas orderedSchemas `json:"schemas"`
	} `json:"components"`
}

type method struct {
	Name           string              `json:"name"`
	Summary        string              `json:"summary"`
	Description    string              `json:"description"`
	ParamStructure string              `json:"paramStructure"`
	Params         []contentDescriptor `json:"params"`
	Result         *contentDescriptor  `json:"result"`
	// Item describes the items of a streaming method, which come before its result.
	Item   *contentDescriptor `json:"x-item"`
	Errors []errorObject      `json:"errors"`
}

type contentDescriptor struct {
	Name        string  `json:"name"`
	Description string  `json:"description"`
	Required    bool    `json:"required"`
	Schema      *schema `json:"schema"`
}

type errorObject struct {
	Code    int64  `json:"code"`
	Message string `json:"message"`
}

type schema struct {
	Ref                  string            `json:"$ref"`
	Type                 typeList          `json:"type"`
	Format               string            `json:"format"`
	Description          string            `json:"description"`
	Pattern              string            `json:"pattern"`
	Properties           orderedSchemas    `json:"properties"`
	Required             []string          `json:"required"`
	Items                *schema           `json:"items"`
	AdditionalProperties *json.RawMessage  `json:"additionalProperties"`
	AnyOf                []*schema         `json:"anyOf"`
	OneOf                []*schema         `json:"oneOf"`
	Enum                 []json.RawMessage `json:"enum"`
}

// typeList is the "type" keyword, a single type or a list of them.
type typeList []string

func (t *typeList) UnmarshalJSON(data []byte) error {
	var one string
	if json.Unmarshal(data, &one) == nil {
		*t = typeList{one}
		return nil
	}
	var many []string
	if err := json.Unmarshal(data, &many); err != nil {
		return err
	}
	*t = many
	return nil
}

// orderedSchemas is an object of named schemas that keeps the order of its keys, so that the generated fields follow the document.
type orderedSchemas struct {
	names   []string
	schemas map[string]*schema
}

func (o *orderedSchemas) UnmarshalJSON(data []byte) error {
	dec := json.NewDecoder(bytes.NewReader(data))
	if tok, err := dec.Token(); err != nil || tok != json.Delim('{') {
		return errors.New("expected an object of schemas")
	}
	o.schemas = map[string]*schema{}
	for dec.More() {
		tok, err := dec.Token()
		if err != nil {
			return err
		}
		name := tok.(string)
		var s schema
		if err := dec.Decode(&s); err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		o.names = append(o.names, name)
		o.schemas[name] = &s
	}
	_, err := dec.Token()
	return err
}

// Code generation.

type generator struct {
	doc *document
	buf *bytes.Buffer
}

func (g *generator) printf(format string, args ...any) {
	fmt.Fprintf(g.buf, format, args...)
}

// goName turns a name such as "greet", "rpc.discover" or "greet_result" into an exported Go identifier.
func goName(name string) string {
	var b strings.Builder
	upper := true
	for _, r := range name {
		if !unicode.IsLetter(r) && !unicode.IsDigit(r) {
			upper = true
			continue
		}
		if upper {
			r = unicode.ToUpper(r)
			upper = false
		}
		b.WriteRune(r)
	}
	s := b.String()
	if s == "" || unicode.IsDigit(rune(s[0])) {
		s = "X" + s
	}
	return s
}

// comment writes text as a Go comment, one line for each of its lines.
func (g *generator) comment(indent, text string) {
	for _, line := range strings.Split(strings.TrimSpace(text), "\n") {
		g.printf("%s// %s\n", indent, strings.TrimRightFunc(line, unicode.IsSpace))
	}
}

const refPrefix = "#/components/schemas/"

// goType is the Go type for s. A schema that admits null becomes a pointer, unless the type can be nil already.
func (g *generator) goType(s *schema) string {
	if s == nil {
		return "json.RawMessage"
	}
	if s.Ref != "" {
		name, ok := strings.CutPrefix(s.Ref, refPrefix)
		if !ok {
			return "json.RawMessage"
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
			return nullable(g.goType(nonNull[0]), len(nonNull) < len(alts))
		}
		return "json.RawMessage"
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
		return "json.RawMessage"
	}
	var t string
	switch types[0] {
	case "string":
		t = "string"
	case "boolean":
		t = "bool"
	case "number":
		t = "float64"
		if s.Format == "float" {
			t = "float32"
		}
	case "integer":
		switch s.Format {
		case "int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64":
			t = s.Format
		case "uint":
			t = "uint"
		default:
			t = "int64"
		}
	case "array":
		t = "[]" + g.goType(s.Items)
	case "object":
		t = g.objectType(s)
	default:
		t = "json.RawMessage"
	}
	return nullable(t, null)
}

func nullable(t string, null bool) string {
	if !null || strings.HasPrefix(t, "[]") || strings.HasPrefix(t, "map[") || t == "json.RawMessage" || strings.HasPrefix(t, "*") {
		return t
	}
	return "*" + t
}

// objectType is a struct for an object with properties, and a map for one without.
func (g *generator) objectType(s *schema) string {
	if len(s.Properties.names) == 0 {
		value := "json.RawMessage"
		if s.AdditionalProperties != nil {
			var sub schema
			if json.Unmarshal(*s.AdditionalProperties, &sub) == nil {
				value = g.goType(&sub)
			}
		}
		return "map[string]" + value
	}
	saved := g.buf
	g.buf = &bytes.Buffer{}
	g.structBody(s)
	body := g.buf.String()
	g.buf = saved
	return "struct {\n" + body + "}"
}

// structBody writes the fields of an object schema.
func (g *generator) structBody(s *schema) {
	required := map[string]bool{}
	for _, name := range s.Required {
		required[name] = true
	}
	for _, name := range s.Properties.names {
		prop := s.Properties.schemas[name]
		g.field(name, prop.Description, prop.Pattern, required[name], prop)
	}
}

// field writes a struct field for a JSON property. An optional property is omitted when empty, and a pointer if a zero value could not be told from it.
func (g *generator) field(name, description, pattern string, required bool, s *schema) {
	if description != "" {
		g.comment("\t", description)
	}
	if pattern != "" {
		g.printf("\t// Pattern: %s\n", pattern)
	}
	t := g.goType(s)
	tag := name
	if !required {
		t = nullable(t, true)
		tag += ",omitempty"
	}
	g.printf("\t%s %s `json:%q`\n", goName(name), t, tag)
}

func (g *generator) generate(schemaPath, pkg, rpcImport string) ([]byte, error) {
	doc := g.doc
	title := doc.Info.Title
	g.printf("// Code generated by openrpcgen from %s; DO NOT EDIT.\n\n", schemaPath)
	g.printf("// Package %s is a client of %s, generated from its OpenRPC document.\n", pkg, title)
	g.printf("package %s\n\n", pkg)
	stdImports := []string{"context", "encoding/json"}
	for _, m := range doc.Methods {
		if m.Item != nil {
			stdImports = append(stdImports, "iter")
			break
		}
	}
	g.printf("import (\n")
	for _, path := range stdImports {
		g.printf("\t%q\n", path)
	}
	g.printf("\n\t%q\n)\n\n", rpcImport)
	// Keep the json import used, whatever the types are.
	g.printf("var _ json.RawMessage\n\n")

	defined := map[string]bool{}
	for _, name := range doc.Components.Schemas.names {
		s := doc.Components.Schemas.schemas[name]
		typeName := goName(name)
		defined[typeName] = true
		if s.Description != "" {
			g.comment("", typeName+" is "+lowerFirst(s.Description))
		}
		if len(s.Type) == 1 && s.Type[0] == "object" && len(s.Properties.names) > 0 {
			g.printf("type %s struct {\n", typeName)
			g.structBody(s)
			g.printf("}\n\n")
		} else {
			g.printf("type %s %s\n\n", typeName, g.goType(s))
		}
	}

	g.printf("// Client calls the methods of %s.\n", title)
	g.printf("type Client struct {\n\tRPC *rpcworker.Client\n}\n\n")
	g.printf("// NewClient returns a client that calls the methods over rpc.\n")
	g.printf("func NewClient(rpc *rpcworker.Client) *Client {\n\treturn &Client{RPC: rpc}\n}\n\n")

	methods := append([]method{}, doc.Methods...)
	sort.SliceStable(methods, func(i, j int) bool { return methods[i].Name < methods[j].Name })
	for _, m := range methods {
		if err := g.method(m, defined); err != nil {
			return nil, err
		}
	}
	return g.buf.Bytes(), nil
}

func lowerFirst(s string) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return s
	}
	r := []rune(s)
	r[0] = unicode.ToLower(r[0])
	return string(r)
}

func (g *generator) method(m method, defined map[string]bool) error {
	name := goName(m.Name)
	if m.ParamStructure == "by-position" {
		return fmt.Errorf("%s: params by position are not supported", m.Name)
	}
	paramsType := name + "Params"
	if defined[paramsType] {
		return fmt.Errorf("%s: %s is already defined by the schemas", m.Name, paramsType)
	}
	defined[paramsType] = true
	g.printf("// %s are the params of %s.\n", paramsType, m.Name)
	g.printf("type %s struct {\n", paramsType)
	for _, p := range m.Params {
		pattern := ""
		if p.Schema != nil {
			pattern = p.Schema.Pattern
		}
		g.field(p.Name, p.Description, pattern, p.Required, p.Schema)
	}
	g.printf("}\n\n")

	if len(m.Errors) > 0 {
		g.printf("// The codes of the errors that %s returns, as *rpcworker.Error.\nconst (\n", m.Name)
		for _, e := range m.Errors {
			g.comment("\t", e.Message+".")
			g.printf("\t%sError%s int64 = %d\n", name, goName(e.Message), e.Code)
		}
		g.printf(")\n\n")
	}

	if m.Item != nil {
		itemType := g.goType(m.Item.Schema)
		g.printf("// %s calls %s, a streaming method, and yields each of its items as it comes, then the error that ends them, if any.\n", name, m.Name)
		g.methodDoc(m)
		g.printf("func (c *Client) %s(ctx context.Context, params %s) iter.Seq2[%s, error] {\n", name, paramsType, itemType)
		g.printf("\treturn rpcworker.CallStream[%s](ctx, c.RPC, %q, params)\n}\n\n", itemType, m.Name)
		return nil
	}

	resultType := "json.RawMessage"
	if m.Result != nil {
		resultType = g.goType(m.Result.Schema)
	}
	g.printf("// %s calls %s.\n", name, m.Name)
	g.methodDoc(m)
	g.printf("func (c *Client) %s(ctx context.Context, params %s) (%s, error) {\n", name, paramsType, resultType)
	g.printf("\tvar result %s\n", resultType)
	g.printf("\terr := c.RPC.Call(ctx, %q, params, &result)\n", m.Name)
	g.printf("\treturn result, err\n}\n\n")
	return nil
}

// methodDoc writes the summary and the description of m, if any, after the first line of the comment of its function.
func (g *generator) methodDoc(m method) {
	if doc := strings.TrimSpace(m.Summary + "\n\n" + m.Description); doc != "" {
		g.printf("//\n")
		g.comment("", doc)
	}
}
