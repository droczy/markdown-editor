//! Platform-independent core of the markdown editor.
//!
//! The central entry point is [`render_html`], which converts **untrusted**
//! Markdown into HTML that is safe to show in the preview.
//!
//! # Security model
//!
//! Every document is treated as potentially malicious. Rendering uses two
//! independent layers so that a bug in one layer alone does not lead to
//! script execution or data leaks:
//!
//! 1. **comrak** parses CommonMark + GitHub Flavored Markdown. Raw HTML in the
//!    document is escaped (shown as text) and dangerous link schemes are
//!    removed.
//! 2. **ammonia** sanitizes the generated HTML against a strict allowlist that
//!    contains only the elements and attributes comrak legitimately produces.
//!    Remote and absolute image sources are removed, because the application
//!    must never load anything from the network.
//!
//! The preview shows the result in a page with a Content Security Policy
//! ([`render_page`], or [`EMPTY_PAGE`] filled with [`render_page_content`]),
//! which forms a third layer. The platform must
//! additionally disable JavaScript and block navigation; clicked links are
//! checked with [`link_action`]. The first two layers do not rely on that.

mod link;
mod page;
mod sanitize;
mod task;

pub use link::{LinkAction, MAX_LINK_BYTES, link_action};
pub use page::{
    EMPTY_PAGE, PAGE_BASE_URL, PAGE_CONTENT_SECURITY_POLICY, PAGE_STYLESHEET, PAGE_STYLESHEET_HASH,
    render_page, render_page_content,
};
pub use task::{MAX_TASK_TOKEN_BYTES, TaskToggle, is_valid_task_token, toggle_task};

use std::fmt;
use std::time::{Duration, Instant};

/// Largest accepted Markdown input in bytes (10 MiB).
///
/// Larger inputs are rejected to bound memory use and rendering time.
pub const MAX_INPUT_BYTES: usize = 10 * 1024 * 1024;

/// Deepest accepted nesting of Markdown elements (block quotes, lists,
/// emphasis, …).
///
/// Real documents rarely exceed a depth of 20. The limit exists because the
/// sanitizer's run time grows quadratically with nesting depth: 100 000
/// nested block quotes would take several seconds.
pub const MAX_NESTING_DEPTH: usize = 1_000;

/// Largest accepted syntax tree, in nodes (1 000 000).
///
/// Bounds memory use and rendering time independently of the input size,
/// because some Markdown constructs expand to far more nodes than they have
/// bytes. A node costs up to about 600 bytes across all rendering stages,
/// and up to about 2 KB in the preview's web engine, which also bounds the
/// preview (SR-2026-005). Ordinary documents stay well below the limit:
/// real documents have 50 to 80 nodes per KiB, and 10 MiB of dense prose
/// produce about 700 000 nodes.
pub const MAX_NODES: usize = 1_000_000;

/// Longest time parsing may take: 3 seconds, or 15 seconds in unoptimized
/// builds, which parse about ten times slower.
///
/// Bounds the time of parsing, also for inputs on which the parser needs
/// quadratic time (SR-2026-007). The parser checks the time every few
/// hundred steps, so parsing stops shortly after the limit is reached; for
/// the one step it does not check often enough, see
/// [`MAX_LINK_REFERENCE_DEFINITIONS`]. Ordinary documents stay far below the
/// limit: 10 MiB of prose parse in about 0.1 seconds, and no accepted test
/// input takes longer than 0.15 seconds.
pub const MAX_PARSE_TIME: Duration = if cfg!(debug_assertions) {
    Duration::from_secs(15)
} else {
    Duration::from_secs(3)
};

/// Most link reference definitions (`[label]: destination`) a document may
/// contain (10 000).
///
/// Bounds the work of collecting the definitions, which [`MAX_PARSE_TIME`]
/// does not cover (SR-2026-007). Every definition contains `]:`, so the core
/// counts that sequence instead of parsing: an upper bound, which also counts
/// `]:` elsewhere, for example in code. Real documents rarely have more than
/// a few hundred definitions.
pub const MAX_LINK_REFERENCE_DEFINITIONS: usize = 10_000;

