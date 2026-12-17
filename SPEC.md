# Spec

What the editor is to be. An entry says what the editor is, never what it leaves out: what this file does not mention is open. The file holds only what is essential and cannot be looked up, and each entry entered through a pull request of its own, merged by the owner.

- The editor is for the Markdown its owner writes and reads: short-lived and lasting notes that stay with the owner, documentation of projects and research that is read on GitHub, and documents that are passed on as PDF. It is built because no open-source editor offers everything below at once.
- Markdown means GitHub Flavored Markdown, with mathematics in LaTeX notation and diagrams in Mermaid.
- The core of the editor is three views of a document: the editor view shows its source, the render view its rendering, and the split view both side by side. The owner switches between them at any time, and the rendering follows the text as it is typed, before any save.
- By default the source is edited in the editor view. The owner can also edit in their own Neovim: a window of the editor then shows the text live, as it is typed and before any save, and the views can be switched there as well.
- The same program opens a single file anywhere on disk and a folder as a vault. A vault adds a file tree, search, links between its files, and the automatic filing of pasted images and documents.
- The editor works completely offline: everything it does happens on the owner's machine, on ordinary local files.
- The files are normal Markdown and stay so: whatever the editor writes into one is standard syntax in plain view, and the file remains fully usable in any other editor.
- A save changes only the places the owner edited; every other byte of the file stays as it was.
- Other programs change the files while they are open: Neovim, git, other editors, Claude.
- A file from any source is safe to open: the editor treats its content purely as data and reaches the network only when the owner asks.
- A document exports to a PDF that can be passed on as it is: paged, with page numbers, and with page breaks where the owner wants them.
