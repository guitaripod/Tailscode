import Foundation

public enum TokenCount {
    /// Counts read in the largest unit that still says something: a conversation that has read a
    /// hundred million cache tokens must not report "104857.6k", which is a number nobody can see
    /// the size of.
    public static func words(_ count: Int) -> String {
        if count >= 1_000_000_000 { return String(format: "%.1fB", Double(count) / 1_000_000_000) }
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1000 { return String(format: "%.1fk", Double(count) / 1000) }
        return "\(count)"
    }
}
