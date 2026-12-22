/// How a controller finds its way about the Colosseum.
public enum PadArena {
    /// Where the ring begins: on what an agent asks there, or else on the first of the agents.
    public static func home(of controls: [ColosseumControl]) -> ColosseumControl? {
        controls.first { $0.kind == .approve || $0.kind == .answer } ?? controls.first { $0.kind == .agent }
    }
}
