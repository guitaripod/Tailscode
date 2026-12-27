import Darwin
import MidgarMediaUI
import Testing
import UIKit

@testable import Tailscode

/// A Studio that is closed takes all of itself along, the thread that drew its light above all.
@MainActor
@Suite(.serialized) struct StudioDepartureTests {
    /// How many threads of this app draw a portal right now.
    private static func drawingThreads() -> Int {
        var threads: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &threads, &count) == KERN_SUCCESS, let threads else { return 0 }
        defer {
            for index in 0..<Int(count) { mach_port_deallocate(mach_task_self_, threads[index]) }
            let size = vm_size_t(Int(count) * MemoryLayout<thread_act_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threads)), size)
        }
        return (0..<Int(count)).count { index in
            guard let thread = pthread_from_mach_thread_np(threads[index]) else { return false }
            var name = [CChar](repeating: 0, count: 64)
            pthread_getname_np(thread, &name, name.count)
            return strcmp(name, "portal") == 0
        }
    }

    private static func settles(_ isSo: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if isSo() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return isSo()
    }

    private static func window() -> UIWindow {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: .zero)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        return window
    }

    @Test func aStageThatIsGoneLeavesNobodyDrawing() async {
        let before = Self.drawingThreads()
        var window: UIWindow? = Self.window()
        window?.isHidden = false
        var stage: MediaStageView? = MediaStageView(look: .studio, furniture: StudioStageColumn())
        stage?.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        weak var left = stage
        if let stage { window?.addSubview(stage) }
        window?.layoutIfNeeded()
        #expect(await Self.settles { Self.drawingThreads() == before + 1 })
        stage?.removeFromSuperview()
        stage = nil
        window = nil
        #expect(await Self.settles { left == nil && Self.drawingThreads() == before })
    }

    @Test(arguments: [true, false]) func aStudioThatIsClosedIsGone(isImages: Bool) async {
        let before = Self.drawingThreads()
        var window: UIWindow? = Self.window()
        var studio: UIViewController? = isImages ? ImageStudioViewController() : VideoForgeViewController()
        weak var left = studio
        window?.rootViewController = studio
        window?.isHidden = false
        window?.layoutIfNeeded()
        #expect(await Self.settles { Self.drawingThreads() == before + 1 })
        window?.rootViewController = nil
        studio = nil
        window?.isHidden = true
        window = nil
        #expect(await Self.settles { left == nil && Self.drawingThreads() == before })
    }
}
