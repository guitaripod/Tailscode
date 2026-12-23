#if DEBUG
    import Darwin
    import Foundation
    import MidgarCore
    import QuartzCore

    /// A profiler for a phone Instruments cannot reach (Xcode 27.3 lists every device offline):
    /// `TAILSCODE_SAMPLE=<microseconds>` reads the main thread's stack from a thread of its own at
    /// that interval and keeps the last ten seconds of it, and code that timed a slow stretch asks
    /// for the stretch by its start (``report(_:since:every:)``); `TAILSCODE_SAMPLE_WINDOW=<s>`
    /// also tells every stretch of that many seconds. A report names where the stretch spent its
    /// samples by the innermost app function on each stack, which is the one a change can reach,
    /// by the last few app calls that led there, and by app function inclusive. System frames are
    /// named only as leaves: the phone's shared cache keeps no local symbols.
    /// `TAILSCODE_SAMPLE_RAW=<prefix>` also writes the stacks of every stretch whose label begins
    /// with it to `Library/Logs/sample-<label>.txt`, one a line from the innermost frame out, each frame as
    /// its library's path and the offset into it, for `scripts/name-samples.py` to name from the
    /// symbols Xcode copied off the phone. No other stretch is told then: naming the five seconds
    /// after launch alone takes an iPhone XS longer than most walks last.
    /// `TAILSCODE_SAMPLE_THREAD=<name>` reads the thread of that name instead, from when it starts,
    /// and only while it runs on a processor; `*` reads every thread there is, and says first whose
    /// the samples were and which libraries a stack with no app function in it ran through.
    ///
    /// Reading a thread's stack means stopping it, and a stopped thread can hold any lock, the
    /// allocator's among them, so nothing between `thread_suspend` and `thread_resume` allocates or
    /// locks: the registers and the frame chain go into memory set aside at start, and the stacks
    /// are named and written on a queue of their own, away from the thread being measured.
    final class MainSampler: @unchecked Sendable {
        nonisolated(unsafe) private(set) static var shared: MainSampler?

        private static let depth = 96
        private static let capacity = 10_000
        private static let pointerMask: UInt = 0x0000_000F_FFFF_FFFF

        private var thread: thread_act_t
        private var low: UInt
        private var high: UInt
        /// The thread to read in place of the main one, by its name.
        private let wanted: String?
        /// What the labels of the stretches whose stacks are written out begin with, where that was asked.
        private let raw = ProcessInfo.processInfo.environment["TAILSCODE_SAMPLE_RAW"]
        private let deepest = MainSampler.depth
        private let mask = MainSampler.pointerMask
        private let interval: useconds_t
        private let frames: UnsafeMutablePointer<UInt>
        private let depths: UnsafeMutablePointer<Int>
        private let stamps: UnsafeMutablePointer<UInt64>
        private let owners: UnsafeMutablePointer<thread_act_t>
        private var ownerNames: [thread_act_t: String] = [:]
        private let scratch: UnsafeMutablePointer<UInt>
        private let ticksPerSecond: Double
        private let appImage: String
        private let lock = NSLock()
        private var written = 0
        private let namer = DispatchQueue(label: "tailscode.sampler.names", qos: .utility)
        private var names: [UInt: Frame] = [:]
        /// What each function is called, by where it starts.
        private var functions: [UInt: String] = [:]
        private var gathered: [String: (reports: Int, spanned: Double, stacks: [[UInt]])] = [:]

        /// Starts sampling the calling thread, which must be the main one, when the launch asks.
        @MainActor
        static func startIfAsked() {
            guard shared == nil,
                let micros = ProcessInfo.processInfo.environment["TAILSCODE_SAMPLE"]
                    .flatMap(UInt32.init), micros >= 200
            else { return }
            #if arch(arm64)
                let sampler = MainSampler(interval: micros)
                shared = sampler
                sampler.begin()
                MidgarLog.notice("sampler: \(sampler.wanted ?? "main") thread every \(micros) us", category: .performance)
                let started = CACurrentMediaTime()
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    sampler.report("the first five seconds", since: started)
                }
                if let window = ProcessInfo.processInfo.environment["TAILSCODE_SAMPLE_WINDOW"]
                    .flatMap(Double.init), window >= 1
                {
                    sampler.tellEvery(window)
                }
            #endif
        }

        private init(interval: UInt32) {
            self.interval = interval
            wanted = ProcessInfo.processInfo.environment["TAILSCODE_SAMPLE_THREAD"]
            thread = mach_thread_self()
            let main = pthread_self()
            high = UInt(bitPattern: pthread_get_stackaddr_np(main))
            low = high - UInt(pthread_get_stacksize_np(main))
            frames = .allocate(capacity: Self.capacity * Self.depth)
            depths = .allocate(capacity: Self.capacity)
            depths.initialize(repeating: 0, count: Self.capacity)
            stamps = .allocate(capacity: Self.capacity)
            stamps.initialize(repeating: 0, count: Self.capacity)
            owners = .allocate(capacity: Self.capacity)
            owners.initialize(repeating: 0, count: Self.capacity)
            scratch = .allocate(capacity: Self.depth)
            var base = mach_timebase_info_data_t()
            mach_timebase_info(&base)
            ticksPerSecond = 1_000_000_000 * Double(base.denom) / Double(base.numer)
            appImage = (Bundle.main.executablePath as NSString?)?.lastPathComponent ?? "Tailscode"
        }

        /// Writes where the main thread spent each stretch of `seconds`, whatever it was doing, for
        /// a bench whose cost is spread over a stretch rather than gathered in one slow pass.
        private func tellEvery(_ seconds: Double) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in
                report("the last \(Int(seconds)) s", since: CACurrentMediaTime() - seconds)
                tellEvery(seconds)
            }
        }

        private func begin() {
            let worker = Thread { [self] in loop() }
            worker.name = "tailscode.sampler"
            worker.qualityOfService = .userInteractive
            worker.start()
        }

        #if arch(arm64)
            private func loop() {
                var state = arm_thread_state64_t()
                let words = mach_msg_type_number_t(
                    MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
                while let wanted, wanted != "*", !find(wanted) { usleep(100_000) }
                while true {
                    usleep(interval)
                    guard wanted != "*" else {
                        everyThread { sample(&state, words) }
                        continue
                    }
                    guard wanted == nil || isRunning() else { continue }
                    sample(&state, words)
                }
            }

            private func sample(_ state: inout arm_thread_state64_t, _ words: mach_msg_type_number_t) {
                var count = words
                guard thread_suspend(thread) == KERN_SUCCESS else { return }
                let read = withUnsafeMutablePointer(to: &state) {
                    $0.withMemoryRebound(to: natural_t.self, capacity: Int(words)) {
                        thread_get_state(thread, ARM_THREAD_STATE64, $0, &count)
                    }
                }
                let taken = read == KERN_SUCCESS ? walk(pc: UInt(state.__pc), fp: UInt(state.__fp)) : 0
                thread_resume(thread)
                guard taken > 0 else { return }
                keep(taken)
            }

            /// Turns to each thread that is on a processor now, all but this one, and does `body` for it.
            private func everyThread(_ body: () -> Void) {
                var list: thread_act_array_t?
                var count: mach_msg_type_number_t = 0
                guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return }
                defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: list), vm_size_t(count) * vm_size_t(MemoryLayout<thread_t>.stride)) }
                let own = pthread_mach_thread_np(pthread_self())
                for index in 0..<Int(count) {
                    defer { mach_port_deallocate(mach_task_self_, list[index]) }
                    thread = list[index]
                    guard thread != own, isRunning(), let known = pthread_from_mach_thread_np(thread) else { continue }
                    high = UInt(bitPattern: pthread_get_stackaddr_np(known))
                    low = high - UInt(pthread_get_stacksize_np(known))
                    if ownerNames[thread] == nil {
                        var letters = [CChar](repeating: 0, count: 64)
                        pthread_getname_np(known, &letters, letters.count)
                        let name = String(cString: letters)
                        lock.withLock { ownerNames[thread] = name.isEmpty ? "#\(thread)" : name }
                    }
                    body()
                }
            }

            /// Turns to the thread called `name`, once there is one.
            private func find(_ name: String) -> Bool {
                var list: thread_act_array_t?
                var count: mach_msg_type_number_t = 0
                guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return false }
                defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: list), vm_size_t(count) * vm_size_t(MemoryLayout<thread_t>.stride)) }
                var isFound = false
                for index in 0..<Int(count) {
                    var letters = [CChar](repeating: 0, count: 64)
                    guard !isFound, let known = pthread_from_mach_thread_np(list[index]),
                        pthread_getname_np(known, &letters, letters.count) == 0, String(cString: letters) == name
                    else {
                        mach_port_deallocate(mach_task_self_, list[index])
                        continue
                    }
                    thread = list[index]
                    high = UInt(bitPattern: pthread_get_stackaddr_np(known))
                    low = high - UInt(pthread_get_stacksize_np(known))
                    isFound = true
                }
                return isFound
            }

            private func isRunning() -> Bool {
                var info = thread_basic_info()
                var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
                let known = withUnsafeMutablePointer(to: &info) { pointer in
                    pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                        thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
                    }
                }
                return known == KERN_SUCCESS && info.run_state == TH_STATE_RUNNING
            }
        #else
            private func loop() {}
        #endif

        /// Follows the frame records from the stopped thread's frame pointer, each one the caller's
        /// frame pointer and the address it returns to, for as long as they stay inside its stack.
        private func walk(pc: UInt, fp start: UInt) -> Int {
            scratch[0] = pc & mask
            var taken = 1
            var fp = start
            while taken < deepest, fp >= low, fp + 16 <= high, fp & 7 == 0 {
                guard let record = UnsafePointer<UInt>(bitPattern: fp) else { break }
                let caller = record[1] & mask
                guard caller != 0 else { break }
                scratch[taken] = caller
                taken += 1
                let next = record[0]
                guard next > fp else { break }
                fp = next
            }
            return taken
        }

        private func keep(_ taken: Int) {
            lock.lock()
            let slot = written % Self.capacity
            (frames + slot * Self.depth).update(from: scratch, count: taken)
            depths[slot] = taken
            stamps[slot] = mach_absolute_time()
            owners[slot] = thread
            written += 1
            lock.unlock()
        }

        /// Writes where the main thread spent the stretch that began at `start` (a
        /// `CACurrentMediaTime` reading) and ends now. A stretch too short to say much on its own
        /// is gathered under its label and told once `every` of them have come in. Its stacks are taken
        /// out at once, since naming what was asked for before can take longer than they are kept.
        func report(_ label: String, since start: CFTimeInterval, every: Int = 1) {
            if let raw, !label.hasPrefix(raw) { return }
            let from = UInt64(max(0, start) * ticksPerSecond)
            let until = mach_absolute_time()
            let spanned = Double(until - min(from, until)) / ticksPerSecond
            let (stacks, whose) = taken(from: from, until: until)
            namer.async { [self] in
                if wanted == "*" { MidgarLog.notice("sample threads \(whose.sorted { $0.value > $1.value }.prefix(14).map { "\($0.key) \($0.value)" })", category: .performance) }
                var batch = gathered[label] ?? (0, 0, [])
                batch.reports += 1
                batch.spanned += spanned
                batch.stacks += stacks
                guard batch.reports >= every else {
                    gathered[label] = batch
                    return
                }
                gathered[label] = nil
                tell(label, batch)
            }
        }

        /// The stacks read between two moments, and how many each thread had where all of them are read.
        private func taken(from: UInt64, until: UInt64) -> (stacks: [[UInt]], whose: [String: Int]) {
            var stacks: [[UInt]] = []
            var whose: [String: Int] = [:]
            lock.lock()
            defer { lock.unlock() }
            for index in max(0, written - Self.capacity)..<written {
                let slot = index % Self.capacity
                guard stamps[slot] >= from, stamps[slot] <= until else { continue }
                stacks.append(Array(UnsafeBufferPointer(start: frames + slot * Self.depth, count: depths[slot])))
                if wanted == "*" { whose[ownerNames[owners[slot]] ?? "?", default: 0] += 1 }
            }
            return (stacks, whose)
        }

        private struct Frame {
            let symbol: String
            let image: String
            let isApp: Bool
        }

        private func tell(_ label: String, _ batch: (reports: Int, spanned: Double, stacks: [[UInt]])) {
            let stacks = batch.stacks.filter { !isIdle($0) }
            let idle = batch.stacks.count - stacks.count
            guard stacks.count >= 3 else { return }
            if raw != nil { keep(stacks, label) }
            var inclusive: [String: Int] = [:]
            var leaf: [String: Int] = [:]
            var own: [String: Int] = [:]
            var paths: [String: Int] = [:]
            for stack in stacks {
                var seen = Set<String>()
                var chain: [String] = []
                for (depth, address) in stack.enumerated() {
                    let frame = name(address, isReturn: depth > 0)
                    if depth == 0 { leaf[frame.isApp ? frame.symbol : "\(frame.symbol) · \(frame.image)", default: 0] += 1 }
                    guard frame.isApp else { continue }
                    if chain.last != frame.symbol { chain.append(frame.symbol) }
                    if seen.insert(frame.symbol).inserted { inclusive[frame.symbol, default: 0] += 1 }
                }
                if let innermost = chain.first {
                    own[innermost, default: 0] += 1
                    paths[chain.prefix(4).reversed().joined(separator: " › "), default: 0] += 1
                } else {
                    own["(no app frame)", default: 0] += 1
                    if wanted == "*" { paths["(system) " + libraries(stack), default: 0] += 1 }
                }
            }
            let total = Double(stacks.count)
            func lines(_ counts: [String: Int], _ kind: String, _ limit: Int, skipEverywhere: Bool) -> [String] {
                counts.filter { !skipEverywhere || Double($0.value) / total < 0.97 }
                    .sorted { $0.value > $1.value }
                    .prefix(limit)
                    .map { key, count in "  \(kind) \(String(format: "%5.1f%%", Double(count) / total * 100)) \(key)" }
            }
            var out = [
                "sample \(label): \(stacks.count) busy samples (\(idle) idle) in \(batch.reports) stretch(es), \(Int((batch.spanned * 1000).rounded())) ms"
            ]
            out += lines(own, "own ", 20, skipEverywhere: false)
            out += lines(paths, "path", 20, skipEverywhere: false)
            out += lines(inclusive, "incl", 30, skipEverywhere: true)
            out += lines(leaf, "leaf", 8, skipEverywhere: false)
            MidgarLog.notice(out.joined(separator: "\n"), category: .performance)
        }

        private func keep(_ stacks: [[UInt]], _ label: String) {
            let lines = stacks.map { stack in
                stack.enumerated().map { depth, address in
                    var info = Dl_info()
                    let probe = depth > 0 ? address &- 1 : address
                    guard dladdr(UnsafeRawPointer(bitPattern: probe), &info) != 0, let path = info.dli_fname
                    else { return "?+0" }
                    let offset = probe - UInt(bitPattern: info.dli_fbase)
                    return "\(String(cString: path))+\(String(offset, radix: 16))"
                }.joined(separator: "\t")
            }
            let folder = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Logs")
            let name = "sample-\(label.replacingOccurrences(of: " ", with: "-")).txt"
            try? lines.joined(separator: "\n").write(
                to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }

        /// The libraries `stack` runs through, outermost first, each once in a row.
        private func libraries(_ stack: [UInt]) -> String {
            stack.reversed().reduce(into: [String]()) { names, address in
                let image = name(address, isReturn: true).image
                if names.last != image { names.append(image) }
            }.joined(separator: " › ")
        }

        /// A main thread waiting for its run loop's next event: a stack that ends in a Mach receive
        /// with no app frame under `main`. A receive an app function is waiting in (a synchronous
        /// call to another process) is the app's time and counts.
        private func isIdle(_ stack: [UInt]) -> Bool {
            guard let leaf = stack.first, name(leaf, isReturn: false).symbol.hasPrefix("mach_msg") else {
                return false
            }
            return !stack.dropFirst().enumerated().contains { depth, address in
                let frame = name(address, isReturn: true)
                return frame.isApp && frame.symbol != "main"
            }
        }

        /// The function an address lies in, from the image's own symbol table. An app frame is named
        /// in full; a system frame in the shared cache only has its exported symbols on the phone,
        /// so one far from its nearest symbol is named by its image and offset.
        private func name(_ address: UInt, isReturn: Bool) -> Frame {
            if let known = names[address] { return known }
            let probe = isReturn ? address &- 1 : address
            var info = Dl_info()
            let frame: Frame
            if dladdr(UnsafeRawPointer(bitPattern: probe), &info) != 0 {
                let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
                let base = UInt(bitPattern: info.dli_fbase)
                let start = UInt(bitPattern: info.dli_saddr)
                let raw = info.dli_sname.map { String(cString: $0) } ?? ""
                let isApp = image == appImage
                let near = start != 0 && probe >= start && probe - start < 0x8000
                let symbol = near && !raw.isEmpty ? called(raw, at: start) : "\(image)+0x\(String(probe - base, radix: 16))"
                frame = Frame(symbol: symbol, image: image, isApp: isApp)
            } else {
                frame = Frame(symbol: "0x\(String(probe, radix: 16))", image: "?", isApp: false)
            }
            names[address] = frame
            return frame
        }

        /// The name a function that starts at `start` is told by, worked out once for all the addresses in it.
        private func called(_ raw: String, at start: UInt) -> String {
            if let known = functions[start] { return known }
            let name = Self.shortened(Self.demangled(raw))
            functions[start] = name
            return name
        }

        private static func demangled(_ symbol: String) -> String {
            let mangled = symbol.hasPrefix("_$s") ? String(symbol.dropFirst()) : symbol
            guard mangled.hasPrefix("$s") else { return symbol }
            return mangled.withCString { pointer -> String in
                guard let made = swiftDemangle(pointer, strlen(pointer), nil, nil, 0) else { return symbol }
                defer { free(made) }
                return String(cString: made)
            }
        }

        /// A demangled name without its parameter lists, result types, module prefixes and the
        /// thunks and specializations the optimizer wraps a function in, so the samples of one
        /// function count as one and a report line stays readable.
        private static func shortened(_ name: String) -> String {
            var text = name
            var isResumption = false
            if let resume = text.range(
                of: #"^\(\d+\) (suspend resume|await resume) partial function for "#, options: .regularExpression)
            {
                text.removeSubrange(resume)
                isResumption = true
            }
            text = text.replacingOccurrences(
                of: #"\(([A-Za-z_][A-Za-z0-9_]*) in _[0-9A-F]+\)"#, with: "$1", options: .regularExpression)
            text = text.replacingOccurrences(
                of: #"\(extension in [^)]*\):"#, with: "", options: .regularExpression)
            for wrapper in ["function signature specialization", "generic specialization", "specialized"]
            where text.hasPrefix(wrapper) {
                if let of = text.range(of: "> of ") { text = String(text[of.upperBound...]) }
            }
            for prefix in [
                "partial apply forwarder for ", "merged ", "@objc ", "reabstraction thunk helper from ",
                "outlined copy of ", "outlined destroy of ", "protocol witness for ",
            ] where text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count))
            }
            var out = ""
            var depth = 0
            for character in text {
                if character == "(" {
                    if depth == 0 { out.append("()") }
                    depth += 1
                } else if character == ")" {
                    depth = max(0, depth - 1)
                } else if depth == 0 {
                    out.append(character)
                }
            }
            for prefix in ["Tailscode.", "TailscodeCore.", "CodingAgentKit.", "CodingAgentKitApple.", "AgentCore.", "MidgarCore.", "MidgarUI."] {
                out = out.replacingOccurrences(of: prefix, with: "")
            }
            out = out.replacingOccurrences(of: #" -> [^ ]+"#, with: "", options: .regularExpression)
            out = out.replacingOccurrences(of: "@Swift.MainActor ", with: "")
            out = out.replacingOccurrences(of: "@Sendable ", with: "")
            if let colon = out.range(of: " : ") { out = String(out[..<colon.lowerBound]) }
            if isResumption { out = "async " + out }
            return out.count > 120 ? String(out.prefix(120)) + "…" : out
        }
    }

    @_silgen_name("swift_demangle")
    private func swiftDemangle(
        _ mangled: UnsafePointer<CChar>?, _ length: Int, _ output: UnsafeMutablePointer<CChar>?,
        _ outputSize: UnsafeMutablePointer<Int>?, _ flags: UInt32
    ) -> UnsafeMutablePointer<CChar>?
#endif
