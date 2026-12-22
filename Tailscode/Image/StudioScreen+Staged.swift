#if DEBUG
    import TailscodeCore
    import UIKit

    extension StudioScreen {
        private static var walked: Set<String> = []

        /// Takes the steps the environment names under `variable`, one every two seconds: a key of the
        /// studio's, or anything else `other` knows. A run that only takes photographs gets everywhere
        /// a finger would.
        func walk(_ variable: String, _ other: @escaping (String) -> Void) {
            guard Self.walked.insert(variable).inserted else { return }
            let named = ProcessInfo.processInfo.environment[variable] ?? ""
            for (index, step) in named.split(separator: ",").map(String.init).enumerated() {
                after(2 + Double(index) * 2) {
                    if let key = StudioKey(rawValue: step) { $0.perform(key) } else { other(step) }
                }
            }
        }

        func after(_ seconds: Double, _ step: @escaping (StudioScreen) -> Void) {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard let self else { return }
                step(self)
            }
        }
    }
#endif
