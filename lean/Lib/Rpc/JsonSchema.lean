import Lean

/-!
JSON Schemas for the JSON forms of Lean types, draft-07 as OpenRPC assumes, so that the code is the single source of truth of a worker's calling convention.

`deriving instance JsonSchema for S` after a structure `S` describes it as an object with a property for each field, taking the descriptions from the doc comments of the structure and its fields. In the `deriving` clause of the structure, the doc comment of the structure itself is not there yet, and is left out. A named structure is given as a `$ref` to its schema under `#/components/schemas/`, which it carries in `defs`.
-/

open Lean

namespace Lib.Rpc

/-- Where the named schemas are put in the OpenRPC document. -/
def schemasRef : String := "#/components/schemas/"

/-- A field of a structure: a property of its object schema, or a param of a method that takes the structure as its params. -/
structure FieldSchema where
  name : String
  description : Option String
  schema : Json
  /-- Whether the field may be missing. -/
  optional : Bool
  /-- The named schemas that `schema` refers to. -/
  defs : List (String × Json)

/-- A JSON Schema for the JSON form of `α`. -/
class JsonSchema (α : Type) where
  /-- The schema, or a `$ref` to it for a named type. -/
  schema : Json
  /-- The named schemas that `schema` refers to, directly or not. -/
  defs : List (String × Json) := []
  /-- Whether a value may be missing, as for `Option`. -/
  optional : Bool := false
  /-- The fields of a structure. -/
  fields : List FieldSchema := []

instance : JsonSchema String where
  schema := Json.mkObj [("type", "string")]

instance : JsonSchema Bool where
  schema := Json.mkObj [("type", "boolean")]

instance : JsonSchema Nat where
  schema := Json.mkObj [("type", "integer"), ("minimum", (0 : Nat))]

instance : JsonSchema Int where
  schema := Json.mkObj [("type", "integer")]

instance : JsonSchema Float where
  schema := Json.mkObj [("type", "number")]

instance [JsonSchema α] : JsonSchema (Array α) where
  schema := Json.mkObj [("type", "array"), ("items", JsonSchema.schema α)]
  defs := JsonSchema.defs α

instance [JsonSchema α] : JsonSchema (List α) where
  schema := Json.mkObj [("type", "array"), ("items", JsonSchema.schema α)]
  defs := JsonSchema.defs α

instance [JsonSchema α] : JsonSchema (Option α) where
  schema := Json.mkObj [("anyOf", Json.arr #[JsonSchema.schema α, Json.mkObj [("type", "null")]])]
  defs := JsonSchema.defs α
  optional := true

/-- The field `name` of type `α`, as the derived instances list them. -/
def field (α : Type) [JsonSchema α] (name : String) (description : Option String) : FieldSchema where
  name := name
  description := description
  schema := JsonSchema.schema α
  optional := JsonSchema.optional α
  defs := JsonSchema.defs α

/-- Add a description to a schema, unless it is a `$ref`, whose siblings draft-07 ignores. -/
def withDescription (schema : Json) : Option String → Json
  | none => schema
  | some description =>
    match schema with
    | .obj kvs => if kvs.contains "$ref" then schema else .obj (kvs.insert "description" (.str description))
    | _ => schema

/-- The schema of a structure named `name`, given as a `$ref` to its object schema. -/
@[instance_reducible]
def structSchema (α : Type) (name : String) (description : Option String) (fields : List FieldSchema) : JsonSchema α where
  schema := Json.mkObj [("$ref", .str (schemasRef ++ name))]
  defs :=
    let object := withDescription (Json.mkObj [
      ("type", "object"),
      ("properties", Json.mkObj (fields.map fun f => (f.name, withDescription f.schema f.description))),
      ("required", toJson ((fields.filter (!·.optional)).map (·.name)))
    ]) description
    (name, object) :: fields.flatMap (·.defs)
  fields := fields

/-- A doc comment as a description: trimmed, or none if there is none. -/
def docDescription? (doc? : Option String) : Option String :=
  doc?.bind fun doc =>
    let doc := doc.trimAscii.copy
    if doc.isEmpty then none else some doc

open Elab Command Meta in
/-- Derive `JsonSchema` for the structure `declName`, which must take no parameters. -/
def mkJsonSchemaInstance (declName : Name) : CommandElabM Bool := do
  let env ← getEnv
  unless isStructure env declName do return false
  let fieldNames := getStructureFieldsFlattened env declName (includeSubobjectFields := false)
  let doc? := docDescription? (← findDocString? env declName)
  let fieldStxs ← liftTermElabM do
    fieldNames.mapM fun fieldName => do
      let projType ← inferType (mkConst (declName ++ fieldName))
      let fieldType ← forallTelescope projType fun _ body => pure body
      let typeStx ← PrettyPrinter.delab fieldType
      let fieldDoc? := docDescription? (← findDocString? env (declName ++ fieldName))
      let docStx ← match fieldDoc? with
        | some d => `(some $(Syntax.mkStrLit d))
        | none => `(none)
      `(Lib.Rpc.field $typeStx $(Syntax.mkStrLit fieldName.toString) $docStx)
  let docStx ← match doc? with
    | some d => `(some $(Syntax.mkStrLit d))
    | none => `(none)
  let typeId := mkCIdent declName
  let cmd ← `(instance : Lib.Rpc.JsonSchema $typeId :=
    Lib.Rpc.structSchema $typeId $(Syntax.mkStrLit declName.getString!) $docStx [$fieldStxs,*])
  elabCommand cmd
  return true

initialize
  Elab.registerDerivingHandler ``JsonSchema fun declNames => do
    for declName in declNames do
      unless ← mkJsonSchemaInstance declName do
        return false
    return true

end Lib.Rpc
