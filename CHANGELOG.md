# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The nightly advisory check also covers the latest published release: its
  locked dependencies are checked against new RustSec advisories every
  night, with the exceptions in `deny.toml` on `main`, so a new advisory for
  a published version is noticed even after `main` has moved on.
- Dependabot updates a dependency that the main workspace and the fuzzing
  workspace share in one pull request for both lock files. Before, it
  opened one pull request per workspace, and each of them left the other
  lock file out of date.
- Security reviews also check the advisories that the crates processing
  document content (comrak, ammonia, html5ever and url) publish in their
  own repositories. Such advisories reach GitHub's advisory database late
  or not at all, so Dependabot and the advisory checks can miss them.

### Fixed

- Nightly mutation testing passes again. One mutant of the new parsing time
  limit stopped exactly at the limit instead of right after it, which no
  test can tell apart. Parsing now stops as soon as the limit is reached,
  so this mutant no longer exists; the limit itself is unchanged.

### Security

- Fuzzing, in every pull request and every night, first checks that
  `fuzz/Cargo.lock` is up to date and then builds exactly the locked
  versions. Before, a lock file that no longer matched the manifests went
  unnoticed, and fuzzing built the newest matching versions instead, which
  can be younger than the 14-day minimum for new releases.
- CI tools are installed only with a verified checksum or from crates.io.
  Before, the fuzzing jobs downloaded `cargo-fuzz` as a ready-made binary
  without verifying it, because the action that installs the tools has no
  checksum for it; they now build it from its source on crates.io. For all
  other tools, a missing checksum now fails the job instead of leading to
  such a download. The fuzzing jobs can only read the repository, and no
  release file comes from them.
- Parsing a document stops after 3 seconds, and documents with more than
  10,000 possible link reference definitions are not parsed at all; in both
  cases the preview reports the document as too complex, as for the other
  limits (denial of service, SR-2026-007). Certain crafted documents took
  quadratic time to parse: one of 1 MiB kept the preview busy for about 16
  seconds, larger ones for several minutes, while the editor kept working.
  The time limit also bounds parsing for inputs of this kind not known yet.
  Ordinary documents stay far below both limits: 10 MiB of prose parse in
  about 0.1 seconds. v0.1.0-beta.1 and v0.1.0-beta.2 are affected.
- Two advisories for `serde_json` (RUSTSEC-2026-0649 and RUSTSEC-2026-0650)
  are accepted until the fixed version is 14 days old. They do not affect
  the app or its published versions: only the tool that generates the Swift
  bindings uses `serde_json`, and the affected feature is off. The
  dependency check now fails if a dependency turns it on.

## [0.1.0-beta.2] - 2026-12-01

### Added

- Snapshot test of `docs/example.md`: the preview content of the example
  document is recorded and reviewed by hand, so that a change in how the
  app renders the features it shows (for example after a dependency
  update) fails the tests.
- `FEATURES.md` plans a command to open files from the terminal, together
  with the folders and file tree.
- Full security review of this release (preview updates in place, reload
  limit, task clicks and the mouse pointer, link notice, the update of
  `url`): report in `docs/security/reviews/2026-11-v0.1.0-beta.2.md`. It
  has one finding, SR-2026-006, fixed before this release; the finding and
  the hardening the review led to are listed under *Security*.

### Changed

- `docs/releasing.md` recommends the release rehearsal and asks to read the
  release notes it assembles before tagging.
- The preview updates in place: it loads its page once and then replaces
  only the content of the page for every new version of the document. An
  edit appears at once, and the scroll position simply stays; it no longer
  needs to be restored after a reload. The core provides the page without
  content (`EMPTY_PAGE`) and the content itself (`render_page_content`).
- A click on a task checkbox shows the change in the preview at once,
  without the pause the preview waits for while typing. Before, a click
  waited for that pause and reloaded the whole page.
- Task checkboxes in the preview show the arrow pointer, like other
  checkboxes on the Mac; links keep the pointing hand. A test checks the
  pointer of both in the web view.
- The notice after a click on a link appears at once and fades out within
  0.15 seconds; it used to fade and slide in and out over 0.2 seconds. A
  new notice replaces the current one at once. A UI test checks that the
  notice disappears by itself.

### Fixed

- The mouse pointer over the preview keeps the shape the page shows, such
  as the pointing hand on a link, when the window's title bar changes,
  for example when a click on a task checkbox marks the document as
  edited or when it is saved. Before, it turned into an arrow until the
  mouse moved, or flickered while the mouse moved. Unit tests cover when
  the preview keeps the pointer and when it leaves it to the system.

### Security

