import CodingAgentKitApple
import Foundation

/// What the looks of the chat list are shown with where a person chooses one: the same chats in
/// every look, drawn by the client's own row, so what differs between two previews is the look.
///
/// The chats are ``ChatListFixture``'s, in the order a listing would have them: one that waits, an
/// answer nobody has read, one at work, one that failed, and then the read ones most of a real list
/// is made of, without which every look would seem to hold as few chats as its loudest row.
public enum ChatLookPreview {
    private static let order = [
        "fx-asking", "fx-said", "fx-working", "fx-read-2", "fx-failed", "fx-yesterday", "fx-read-1", "fx-week",
        "fx-saved-1", "fx-saved-2", "fx-mute", "fx-away", "fx-pinned", "fx-carrying",
    ]

    /// - Parameter count: how many of the chats, from the first.
    public static func rows(_ count: Int = 14, now: Date = Date()) -> [ChatListFixture.Row] {
        let models = Dictionary(
            ChatListFixture.models(now: now).map { ($0.entry.session.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.prefix(count).compactMap { id in
            models[id].map { model in
                ChatListFixture.Row(
                    model: model,
                    news: ChatRowNews.reading(
                        for: model, ask: ChatListFixture.asks[id], missed: ChatListFixture.missed[id]),
                    section: .recent)
            }
        }
    }

    /// How many whole rows a list this tall shows, when the previewed ones come round again below
    /// their last.
    ///
    /// - Parameter heights: the rows' heights as the client measured them in one look.
    public static func fits(_ heights: [Double], in height: Double) -> Int {
        guard !heights.isEmpty, heights.allSatisfy({ $0 > 0 }) else { return 0 }
        var left = height
        var count = 0
        while left >= heights[count % heights.count] {
            left -= heights[count % heights.count]
            count += 1
        }
        return count
    }
}

/// Whether a newcomer has still to be asked how their chats should look.
///
/// It is asked once, as their first machine connects: before that there is no list to have a look,
/// and a step more on the way to a machine is a step somebody stops at. Whoever passes it by has
/// the detailed rows, and a copy whose list was ever set is never asked.
public enum ChatLookOffer {
    static let key = "tailscode.chatList.offered"

    /// - Parameter profiles: what the copy holds now, its new machine among them: a second machine is
    ///   no newcomer's.
    public static func isDue(holding profiles: [ConnectionProfile]) -> Bool {
        profiles.count(where: \.isOwnServer) == 1 && !UserDefaults.standard.bool(forKey: key)
            && UserDefaults.standard.data(forKey: ChatListSettingsStore.key) == nil
    }

    /// The question was put on screen, which is the whole of it: it does not come back.
    public static func noteAsked() {
        UserDefaults.standard.set(true, forKey: key)
    }
}
