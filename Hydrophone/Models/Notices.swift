import Foundation
import Observation

/// A short message about something that happened out of sight: a song added to
/// a playlist, or an edit the server refused. Shown for a moment, by
/// `showsNotices()`.
@MainActor
@Observable
final class Notices {
    struct Notice: Equatable, Identifiable {
        let id: Int
        let text: String
        let isFailure: Bool
    }

    private(set) var current: Notice?
    @ObservationIgnored private var count = 0

    func say(_ text: String) { show(text, isFailure: false) }

    /// "Can’t add to “Mix”", and why.
    func fail(_ what: String, _ reason: String) { show("\(what). \(reason)", isFailure: true) }

    private func show(_ text: String, isFailure: Bool) {
        count += 1
        let notice = Notice(id: count, text: text, isFailure: isFailure)
        current = notice
        Task {
            // A reason takes longer to read.
            try? await Task.sleep(for: .seconds(isFailure ? 5 : 2.5))
            if current == notice { current = nil }
        }
    }
}
