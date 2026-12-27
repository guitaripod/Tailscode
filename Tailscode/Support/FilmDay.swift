#if DEBUG
    import Foundation

    /// The time of day while the app is filmed, for everything in it that counts seconds by the date. `scripts/store/film-wall.c`
    /// keeps it, where the script that films has had the app load that. Anywhere else nothing here does anything, and the
    /// time of day is the system's.
    enum FilmDay {
        private typealias Tell = @convention(c) (Double) -> Void

        /// Has it stand at this second since 1970, until it is told another.
        static func stand(at seconds: TimeInterval) { stands?(seconds) }

        /// Has it go on from what it is now, so many times slower than the system's.
        static func run(slowed times: Double) { runs?(times) }

        private static let stands = found("film_day_stands")
        private static let runs = found("film_day_runs")

        private static func found(_ name: String) -> Tell? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: Tell.self) }
        }
    }
#endif