/// Errors that can occur while rendering Markdown.
/// Deliberately exhaustive: adding a variant must fail to compile in every
/// consumer (e.g. the FFI crate) until it is handled there.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RenderError {
    /// The input exceeds [`MAX_INPUT_BYTES`].
    InputTooLarge {
        /// Size of the rejected input in bytes.
        size: usize,
        /// The maximum allowed size in bytes.
        limit: usize,
    },
    /// The document nests elements deeper than [`MAX_NESTING_DEPTH`].
    NestingTooDeep {
        /// Nesting depth of the rejected document.
        depth: usize,
        /// The maximum allowed depth.
        limit: usize,
    },
    /// The document's syntax tree would have more than [`MAX_NODES`] nodes.
    TooManyNodes {
        /// The maximum allowed number of nodes.
        limit: usize,
    },
    /// Parsing the document takes longer than [`MAX_PARSE_TIME`].
    ParsingTooSlow {
        /// The maximum allowed parsing time.
        limit: Duration,
    },
    /// The document may contain more than [`MAX_LINK_REFERENCE_DEFINITIONS`]
    /// link reference definitions.
    TooManyLinkReferenceDefinitions {
        /// The maximum allowed number of definitions.
        limit: usize,
    },
}

impl fmt::Display for RenderError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InputTooLarge { size, limit } => write!(
                f,
                "document is too large to render ({size} bytes, limit is {limit} bytes)"
            ),
            Self::NestingTooDeep { depth, limit } => write!(
                f,
                "document is nested too deeply to render (depth {depth}, limit is {limit})"
            ),
            Self::TooManyNodes { limit } => write!(
                f,
                "document is too complex to render (more than {limit} syntax tree nodes)"
            ),
            Self::ParsingTooSlow { limit } => write!(
                f,
                "document is too complex to render (parsing takes longer than {} seconds)",
                limit.as_secs_f64()
            ),
            Self::TooManyLinkReferenceDefinitions { limit } => write!(
                f,
                "document is too complex to render \
                 (more than {limit} possible link reference definitions)"
            ),
        }
    }
}

impl std::error::Error for RenderError {}

/// Renders untrusted Markdown to sanitized HTML.
///
/// Supported syntax: CommonMark plus the GitHub Flavored Markdown extensions
/// tables, task lists, strikethrough and autolinks. Raw HTML in the input is
/// escaped and therefore displayed as text.
///
/// # Errors
///
/// Returns [`RenderError::InputTooLarge`] if `markdown` is larger than
/// [`MAX_INPUT_BYTES`], [`RenderError::TooManyNodes`] if its syntax tree
/// would exceed [`MAX_NODES`], [`RenderError::ParsingTooSlow`] if parsing it
/// takes longer than [`MAX_PARSE_TIME`],
/// [`RenderError::TooManyLinkReferenceDefinitions`] if it may contain more
/// than [`MAX_LINK_REFERENCE_DEFINITIONS`] link reference definitions, and
/// [`RenderError::NestingTooDeep`] if it nests elements deeper than
/// [`MAX_NESTING_DEPTH`].
///
/// # Panics
///
/// Does not panic: the only fallible step writes into a `String`, which
/// cannot fail.
///
/// # Examples
///
/// ```
/// let html = markdown_editor_core::render_html("# Hello *world*").unwrap();
/// assert_eq!(html, "<h1>Hello <em>world</em></h1>\n");
/// ```
pub fn render_html(markdown: &str) -> Result<String, RenderError> {
    if markdown.len() > MAX_INPUT_BYTES {
        return Err(RenderError::InputTooLarge {
            size: markdown.len(),
            limit: MAX_INPUT_BYTES,
        });
    }
    let options = markdown_options();
    let arena = comrak::Arena::new();
    let root = parse_within_limits(&arena, markdown, &options, MAX_NODES, MAX_PARSE_TIME)?;

    let depth = nesting_depth(root);
    if depth > MAX_NESTING_DEPTH {
        return Err(RenderError::NestingTooDeep {
            depth,
            limit: MAX_NESTING_DEPTH,
        });
    }

    let mut unsanitized = String::new();
    #[allow(clippy::expect_used)]
    comrak::format_html(root, &options, &mut unsanitized)
        .expect("writing into a String cannot fail");
    Ok(sanitize::sanitize(&unsanitized))
}

