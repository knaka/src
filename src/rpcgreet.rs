//! greet as an RPC method: its params and result, with their JSON forms and schemas. Kept apart from `greeting`, which stays free of the RPC layer.

use std::borrow::Cow;
use std::convert::Infallible;

use schemars::{json_schema, JsonSchema, Schema, SchemaGenerator};
use serde::{Deserialize, Deserializer, Serialize};

use crate::greeting::{greet, Name, NAME_PATTERN};

/// A name that is not accepted is refused as the params are read, and the request fails as invalid params.
impl<'de> Deserialize<'de> for Name {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Name, D::Error> {
        Name::new(String::deserialize(deserializer)?).map_err(serde::de::Error::custom)
    }
}

impl JsonSchema for Name {
    fn schema_name() -> Cow<'static, str> {
        "Name".into()
    }

    /// Given in place, as a string with its pattern, rather than as a `$ref`.
    fn inline_schema() -> bool {
        true
    }

    fn json_schema(_: &mut SchemaGenerator) -> Schema {
        json_schema!({ "type": "string", "pattern": NAME_PATTERN })
    }
}

/// The parameters of greet.
#[derive(Debug, Deserialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct GreetParams {
    /// The name to greet: a capital letter followed by one or more lowercase letters.
    pub name: Name,
}

/// The result of greet.
#[derive(Debug, Serialize, JsonSchema)]
pub struct GreetResult {
    /// The greeting.
    pub message: String,
}

/// Greet `params.name`, which cannot fail, as the name has been checked already.
pub fn greet_valid(params: GreetParams) -> Result<GreetResult, Infallible> {
    Ok(GreetResult {
        message: greet(params.name.as_str()),
    })
}
