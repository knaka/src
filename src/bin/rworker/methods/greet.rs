use std::convert::Infallible;

use src::rpc_method;
use src::rpcgreet::{greet_valid, GreetParams, GreetResult};

rpc_method! {
    /// Greet the given name.
    greet(GreetParams) -> GreetResult, Infallible = greet_valid;
}
