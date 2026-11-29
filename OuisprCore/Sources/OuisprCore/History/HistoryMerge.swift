// OuisprCore/Sources/OuisprCore/History/HistoryMerge.swift
// Merging another install's dictations into this history without touching what is here.
import Foundation

/// The rule for bringing the Beta's history into the main app.
///
/// WHY a pure function: the guarantees — nothing existing changes, nothing is
/// removed, a second import adds nothing — are the whole point of the merge, and a
/// pure function is the one place they can be tested exhaustively.
public enum HistoryMerge {

    /// What the merge produced.
    public struct Result: Equatable {
        /// Newest first, every existing record in its original relative order.
        public let records: [TranscriptionRecord]
        public let added: Int
    }

    /// Add `incoming` to `existing`.
    ///
    /// - A record whose id is already here is skipped.
    /// - So is one with the same text created in the same second: the Beta and the
    ///   main app never share ids, but a record copied by hand could.
    /// - Records with empty text are skipped, as `append` refuses them.
    /// - Each added record goes in front of the first existing record older than it,
    ///   so the existing list keeps its exact order.
    public static func merge(existing: [TranscriptionRecord], incoming: [TranscriptionRecord]) -> Result {
        var ids = Set(existing.map(\.id))
        var keys = Set(existing.map(duplicateKey))
        var toAdd: [TranscriptionRecord] = []
        for record in incoming {
            guard !record.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let key = duplicateKey(record)
            guard !ids.contains(record.id), !keys.contains(key) else { continue }
            ids.insert(record.id)
            keys.insert(key)
            toAdd.append(record)
        }
        guard !toAdd.isEmpty else { return Result(records: existing, added: 0) }

        // Newest first among the additions, then interleave with the existing list.
        let additions = toAdd.sorted { $0.createdAt > $1.createdAt }
        var merged: [TranscriptionRecord] = []
        merged.reserveCapacity(existing.count + additions.count)
        var next = 0
        for record in existing {
            while next < additions.count, additions[next].createdAt > record.createdAt {
                merged.append(additions[next])
                next += 1
            }
            merged.append(record)
        }
        merged.append(contentsOf: additions[next...])
        return Result(records: merged, added: additions.count)
    }

    /// Same text, same second.
    static func duplicateKey(_ record: TranscriptionRecord) -> String {
        "\(Int(record.createdAt.timeIntervalSince1970.rounded(.down)))|\(record.text)"
    }
}