- Content that replaces the preview's content is governed by the same
  defences as a loaded page: the page's Content Security Policy, the
  content blocker, disabled JavaScript of the page and Lockdown Mode. The
  app's script that replaces it runs in an isolated world, receives the
  content as data and uses nothing the content could shadow. Tests put
  hostile markup into the page in place: the policy alone and the content
  blocker alone each stop every request and script.
- After the preview's web content process ends, for example because it
  ran out of memory, the preview loads its page again at most twice until
  the document changes, also when the process ends while the preview
  replaces its content; before, it tried again without limit
  (recommendation of the v0.1.0-beta.1 review).
- Link addresses are checked in linear time (denial of service,
  SR-2026-006). Certain long link addresses took quadratic time to check:
  a crafted document of 4 MB kept the preview busy for about a minute,
  and one at the size limit for several minutes, while the editor kept
  working. Updated `url`, which the sanitizer uses to check link
  addresses, from 2.5.8 to 2.5.9, and with it `form_urlencoded` from
  1.2.2 to 1.2.3. A regression test renders such a link of 4 MiB within
  the time limit. v0.1.0-beta.1 is affected.
- The same update fixes RUSTSEC-2026-0592 (stack overflow when computing
  the origin of nested `blob:` addresses). Not exploitable here: neither
  the sanitizer nor the app computes the origin of an address.

## [0.1.0-beta.1] - 2026-11-19

### Added

- Rust core crate `markdown-editor-core` with `render_html`, converting
  CommonMark and GitHub Flavored Markdown (tables, task lists,
  strikethrough, autolinks) to sanitized HTML.
- Test suite: unit, snapshot, property-based, security payload and
  resource-limit tests; fuzz target `render_html`.
- CI on macOS and Linux: formatting, lints, tests, coverage threshold,
  dependency audit, short fuzzing run, PR title check. Nightly fuzzing and
  mutation testing. Dependabot with update cooldown.
- Project documentation: README, security policy, contribution guide.
- macOS app skeleton (macOS 26+, Apple Silicon): SwiftUI document app that
  opens, edits and saves `.md` and `.markdown` files. The Xcode project is
  generated from `apps/macos/project.yml` with XcodeGen.
- Swift package `MarkdownEditorKit` with the document model and unit tests
  (Swift Testing); UI test that creates and edits a document.
- CI job building, verifying and testing the macOS app; Swift sources are
  checked with `swift-format`.
- Bridge between the Rust core and the macOS app: crate `markdown-editor-ffi`
  (UniFFI 0.32.2), `scripts/build-core-xcframework.sh` producing a static
  XCFramework with generated Swift bindings, and the Swift API
  `MarkdownRenderer` that renders off the calling actor and reports typed
  errors.
- Robust document handling in the macOS app: files up to 50 MiB, UTF-8
  only; opened plain-text files keep their type and name; autosave in place
  with versions (system default); clear error messages with a reason and a
  suggested fix when a file cannot be opened. Plain text is offered under
  "Open With" without becoming the default app for `.txt`.
- UI tests with real files: edit and save, autosave on close, Windows line
  endings, plain-text files, invalid UTF-8, oversized files, external
  changes and read-only files.
- UI tests for the zoom level kept after quitting and relaunching the app,
  the Tab key inserting a tab character, the preview's notice disappearing
  once a document can be rendered again, and the privacy window staying
  closed after the first launch.
- `scripts/verify-macos-app.sh` checks the built app's signature, hardened
  runtime, architecture, entitlements and linked libraries.
- Security review process in `docs/security`: short reviews for
  security-relevant pull requests, full reviews per phase and release,
  threat model, checklist based on OWASP ASVS 5.0, report template,
  severity deadlines and disclosure rules. A pull request template asks
  for the short review.
- First full security review (phase 2): report in
  `docs/security/reviews/2026-11-phase-2.md`.
- Full security review of this release (editor, preview, links, task
  checkboxes, release workflow): report in
  `docs/security/reviews/2026-11-v0.1.0-beta.1.md`. Its two findings are
  fixed (see *Security*).
- The README explains autosave and document versions.
- `FEATURES.md` lists what the app can do and what is planned; the README
  summarizes it.
- `docs/example.md` shows the main features in one document, to read on
  GitHub or open in the app.
- Editor and preview side by side in the macOS app, each taking half of the
  window. The editor (`NSTextView`, TextKit 1, system font) never changes
  text on its own: smart quotes and dashes, text replacement, spelling
  correction, link detection, inline predictions and writing tools are off.
  Undo works per typing step. The preview updates after a short pause in
  typing, renders at most once at a time, keeps its scroll position, follows
  the light or dark appearance and shows a notice, with the last result
  dimmed, when a document is too large or too complex to render.
- Zoom for editor and preview together: View > Zoom In (⌘+), Zoom Out (⌘−)
  and Actual Size (⌘0), in even steps of about 12 % from 50 % to 283 %,
  kept across launches.
