//! The core as a library for the Swift frontend.
//!
//! Swift cannot call Rust as it is. This crate names what a frontend may
//! call, and `UniFFI` writes both sides of the crossing from it: C functions
//! here, and the Swift module `Core` that calls them.
//!
//! Nothing is decided here. Each item hands on to the core and puts what
//! comes back into a form that can cross. A frontend written in Rust would
//! use the core directly and not need this crate.
//!
//! The types of Swift say less than those of Rust, so every item states its
//! contract in words: what it expects, what it returns, and what it never
//! does.

// The functions that `UniFFI` writes for the crossing take raw pointers from
// C, which is unsafe by its nature. No line written by hand in this crate is.
#![allow(unsafe_code, reason = "the crossing that UniFFI writes is unsafe")]

use std::fmt;
use std::path::Path;

uniffi::setup_scaffolding!();

/// A document that was read from a file, ready to be shown.
#[derive(uniffi::Record)]
pub struct Document {
    /// The complete page for the render view. The frontend hands it to its
    /// web view as it is and adds nothing. The page holds no script and
    /// loads nothing, whatever the file contains.
    pub page: String,
}

/// Why a document could not be opened.
#[derive(Debug, uniffi::Error)]
pub enum OpenError {
    /// The file could not be read. `message` is a sentence that names the
    /// file and the reason, fit to be shown to the owner.
    Unreadable { message: String },
}

impl fmt::Display for OpenError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Unreadable { message } => formatter.write_str(message),
        }
    }
}

impl std::error::Error for OpenError {}

/// Reads the file at `path` and renders it.
///
/// `path` is the path of a file as the system gave it to the frontend. The
/// file is only read, never written or created.
///
/// # Errors
///
/// Fails when the file cannot be read, for instance because it does not
/// exist or is a folder.
#[uniffi::export]
pub fn open_document(path: &str) -> Result<Document, OpenError> {
    match editor_core::open(Path::new(path)) {
        Ok(document) => Ok(Document {
            page: document.page,
        }),
        Err(error) => Err(OpenError::Unreadable {
            message: error.to_string(),
        }),
    }
}
