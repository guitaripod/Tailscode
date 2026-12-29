#if DEBUG
    import AppKit
    import TailscodeCore

    /// The Colosseum's own `TAILSCODE_DRIVE` verbs, for a window nobody is sitting at:
    /// `colosseum=toggle`, `leave`, `hold:<scale>`, `drop:<scale>[:<speed>]`, `look:<n>`, `style`, `dim`,
    /// `fullscreen`, `room[:<name>]` (over to the next one), `press:<kind>` and `state`.
    extension MainWindowController {
        func driveColosseum(_ argument: String) -> String {
            let words = argument.split(separator: ":").map(String.init)
            let numbers = words.dropFirst().compactMap(Double.init)
            guard let colosseum else {
                guard words.first == "toggle" else { return "COLOSSEUM none" }
                toggleAgents()
                return "COLOSSEUM made"
            }
            switch words.first {
            case "toggle": colosseum.isUp ? colosseum.leave() : presentAgents()
            case "leave": colosseum.leave()
            case "hold": colosseum.pinched(.moved(scale: numbers.first ?? 0.5))
            case "drop": colosseum.pinched(.ended(scale: numbers.first ?? 0.5, speed: numbers.dropFirst().first ?? 0))
            case "look":
                let agents = colosseum.stage?.buttons.agents ?? [], index = Int(numbers.first ?? 0)
                if agents.indices.contains(index) { colosseum.look(at: agents[index].agent) }
            case "style": colosseum.showStyle()
            case "dim": colosseum.dim()
            case "fullscreen": colosseum.window?.toggleFullScreen(nil)
            case "room": colosseum.go(to: words.last.flatMap(ColosseumRoom.init(rawValue:)) ?? colosseum.style.room.next)
            case "press":
                let all = colosseum.stage?.buttons.order.compactMap(\.control) ?? []
                guard let control = all.first(where: { "\($0.kind)" == words.last }) else { return "COLOSSEUM no \(words.last ?? "") button" }
                colosseum.press(control)
            default: break
            }
            let world = colosseum.stage?.world
            return "COLOSSEUM \(argument) standing=\(colosseum.passage.standing) shown=\(colosseum.window?.isVisible == true) "
                + "watching=\(colosseum.isWatching) fullscreen=\(colosseum.isFullScreen) resting=\(world?.isResting == true)"
        }
    }
#endif
