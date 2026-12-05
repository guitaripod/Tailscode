# The repository, as layers of work

What a person who works through agents wants from a repository is not a list of commits. It is
where the work is: what is only on disk and whose it is, what is committed and has not left the
machine, what a remote has, what shipped. Several chats often share one checkout, and the working
tree shows all their changes as one pile; the history shows commits by hash. Both hide the one
fact that matters here, which chat did what.

## Look

Before this pass each client's panel was a header with a six-row table of facts (upstream, head,
stash, fetched, remote, folder), the working tree in git's own sections (staged, changed,
untracked), and "Recent commits": hash, subject, age. On the Mac that was 460 x 580 points of
which the table took a quarter, and nothing on it said which chat had made anything.

## Think

- The header's job is "where is this landing". Branch, upstream drift and the working tree's
  counts answer it; the table is for the rare day someone needs the stash count.
- The working tree's question is whose a change is, before anyone says "commit". The transcripts
  already hold the answer: every file edit names its file and every shell command has a time and
  its words.
- The history's question is how far work got and which chat did it. Git already draws the lines
  (the upstream, each tag), and Shipped already knows who made each commit.
- None of this needs a new window. The platform's own search is where a person already goes to
  find a thing, so the commits go there too.

## Design

The panel is three things, top to bottom:

1. **The header**: the branch; what it owes the upstream with the working tree in the same line,
   each count in its own ink; the upstream and when it was last fetched on one quiet line; the
   alert for an unfinished merge or rebase. The rest of the facts fold under it (an expander on
   Linux, an outline on the iPhone and iPad, the hover on the Mac).
2. **Now**: the working tree by whose it is (`GitStrata.groups`). This chat first, then each
   other chat under its name and whether it is working (a press opens it), then what was not
   traced to a chat. "Staged" is said on the row. A server that cannot trace (`ownersTraced`
   false: an older bridge, or one still reading after a start) keeps git's own sections.
3. **The layers**: not pushed, the upstream, each tag (`GitStrata.strata`). Inside a layer the
   unit is a run of one chat's consecutive commits under that chat's title, saying this chat or
   the server and how long ago, and opening the chat. A commit is its subject's first clause and
   an age; a long run shows two and the rest one press away; a commit nobody's chat is known for
   stands alone under its own words. No row leads with a hash.

Whose a change is comes from tailscode-server 1.43 (`EditLedger`): a path belongs to the chat whose
file edit of that very file was running when it was last written, or failing that to the only
chat whose shell command named the file while it was written. On arch, every change this session
made in three repositories was traced, including the many its shell scripts wrote; the files an
opencode chat changed in the main checkout were left untraced, which is the honest answer.

Each platform's strength, and nothing more:

- **iPhone and iPad**: the list's own outline (a run opens to its commits, the header to its
  facts), a press and hold that shows a file's or a commit's change in place with Copy Hash and
  Open the Chat That Made This, and Spotlight.
- **Mac**: Spotlight, and Find the Chat That Made This in the Services menu for text selected in
  any app (a hash a server knows opens its chat at once).
- **Linux**: KRunner on Plasma, answered over D-Bus by the running app from what it holds.

The system search items are `ShippedSpotlight`'s: the subject's first clause, the chat, project,
reach and age, the hash and file names as keywords, and the chat's own `tailscode://session/<id>`
link as the identifier, so opening a result follows the link every other way in follows.

## Mocks, and what looking at them changed

`git-strata-mocks/strata.png` (rendered by `render.sh` from `strata.html`) is the design; the
`built-*.png` beside it are the clients as built.

- The mock showed the header's provenance line with a chevron to the facts. On the Mac a chevron
  in a popover is one more control; the facts went to the line's hover there and stayed a
  disclosure on Linux and the iPhone, where it is the platform's own.
- In the mock every run listed all its commits. The fixture's v2.3 run has five, which made the
  layer the longest thing on the panel for the least news: runs now show two and fold the rest,
  and on the iPhone a long run starts folded as an outline row that says how many it holds.
- The mock's "Outside a chat" claimed something the bridge cannot know. A file the bridge could
  not trace may still be a chat's (an agent it does not host, a command that never named the
  file), so the group says "Not traced to a chat".
- The Mac's first build squeezed every row a few points short once the panel was taller than its
  cap, which is also what clipped the layer names: the column's tie to the scroll view was as
  strong as a label's hold on its own height. It is weaker now and the panel scrolls.
