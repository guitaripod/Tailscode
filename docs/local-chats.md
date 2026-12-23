# This computer's own chats

Somebody who uses Claude Code in a terminal has chats before they have a server. The desktop apps
read them where Claude Code keeps them, so the free app is worth opening before anything is
installed, and the install line is asked for when it is worth something to the person: there is a
question on the screen and they have typed the answer.

Watching is free, for good. Answering is what a server and Pro are for.

## What is shown

- **The folder.** `LocalChatsFolder.usual()`: `projects` inside `CLAUDE_CONFIG_DIR`, else inside
  `~/.claude`. An empty window offers it (`EmptyWelcome.make(showing:)`) and one press shows the
  chats. The App Store's Mac copy is sandboxed, so there the press opens the system's own panel
  already standing on the folder, and the grant is kept as a security-scoped bookmark
  (`MacLocalChats`). A wrong folder is refused with the name of the right one. On a Mac nothing
  outside the folder is read, because a picture in Documents would raise the system's question about
  that folder; Linux also shows a picture or a video a chat names by its path.
- **One more machine.** The folder is a `ConnectionProfile` with the scheme `claude-code://localhost`,
  last in `ServerDirectory.profiles`. `ServerDirectory.servers` leaves it out, and whatever asks a
  server for something, counts servers, sells the next one or updates them reads that. Lists,
  search, marks, pins, the Colosseum and Megatron read `profiles` and need to know nothing. Put away
  and shown again it goes by the id it had (`LocalChatsStore.idForNext`), so drafts, pins and marks
  come back; its saved chats and notices go when it is put away. A folder that was moved is chosen
  again where it is now, and every pane keeps its chat and reads on there (`reseat`).
