use std::error::Error;
use std::fmt;
use std::fs;
use std::path::{Path, PathBuf};

use crate::page::render;

/// A document that was read from a file, ready to be shown.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Document {
    /// The complete page for a render view, as [`render`] makes it.
    pub page: String,
}

/// Why a file could not be read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpenError {
    /// The file that was to be read.
    pub path: PathBuf,
    /// What the system said, in its own words.
    pub reason: String,
}

impl fmt::Display for OpenError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            formatter,
            "cannot read {}: {}",
            self.path.display(),
            self.reason
        )
    }
}

impl Error for OpenError {}

/// Reads a file and renders it. The file is only read, never written.
///
/// # Errors
///
/// Fails when the file cannot be read, for instance because it does not exist.
pub fn open(path: &Path) -> Result<Document, OpenError> {
    let bytes = fs::read(path).map_err(|error| OpenError {
        path: path.to_owned(),
        reason: error.to_string(),
    })?;
    // A file is shown whatever its bytes are: what is not UTF-8 appears as
    // the replacement character. Nothing is written from this text, so the
    // loss stays on the screen.
    let source = String::from_utf8_lossy(&bytes);
    let title = path
        .file_name()
        .map_or_else(|| path.to_string_lossy(), |name| name.to_string_lossy());
    Ok(Document {
        page: render(&source, &title),
    })
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::path::PathBuf;

    use super::open;

    /// A file of its own for one test, removed when the test ends.
    struct TestFile(PathBuf);

    impl TestFile {
        fn new(name: &str, bytes: &[u8]) -> Self {
            let directory =
                std::env::temp_dir().join(format!("editor-core-{}-{name}", std::process::id()));
            fs::create_dir_all(&directory).unwrap();
            let path = directory.join(name);
            fs::write(&path, bytes).unwrap();
            Self(path)
        }
    }

    impl Drop for TestFile {
        fn drop(&mut self) {
            if let Some(directory) = self.0.parent() {
                let _ = fs::remove_dir_all(directory);
            }
        }
    }

    #[test]
    fn opens_a_file_as_a_page_named_after_it() {
        let file = TestFile::new("notes.md", b"# Notes\n\nA line.\n");
        let document = open(&file.0).unwrap();
        assert!(document.page.contains("<title>notes.md</title>"));
        assert!(document.page.contains("<h1 id=\"notes\">"));
        assert!(document.page.contains("<p>A line.</p>"));
    }

    #[test]
    fn leaves_the_file_as_it_was() {
        let bytes = b"# Title\r\n\r\ntext without a last line break";
        let file = TestFile::new("untouched.md", bytes);
        let before = fs::metadata(&file.0).unwrap().modified().unwrap();
        open(&file.0).unwrap();
        assert_eq!(fs::read(&file.0).unwrap(), bytes);
        assert_eq!(fs::metadata(&file.0).unwrap().modified().unwrap(), before);
    }

    #[test]
    fn shows_bytes_that_are_not_text_as_the_replacement_character() {
        let file = TestFile::new("latin1.md", b"caf\xe9\n");
        let document = open(&file.0).unwrap();
        assert!(document.page.contains("<p>caf\u{fffd}</p>"));
    }

    #[test]
    fn says_which_file_could_not_be_read() {
        let file = TestFile::new("present.md", b"");
        let missing = file.0.with_file_name("missing.md");
        let error = open(&missing).unwrap_err();
        assert_eq!(error.path, missing);
        assert!(error.to_string().starts_with("cannot read "));
        assert!(error.to_string().contains("missing.md"));
    }
}