/// Parses `markdown`, or returns [`RenderError::TooManyNodes`] if the syntax
/// tree would have more than `max_nodes` nodes,
/// [`RenderError::ParsingTooSlow`] if parsing takes longer than `max_time`,
/// or [`RenderError::TooManyLinkReferenceDefinitions`] before parsing if the
/// document may contain more than [`MAX_LINK_REFERENCE_DEFINITIONS`] link
/// reference definitions.
///
/// Parsing stops shortly after a limit is reached instead of completing
/// first, so memory use and time stay bounded while parsing, too.
fn parse_within_limits<'a>(
    arena: &'a comrak::Arena<'a>,
    markdown: &str,
    options: &comrak::Options<'_>,
    max_nodes: usize,
    max_time: Duration,
) -> Result<comrak::Node<'a>, RenderError> {
    if may_have_more_link_reference_definitions(markdown, MAX_LINK_REFERENCE_DEFINITIONS) {
        return Err(RenderError::TooManyLinkReferenceDefinitions {
            limit: MAX_LINK_REFERENCE_DEFINITIONS,
        });
    }
    // The arena holds every node allocated so far, including nodes that are
    // merged away later, so its size reflects the memory actually in use.
    let too_many_nodes = || arena.len() > max_nodes;
    let start = Instant::now();
    let should_stop = || too_many_nodes() || start.elapsed() >= max_time;
    let parsed = comrak::try_parse_document(arena, markdown, options, &should_stop);
    // comrak asks only every few hundred steps; check the final size exactly.
    if too_many_nodes() {
        return Err(RenderError::TooManyNodes { limit: max_nodes });
    }
    // Within the node limit, only the time limit stops parsing.
    parsed.map_err(|_| RenderError::ParsingTooSlow { limit: max_time })
}

/// Whether `markdown` may contain more than `limit` link reference
/// definitions. A definition's label must be followed directly by a colon,
/// so every definition contains `]:`; counting that sequence gives an upper
/// bound without parsing.
fn may_have_more_link_reference_definitions(markdown: &str, limit: usize) -> bool {
    markdown.matches("]:").nth(limit).is_some()
}

/// Maximum depth of the syntax tree, computed iteratively so that deep trees
/// cannot overflow the stack.
fn nesting_depth(root: comrak::Node<'_>) -> usize {
    let mut depth = 0_usize;
    let mut max_depth = 0;
    for edge in root.traverse() {
        match edge {
            comrak::arena_tree::NodeEdge::Start(_) => {
                depth += 1;
                max_depth = max_depth.max(depth);
            }
            comrak::arena_tree::NodeEdge::End(_) => depth = depth.saturating_sub(1),
        }
    }
    max_depth
}

