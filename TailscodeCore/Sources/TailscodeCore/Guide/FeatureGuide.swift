import Foundation

/// Why a part of the app is there and what it cannot do, in words the person can hold it to. The
/// three clients show the same page: from the feature itself, and all of them together in Settings.
public struct FeatureGuide: Sendable, Equatable {
    public let area: FeatureArea
    public let title: String
    /// What it is for, in one or two sentences.
    public let purpose: String
    /// What it cannot do or gets wrong, the limit met first said first. Never empty.
    public let limits: [String]

    /// What the page and every way to it is called.
    public static var title: String { Localized.text("What it is for, and its limits") }
    /// The same on a tab, which has room for a word.
    public static var tab: String { Localized.text("Guide") }
    public static var purposeHeading: String { Localized.text("What it is for") }
    public static var limitsHeading: String { Localized.text("Its limits") }
    public static var summary: String {
        Localized.text("Why each part of Tailscode is here, and what it cannot do")
    }

    /// The parts this copy has, by the client's own account of what it does, so the guide never
    /// explains a thing that is not there.
    public static func areas(
        in group: FeatureArea.Group, distribution: ParityDistribution,
        evidence: (AppCapability) -> ParityEvidence
    ) -> [FeatureArea] {
        let held = Set(
            AppCapability.allCases.filter { evidence($0).resolved(for: distribution).isThere }.map(\.guideArea))
        return group.areas.filter(held.contains)
    }
}

extension ParityEvidence {
    /// Whether a client does this at all, wholly or in part.
    var isThere: Bool {
        switch self {
        case .implemented, .partial: true
        case .gap, .notApplicable, .varies: false
        }
    }
}

extension FeatureArea {
    /// What stands in the way of the part on this device now, and nothing while it works.
    public var standing: String? { self == .deviceChat ? DeviceChatDesk.shared.blocker : nil }

    public var guide: FeatureGuide {
        let words = words
        return FeatureGuide(area: self, title: words.title, purpose: words.purpose, limits: words.limits)
    }

