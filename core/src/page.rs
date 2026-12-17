use std::fmt::Write;

use comrak::html::ChildRendering;
use comrak::nodes::NodeValue;
use comrak::{Arena, Options, create_formatter, parse_document};

const STYLE: &str = include_str!("page.css");

/// What the page is allowed to load: nothing but the stylesheet inside it.
///
/// This is the second line of defence. The first is that [`render`] lets no
/// markup of the document through, so nothing in a document should be able to
/// name a script or an address at all. Should something get through, this
/// policy still keeps the web view from loading or running it.
///
/// `'unsafe-inline'` for styles is what allows the stylesheet of the page
/// itself. A style can run nothing and, with everything else forbidden, load
/// nothing either.
const CONTENT_SECURITY_POLICY: &str = "default-src 'none'; style-src 'unsafe-inline'";

// How the page is written, where it differs from what the parser would
// write: a page holds no address that a web view could follow or load.
//
// Measured on macOS 27.2 on 2026-12-17: when a click on a link starts a
// navigation, WebKit connects to the host of the link before it asks the app
// whether to go there. The app can refuse the navigation, and a rule that
// blocks every load does not stop the connection either; by then the host has
// learned that somebody clicked. Only a link that is no link to the web view
// starts nothing.
//
// So a link keeps its `href` only if it leads to a place in the document.
// Every other address is carried as data, in `data-href` for a link and in
// `data-src` for an image, where a frontend finds it once the owner asks to
// follow or to load it. An address of a kind that is not known to be
// harmless is dropped; see `harmless`.
create_formatter!(PageFormatter, {
    NodeValue::Link(ref link) => |context, entering| {
        if entering {
            let address = harmless(&link.url);
            let stays = address.starts_with('#');
            context.write_str(if stays { "<a href=\"" } else { "<a data-href=\"" })?;
            context.escape_href(address)?;
            // A link that cannot be followed at least says where it leads,
            // when the pointer rests on it.
            let title = if link.title.is_empty() && !stays {
                address
            } else {
                link.title.as_str()
            };
            if !title.is_empty() {
                context.write_str("\" title=\"")?;
                context.escape(title)?;
            }
            context.write_str("\">")?;
        } else {
            context.write_str("</a>")?;
        }
    },
    NodeValue::Image(ref link) => |context, entering| {
        if entering {
            context.write_str("<img data-src=\"")?;
            context.escape_href(harmless(&link.url))?;
            // The text of the image follows as plain text and becomes the
            // value of `alt`, which is what a view shows for an image that
            // has no source.
            context.write_str("\" alt=\"")?;
            return Ok(ChildRendering::Plain);
        }
        if !link.title.is_empty() {
            context.write_str("\" title=\"")?;
            context.escape(&link.title)?;
        }
        context.write_str("\" />")?;
    },
});

/// An address as it may be carried in a page, or nothing.
///
/// An address is kept if it is one of the web, a mail address, or names no
/// kind at all: a path, or a place in the document. Every other kind is
/// dropped, among them the ones that run something, like `javascript:`. The
/// list names what is harmless, so a kind that nobody thought of is dropped
/// too.
fn harmless(address: &str) -> &str {
    // The kind of an address is what stands before its first colon, unless a
    // path, a query or a place has begun by then. A kind that is spelled in
    // any other way than the three below, with a tab inside for instance, is
    // not one of them.
    let Some((kind, _)) = address.split_once(':') else {
        return address;
    };
    if kind.contains(['/', '?', '#']) {
        return address;
    }
    let known = ["http", "https", "mailto"];
    if known.iter().any(|name| kind.eq_ignore_ascii_case(name)) {
        address
    } else {
        ""
    }
}

