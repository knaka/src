import Lean.Data.Json
import Lib.Greeting
import Lib.Rpc.JsonSchema
import Lib.Rpc.Server

/-!
`greet` as an RPC method: its params, result and errors, with their JSON forms and schemas. Kept apart from Lib.Greeting, as these import Lean itself, which every executable importing them links in.
-/

open Lean Lib.Rpc

namespace Lib.Greeting

/-- The pattern a name must match as a whole, as the schema and the error message tell it. -/
def namePattern : String := "^[A-Z][a-z]+$"

/-- Whether `name` matches `namePattern`: an ASCII capital letter followed by one or more ASCII lowercase letters. Lean has no regular expressions of its own, so this is written by hand, and the examples below keep it in line with `namePattern`. -/
def isValidName (name : String) : Bool :=
  match name.toList with
  | first :: rest@(_ :: _) => first.isUpper && rest.all Char.isLower
  | _ => false

#guard isValidName "Alice"
#guard isValidName "Al"
#guard !isValidName ""
#guard !isValidName "A"
#guard !isValidName "alice"
#guard !isValidName "ALICE"
#guard !isValidName "Al1ce"
#guard !isValidName "Ali ce"
#guard !isValidName "Alice\n"
#guard !isValidName "Élise"

/-- A name that greet accepts: a string with the proof that it matches `namePattern`. A value can be made only by checking the string, so whatever takes one need not check it again. -/
structure ValidName where
  val : String
  valid : isValidName val = true

namespace ValidName

/-- Check `name`, telling why it is not accepted if it is not. -/
def ofString? (name : String) : Except String ValidName :=
  if h : isValidName name = true then
    .ok ⟨name, h⟩
  else
    .error s!"{repr name} is not accepted as a name: it must match /{namePattern}/"

instance : ToString ValidName := ⟨ValidName.val⟩

/-- A name that is not accepted is refused as the params are read, and the request fails as invalid params. -/
instance : FromJson ValidName where
  fromJson? json := do ofString? (← json.getStr?)

instance : ToJson ValidName := ⟨fun name => .str name.val⟩

instance : JsonSchema ValidName where
  schema := Json.mkObj [("type", "string"), ("pattern", .str namePattern)]

end ValidName

/-- The parameters of greet. -/
structure GreetParams where
  /-- The name to greet: a capital letter followed by one or more lowercase letters. -/
  name : ValidName
  deriving FromJson

/-- The result of greet. -/
structure GreetResult where
  /-- The greeting. -/
  message : String
  deriving ToJson

-- Derived after the structures rather than in their `deriving` clauses, where their doc comments are not there yet.
deriving instance JsonSchema for GreetParams, GreetResult

/-- Greet `params.name`, which cannot fail, as the name has been checked already. -/
def greetValid (params : GreetParams) : GreetResult :=
  { message := greet params.name.val }

end Lib.Greeting
