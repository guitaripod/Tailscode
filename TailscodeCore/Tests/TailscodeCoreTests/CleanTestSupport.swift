import Foundation

@testable import TailscodeCore

enum CleanFixtures {
    /// A long answer with a lead-in, a sign-off, code and three decisions, which every rule has something to say about.
    static let reply = """
        Sure! Yes, and the iPad can share most of it. Today every detail page on Linux and iPad is one long column: the hero takes 36% of the window on desktop, then actions, then the sections stack down the page. On a wide monitor that means a lot of scrolling past empty space on both sides. The model picker solves the same problem by deciding the layout in shared code, drawing several columns at once, and adding a side pane.

        **The layout: a "board" for wide windows**
        - **Header that stays put:** a short band, about 22% of the height, holding the title, meta, ratings and actions. Only the columns below it scroll, each on its own.
        - **Show page, three columns:**
          - Seasons as a list, each with its watched count. This replaces the season chip.
          - A side pane for the episode under the pointer: a big still, the full summary and Play.
        - **Person page:** portrait and biography fixed on the left, the filmography as one grid on the right.
        - **Goal I'd hold it to:** at 2560×1440 the median show page needs no page scrolling at all. I'd prove it with captures in `Gallery/DetailBoard.swift`.

        ```swift
        let columns = DetailBoard.columns(for: width)
        ```

        In summary, the board removes most scrolling on wide windows. Let me know if you want me to change anything.

        **Decisions I need from you:**
        - Show page: three columns (seasons, episodes, side pane), or seasons kept in a menu and two wider columns?
        - Person page: one filmography grid with department tabs instead of a shelf per department?
        - Order: Linux first and judge it in daily use, then the iPad on the shared Core layout?
        """
}

final class FakeDevice: CleanDeviceModel, @unchecked Sendable {
    let name: String
    let place = "on this iPad"
    let isAvailable = true
    let mayTell = true
    let isWarm = false
    let answer: @Sendable (CleanAsk) -> CleanAnswer?
    private let lock = NSLock()
    private var asked = 0

    init(_ answer: @escaping @Sendable (CleanAsk) -> CleanAnswer?, name: String = "Apple Intelligence") {
        self.answer = answer
        self.name = name
    }

    var asks: Int { lock.withLock { asked } }

    func clean(_ ask: CleanAsk) async -> CleanAnswer? {
        lock.withLock { asked += 1 }
        return answer(ask)
    }
}

/// A clock a test moves by hand, so a retry's rest passes without waiting for it.
final class MovingClock: @unchecked Sendable {
    var now = Date()
}
