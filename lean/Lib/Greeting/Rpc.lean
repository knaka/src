import Lean.Data.Json
import Lib.Greeting
import Lib.Rpc.JsonSchema
import Lib.Rpc.Server

/-!
`greet` as an RPC method: its params, result and errors, with their JSON forms and schemas. Kept apart from Lib.Greeting, as these import Lean itself, which every executable importing them links in.
-/

open Lean Lib.Rpc

namespace Lib.Greeting

/-- The pattern a name must match as a whole, as the error message tells it. -/
def namePattern : String := "^[A-Z][a-z]+$"

/-- Whether `name` matches `namePattern`: an ASCII capital letter followed by one or more ASCII lowercase letters. -/
def isValidName (name : String) : Bool :=
  match name.toList with
  | first :: rest@(_ :: _) => first.isUpper && rest.all Char.isLower
  | _ => false

/-- The parameters of greet. -/
structure GreetParams where
  /-- The name to greet: a capital letter followed by one or more lowercase letters. -/
  name : String
  deriving FromJson

/-- The result of greet. -/
structure GreetResult where
  /-- The greeting. -/
  message : String
  deriving ToJson

-- Derived after the structures rather than in their `deriving` clauses, where their doc comments are not there yet.
deriving instance JsonSchema for GreetParams, GreetResult

/-- The errors of greet. -/
inductive GreetError where
  /-- The name does not match `namePattern`. -/
  | invalidName (name : String)

def GreetError.invalidNameCode : Int := 1
def GreetError.invalidNameMessage : String := "Not accepted as a name"

instance : ToString GreetError where
  toString
    | .invalidName name => s!"{repr name} is not accepted as a name: it must match /{namePattern}/"

instance : RpcErrors GreetError where
  specs := [{ code := GreetError.invalidNameCode, message := GreetError.invalidNameMessage }]
  toRpcError err := match err with
    | .invalidName _ => { code := GreetError.invalidNameCode, message := GreetError.invalidNameMessage, data := some (.str (toString err)) }

/-- Return a greeting to `params.name`, which must match `namePattern`. -/
def greetChecked (params : GreetParams) : Except GreetError GreetResult :=
  if isValidName params.name then
    .ok { message := greet params.name }
  else
    .error (.invalidName params.name)

end Lib.Greeting