/// Renders the source of a document as the page that a render view shows.
///
/// The page is complete: a frontend hands it to its web view as it is and adds
/// nothing. `title` is the name of the document; it becomes the title of the
/// page.
///
/// The source is treated purely as data. Whatever it contains, the page holds
/// no script, no markup of the document's own and no address that a web view
/// could follow or load. The tests of this module hold that promise.
#[must_use]
pub fn render(source: &str, title: &str) -> String {
    let options = options();
    let arena = Arena::new();
    let root = parse_document(&arena, source, &options);
    let mut body = String::new();
    // Writing into a string cannot fail. Should it ever, the page is shown
    // without the document rather than with half of it.
    if PageFormatter::format_document(root, &options, &mut body).is_err() {
        body.clear();
    }
    let title = escape_text(title);
    // The policy comes before anything of the document, so that it is in
    // force when the document is parsed. The switch for DNS is a precaution
    // that was not measured: a web view may look up the hosts of links ahead
    // of any click, and this is the documented way to forbid it.
    format!(
        "<!doctype html>\n\
         <html>\n\
         <head>\n\
         <meta charset=\"utf-8\">\n\
         <meta http-equiv=\"Content-Security-Policy\" content=\"{CONTENT_SECURITY_POLICY}\">\n\
         <meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">\n\
         <title>{title}</title>\n\
         <style>\n{STYLE}</style>\n\
         </head>\n\
         <body>\n\
         <main>\n{body}</main>\n\
         </body>\n\
         </html>\n"
    )
}

/// The Markdown that the editor understands, as options of the parser.
fn options() -> Options<'static> {
    let mut options = Options::default();
    // GitHub Flavored Markdown is CommonMark with these four extensions.
    options.extension.strikethrough = true;
    options.extension.table = true;
    options.extension.autolink = true;
    options.extension.tasklist = true;
    options.render.tasklist_classes = true;
    // Every heading gets an id made from its text, as on GitHub, so that a
    // link inside a document finds its heading.
    options.extension.header_id_prefix = Some(String::new());
    // `options.render.r#unsafe` stays off: the parser then drops raw HTML.
    // The promise of `render` rests on it.
    options
}

/// Escapes text for the content of an element.
fn escape_text(text: &str) -> String {
    let mut escaped = String::with_capacity(text.len());
    for character in text.chars() {
        match character {
            '&' => escaped.push_str("&amp;"),
            '<' => escaped.push_str("&lt;"),
            '>' => escaped.push_str("&gt;"),
            other => escaped.push(other),
        }
    }
    escaped
}

#[cfg(test)]
#[allow(
    clippy::string_slice,
    reason = "a test may stop at the first thing that is not as expected"
)]
mod tests {
    use super::{CONTENT_SECURITY_POLICY, harmless, render};

    /// The part of the page that comes from the document.
    fn body(source: &str) -> String {
        let page = render(source, "test");
        let start = page.find("<main>").unwrap() + "<main>".len();
        let end = page.rfind("</main>").unwrap();
        page[start..end].trim().to_owned()
    }

    #[test]
    fn renders_commonmark() {
        assert_eq!(body("A *short* text."), "<p>A <em>short</em> text.</p>");
    }

    #[test]
    fn renders_the_extensions_of_github() {
        assert_eq!(body("~~gone~~"), "<p><del>gone</del></p>");
        assert_eq!(
            body("see https://example.com/a"),
            "<p>see <a data-href=\"https://example.com/a\" \
             title=\"https://example.com/a\">https://example.com/a</a></p>"
        );
        let table = body("| a | b |\n|---|---|\n| 1 | 2 |");
        assert!(table.starts_with("<table>"), "{table}");
        assert!(table.contains("<th>a</th>"), "{table}");
        assert!(table.contains("<td>2</td>"), "{table}");
        let tasks = body("- [x] done\n- [ ] open");
        assert!(tasks.contains("type=\"checkbox\""), "{tasks}");
        assert!(tasks.contains("checked"), "{tasks}");
        // A box in a rendering is not a control: ticking it would not change
        // the file.
        assert_eq!(tasks.matches("disabled").count(), 2, "{tasks}");
    }

    #[test]
    fn gives_headings_an_id_for_links_inside_the_document() {
        let html = body("# Getting started\n\n[up](#getting-started)");
        assert!(html.contains("<h1 id=\"getting-started\">"), "{html}");
        assert!(
            html.contains("<a href=\"#getting-started\">up</a>"),
            "{html}"
        );
    }