- **One reader.** `LocalBackend` (the Kit's `LocalKit`) answers for the folder, and reads it with
  `TranscriptKit`, which is also the reader inside tailscode-server. A chat therefore says the same
  thing before and after there is a server.
- **Needs you.** Claude Code writes a question it asks into the transcript, so an unanswered
  `AskUserQuestion` is known (`AgentSession.asks`) and stands under Needs you for three days, or
  until anything is said after it. While it waits for a permission it writes nothing, so nothing is
  claimed about that.
- **At work.** A chat is at work while its transcript has an open turn that was written to lately.
  A workflow's agents are counted from their own journals, which a killed run leaves unfinished: on
  Linux they count only while a live Claude Code holds that chat's files open (`LiveCLI`), and on a
  Mac, where nothing says who holds them, for up to thirty minutes after the last write.
- **After the demo.** Somebody may have looked at the demo first. Once that is over, whether they left it,
  put these chats or a server on show, or quit (Linux keeps a demo for one launch), none of its chats
  stays in a pane, in the arrangement or the listing the next launch begins with, or among the saved
  ones (`DemoMode.isOver`, `letGoOfTheDemo`): the window offers these again instead of a chat that opens
  nowhere.
- **They stay on this computer.** The window says so before anybody presses, and two kinds of thing would
  carry what a chat says elsewhere with nobody pressing anything.
  - *A model.* Megatron's In short (`NeuralGistDesk`), Clean (`CleanDesk`) and the Colosseum's plain words on
    Linux ask the model the person filed as theirs. About these chats only a model on this very computer is
    asked (`YourModelStore.mayRead`, `PlainModel.isHere`), or the device's own, and Clean's preview in
    Settings, which any filed model may tidy, is never given their words. A model filed by a name counts as
    elsewhere even where the name leads here, because it may lead somewhere else by the time it is asked:
    only loopback and an address the computer holds at that moment are here. A tunnel somebody opened
    themselves from a loopback address to another machine cannot be told from a model here.
  - *The web.* A link card and a picture named by its address are fetched as they are drawn, and the site
    learns who reads about it. These chats draw neither (`LinkEmbedsSetting.isEnabled(staysHere:)`): an
    address is a link, asked for when it is pressed.

  Anything new that has a model read a chat, or fetches what a chat names, by itself takes the same
  `staysHere`. Whose a chat is moves: once a server answers for it, it is a chat like any other and its
  replies are read anew, and when the folder comes on show whatever still waited for a model is kept here
  until it is drawn again (`keepAllHere`).
- **What is absent.** `capabilities.watchesOnly` takes away what only a server can do: delete, stop,
  a model, a terminal, files, git. Archive, pin, mark as read and search work, because they are this
  device's own.

## Answering

Everything that steers goes through the pane's `maySteer`: a send, an answer to a question, a retry,
a command, a nudge, an ask for later, a new chat. In a chat that can only be read it draws
`LocalAnswerCard` instead of sending, over the box (or on a sheet where no box holds the words), and
the words stay where they were typed.

1. **Pro first.** A copy whose free week is over opens Pro, because a server would not help it.
   Otherwise the gate is not asked yet: a day of the week is spent when the answer goes out, never
   by the press that found no server.
2. **`LocalAnswer` looks for a server here.** This computer's own port is tried before any request,
   because a request to a closed port waits out its whole deadline. Then loopback, then this
   computer's tailnet address, which admits its own person without a password. Only what names
   itself as Claude Code's server and says its version is taken for one.
3. **Nothing there: one line to paste**, `BridgeInstall.installCommand(carrying:)`, with a password this device
   minted already in it. Loopback has no tailnet login to go by, so without it the server's own
   password would have to be typed over. It is kept where servers' passwords are, is on the screen
   and the clipboard and nowhere else, is never logged, and is sent only to a server that refused
   to answer without one. The card also says that Claude then works without asking for permission
   first: the server runs it with `bypassPermissions`, and the chat may have asked in its terminal
   until now. For a folder that `CLAUDE_CONFIG_DIR` moved, the line names that too
   (`LocalChatsFolder.moved`): the server is started by no shell and would go by `~/.claude`, where neither
   the chat nor a sign-in is.
4. **A server with a password of its own: its link once.** The line prints it on Linux and copies it on
   a Mac, where it is on no screen then, and Paste Link reads the clipboard on that press only.
5. **The take-over.** The server is saved under the id the folder had, so every chat, draft, pin,
   mark and pane is the one it was, the folder is put away for good (`LocalChatsStore.handOver`), and
   the pane swaps its backend and its conversation under the same page (`takeServer`,
   `ConversationHub.reopen`). A chat begun in a terminal keeps its name. Only a Claude Code server on
   this computer takes the folder's place, by whichever way in the app it was added
   (`LocalChats.adopting`); any other stands beside it. The command line's `--connect` saves one under
   an id of its own, and the folder then steps aside (`LocalChats.isServed`).
6. **The answers go out by themselves.** One waits in each chat that was given one, and one thing
   more on the sheet (`LocalAnswerWaits`); ✕ on a card lets go of that chat's. One goes on in its own
   pane when the box still holds the words that were sent (`LocalAnswerWait.goesOn`). Words changed
   since are a draft again, and a draft goes out when the person sends it. Where the pane has gone on
   to another chat, words alone go straight to the server while the chat's draft is as it was and they
   were asked for within a quarter of an hour, and a toast says so; a command, a file or an old answer
   is named there instead, for the person to send. A draft that was changed since is not named: nothing
   was promised about it any more. The same holds on Linux for a pane that goes on or is closed before
   the server's conversation is there (`onceServed`). The first answer starts the free Pro week, and if
   the week ended while they waited they all wait for Pro together.

The look repeats every second for fifteen minutes after somebody last asked for the server, and every
fifteen seconds under a card that stands for longer. It goes on for those fifteen minutes after a copy
with no card on screen, so a line pasted with the app behind the terminal is still noticed. Launch and
coming to the front look once more.

The app never runs the line, never starts a shell and never writes into the folder.

## Checks

- Core: `LocalChatsTests`, `LocalChatsFixtureTests`, `ListedQuestionTests`, `PastDemoTests`, `HubTests`; the Kit:
  `TranscriptKitTests`, `LocalKitTests`. The Kit's `DamagedChatTests` reads chats with lines damaged at
  random, `DAMAGED_CHATS=<folders>` of sixteen each for a longer run than the two every test run makes.
- The whole path without a hand on the pointer: `TAILSCODE_SELFTEST_ONLY=localchats` on Linux, and
  `TailscodeMac --bench keys-check` with `TAILSCODE_KEYS_ONLY=localchats` in a home of its own.
- The same on a Mac that has nothing of ours on it, with a real server at the end:
  `scripts/first-answer/walk-mac.sh` presses the app from outside, pastes the line it was given and waits
  for the answer to go out by itself and for Claude Code's to stand under it, in sight. It installs for real
  and refuses a Mac that has a server or a Claude Code, so it is for one that is thrown away, a CI runner's.
  A copy signed by nobody with the App Store's rights goes as far as the line, because it may keep no
  password.
- Any state on screen: `--open local-chats[:state]` on the Mac (`newchat:`, `pick:` and `offer` too),
  `TAILSCODE_DRIVE='2000:localchats=<state>'` on Linux. The states are `LocalAnswerFixtures.names`
  over the chats `TAILSCODE_LOCAL_CHATS` names.
- A check or a staged run never looks for a server: the one it would find is the real one of whoever
  is at the computer, and the tailnet admits it without a password.
