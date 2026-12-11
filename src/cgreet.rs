//! `greeting` for C, and for whatever calls C functions, such as Go through cgo. Strings are NUL-terminated UTF-8.
//!
//! ```c
//! #include <stdbool.h>
//!
//! // Return a greeting to name, whatever it is, to be freed with greeting_free; NULL if name is NULL or not UTF-8.
//! char *greeting_greet(const char *name);
//! // Whether name is accepted as a name; false if it is NULL or not UTF-8.
//! bool greeting_is_valid_name(const char *name);
//! // Free a string that this library returned. Does nothing for NULL.
//! void greeting_free(char *s);
//! ```
//!
//! The functions are exported only from a library built as a staticlib or a cdylib.

use std::ffi::{c_char, CStr, CString};

use crate::greeting::{greet, Name};

/// The string `s` points to, or none if it is null or not UTF-8.
///
/// # Safety
///
/// `s` must be null or point to a NUL-terminated string that stays valid for `'a`.
unsafe fn str_from<'a>(s: *const c_char) -> Option<&'a str> {
    if s.is_null() {
        return None;
    }
    CStr::from_ptr(s).to_str().ok()
}

/// Return a greeting to `name`, whatever it is, to be freed with `greeting_free`; null if `name` is null or not UTF-8.
///
/// # Safety
///
/// `name` must be null or point to a NUL-terminated string.
#[no_mangle]
pub unsafe extern "C" fn greeting_greet(name: *const c_char) -> *mut c_char {
    let Some(name) = str_from(name) else {
        return std::ptr::null_mut();
    };
    // A greeting has no NUL in it unless the name has, and a C string cannot have one.
    match CString::new(greet(name)) {
        Ok(greeting) => greeting.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Whether `name` is accepted as a name; false if it is null or not UTF-8.
///
/// # Safety
///
/// `name` must be null or point to a NUL-terminated string.
#[no_mangle]
pub unsafe extern "C" fn greeting_is_valid_name(name: *const c_char) -> bool {
    str_from(name).is_some_and(|name| Name::new(name).is_ok())
}

/// Free a string that this library returned. Does nothing for null.
///
/// # Safety
///
/// `s` must be null or a string that this library returned and that has not been freed yet.
#[no_mangle]
pub unsafe extern "C" fn greeting_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn greet_c(name: &CStr) -> Option<String> {
        unsafe {
            let greeting = greeting_greet(name.as_ptr());
            if greeting.is_null() {
                return None;
            }
            let s = CStr::from_ptr(greeting).to_str().unwrap().to_string();
            greeting_free(greeting);
            Some(s)
        }
    }

    #[test]
    fn greet() {
        assert_eq!(greet_c(c"Alice").as_deref(), Some("Hello, Alice!"));
        assert_eq!(greet_c(c"alice").as_deref(), Some("Hello, alice!"));
        assert_eq!(greet_c(c"\xff"), None);
        unsafe {
            assert!(greeting_greet(std::ptr::null()).is_null());
        }
    }

    #[test]
    fn is_valid_name() {
        unsafe {
            assert!(greeting_is_valid_name(c"Alice".as_ptr()));
            assert!(!greeting_is_valid_name(c"alice".as_ptr()));
            assert!(!greeting_is_valid_name(c"\xff".as_ptr()));
            assert!(!greeting_is_valid_name(std::ptr::null()));
        }
    }

    #[test]
    fn free_null() {
        unsafe { greeting_free(std::ptr::null_mut()) }
    }
}
