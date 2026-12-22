/// The orders the note browser offers. The engine sorts, so the order covers
/// every match and not only the rows loaded so far.
public enum NoteSortOrder: String, CaseIterable, Sendable {
    /// Last changed first.
    case newest
    case title
    case notetype
}
