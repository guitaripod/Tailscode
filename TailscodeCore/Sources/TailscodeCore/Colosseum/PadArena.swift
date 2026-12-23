/// How a controller finds its way about the Colosseum.
public enum PadArena {
    /// What its buttons mean in a room.
    public static func context(of room: ColosseumRoom) -> PadContext { room == .raid ? .raid : .colosseum }

    /// What there is to do in a room whatever the ring is on: go over to the other one, and in the raid call the
    /// army on and put the view back.
    public static func can(in room: ColosseumRoom) -> Set<PadAction> { room == .raid ? [.previous, .next, .rally, .resetView] : [.previous, .next] }

    /// Where the ring begins: on what an agent asks there, or else on the first of the agents.
    public static func home(of controls: [ColosseumControl]) -> ColosseumControl? {
        controls.first { $0.kind == .approve || $0.kind == .answer } ?? controls.first { $0.kind == .agent }
    }
}