    #[test]
    fn carries_an_address_that_leaves_the_document_as_data() {
        assert_eq!(
            body("[text](https://example.com/a?b=1&c=2)"),
            "<p><a data-href=\"https://example.com/a?b=1&amp;c=2\" \
             title=\"https://example.com/a?b=1&amp;c=2\">text</a></p>"
        );
        assert_eq!(
            body("[text](other.md \"a title\")"),
            "<p><a data-href=\"other.md\" title=\"a title\">text</a></p>"
        );
        assert_eq!(
            body("![a *picture*](pictures/a.png \"a title\")"),
            "<p><img data-src=\"pictures/a.png\" alt=\"a picture\" title=\"a title\" /></p>"
        );
        assert_eq!(
            body("[x](javascript:alert(1))"),
            "<p><a data-href=\"\">x</a></p>"
        );
    }

    #[test]
    fn keeps_only_the_kinds_of_address_that_are_known_to_be_harmless() {
        for kept in [
            "https://example.com/a",
            "HTTP://example.com",
            "mailto:a@example.com",
            "other.md",
            "../notes/a:b.md",
            "?q=a:b",
            "#a:b",
            "",
        ] {
            assert_eq!(harmless(kept), kept);
        }
        for dropped in [
            "javascript:alert(1)",
            "JaVaScRiPt:alert(1)",
            "java\tscript:alert(1)",
            " javascript:alert(1)",
            "vbscript:x",
            "data:text/html,x",
            "data:image/png;base64,AAAA",
            "file:///etc/passwd",
            "ftp://example.com/a",
            "x-some-app://do/something",
            "tel:+491234",
            ":a",
        ] {
            assert_eq!(harmless(dropped), "", "{dropped:?}");
        }
    }

    #[test]
    fn escapes_the_title() {
        let page = render("", "</title><script>alert(1)</script>");
        assert!(
            page.contains("<title>&lt;/title&gt;&lt;script&gt;alert(1)&lt;/script&gt;</title>"),
            "{page}"
        );
    }

    #[test]
    fn sets_the_policy_before_anything_of_the_document() {
        let page = render("text", "test");
        let policy = page.find(CONTENT_SECURITY_POLICY).unwrap();
        let title = page.find("<title>").unwrap();
        let main = page.find("<main>").unwrap();
        assert!(policy < title && title < main, "{page}");
        assert!(CONTENT_SECURITY_POLICY.starts_with("default-src 'none'"));
        assert!(!CONTENT_SECURITY_POLICY.contains("script-src"));
    }

    // What follows holds the promise that a document is only data. Each
    // hostile document must come out as a page that holds nothing but the
    // elements, attributes and addresses listed below. The list names what is
    // harmless; a test that named what is harmful would miss what nobody
    // thought of.

    /// The elements that a page may hold: those of the frame and those the
    /// parser writes for Markdown.
    const ELEMENTS: &[&str] = &[
        "html",
        "head",
        "meta",
        "title",
        "style",
        "body",
        "main",
        "p",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        "h6",
        "a",
        "em",
        "strong",
        "del",
        "code",
        "pre",
        "blockquote",
        "ul",
        "ol",
        "li",
        "table",
        "thead",
        "tbody",
        "tr",
        "th",
        "td",
        "hr",
        "br",
        "img",
        "input",
    ];

    /// The attributes that a page may hold. None of them can carry code.
    const ATTRIBUTES: &[&str] = &[
        "charset",
        "http-equiv",
        "content",
        "href",
        "data-href",
        "data-src",
        "alt",
        "title",
        "id",
        "class",
        "align",
        "start",
        "type",
        "checked",
        "disabled",
        "aria-label",
        "data-heading-content",
    ];

    /// One opening tag of a page: the name of the element and its attributes.
    struct Tag {
        name: String,
        attributes: Vec<(String, String)>,
    }

