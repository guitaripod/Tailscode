#if DEBUG
    import Foundation

    /// Stands in for the model inside a device where a staged turn is filmed or photographed. A simulator runs on the
    /// model of the Mac under it, which may not be there, and then the page never gets past the agent's own words.
    ///
    /// What it answers is what Apple Intelligence on an iPad answered about the same turn, kept in the folder's
    /// `turn.json` (`PictureWorkScript`). It answers only for that turn: an ask about any other number of scenes gets nothing.
    public struct PictureStoryStage: PictureSceneModel {
        public let name: String
        public let place: String
        private let told: PictureWorkScript.Told
        private let thinking: Duration

        /// - Parameter thinking: how long it reads before it answers, at the pace the screen is filmed at.
        public init(_ told: PictureWorkScript.Told, name: String, place: String, thinking: Duration) {
            self.told = told
            self.name = name
            self.place = place
            self.thinking = thinking
        }

        public var isAvailable: Bool { true }
        public var mayTell: Bool { true }
        public var isWarm: Bool { false }
        public var needsRest: Bool { false }

        public func tell(
            fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?
        ) async -> (ask: NeuralGistAsk, text: String)? { nil }

        public func direct(
            fitting make: @escaping @Sendable (Int) -> PictureStoryAsk?
        ) async -> (ask: PictureStoryAsk, text: String)? {
            guard let ask = make(PictureStoryAsk.saidLimits[0]), ask.parts.count == told.stages.count,
                let text = try? JSONEncoder().encode(told)
            else { return nil }
            try? await Task.sleep(for: thinking)
            return Task.isCancelled ? nil : (ask, String(decoding: text, as: UTF8.self))
        }
    }
#endif
