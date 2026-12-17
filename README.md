# markdown-editor

An editor for Markdown files, at an early stage and built for its author's own use. The name is a working title: it stands in this file and nowhere else, which `check.sh` enforces, so that it stays cheap to change.

## How it is built

The editor is a core in Rust, in `core/`, with a native frontend on top: for macOS it is written in Swift, in `mac/`, and `bridge/` joins the two. Everything that is not user interface belongs in the core.

Claude Code writes all of the code. The owner decides what is built, tries every build and merges every pull request. What is wanted next is an open issue; what was set aside is an issue closed as not planned, which can be reopened at any time.

Pull requests from outside are not accepted.

## New machine

Clone the repo, then run in it:

```sh
./setup.sh --dry-run
./setup.sh
```

`setup.sh` activates the git hooks and names the tools that are missing; it installs nothing. The tools are `gitleaks`, `shellcheck` and `shfmt` for the checks, and Rust through `rustup` and Xcode for the editor itself.

## Build

On a Mac:

```sh
./build.sh
open -a "$PWD/build/markdown-editor.app" SPEC.md
```

`build.sh` builds the app into `build/`; `open` finds it only by its full path. The app shows each file in a window of its own and only reads it.

## Rules

`./check.sh` runs every check. The pre-commit hook runs it before each commit, and the workflows in `.github/` run it and the rules for the owner's files for each pull request. No hook or check enforces the following in full.

- A change is done when its checks pass and the owner has tried the build.
- Before a feature is proposed or built, the open and the closed issues are searched for it.
- Only the owner merges. `.claude/settings.json` denies Claude the merge command, which stops a slip but not every other way.
- Issues, pull requests and docs contain no emojis; the commit-msg hook keeps them out of commit messages. Test data may contain them.
- A comment gives the reason for a line that the code cannot show: a demand of the spec, a behaviour of the platform that was measured, an alternative that was rejected. It retells neither the code nor the change; the reason for a change is in its commit message.
- What a type or a test can hold is not left to a comment: a comment that has gone stale fails nowhere, and the next session believes it.
- Work that is left to do is an issue, not a mark in a file. `check.sh` rejects the usual marks.

## License

MIT, see `LICENSE`.
