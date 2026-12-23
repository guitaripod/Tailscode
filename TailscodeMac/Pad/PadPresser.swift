import AppKit
import TailscodeCore

/// Presses things the way a pointer does it.
@MainActor
enum PadPresser {
    /// Events the pad makes carry this number, so nothing takes them for a hand on the mouse.
    static let mark = 0x7061

    static func press(_ thing: PadThing, in window: NSWindow) {
        switch thing.kind {
        case .control(let button as ColosseumButton):
            button.padDown()
            button.padUp(isCut: false)
        case .control(let control): control.performClick(nil)
        case .click, .row: post([.leftMouseDown, .leftMouseUp], at: thing.spot, in: window)
        case .segment(let control, let index): choose(index, of: control)
        case .link(let text, let link, let at): text.clicked(onLink: link, at: at)
        case .text, .focus: window.makeFirstResponder(thing.view)
        case .turn: break
        }
    }

    /// Opens whatever a secondary click on it opens.
    static func openMenu(of thing: PadThing, in window: NSWindow) { post([.rightMouseDown, .rightMouseUp], at: thing.spot, in: window) }

    /// Whether a secondary click on it opens anything, as far as can be told without making one.
    static func hasMenu(_ thing: PadThing) -> Bool {
        var view: NSView? = thing.view
        while let here = view, !(here is NSScrollView), !String(describing: type(of: here)).contains("Toolbar") {
            if here.menu != nil || opensMenus(here) { return true }
            view = here.superview
        }
        return false
    }

    private static var openers: [ObjectIdentifier: Bool] = [:]

    private static func opensMenus(_ view: NSView) -> Bool {
        let kind = ObjectIdentifier(type(of: view))
        if let known = openers[kind] { return known }
        let opens = [#selector(NSView.menu(for:)), #selector(NSResponder.rightMouseDown(with:))].contains {
            PadFinder.isWrittenHere($0, by: type(of: view))
        }
        openers[kind] = opens
        return opens
    }

    private static func choose(_ index: Int, of control: NSSegmentedControl) {
        if control.trackingMode == .selectAny {
            control.setSelected(!control.isSelected(forSegment: index), forSegment: index)
        } else {
            control.selectedSegment = index
        }
        control.sendAction(control.action, to: control.target)
    }

    /// Turns a slider or a stepper by a step. False when it is at its end.
    static func turn(_ control: NSControl, _ way: PadDirection) -> Bool {
        let was = control.doubleValue, sign = way.isForward ? 1.0 : -1.0
        switch control {
        case let slider as NSSlider:
            let marks = slider.numberOfTickMarks
            let step = marks > 1 && slider.allowsTickMarkValuesOnly ? (slider.maxValue - slider.minValue) / Double(marks - 1) : (slider.maxValue - slider.minValue) / 20
            slider.doubleValue = min(slider.maxValue, max(slider.minValue, was + sign * step))
        case let stepper as NSStepper: stepper.doubleValue = min(stepper.maxValue, max(stepper.minValue, was + sign * stepper.increment))
        default: return false
        }
        guard control.doubleValue != was else { return false }
        control.sendAction(control.action, to: control.target)
        return true
    }

    /// A click as a hand makes it, through the application's own queue, so whatever reads clicks on the way reads
    /// this one too.
    private static func post(_ kinds: [NSEvent.EventType], at point: NSPoint, in window: NSWindow) {
        for kind in kinds {
            let isDown = kind == .leftMouseDown || kind == .rightMouseDown
            NSEvent.mouseEvent(
                with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: mark, clickCount: 1, pressure: isDown ? 1 : 0
            ).map { NSApp.postEvent($0, atStart: false) }
        }
    }

    /// A key as a hand presses it, for a menu, which listens to nothing else.
    static func key(_ code: UInt16, _ characters: String, in window: NSWindow?) {
        for kind in [NSEvent.EventType.keyDown, .keyUp] {
            NSEvent.keyEvent(
                with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            ).map {
                posted.insert($0.timestamp)
                NSApp.postEvent($0, atStart: false)
            }
        }
    }

    /// When the keys the pad pressed were pressed, which is all an event brings along.
    private static var posted: Set<TimeInterval> = []

    /// Whether the pad made this event itself.
    static func isOwn(_ event: NSEvent) -> Bool {
        switch event.type {
        case .keyDown, .keyUp: return posted.contains(event.timestamp)
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp: return event.eventNumber == mark
        default: return false
        }
    }

    /// Leaves a panel or a sheet the way Escape does.
    static func escape(in window: NSWindow) { key(53, "\u{1b}", in: window) }

    static func forgetKeys() { posted = posted.filter { ProcessInfo.processInfo.systemUptime - $0 < 2 } }
}

extension NSView {
    /// How round the corners of what a person sees of this are.
    var padRadius: Double {
        let half = Double(min(bounds.width, bounds.height)) / 2
        if let own = layer?.cornerRadius, own > 0 { return min(Double(own), half) }
        if self is NSSwitch { return half }
        if self is ColosseumButton { return min(half, 14) }
        if let button = self as? NSButton, button.isBordered || padIsInBar {
            switch button.bezelStyle {
            case .circular, .helpButton: return half
            default: return button.controlSize == .large || button.controlSize == .extraLarge || padIsInBar ? half : min(half, 8)
            }
        }
        return min(half, bounds.height > 60 ? 12 : 8)
    }

    private var padIsInBar: Bool {
        var view = superview
        while let here = view {
            if String(describing: type(of: here)).hasPrefix("NSToolbar") { return true }
            view = here.superview
        }
        return false
    }
}
