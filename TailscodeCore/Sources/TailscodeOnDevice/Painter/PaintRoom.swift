#if canImport(CoreAI)
    import Darwin

    /// The address space this process has left. An app on an iPhone is given little more of it than the
    /// phone has memory, and the framework, which maps a part twice over while it opens one, ends the app
    /// when it runs out. So it is asked first.
    enum PaintRoom {
        private static let slack = 500_000_000
        private static let piece = 256 << 20

        /// Whether a part with this much of weights can be opened now.
        static func opens(_ weights: Int) -> Bool {
            reserved([weights, weights, slack]) == nil
        }

        /// About how much could be mapped now.
        static var left: Int {
            (reserved([Int](repeating: piece, count: 256)) ?? 256) * piece
        }

        /// Maps every piece without touching one and gives them all back. Answers with how many there was
        /// room for, or nil when there was for all.
        private static func reserved(_ pieces: [Int]) -> Int? {
            var held: [(UnsafeMutableRawPointer, Int)] = []
            defer { for (start, size) in held { munmap(start, size) } }
            for size in pieces {
                guard let start = mmap(nil, size, PROT_NONE, MAP_ANON | MAP_PRIVATE, -1, 0), start != MAP_FAILED
                else { return held.count }
                held.append((start, size))
            }
            return nil
        }
    }
#endif
