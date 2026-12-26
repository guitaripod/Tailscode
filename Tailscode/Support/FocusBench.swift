#if DEBUG
    import MidgarCore
    import UIKit

    /// Times a message box from the finger to the keyboard: `TAILSCODE_FOCUS_BENCH=tap` listens to real taps and
    /// `=<rounds>` writes in the box by itself that many times, four seconds after it is on screen, with every other
    /// round in a bare text view under `TAILSCODE_FOCUS_BARE=1`, which is the least iOS takes.
    /// `TAILSCODE_KEYBOARD_LOAD=cold` leaves the keyboard for the first tap to load, and `=ahead` has it
    /// loaded on a simulator too (`KeyboardWarmth`). Each time is one
    /// `FOCUS_BENCH` line, every moment in milliseconds since the box was asked: when the finger came down and
    /// lifted, when the row of levels was ready, the box had begun and its screen had answered, the keyboard set
    /// out, the first frame after it was shown, and the longest any frame waited until the keyboard stood.
    @MainActor
    final class FocusBench: NSObject, UIGestureRecognizerDelegate {
        private static var shared: FocusBench?

        private let rounds: Int?
        private weak var field: UITextView?
        private var place = ""
        private var asked: CFTimeInterval = 0
        private var marks: [(name: String, at: CFTimeInterval)] = []
        private var down: CFTimeInterval = 0, up: CFTimeInterval = 0
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0, worst: CFTimeInterval = 0
        private var sawFrame = false
        private var isRunning = false

        /// Times `field` from now on, where the launch asks for it.
        static func watch(_ field: UITextView, in place: String) {
            guard let wanted = ProcessInfo.processInfo.environment["TAILSCODE_FOCUS_BENCH"], let window = field.window else { return }
            let bench = shared ?? FocusBench(rounds: Int(wanted))
            shared = bench
            bench.field = field
            bench.place = place
            if window.gestureRecognizers?.contains(where: { $0.delegate === bench }) != true { bench.listen(to: window) }
            bench.run()
        }

        static func mark(_ name: String) { shared?.mark(name) }

        private init(rounds: Int?) {
            self.rounds = rounds
            super.init()
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(rises), name: UIResponder.keyboardWillShowNotification, object: nil)
            center.addObserver(self, selector: #selector(stands), name: UIResponder.keyboardDidShowNotification, object: nil)
        }

        private func listen(to window: UIWindow) {
            let ear = TouchEar(target: nil, action: nil)
            ear.onDown = { [weak self] in self?.down = $0 }
            ear.onUp = { [weak self] in self?.up = $0 }
            ear.cancelsTouchesInView = false
            ear.delaysTouchesEnded = false
            ear.delegate = self
            window.addGestureRecognizer(ear)
        }

        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        private func run() {
            guard let rounds, !isRunning else { return }
            isRunning = true
            Task {
                try? await Task.sleep(for: .seconds(4))
                let bare = UITextView(frame: CGRect(x: 0, y: 200, width: 200, height: 40))
                let wantsBare = ProcessInfo.processInfo.environment["TAILSCODE_FOCUS_BARE"] != nil
                if wantsBare { field?.window?.addSubview(bare) }
                let own = field
                for round in 0..<rounds {
                    let isBare = wantsBare && round % 2 == 1
                    let field = isBare ? bare : own
                    start()
                    if isBare { mark("bare") }
                    _ = field?.becomeFirstResponder()
                    mark("became")
                    try? await Task.sleep(for: .seconds(1.4))
                    field?.resignFirstResponder()
                    try? await Task.sleep(for: .seconds(1.2))
                }
                MidgarLog.info("FOCUS_BENCH done", category: .performance)
            }
        }

        private func start() {
            asked = CACurrentMediaTime()
            marks = []
            worst = 0
            sawFrame = false
            last = asked
            link?.invalidate()
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = MidgarFrameRate.motion.range()
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func mark(_ name: String) {
            if name == "asked", rounds == nil { return start() }
            guard link != nil else { return }
            marks.append((name, CACurrentMediaTime()))
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            worst = max(worst, now - last)
            last = now
            guard !sawFrame, marks.contains(where: { $0.name == "rises" }) else { return }
            sawFrame = true
            mark("frame")
        }

        @objc private func rises() {
            mark("rises")
        }

        @objc private func stands() {
            guard let link else { return }
            mark("stands")
            link.invalidate()
            self.link = nil
            let told = marks.map { "\($0.name)=\(Self.ms($0.at - asked))" }.joined(separator: " ")
            let finger = rounds == nil ? "down=\(Self.ms(down - asked)) up=\(Self.ms(up - asked)) " : ""
            MidgarLog.info("FOCUS_BENCH place=\(place) \(finger)\(told) worst=\(Self.ms(worst))", category: .performance)
            MainSampler.shared?.report("focus \(place)", since: asked)
        }

        private static func ms(_ seconds: CFTimeInterval) -> String { String(format: "%.1f", seconds * 1000) }
    }

    /// Hears when a finger comes down and lifts, and never recognizes anything.
    private final class TouchEar: UIGestureRecognizer {
        var onDown: ((CFTimeInterval) -> Void)?
        var onUp: ((CFTimeInterval) -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { touches.first.map { onDown?($0.timestamp) } }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            touches.first.map { onUp?($0.timestamp) }
            state = .failed
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    }
#endif