    /// Reads the opening tags of a page.
    ///
    /// The parser escapes every `<` of a text, so each `<` of a page starts a
    /// tag, a closing tag or a comment. Anything else makes this function
    /// panic, which fails the test: a page it cannot read is not a page that
    /// was shown to be harmless.
    fn tags(page: &str) -> Vec<Tag> {
        // The stylesheet is the one part of the page that is not markup.
        let style_start = page.find("<style>").unwrap() + "<style>".len();
        let style_end = page.find("</style>").unwrap();
        let markup = format!("{}{}", &page[..style_start], &page[style_end..]);

        let mut tags = Vec::new();
        let mut rest = markup.as_str();
        while let Some(start) = rest.find('<') {
            rest = &rest[start + 1..];
            if let Some(comment) = rest.strip_prefix("!--") {
                let end = comment.find("-->").expect("a comment that ends");
                rest = &comment[end + "-->".len()..];
                continue;
            }
            let end = rest.find('>').expect("a tag that ends");
            let inside = &rest[..end];
            rest = &rest[end + 1..];
            if inside.starts_with('/') || inside.eq_ignore_ascii_case("!doctype html") {
                continue;
            }
            tags.push(tag(inside.trim_end_matches('/').trim()));
        }
        tags
    }

    /// Reads the inside of one opening tag: a name, then attributes that are a
    /// bare name or a name with a value in double quotes.
    fn tag(inside: &str) -> Tag {
        let (name, mut rest) = inside
            .split_once(char::is_whitespace)
            .unwrap_or((inside, ""));
        assert!(
            !name.is_empty() && name.chars().all(|c| c.is_ascii_alphanumeric()),
            "not the name of an element: {inside:?}"
        );
        let mut attributes = Vec::new();
        loop {
            rest = rest.trim_start();
            if rest.is_empty() {
                break;
            }
            let name_end = rest
                .find(|c: char| c == '=' || c.is_whitespace())
                .unwrap_or(rest.len());
            let attribute = &rest[..name_end];
            assert!(
                !attribute.is_empty()
                    && attribute
                        .chars()
                        .all(|c| c.is_ascii_alphanumeric() || c == '-'),
                "not the name of an attribute: {inside:?}"
            );
            rest = &rest[name_end..];
            let value = if let Some(quoted) = rest.strip_prefix("=\"") {
                let value_end = quoted.find('"').expect("a value that ends");
                rest = &quoted[value_end + 1..];
                &quoted[..value_end]
            } else {
                assert!(!rest.starts_with('='), "a value without quotes: {inside:?}");
                ""
            };
            attributes.push((attribute.to_owned(), value.to_owned()));
        }
        Tag {
            name: name.to_owned(),
            attributes,
        }
    }