    private var words: (title: String, purpose: String, limits: [String]) {
        switch self {
        case .deviceChat:
            (DeviceChat.agentName, DeviceChatWords.purpose, DeviceChatWords.limits + [DeviceChatWords.privacy])
        case .chats:
            (
                Localized.text("Chats and lists"),
                Localized.text("Every chat with your agents, from every machine, in one list you can pin, save and file away."),
                [
                    Localized.text("A chat lives on the machine its agent runs on. While that machine is off you can read what this device kept, but not send."),
                    Localized.text("Deleting a chat deletes it on its machine, for every device."),
                ]
            )
        case .reading:
            (
                Localized.text("Reading a chat"),
                Localized.text("See what the agent says, runs and changes while it does it."),
                [
                    Localized.text("It shows what the agent reported. Tailscode does not check that it is right."),
                    Localized.text("A file is fetched from the machine when you open it, so one that was deleted there no longer opens."),
                    Localized.text("A 3D model is made ready by Blender on the machine that holds it. Without Blender there, only a file this device reads by itself is shown."),
                ]
            )
        case .approvals:
            (
                Localized.text("Approvals and questions"),
                Localized.text("An agent stops and asks before it does something you have not allowed, and you answer from wherever you are."),
                [
                    Localized.text("What you allow runs at once, on that machine. There is no undo."),
                    Localized.text("An agent that was set to work without asking never stops here."),
                ]
            )
        case .ironwit:
            (
                Localized.text("Ironwit and In short"),
                Localized.text("One card that says what a long turn did, so you do not have to read every step."),
                [
                    Localized.text("The sentences are written by a model and can be wrong. The numbers beside them are counted."),
                    Localized.text("Only your own model or the one inside this device writes them. With neither, the turn is told in the agent's own words."),
                ]
            )
        case .clean:
            (
                Localized.text("Clean"),
                Localized.text("Replies as short as you want to read them."),
                [
                    Localized.text("A shorter reply leaves things out. Show all brings back every word the agent wrote."),
                    Localized.text("Agents are also asked to write less, and what was never written cannot be shown."),
                ]
            )
        case .search:
            (
                Localized.text("Search and Shipped"),
                Localized.text("Find a chat by its words, or by the commit it made."),
                [
                    Localized.text("Only machines that answer right now are searched."),
                    Localized.text("Shipped knows the commits your agents made in their chats, not the ones you made by hand."),
                ]
            )
        case .localChats:
            (
                Localized.text("Chats on this computer"),
                Localized.text("The Claude Code chats you already have in the terminal, live, before you set anything up."),
                [Localized.text("You can read them here, not answer them. Answering takes a server on this computer.")]
            )
        case .composer:
            (
                Localized.text("The message box"),
                Localized.text("Write, paste, attach and line up the next message while the agent is still working."),
                [
                    Localized.text("A draft stays on this device until you send it."),
                    Localized.text("A message in the queue waits for the running turn to end, however long that takes."),
                    Localized.text("What can be attached depends on the agent and its model."),
                    Localized.text("The pills over the box are yours to choose on an iPhone and an iPad, each device for itself, and one that this chat cannot use is not shown."),
                    Localized.text("An agent sees a video as pictures of its frames and the words said in it, never as moving film, so a flicker between two frames can be missed."),
                    Localized.text("An agent can read and ask another of your chats only when you name it in your message."),
                    Localized.text("Models you call into a chat answer one at a time, and after eight answers to each other they wait for you."),
                ]
            )
        case .models:
            (
                Localized.text("Models and effort"),
                Localized.text("Choose who answers and how hard it thinks."),
                [
                    Localized.text("A chat cannot change machines. A model on another machine starts a new chat, with a summary of this one."),
                    Localized.text("More effort takes longer and spends your plan faster. It does not make an answer right."),
                    Localized.text("Free now lists what OpenRouter and OpenCode Zen give away. Such a model has a limit, can stop being free any day, and whoever runs it may keep what you send."),
                ]
            )
        case .yourModel:
            (
                Localized.text("Your model"),
                Localized.text("A small AI model of your own reads what your agents did and tells it in a few words."),
                [
                    Localized.text(
                        "With Apple Intelligence it is built in. A Linux computer sets one up with one press, and older devices borrow it."),
                    Localized.text("It has to be on this device or on your own network."),
                    Localized.text("It can leave something out. What the agent wrote is always one press away."),
                ]
            )
        case .quickAsk:
            (
                Localized.text("Quick ask"),
                Localized.text("For a question that needs no project."),
                [Localized.text("One of your agents answers, so it spends your plan like any other message.")]
            )
        case .voice:
            (
                Localized.text("Dictation and calls"),
                Localized.text("Speak instead of typing."),
                [
                    Localized.text("It writes down what you say and never talks back."),
                    Localized.text("Names of files and code are often misheard. Read the words before you send them."),
                    Localized.text("A call needs a computer of yours with a strong graphics card."),
                ]
            )
        case .schedules:
            (
                Localized.text("Ask later"),
                Localized.text("Your machine asks at the time you chose, once or again and again, with this app closed."),
                [
                    Localized.text("The machine has to be on at that time. A time it slept through is asked late or marked as missed."),
                    Localized.text("Every repeat spends your plan, also when nobody reads the answer."),
                ]
            )
        case .machines:
            (
                Localized.text("Machines"),
                Localized.text("Your agents run on your own computers, and this app talks to them directly, with no company in between."),
                [
                    Localized.text("With no relay, a machine that is off, asleep or not on your network cannot be reached."),
                    Localized.text("Whoever has a machine's password can have an agent run commands on it. Share it as you would share a key."),
                ]
            )
        case .updates:
            (
                Localized.text("Updates"),
                Localized.text("See what each machine and this app run, and what is newer."),
                [Localized.text("A server restarts only when nothing is running on it, so an update can wait for hours.")]
            )
        case .files:
            (
                Localized.text("Files and changes"),
                Localized.text("Look at the project the agent works in: its files, its branch and what changed."),
                [
                    Localized.text("You can look, not edit. To change something, ask the agent or use the terminal."),
                    Localized.text("Whose a change is comes from what the chats ran. A change made by hand belongs to nobody here."),
                    Localized.text("A web page opened on an iPhone or iPad runs its scripts there. It gets the styles, pictures and data beside it, never a hidden file, and keeps nothing once you close it."),
                    Localized.text("A download on an iPhone or iPad goes on while the app is in the background. Swiping the app away in the app switcher pauses it until you open Tailscode again."),
                ]
            )
        case .terminal:
            (
                Localized.text("Terminal"),
                Localized.text("A shell on the machine the chat runs on, which goes on while the app is closed."),
                [
                    Localized.text("Commands run as you, on that machine, and nothing asks first."),
                    Localized.text("The shell ends when the machine restarts."),
                ]
            )
        case .masters:
            (
                Localized.text("Masters"),
                Localized.text("A standing role that keeps what it learned, while each of its tasks starts fresh."),
                [
                    Localized.text("A master knows its brief and its notebook, not your other chats."),
                    Localized.text("It learns nothing until you accept a note."),
                ]
            )
        case .delegate:
            (
                Localized.text("Delegate"),
                Localized.text("Small coding tasks go to cheaper models, and a check you name decides whether the work is good."),
                [
                    Localized.text("The result is only as good as that check."),
                    Localized.text("A finished patch is left uncommitted, for you to read."),
                ]
            )
        case .colosseum:
            (
                Localized.text("Colosseum and the raid"),
                Localized.text("See every working agent at once, and answer the one that waits for you."),
                [
                    Localized.text("It follows at most six running chats at a time."),
                    Localized.text("Health is the context a chat has left and a blow is a tool call. Neither says how good the work is, and the raid's boss is made up."),
                    Localized.text("In the hunt the tiger lands a blow only for a call or a turn that failed. Whom it chases in between is made up."),
                ]
            )
        case .notifications:
            (
                Localized.text("Notifications"),
                Localized.text("Know that an agent finished, failed or needs you, without watching it."),
                [
                    Localized.text("The system decides when an app that is closed may wake, so a notification can be late."),
                    Localized.text("A machine you cannot reach cannot tell you anything."),
                ]
            )
        case .widgets:
            (
                Localized.text("Widgets"),
                Localized.text("What your plans have left, without opening the app."),
                [Localized.text("The system decides how often a widget is refreshed, so its figures can be older than the app's.")]
            )
        case .usage:
            (
                Localized.text("Usage and limits"),
                Localized.text("See what your plans have left and where it went."),
                [
                    Localized.text("Money is an estimate at the makers' public prices, not a bill."),
                    Localized.text("What you use outside your machines shows only in the makers' own limits."),
                    Localized.text("A prepaid balance (DeepSeek's, OpenRouter's) is read by the machine that holds the key, shows as money rather than a bar, and an empty one stops its own models."),
                    Localized.text("A unit of your own is priced from what your servers saw, so a plan you also use elsewhere looks a little smaller than it is."),
                ]
            )
        case .journal:
            (
                JournalWords.title,
                Localized.text("One page for a day or a week of everything your agents did, on every computer: what it came to, when, in which project and in which chat."),
                [
                    Localized.text("The sentences are written by Apple Intelligence on this device, from what the changes were called. One can be wrong; press it to read the chat."),
                    Localized.text("Without Apple Intelligence the page is still counted, and has no sentences."),
                    Localized.text("It reads your computers when you open it. One that is off is named and left out."),
                    Localized.text("It goes back eight weeks."),
                ]
            )
        case .carMode:
            (
                Localized.text("Car mode"),
                Localized.text("Hear what your agents do and answer them by voice while you drive."),
                [
                    Localized.text("What could destroy work or leave the machine can be allowed only once you are parked."),
                    Localized.text("Spoken commands are understood in English only."),
                ]
            )
        case .livePreview:
            (
                Localized.text("Live preview"),
                Localized.text("Watch and touch the app your agent is building, beside the chat that builds it."),
                [
                    Localized.text("It needs a Mac of yours with Xcode."),
                    Localized.text("It is a simulator, so speed, the camera and sensors are not a real device's."),
                ]
            )
        case .studio:
            (
                StudioEntryPoint.title,
                ([
                    Localized.text(
                        "Make and change pictures and clips with models on your own computer, with no company seeing them. Any picture or clip in a chat can be brought in."
                    )
                ] + (CloudWords.isOffered ? [CloudWords.guidePurpose] : [])).joined(separator: " "),
                (CloudWords.isOffered ? CloudWords.guideLimits : []) + BriefDeviceWords.guideLimits + DeviceSetupWords.guideLimits + [
                    Localized.text("It needs a computer of yours with a strong graphics card and the models on it."),
                    Localized.text("It can set up a Linux computer with an NVIDIA card of 8 GB or more by itself. Any other computer needs a ComfyUI you installed."),
                    Localized.text("Text, hands and likenesses often come out wrong. Make several and choose."),
                    Localized.text("A clip is some seconds long, and making it can take minutes."),
                    Localized.text("A clip you bring in gives one frame to start from. Its motion and its sound stay behind."),
                ]
            )
        case .panes:
            (
                Localized.text("Panes and windows"),
                Localized.text("Several chats side by side, with a web page, a terminal or a picture beside them."),
                [Localized.text("A pane that is too small, or one too many for this device, shows a summary instead of the live chat.")]
            )
        case .keyboard:
            (
                Localized.text("Keyboard and controller"),
                Localized.text("Everything a finger or a pointer does has a key, and you can change each of them."),
                [Localized.text("A key the system keeps for itself never reaches the app.")]
            )
        case .look:
            (
                Localized.text("Look, sound and touch"),
                Localized.text("Themes, avatars, motion and sounds, so the app is yours and a change is felt."),
                [Localized.text("None of it changes how an agent works. A brighter effort level is only a brighter picture of it.")]
            )
        case .systemDoors:
            (
                Localized.text("Outside the app"),
                Localized.text("Start or find a chat from the system: its search, its share menu, shortcuts and links."),
                [Localized.text("The system shows only what the app has told it, so a brand new chat can be missing for a while.")]
            )
        case .demo:
            (
                Localized.text("Demo"),
                Localized.text("Look around before you connect a machine."),
                [Localized.text("Nothing in it is real, and nothing you send reaches an agent.")]
            )
        case .pro:
            (
                Localized.text("Tailscode Pro"),
                Localized.text("Watching your agents is free. Pro is for steering them, and it is what pays for Tailscode."),
                [
                    Localized.text("Without Pro or a day of the Pro week you can read everything and send nothing."),
                    Localized.text("It pays for this app only. Your agents' own plans are paid to their makers."),
                ]
            )
        case .feedback:
            (
                Localized.text("Reports and counts"),
                Localized.text("Say what went wrong and get an answer, and let the app count what breaks."),
                [
                    Localized.text("What goes along with a report is shown before you send it."),
                    Localized.text("The counts never hold a chat, a file or a machine's name, and one switch turns them off."),
                ]
            )
        case .extras:
            (
                Localized.text("Trophies and the clock"),
                Localized.text("A little fun beside the work, and what time it is where your people are."),
                [Localized.text("Trophies come from the same figures as your usage. They reward use, not good work.")]
            )
        }
    }
}
