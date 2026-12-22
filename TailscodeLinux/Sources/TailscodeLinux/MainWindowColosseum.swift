import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension MainWindow {
    /// `colosseum` lets the world in and `colosseum=<word>:<value>` does one thing to it. `window:own`
    /// and `window:main` say where it opens, `close` leaves, `size:1800x1100` sizes the window it is in,
    /// `scene:<name>` shows one of Core's still walls and `scene` what is going on again, `look:2` looks
    /// closer at the second agent, `press:<kind>` presses the first control of a kind, `hold:0.5` takes
    /// the globe between two fingers and `drop:in` or `drop:out` lets it go, `style:<setting>.<choice>`
    /// makes a choice, `key:<name>` presses a key it hears, `dim`, `fullscreen`, `awake`, `move` and
    /// `menu` are its own, `state` prints where it stands, and `bench:<seconds>` measures how it draws.
    func driveColosseum(_ argument: String) {
        let parts = argument.split(separator: ":", maxSplits: 1).map(String.init)
        let word = parts.first ?? "", value = parts.count > 1 ? parts[1] : ""
        guard let door = ColosseumDoor.shared else { return }
        switch word {
        case "": return presentAgents()
        case "window": return Preferences.setColosseumHasWindow(value == "own")
        case "close": return door.leave()
        case "toggle": return toggleAgents()
        case "size":
            let sides = value.split(separator: "x").compactMap { Int32($0) }
            guard sides.count == 2, let window = door.window ?? window else { return }
            return gtk_window_set_default_size(ptr(window), sides[0], sides[1])
        case "state": return FileHandle.standardOutput.write(Data((door.reading + "\n").utf8))
        case "bench": return ColosseumBench.run(seconds: Double(value) ?? 10)
        default: break
        }
        guard let view = door.view else { return }
        switch word {
        case "scene": view.posed = AgentDemo.wallScenes(now: Date()).first { $0.name == value }?.wall
        case "look":
            let agents = view.buttons.agents, index = (Int(value) ?? 1) - 1
            if agents.indices.contains(index) { view.look(at: agents[index].agent) }
        case "press":
            if let control = view.buttons.controls.first(where: { "\($0.kind)" == value }) { view.press(control) }
        case "hold": view.house.pinched(Self.spread(for: Double(value) ?? 1), .moves)
        case "drop": view.house.pinched(Self.spread(for: value == "out" ? 0.2 : 1), .letGo)
        case "style":
            let choice = value.split(separator: ".").map(String.init)
            guard choice.count == 2, let setting = ColosseumSetting(rawValue: choice[0]), let index = Int(choice[1]) else { return }
            Preferences.setColosseumStyle(setting.choosing(index, in: Preferences.colosseumStyle))
            door.restyle()
        case "key":
            guard let window = door.window ?? window, let keyval = Self.keys[value] ?? value.unicodeScalars.first?.value else { return }
            _ = view.handleKey(keyval, 0, in: window)
            view.handleRelease(keyval)
        case "menu": view.presentMenu()
        case "dim": view.dim()
        case "fullscreen": view.house.toggleFullscreen()
        case "awake": view.awake.toggle()
        case "move": view.house.move()
        default: break
        }
    }

    private static let keys: [String: UInt32] = [
        "esc": Keymap.escape, "tab": Keymap.tab, "enter": Keymap.enter, "space": 0x20, "f11": Keymap.functionKey(11),
    ]

    /// How far two fingers have to be apart, of how far they began, for the world to be that open.
    private static func spread(for openness: Double) -> Double { (openness - 0.12) / 0.88 }
}
