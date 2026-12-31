import CoreTransferable
import UniformTypeIdentifiers

/// A song dragged from a track list, to a playlist or the queue. As JSON, a
/// type the system knows, which makes dropping it within the app reliable.
struct DraggedTrack: Codable, Transferable, Sendable {
    let song: Song
    /// Its row in the list.
    let index: Int

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

extension [DraggedTrack] {
    /// As they were in the list: a drop delivers them in any order.
    var songs: [Song] { sorted { $0.index < $1.index }.map(\.song) }
}
