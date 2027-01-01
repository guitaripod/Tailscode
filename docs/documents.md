# Reading Markdown and HTML

A Markdown or an HTML file an agent names opens in the app: the words set as a page, or the page drawn
as it is. iPhone and iPad have it; the Mac and Linux record it as a gap (`AppCapability.documentReader`).

## Ways in

- A card under the answer that names the file (`DocumentCardCell`), or one line each when several stand together.
- The path itself, pressed in any answer.
- The file browser.
- A link from one document to another.

`MediaMentions.expanded(documents:)` finds them. A short name counts only when a call of the same turn
wrote that file, and nothing is read while a row is being built: the row asks `DocumentShelf`, which
tells nobody before the row is done.

## Reading

`MarkdownDocument` (Core) parses the file, `DocumentPassage` cuts it into rows with ids that survive an
edit, and `MarkdownReaderView` draws them. While it is open the reader follows the file every three
seconds or slower, keeps the place, and marks what changed. Files over 2 MB are read once.

The bytes come from `/files/raw`, always the file as it is now. `/files/content` cuts a long file short
and is only what is left for a server that sends no files. Nothing is written to disk but what is shared.

## Pages

`PageReaderView` draws HTML with its scripts running, in a web view that keeps no cookies, storage or
history. Its files come over `tailscode-page://page/<path>`, and `PageReach` alone says which:

- files of a web page's kinds under the page's own folder;
- styles, scripts, fonts and media (never data or text) anywhere in the chat's project;
- never a name that starts with a dot, and only the files right beside the page when its folder holds
  far more than one site (a home, Desktop, Downloads, `/tmp`).

A page can reach the web, so whatever `PageReach` lets in can leave the machine: widen it with that in
mind. A card never runs a page, and a page leaves its place only for a link somebody pressed.

## Looking at it

`TAILSCODE_DOCUMENT=<path>` with `--demo` opens a file of the Mac a simulator runs on, and
`TAILSCODE_DOCUMENT_STEPS` drives it (`DocumentReaderViewController+Debug.swift`). The demo chat
`demo-o4` shows a card.
