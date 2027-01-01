import Foundation

/// Every word the setup and Ironwit's offer say, so the three clients say the same thing.
public enum YourModelSetupWords {
    public static var windowTitle: String { Localized.text("Set up your model") }

    public static var inviteTitle: String { Localized.text("Have your own model tell it") }

    public static var inviteBody: String {
        Localized.text(
            "A model you run reads the agent's notes and says what the turn is for and how it went. Nothing leaves your machines.")
    }

    public static var inviteAction: String { Localized.text("Set up…") }
    public static var inviteDismiss: String { Localized.text("Not now") }

    public static var lookingTitle: String { Localized.text("Looking for a model you run") }

    public static func lookingBody(_ machines: [String]) -> String {
        let named = machines.map(YourModelWords.inSentence)
        guard !named.isEmpty else { return YourModelWords.looking }
        return Localized.text("Asking every model server on %@.", named.joined(separator: ", "))
    }

    /// The pick page's title: the setup's own pick is ready, and one the person chose stands
    /// under the person's name for it, never under its own name twice.
    public static func pickTitle(tookDefault: Bool) -> String {
        tookDefault ? Localized.text("This one is ready") : Localized.text("Your choice")
    }

    public static func pickBody(_ candidate: YourModelCandidate) -> String {
        YourModelWords.defaultReason(candidate)
    }

    public static func use(_ candidate: YourModelCandidate) -> String {
        candidate.running == false ? Localized.text("Load and use %@", candidate.label) : Localized.text("Use %@", candidate.label)
    }

    public static var chooseAnother: String { Localized.text("Choose another") }
    public static var typeAddress: String { Localized.text("Type an address") }
    public static var lookAgain: String { YourModelWords.lookAgain }
    public static var back: String { Localized.text("Back") }
    public static var cancel: String { Localized.text("Cancel") }
    public static var done: String { Localized.text("Done") }
    public static var tryAgain: String { Localized.text("Try again") }

    public static func modelsFound(_ count: Int) -> String {
        count == 1 ? Localized.text("1 model found") : Localized.text("%lld models found", count)
    }

    public static var tooSmall: String {
        Localized.text(
            "A model this small often tells a turn wrong. A larger one reads right.")
    }

    public static var noneTitle: String { Localized.text("Bring your own model") }

    /// What the page under "Bring your own model" says: an Ollama that answered empty is not
    /// "nothing answered", and the fetch into it, on top, is the short road.
    public static func noneBody(_ state: YourModelSetup.State) -> String {
        guard state.fetchesInto == nil else {
            return Localized.text("Ollama answered but holds no model yet. Fetching one is the quickest road.")
        }
        return Localized.text(
            "None of your own was found on this device or the computers your agents run on. Any of these gets you one.")
    }

    public static var borrowTitle: String { Localized.text("From a Linux computer of yours") }

    public static var borrowBody: String {
        Localized.text(
            "Open Tailscode there, press Set it up under Your model, then look again here. It costs nothing and your words stay between your devices.")
    }

    public static var agentTitle: String { Localized.text("Let an agent set one up") }

    public static func agentBody(_ server: String) -> String {
        Localized.text(
            "Opens a new chat on %@ with the ask written out. You read it, send it, and approve each step.", server)
    }

    public static var agentAction: String { Localized.text("Open the chat") }

    public static var fetchTitle: String {
        Localized.text("Fetch %@ into Ollama", YourModelSetup.recommendedLabel)
    }

    public static var fetchBody: String {
        Localized.text(
            "Ollama is running but has no model that tells turns well. This one is about %@.",
            YourModelSetup.recommendedSize)
    }

    public static var fetchAction: String { Localized.text("Fetch it") }
    public static var fetchStarting: String { Localized.text("Starting the download…") }
    public static var fetchVerifying: String { Localized.text("Checking the download…") }
    public static var fetchDone: String { Localized.text("Fetched") }
    public static var fetchFailed: String { Localized.text("Ollama could not fetch it just now.") }
    public static var fetchUnreachable: String { Localized.text("Ollama stopped answering.") }