/// Parser and renderer settings. Changing these affects security; see the
/// crate documentation.
fn markdown_options() -> comrak::Options<'static> {
    let mut options = comrak::Options::default();
    options.extension.strikethrough = true;
    options.extension.table = true;
    options.extension.autolink = true;
    options.extension.tasklist = true;
    // Never pass raw HTML through; show it as text instead of dropping it
    // silently so that the user can see what the document contains.
    options.render.r#unsafe = false;
    options.render.escape = true;
    // Emit `<pre lang="rust">` instead of `class="language-rust"`, which keeps
    // the sanitizer allowlist free of `class` attributes.
    options.render.github_pre_lang = true;
    options
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_input_above_limit() {
        let input = "a".repeat(MAX_INPUT_BYTES + 1);
        assert_eq!(
            render_html(&input),
            Err(RenderError::InputTooLarge {
                size: MAX_INPUT_BYTES + 1,
                limit: MAX_INPUT_BYTES
            })
        );
    }

    #[test]
    fn accepts_input_at_limit() {
        let input = "a".repeat(MAX_INPUT_BYTES);
        assert!(render_html(&input).is_ok());
    }

    #[test]
    fn error_message_is_readable() {
        let error = RenderError::InputTooLarge {
            size: 20,
            limit: 10,
        };
        assert_eq!(
            error.to_string(),
            "document is too large to render (20 bytes, limit is 10 bytes)"
        );
    }

    #[test]
    fn rejects_nesting_above_limit() {
        // Document root and paragraph add two levels to the quotes.
        let input = format!("{}x", ">".repeat(MAX_NESTING_DEPTH));
        assert!(matches!(
            render_html(&input),
            Err(RenderError::NestingTooDeep {
                limit: MAX_NESTING_DEPTH,
                ..
            })
        ));
    }

    #[test]
    fn accepts_nesting_at_limit() {
        let input = format!("{}x", ">".repeat(MAX_NESTING_DEPTH - 3));
        assert!(render_html(&input).is_ok());
    }

    #[test]
    fn many_shallow_elements_are_accepted() {
        // Far more nodes than MAX_NESTING_DEPTH, but only three levels deep.
        let input = "paragraph\n\n".repeat(MAX_NESTING_DEPTH * 5);
        assert!(render_html(&input).is_ok());
    }

    #[test]
    fn nesting_depth_counts_levels_not_nodes() {
        let arena = comrak::Arena::new();
        let options = markdown_options();
        // document > block_quote > block_quote > paragraph > text
        let root = comrak::parse_document(&arena, "> > a\n\nb\n\nc", &options);
        assert_eq!(nesting_depth(root), 5);
    }

    #[test]
    fn nesting_error_message_is_readable() {
        let error = RenderError::NestingTooDeep { depth: 5, limit: 3 };
        assert_eq!(
            error.to_string(),
            "document is nested too deeply to render (depth 5, limit is 3)"
        );
    }

    #[test]
    fn node_limit_is_exact() {
        // document, then paragraph + text for each of the three paragraphs
        let markdown = "a\n\nb\n\nc";
        let options = markdown_options();
        let arena = comrak::Arena::new();
        assert!(parse_within_limits(&arena, markdown, &options, 7, MAX_PARSE_TIME).is_ok());
        assert_eq!(arena.len(), 7);
        let arena = comrak::Arena::new();
        assert_eq!(
            parse_within_limits(&arena, markdown, &options, 6, MAX_PARSE_TIME).err(),
            Some(RenderError::TooManyNodes { limit: 6 })
        );
    }

    #[test]
    fn parsing_stops_soon_after_node_limit() {
        // Short rows are filled up to the header width: 500 000 cells.
        let markdown = "|a".repeat(500) + "|\n" + &"|-".repeat(500) + "|\n" + &"x\n".repeat(1_000);
        let options = markdown_options();
        let arena = comrak::Arena::new();
        assert_eq!(
            parse_within_limits(&arena, &markdown, &options, 1_000, MAX_PARSE_TIME).err(),
            Some(RenderError::TooManyNodes { limit: 1_000 })
        );
        // comrak checks every 256 steps; one step adds at most a few nodes.
        assert!(arena.len() < 5_000, "allocated {} nodes", arena.len());
    }

    #[test]
    fn parsing_stops_soon_after_time_limit() {
        // Without any time to spend, parsing stops at the first check: well
        // before the 10 000 paragraphs, which need 20 001 nodes, are parsed.
        let markdown = "a\n\n".repeat(10_000);
        let options = markdown_options();
        let arena = comrak::Arena::new();
        assert_eq!(
            parse_within_limits(&arena, &markdown, &options, MAX_NODES, Duration::ZERO).err(),
            Some(RenderError::ParsingTooSlow {
                limit: Duration::ZERO
            })
        );
        assert!(arena.len() < 5_000, "allocated {} nodes", arena.len());
    }

    #[test]
    fn node_limit_takes_precedence_over_time_limit() {
        let markdown = "a\n\n".repeat(10_000);
        let options = markdown_options();
        let arena = comrak::Arena::new();
        assert_eq!(
            parse_within_limits(&arena, &markdown, &options, 0, Duration::ZERO).err(),
            Some(RenderError::TooManyNodes { limit: 0 })
        );
    }

    #[test]
    fn link_reference_definitions_are_counted_by_their_colon() {
        let markdown = "[a]: /u\n> [b]: /v\n";
        assert!(!may_have_more_link_reference_definitions(markdown, 2));
        assert!(may_have_more_link_reference_definitions(markdown, 1));
        // A label may span lines, but the colon follows its bracket.
        assert!(may_have_more_link_reference_definitions("[a\nb]: /u\n", 0));
    }

    fn link_reference_definitions(count: usize) -> String {
        use std::fmt::Write as _;
        let mut markdown = String::new();
        for i in 0..count {
            writeln!(markdown, "[l{i}]: /u").unwrap();
        }
        markdown
    }

    #[test]
    fn accepts_link_reference_definitions_at_limit() {
        let markdown = link_reference_definitions(MAX_LINK_REFERENCE_DEFINITIONS);
        assert!(render_html(&markdown).is_ok());
    }

    #[test]
    fn rejects_link_reference_definitions_above_limit() {
        let markdown = link_reference_definitions(MAX_LINK_REFERENCE_DEFINITIONS + 1);
        assert_eq!(
            render_html(&markdown),
            Err(RenderError::TooManyLinkReferenceDefinitions {
                limit: MAX_LINK_REFERENCE_DEFINITIONS
            })
        );
        assert!(toggle_task(&format!("- [ ] t\n\n{markdown}"), 0).is_none());
    }

    #[test]
    fn link_reference_definition_error_message_is_readable() {
        let error = RenderError::TooManyLinkReferenceDefinitions { limit: 10 };
        assert_eq!(
            error.to_string(),
            "document is too complex to render (more than 10 possible link reference definitions)"
        );
    }

    #[test]
    fn parse_time_error_message_is_readable() {
        let error = RenderError::ParsingTooSlow {
            limit: Duration::from_secs(3),
        };
        assert_eq!(
            error.to_string(),
            "document is too complex to render (parsing takes longer than 3 seconds)"
        );
    }

    #[test]
    fn rejects_documents_above_node_limit() {
        // Short rows are filled up to the header width, so a small document
        // can exceed the limit.
        let table = "|a".repeat(500) + "|\n" + &"|-".repeat(500) + "|\n" + &"x\n".repeat(1_000);
        let markdown = format!("{table}\n").repeat(MAX_NODES / 500_000 + 1);
        assert!(markdown.len() < 30_000);
        assert_eq!(
            render_html(&markdown),
            Err(RenderError::TooManyNodes { limit: MAX_NODES })
        );
    }

    #[test]
    fn node_error_message_is_readable() {
        let error = RenderError::TooManyNodes { limit: 10 };
        assert_eq!(
            error.to_string(),
            "document is too complex to render (more than 10 syntax tree nodes)"
        );
    }

    #[test]
    fn empty_input_renders_empty_output() {
        assert_eq!(render_html(""), Ok(String::new()));
    }
}
