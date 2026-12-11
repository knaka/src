use src::greeting::{greet_checked, GreetError, GreetParams, GreetResult};
use src::rpc_method;

rpc_method! {
    /// Greet the given name.
    greet(GreetParams) -> GreetResult, GreetError = greet_checked;
}