    public static func fetchProgress(done: Double, total: Double) -> String {
        let format = ByteCountFormatter()
        format.countStyle = .file
        return Localized.text(
            "%1$@ of %2$@", format.string(fromByteCount: Int64(done)), format.string(fromByteCount: Int64(total)))
    }

    public static var ollamaTitle: String { Localized.text("Install Ollama yourself") }

    public static var ollamaBody: String {
        Localized.text(
            "Ollama runs models on your own computer. Install it, then come back and look again: the setup fetches a model into it for you.")
    }

    public static var ollamaAction: String { Localized.text("Get Ollama") }
    public static let ollamaPage = "https://ollama.com/download"

    public static var manualTitle: String { Localized.text("A model at an address") }

    public static var manualBody: String {
        Localized.text(
            "Any OpenAI-compatible server on this device or your own network: Ollama, llama.cpp, LM Studio, vLLM, llama-swap and others.")
    }

    public static var addressLabel: String { Localized.text("Address") }
    public static let addressPlaceholder = "http://192.168.1.20:11434"
    public static var modelLabel: String { Localized.text("Model") }
    public static var modelPlaceholder: String { Localized.text("Its name, or check to list them") }
    public static var check: String { Localized.text("Check") }
    public static var checking: String { Localized.text("Asking it…") }
    public static var useThis: String { Localized.text("Use this model") }

    public static var notPrivate: String {
        Localized.text("Only an address on this device or your own network can be used, so a turn never leaves it.")
    }

    public static var nothingListed: String { Localized.text("Nothing there listed a model.") }

    public static func listed(_ count: Int) -> String {
        count == 1 ? Localized.text("It lists 1 model") : Localized.text("It lists %lld models", count)
    }

    public static var tryingTitle: String { Localized.text("Here is a turn in its words") }

    public static func asking(_ label: String, steps: Int) -> String {
        Localized.text("%1$@ is reading a turn of %2$lld steps…", label, steps)
    }

    public static func told(seconds: TimeInterval) -> String {
        Localized.text("Told in %@", YourModelWords.seconds(seconds))
    }

    public static var rulesSay: String { YourModelWords.rulesSay }
    public static var itSays: String { YourModelWords.itSays }

    public static var usesTitle: String { Localized.text("What it does for you") }
    public static var useInShort: String { NeuralGistWords.settingTitle }
    public static var useInShortBody: String { Localized.text("Ironwit opens on what a turn is for and how it went.") }
    public static var useStudio: String { YourModelWords.studioTitle }
    public static var useStudioBody: String { Localized.text("A few words in the Studio become a full picture brief.") }
    public static var useShipped: String { ShippedWords.useTitle }
    public static var useShippedBody: String { Localized.text("Finds the chat a commit came from when the clues alone cannot.") }

    public static func privacy(_ candidate: YourModelCandidate) -> String {
        YourModelWords.privacy(candidate.helper(chosenByHand: true))
    }

    public static var finish: String { Localized.text("Start using it") }

    public static func doneTitle(_ label: String) -> String {
        Localized.text("%@ is your model", label)
    }

    public static var doneBody: String {
        Localized.text("Change it any time in Settings under Your model.")
    }

    public static func failed(_ label: String) -> String {
        Localized.text("%@ did not answer with a telling. It may still be loading, or too small to follow the ask.", label)
    }

    public static var stageNames: [String] { [Localized.text("Find"), Localized.text("Try"), Localized.text("Use")] }

    /// Which of Find, Try and Use a page belongs to.
    public static func stage(_ page: YourModelSetup.Page) -> Int {
        switch page {
        case .looking, .pick, .getOne, .manual: return 0
        case .trying: return 1
        case .done: return 2
        }
    }
}
