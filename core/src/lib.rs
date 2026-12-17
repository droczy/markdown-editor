//! The core of the editor: everything that is not user interface.
//!
//! A frontend is the native user interface of one platform and stays thin. It
//! shows what the core hands it and reports what the owner does. Whatever a
//! second frontend would have to write again belongs here instead, and so
//! does every promise of the spec, because here it can be tested once and
//! holds for all frontends.

// The core holds the promises of the spec about the owner's files. None of
// them may rest on code that the compiler cannot check.
#![forbid(unsafe_code)]

mod document;
mod page;

pub use document::{Document, OpenError, open};
pub use page::render;