- "Privacy and Permissions" window, shown once at the first launch and
  later from the Help menu: which permissions the app has, why, and what it
  never does. macOS does not ask the user for these permissions itself.
- Task list checkboxes in the preview can be clicked to check or uncheck
  the task: exactly the character between the brackets changes in the
  editor, and ⌘Z undoes it. Core function `toggle_task` finds the
  character; `render_page` turns checkboxes into task links when given a
  token.
- Core functions `render_page`, which wraps the sanitized HTML in the
  preview page (Content Security Policy and stylesheet), and `link_action`,
  which decides what a click on a link does after the web engine resolved
  it; both are available to Swift through the FFI crate.
- Release workflow: a signed tag `vX.Y.Z` or `vX.Y.Z-beta.N` on `main`
  whose CI passed is built into a draft GitHub release with the app, an
  SBOM of its Rust crates (CycloneDX, `cargo-cyclonedx`), SHA-256
  checksums, and build provenance and SBOM attestations signed by GitHub.
  `scripts/prepare-release.sh` checks versions, CHANGELOG and release
  notes and packages the files; the process is described in
  `docs/releasing.md`.
- `scripts/check-no-network.sh` (run in CI) fails if the app's Swift code
  uses networking or URL loading APIs or hands URLs or files to other apps
  (`NSWorkspace`, Launch Services, SwiftUI `openURL` and `Link`).

### Changed

- Window tabs are turned off: every document opens in its own window, and
  the View and Window menus offer no tab commands. To be reconsidered with
  the folder and file tree.
- The GitHub workflows are audited with zizmor 1.31.1 on every pull
  request (new required check "Workflow security (zizmor)"), and the
  locked dependencies are checked against the RustSec advisories every
  night, not only when a pull request runs. CodeQL and nightly runs no
  longer overlap: a newer commit replaces a running analysis, and nightly
  runs wait for each other.
- Code scanning uses an advanced CodeQL setup (`.github/workflows/codeql.yml`)
  that builds the macOS app, so the Swift code is analyzed as well; GitHub's
  default setup could not build it. Actions, Rust and Swift are analyzed
  with the `security-extended` queries on every pull request, on `main` and
  weekly.
- The macOS app's sandbox allows outgoing connections. WebKit requires this
  permission for the preview even though nothing is loaded from the
  network; the app's own code still never connects (see *Security*).
- The document model is a reference type, so that the editor's undo steps
  are the only ones and mark the document as edited.
- CI hardening: every job has a timeout; fuzzing uses a pinned nightly
  toolchain and fails on any input that takes longer than 10 seconds; the
  CI tools cargo-deny, cargo-llvm-cov, cargo-fuzz and cargo-mutants are
  pinned to exact versions. `scripts/verify-macos-app.sh` reads
  entitlements with PlistBuddy instead of Python.
- Release builds unwind on panic instead of aborting, so that UniFFI can
  turn an unexpected panic in the core into a Swift error instead of
  crashing the app.
- `RenderError` of the core is exhaustive, so that new error cases must be
  handled in every consumer at compile time.

### Fixed

- Task checkboxes in the preview react to clicks anywhere on the box. With
  the web engine of macOS 27, only a one-pixel strip next to the checkbox
  was clickable, so clicking the checkbox itself did nothing.
- Nightly mutation testing completes again. Two mutants of the percent
  decoding of e-mail addresses turned its loop into one that allocated
  without bound, and the runner was shut down without any result. The
  decoding now splits at `%` instead of counting positions (same results,
  more tests), so these mutants no longer exist. The job runs in four
  parallel shards, limits every process to 8 GiB of address space so that
  such a mutant fails like any other, checks that this limit is enforced,
  and keeps the per-mutant logs for 14 days.
- CI fuzzing jobs build for the glibc Linux target explicitly; the
  prebuilt `cargo-fuzz` binary otherwise defaulted to musl, which is
  incompatible with the sanitizers.

### Security

- The editor stays responsive with very long paragraphs (denial of
  service, SR-2026-004). Documents with a paragraph of several megabytes,
  such as data without line breaks or an embedded Base64 image, made the
  app unresponsive for minutes and use several gigabytes of memory: the
  editor's text layout (TextKit 2) took time that grew much faster than
  the paragraph. The editor now uses TextKit 1 with non-contiguous layout:
  a 6 MB paragraph opens within a few seconds, and typing in it stays
  immediate. Nothing visible changes. No released version was affected.
- The preview is locked down in independent layers: a Content Security
  Policy that allows nothing but the preview's own stylesheet, a content
  blocker that refuses every load, a navigation policy that cancels every
  navigation, JavaScript of the page disabled, WebKit's Lockdown Mode,
  website data kept in memory only, no link previews, no dropped files, and
  a context menu without system services. Tests load a page with dozens of
  ways to reach a local server and run scripts: each of the policy and the
  content blocker alone stops all of them.
