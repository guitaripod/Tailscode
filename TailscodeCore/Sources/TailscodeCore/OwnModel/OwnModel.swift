import Foundation

/// Tailscode's own model: a small one the app sets up by itself on a computer that has no model inside it, so
/// nobody has to know what a model server is to have their turns told. Apple's devices have one built in, which
/// is asked first there (`DeviceLead`); this is the same thing for a Linux computer, which can also lend it to
/// an older iPhone or iPad over the person's own network.
///
/// It is one size for everybody. Asked about forty of the longest real turns with the log cut into parts for it
/// (`SmallModel`), a model of two billion parameters told every one of them, as one twice its size did, and it
/// answers at a usable pace on a processor alone.
public enum OwnModel {
    /// What the server calls it, which is how every copy of the app knows it on any machine.
    public static let alias = "tailscode"
    public static let port = 8465
    public static let address = "http://127.0.0.1:\(port)"
    public static var name: String { Localized.text("Tailscode's model") }
    /// What it is underneath, for whoever wants to know.
    public static let origin = "Qwen3.5 2B"
    static let parameters = 1.9

    /// Whether a filed model is this one, wherever it runs.
    public static func isOwn(_ helper: ImageGenHelper?) -> Bool { helper?.model == alias }

    /// Whether it is the one on this very computer, whose work this computer feels.
    static func isHere(_ helper: ImageGenHelper) -> Bool { isOwn(helper) && PlainModel.isHere(helper.address) }

    /// The longest a telling may take on this computer without a rest after it.
    static let shortWork: TimeInterval = 3

    /// How many characters of a turn's log a filed model is shown at most.
    static func logBudget(for helper: ImageGenHelper) -> Int {
        #if os(Linux)
            if isHere(helper) { return OwnModelDesk.shared.logBudget }
        #endif
        return NeuralGistAsk.logBudget
    }

    /// The model as a list shows it. Its server answers for it whether or not it is in memory, and wakes it by
    /// itself, so it always counts as running.
    static func candidate(
        at address: String = OwnModel.address, on machine: String = YourModelWords.thisDevice
    ) -> YourModelCandidate {
        YourModelCandidate(
            address: address, model: alias, name: name, detail: origin, parameters: parameters, running: true,
            machine: machine)
    }
}

/// One published file, pinned by what is in it: a download that is not exactly this is never opened.
struct OwnModelFile: Sendable, Equatable {
    let name: String
    let url: URL
    let bytes: Int64
    let sha256: String
}

/// What is set up: the engine that runs the model and the model itself. Another release is another pair of
/// pins here and nothing else, and a copy that has the old pair keeps it until the person updates.
struct OwnModelRelease: Sendable, Equatable {
    let version: String
    let engine: OwnModelFile
    let model: OwnModelFile

    var bytes: Int64 { engine.bytes + model.bytes }

    private static let engineTag = "b13879"

    /// The engine for a processor, nil where none is published for it.
    private static func engine(for machine: String) -> OwnModelFile? {
        let found: (name: String, bytes: Int64, sha256: String)? =
            switch machine {
            case "x86_64":
                (
                    "llama-\(engineTag)-bin-ubuntu-vulkan-x64.tar.gz", 33_153_979,
                    "6e0a515eb886c8d7c5d4912af9b459bba7d90ae0692e2bf1ca059df1adde50fa"
                )
            case "aarch64", "arm64":
                (
                    "llama-\(engineTag)-bin-ubuntu-vulkan-arm64.tar.gz", 28_568_927,
                    "572673d1bcd7d20229bd41f73bcd1058ac69ed0303b3ef6003a80397b3d7fb7a"
                )
            default: nil
            }
        guard let found, let url = URL(
            string: "https://github.com/ggml-org/llama.cpp/releases/download/\(engineTag)/\(found.name)")
        else { return nil }
        return OwnModelFile(name: found.name, url: url, bytes: found.bytes, sha256: found.sha256)
    }

    static func current(for machine: String) -> OwnModelRelease? {
        let revision = "f6d5376be1edb4d416d56da11e5397a961aca8ae"
        let name = "Qwen3.5-2B-Q4_K_M.gguf"
        guard let engine = engine(for: machine),
            let url = URL(string: "https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/\(revision)/\(name)")
        else { return nil }
        return OwnModelRelease(
            version: "1", engine: engine,
            model: OwnModelFile(
                name: name, url: url, bytes: 1_280_835_840,
                sha256: "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223"))
    }
}
