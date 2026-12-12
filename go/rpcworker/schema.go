package rpcworker

import (
	"bytes"
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"time"
)

// SchemasRef is where the named schemas are put in the OpenRPC document.
const SchemasRef = "#/components/schemas/"

// SchemaDescriber is implemented by a type that describes itself in its JSON Schema. The method is called on the zero value.
type SchemaDescriber interface {
	SchemaDescription() string
}

// Object is a JSON object that keeps the order of its members.
type Object []Member

// Member is a member of an Object.
type Member struct {
	Key   string
	Value any
}

// MarshalJSON writes the members in their order.
func (o Object) MarshalJSON() ([]byte, error) {
	var buf bytes.Buffer
	buf.WriteByte('{')
	for i, m := range o {
		if i > 0 {
			buf.WriteByte(',')
		}
		key, err := json.Marshal(m.Key)
		if err != nil {
			return nil, err
		}
		buf.Write(key)
		buf.WriteByte(':')
		value, err := json.Marshal(m.Value)
		if err != nil {
			return nil, err
		}
		buf.Write(value)
	}
	buf.WriteByte('}')
	return buf.Bytes(), nil
}

// Get returns the value of the member key, if there is one.
func (o Object) Get(key string) (any, bool) {
	for _, m := range o {
		if m.Key == key {
			return m.Value, true
		}
	}
	return nil, false
}

// With returns o with key set to value, replacing the member if there is one.
func (o Object) With(key string, value any) Object {
	out := make(Object, 0, len(o)+1)
	replaced := false
	for _, m := range o {
		if m.Key == key {
			out = append(out, Member{key, value})
			replaced = true
		} else {
			out = append(out, m)
		}
	}
	if !replaced {
		out = append(out, Member{key, value})
	}
	return out
}

// Field is a field of a struct as JSON sees it: a property of its object schema, or a param of a method that takes the struct as its params.
type Field struct {
	Name        string
	Description string
	Schema      Object
	Required    bool
}

// SchemaGenerator generates JSON Schemas, draft-07 as OpenRPC assumes, for the JSON forms of Go types, as encoding/json gives them. A named struct is given as a $ref to its schema, which is kept in Defs.
//
// Descriptions come from the `description` tags of the fields and from SchemaDescription of the types, and patterns of strings from the `pattern` tags.
type SchemaGenerator struct {
	// Defs are the named schemas, in the order they were first met.
	Defs Object
	// inProgress holds the structs whose schemas are being generated, which recursive types refer to.
	inProgress map[reflect.Type]bool
}

var (
	timeType       = reflect.TypeFor[time.Time]()
	rawMessageType = reflect.TypeFor[json.RawMessage]()
	marshalerType  = reflect.TypeFor[json.Marshaler]()
)

// Schema returns the schema of t.
func (g *SchemaGenerator) Schema(t reflect.Type) Object {
	switch {
	case t == timeType:
		return Object{{"type", "string"}, {"format", "date-time"}}
	case t == rawMessageType:
		return Object{}
	case t.Kind() != reflect.Pointer && (t.Implements(marshalerType) || reflect.PointerTo(t).Implements(marshalerType)):
		// A type that marshals itself can take any form.
		return Object{}
	}
	switch t.Kind() {
	case reflect.Pointer:
		return Object{{"anyOf", []Object{g.Schema(t.Elem()), {{"type", "null"}}}}}
	case reflect.String:
		return Object{{"type", "string"}}
	case reflect.Bool:
		return Object{{"type", "boolean"}}
	case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
		return Object{{"type", "integer"}, {"format", intFormat(t)}}
	case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Uintptr:
		return Object{{"type", "integer"}, {"format", intFormat(t)}, {"minimum", 0}}
	case reflect.Float32:
		return Object{{"type", "number"}, {"format", "float"}}
	case reflect.Float64:
		return Object{{"type", "number"}, {"format", "double"}}
	case reflect.Slice:
		if t.Elem().Kind() == reflect.Uint8 {
			return Object{{"type", "string"}, {"contentEncoding", "base64"}}
		}
		return Object{{"type", "array"}, {"items", g.Schema(t.Elem())}}
	case reflect.Array:
		return Object{{"type", "array"}, {"items", g.Schema(t.Elem())}, {"minItems", t.Len()}, {"maxItems", t.Len()}}
	case reflect.Map:
		return Object{{"type", "object"}, {"additionalProperties", g.Schema(t.Elem())}}
	case reflect.Struct:
		if t.Name() == "" {
			return g.objectSchema(t)
		}
		name := t.Name()
		ref := Object{{"$ref", SchemasRef + name}}
		if _, ok := g.Defs.Get(name); ok || g.inProgress[t] {
			return ref
		}
		if g.inProgress == nil {
			g.inProgress = map[reflect.Type]bool{}
		}
		g.inProgress[t] = true
		schema := g.objectSchema(t)
		delete(g.inProgress, t)
		if d, ok := reflect.Zero(t).Interface().(SchemaDescriber); ok {
			schema = schema.With("description", d.SchemaDescription())
		}
		g.Defs = append(g.Defs, Member{name, schema})
		return ref
	default:
		// Interfaces and anything else: any JSON value.
		return Object{}
	}
}

func intFormat(t reflect.Type) string {
	switch t.Kind() {
	case reflect.Int:
		return "int"
	case reflect.Uint, reflect.Uintptr:
		return "uint"
	default:
		return t.Kind().String()
	}
}

// Fields returns the fields of the struct t as encoding/json gives them, with those of embedded structs promoted.
func (g *SchemaGenerator) Fields(t reflect.Type) []Field {
	var fields []Field
	for i := range t.NumField() {
		sf := t.Field(i)
		tag := sf.Tag.Get("json")
		if tag == "-" {
			continue
		}
		name, options, _ := strings.Cut(tag, ",")
		ft := sf.Type
		if sf.Anonymous && name == "" {
			embedded := ft
			if embedded.Kind() == reflect.Pointer {
				embedded = embedded.Elem()
			}
			if embedded.Kind() == reflect.Struct {
				fields = append(fields, g.Fields(embedded)...)
				continue
			}
		}
		if !sf.IsExported() {
			continue
		}
		if name == "" {
			name = sf.Name
		}
		schema := g.Schema(ft)
		if pattern := sf.Tag.Get("pattern"); pattern != "" {
			schema = schema.With("pattern", pattern)
		}
		omit := strings.Contains(","+options+",", ",omitempty,") || strings.Contains(","+options+",", ",omitzero,")
		fields = append(fields, Field{
			Name:        name,
			Description: sf.Tag.Get("description"),
			Schema:      schema,
			Required:    !omit && ft.Kind() != reflect.Pointer,
		})
	}
	return fields
}

func (g *SchemaGenerator) objectSchema(t reflect.Type) Object {
	properties := Object{}
	required := []string{}
	for _, f := range g.Fields(t) {
		schema := f.Schema
		if f.Description != "" {
			if _, isRef := schema.Get("$ref"); !isRef {
				schema = schema.With("description", f.Description)
			}
		}
		properties = append(properties, Member{f.Name, schema})
		if f.Required {
			required = append(required, f.Name)
		}
	}
	return Object{{"type", "object"}, {"properties", properties}, {"required", required}}
}

// ParamsFields returns the fields of the params struct P, which must be a struct, as the params of a method.
func (g *SchemaGenerator) ParamsFields(p reflect.Type) ([]Field, error) {
	if p.Kind() != reflect.Struct {
		return nil, fmt.Errorf("rpcworker: params must be a struct, not %s", p)
	}
	return g.Fields(p), nil
}