- Links are never opened. A click on a web link copies its address, a
  click on an email link copies the address only; a short notice at the
  bottom of the preview names the real host (without user name or
  password), and the first copy explains once why links are not opened.
  What is copied comes from the core and is printable ASCII only (no
  spaces, line breaks or invisible characters). Other files, headings and
  blocked addresses (`file:`, `javascript:`, other apps' schemes) only get
  a notice; the scheme is checked after the link was resolved, so relative
  links such as `java%09script:` can never act as a scheme.
- Networking crates (HTTP clients, TLS, async I/O runtimes) are banned in
  `deny.toml`.
- Clicks on task checkboxes are applied only if they carry the random token
  of the page that is shown and the text has not changed since that page
  was rendered. Protocol-relative links (`//host/path`) are removed from
  documents, because in the preview they would lead to its internal
  addresses.
- Rendering time now grows linearly with the input size, also for long
  paragraphs, code blocks, link targets, titles and image descriptions
  full of characters such as `&`, `°` or no-break spaces (denial of
  service). Escaping such text previously took quadratic time: a 1.4 MB
  code block with many `&&` needed about 9 seconds, larger inputs
  minutes. Long runs of such text are now split into separate text nodes
  before sanitization, which does not change the output, and attribute
  values that would be excessively expensive to escape are removed; real
  links, titles and image descriptions stay far below that limit. No
  released version was affected.
- The node limit also bounds the memory of the preview (denial of service,
  SR-2026-005). The preview's web engine needs up to about 2 KB per node,
  so documents of 2 to 3 MB within the earlier limit of 2,000,000 nodes
  made it use up to 3.4 GB of memory, in addition to the app. The limit is
  now 1,000,000 nodes: at most about 1.8 GB for the preview and 0.5 GB for
  the app. Real documents have 50 to 80 nodes per KiB and stay below the
  limit up to the size limit of 10 MiB. No released version was affected.
- Documents whose syntax tree would exceed 1,000,000 nodes are rejected
  (denial of service). Some Markdown constructs expand to far more nodes
  than they have bytes, so small crafted inputs could make rendering
  exhaust memory. Parsing now stops as soon as the limit is reached, which
  bounds memory use and rendering time independently of the input size:
  10 MiB documents previously needed up to 4 GB of memory, the core now
  at most about 0.6 GB. Typical documents up to the size limit, such as
  10 MiB of prose, are not affected. The limit is available to the app as
  `MarkdownRenderer.maxNodes`, and exceeding it is reported as a typed
  error. No released version was affected.
- Updated ammonia from 4.2.4 to 4.2.5, which fixes RUSTSEC-2026-0533
  (GHSA-934p-vp7m-gx3c, mutation XSS by mixing MathML and SVG). Not
  exploitable here: the sanitizer allows no MathML, SVG or raw-text
  elements, and raw HTML is escaped before sanitization. A regression test
  checks that the sanitizer alone removes the published payloads.
- Raw HTML in documents is escaped instead of rendered.
- Allowlist sanitization of all generated HTML; links restricted to `http`,
  `https`, `mailto` and relative targets.
- Remote, absolute and scheme-based image sources are removed, so documents
  cannot trigger network requests or read arbitrary local files.
- Inputs larger than 10 MiB or nested deeper than 1000 levels are rejected,
  preventing a quadratic slowdown in HTML sanitization (denial of service).
- The macOS app runs in the App Sandbox with access only to user-selected
  files, plus outgoing connections for WebKit (see *Changed*), uses the
  hardened runtime, links no third-party dynamic libraries, and release
  builds do not allow debugger attachment. CI fails if any of these
  properties change.
- The Rust core is linked statically; the app still loads no third-party
  dynamic libraries. The UniFFI binding generator is a separate build-time
  tool and not part of the app.
- Documents with invalid UTF-8 are rejected instead of being altered, and a
  byte order mark is preserved, so saving never changes untouched content.
  Line endings and a missing final newline are preserved as well.
- Files larger than 50 MiB are rejected before they are decoded.
- Changes made to a file by another application are never overwritten
  silently: the system asks how to resolve the conflict.
- Read-only files are not modified.

[Unreleased]: https://github.com/droczy/markdown-editor/compare/v0.1.0-beta.2...HEAD
[0.1.0-beta.2]: https://github.com/droczy/markdown-editor/compare/v0.1.0-beta.1...v0.1.0-beta.2
[0.1.0-beta.1]: https://github.com/droczy/markdown-editor/releases/tag/v0.1.0-beta.1
