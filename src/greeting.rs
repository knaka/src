//! Greetings, and the names they accept.

use std::fmt;
use std::sync::LazyLock;

use regex::Regex;

/// The pattern a name must match as a whole.
pub const NAME_PATTERN: &str = "^[A-Z][a-z]+$";

static NAME_RE: LazyLock<Regex> = LazyLock::new(|| Regex::new(NAME_PATTERN).unwrap());

/// A name that matches `NAME_PATTERN`. Its field is private, so a value can be made only by `Name::new`, which checks it, and whatever takes a `Name` need not check it again.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Name(String);

impl Name {
    /// Check `name`, telling why it is not accepted if it is not.
    pub fn new(name: impl Into<String>) -> Result<Name, InvalidName> {
        let name = name.into();
        if NAME_RE.is_match(&name) {
            Ok(Name(name))
        } else {
            Err(InvalidName(name))
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl TryFrom<String> for Name {
    type Error = InvalidName;

    fn try_from(name: String) -> Result<Name, InvalidName> {
        Name::new(name)
    }
}

impl std::str::FromStr for Name {
    type Err = InvalidName;

    fn from_str(name: &str) -> Result<Name, InvalidName> {
        Name::new(name)
    }
}

impl fmt::Display for Name {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

/// A string that is not accepted as a name, as it does not match `NAME_PATTERN`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InvalidName(pub String);

impl fmt::Display for InvalidName {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{:?} is not accepted as a name: it must match /{}/", self.0, NAME_PATTERN)
    }
}

impl std::error::Error for InvalidName {}

/// Return a greeting to `name`, whatever it is. A plain function of a string, so that other languages can call it easily. Check the name with `Name::new` first where only the names it accepts should be greeted.
pub fn greet(name: &str) -> String {
    format!("Hello, {}!", name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names() {
        for name in ["Alice", "Al"] {
            assert_eq!(Name::new(name).unwrap().as_str(), name);
        }
        for name in ["", "A", "alice", "ALICE", "Al1ce", "Ali ce", "Alice\n", "Élise"] {
            assert_eq!(Name::new(name), Err(InvalidName(name.to_string())));
        }
    }

    #[test]
    fn greet_a_name() {
        assert_eq!(greet("Alice"), "Hello, Alice!");
    }

    #[test]
    fn invalid_name_message() {
        assert_eq!(
            Name::new("alice").unwrap_err().to_string(),
            r#""alice" is not accepted as a name: it must match /^[A-Z][a-z]+$/"#
        );
    }
}