    /// Whether an address could only ever be followed or loaded, never run:
    /// one of the web, a mail address, a place in the document, or a path.
    fn is_harmless_address(address: &str) -> bool {
        let address = address.to_ascii_lowercase();
        let scheme_end = address
            .find(|c: char| !(c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.')))
            .unwrap_or(address.len());
        let has_scheme = address[scheme_end..].starts_with(':');
        !has_scheme || matches!(&address[..scheme_end], "http" | "https" | "mailto")
    }

    fn assert_harmless(source: &str) {
        let page = render(source, "test");
        for tag in tags(&page) {
            assert!(
                ELEMENTS.contains(&tag.name.as_str()),
                "element <{}> from {source:?}\n{page}",
                tag.name
            );
            for (name, value) in &tag.attributes {
                assert!(
                    ATTRIBUTES.contains(&name.as_str()),
                    "attribute {name} on <{}> from {source:?}\n{page}",
                    tag.name
                );
                // The only address that a web view may act on is a place in
                // the document itself.
                if name == "href" {
                    assert!(
                        value.starts_with('#'),
                        "a link that can be followed, to {value:?}, from {source:?}\n{page}"
                    );
                }
                if name == "data-href" || name == "data-src" {
                    assert!(
                        is_harmless_address(value),
                        "address {value:?} from {source:?}\n{page}"
                    );
                }
            }
            // Only the frame of the page may hold these two; in a document
            // they could change the policy or bring a stylesheet of its own.
            if tag.name == "meta" || tag.name == "style" {
                let frame = ["charset", "http-equiv", "content"];
                assert!(
                    tag.attributes
                        .iter()
                        .all(|(name, _)| frame.contains(&name.as_str())),
                    "{page}"
                );
            }
        }
        let frame_only = ["meta", "style", "title", "html", "head", "body", "main"];
        for name in frame_only {
            let expected = if name == "meta" { 3 } else { 1 };
            let found = tags(&page).iter().filter(|tag| tag.name == name).count();
            assert_eq!(found, expected, "<{name}> from {source:?}\n{page}");
        }
    }

    #[test]
    fn the_check_itself_passes_an_ordinary_document() {
        assert_harmless(
            "# Title\n\nText with a [link](https://example.com), an ![image](a.png \"t\"), \
             `code` and <https://example.com>.\n\n\
             1. one\n2. two\n\n- [x] done\n\n> quote\n\n---\n\n\
             | a | b |\n|:--|--:|\n| 1 | 2 |\n\n```rust\nfn main() {}\n```\n",
        );
    }

    #[test]
    fn the_check_itself_catches_what_it_must() {
        assert!(!is_harmless_address("javascript:alert(1)"));
        assert!(!is_harmless_address("JaVaScRiPt:alert(1)"));
        assert!(!is_harmless_address("data:text/html,x"));
        assert!(!is_harmless_address("file:///etc/passwd"));
        assert!(!is_harmless_address("vbscript:x"));
        assert!(is_harmless_address("https://example.com/a:b"));
        assert!(is_harmless_address("mailto:a@example.com"));
        assert!(is_harmless_address("notes/2026-12-17.md"));
        assert!(is_harmless_address("#top"));
        assert!(is_harmless_address("a/b:c"));
    }

    #[test]
    fn a_document_cannot_bring_markup_of_its_own() {
        let documents = [
            "<script>alert(1)</script>",
            "<script src=\"https://example.com/a.js\"></script>",
            "text <script>alert(1)</script> text",
            "<img src=x onerror=alert(1)>",
            "<img src=\"https://example.com/track.png\">",
            "<svg onload=alert(1)><circle r=1 /></svg>",
            "<iframe src=\"https://example.com\"></iframe>",
            "<object data=\"https://example.com/a.swf\"></object>",
            "<embed src=\"https://example.com/a.swf\">",
            "<link rel=\"stylesheet\" href=\"https://example.com/a.css\">",
            "<style>body { background: url(https://example.com/a.png) }</style>",
            "<meta http-equiv=\"refresh\" content=\"0; url=https://example.com\">",
            "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src *\">",
            "<base href=\"https://example.com/\">",
            "<form action=\"https://example.com\"><input name=a><button>go</button></form>",
            "<a href=\"javascript:alert(1)\" onclick=\"alert(1)\">x</a>",
            "<div style=\"background: url(https://example.com/a.png)\">x</div>",
            "<details open ontoggle=alert(1)>x</details>",
            "<math><mtext></mtext><script>alert(1)</script></math>",
            "</main></body><script>alert(1)</script>",
            "<!-- comment --><script>alert(1)</script>",
            "<![CDATA[<script>alert(1)</script>]]>",
            "<?php echo 1 ?>",
            "<SCRIPT>alert(1)</SCRIPT>",
            "<scr<script>ipt>alert(1)</scr</script>ipt>",
            "> <script>alert(1)</script>",
            "- <script>alert(1)</script>",
            "| a |\n|---|\n| <script>alert(1)</script> |",
            "# <script>alert(1)</script>",
        ];
        for document in documents {
            assert_harmless(document);
        }
    }

    #[test]
    fn a_document_cannot_name_an_address_that_runs() {
        let documents = [
            "[x](javascript:alert(1))",
            "[x](JaVaScRiPt:alert(1))",
            "[x](java\tscript:alert(1))",
            "[x](&#106;avascript:alert(1))",
            "[x](vbscript:msgbox(1))",
            "[x](data:text/html,<script>alert(1)</script>)",
            "[x](file:///etc/passwd)",
            "![x](javascript:alert(1))",
            "![x](data:image/svg+xml,<svg onload=alert(1)>)",
            "![x](data:image/png;base64,AAAA)",
            "[x](x-some-app://do/something)",
            "[x]( javascript:alert(1))",
            "<javascript:alert(1)>",
            "[x]: javascript:alert(1)\n\n[x]",
            "[x](https://example.com \"a\\\" onmouseover=\\\"alert(1)\")",
            "![a\" onerror=\"alert(1)](x.png)",
            "[x](<javascript:alert(1)>)",
            "```\" onmouseover=\"alert(1)\ncode\n```",
            "# a\" onmouseover=\"alert(1)",
        ];
        for document in documents {
            assert_harmless(document);
        }
    }
}
