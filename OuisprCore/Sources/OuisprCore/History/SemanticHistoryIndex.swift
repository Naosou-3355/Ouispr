// OuisprCore/Sources/OuisprCore/History/SemanticHistoryIndex.swift
// The meaning half of the History search: dictations close to the query in sense,
// with none of its words (step 2 of the study of 25 Nov 2026).
import Foundation
import NaturalLanguage

/// Finds the dictations whose meaning is close to a query, with Apple's on-device
/// sentence embeddings (`NLEmbedding.sentenceEmbedding`): « cadeau pour maman » finds
/// « acheter un livre pour l'anniversaire de ma mère ».
///
/// ### Why an actor, in the app only
///
/// Embedding a text costs milliseconds, the whole history seconds the first time.
/// The actor keeps that off the main thread, so typing in the field never waits on
/// it, and serialises the access to `NLEmbedding`, which Apple does not document as
/// thread-safe. Only `OuisprApp` creates it: the keyboard extension's memory limit
/// (~50 MB) leaves no room for an embedding model (study, step 2).
///
/// ### What is kept, and for how long
///
/// One vector per record, in memory, recomputed when the record's text changes and
/// dropped with the process. Nothing is written to disk: a vector is data derived from
/// a dictation, and keeping it only in memory is what guarantees it goes when the
/// dictation goes (study, "Vie privée"). The price is one pass over the history per
/// launch, in the background, on the first search.
///
/// ### When the model is missing
///
/// `NLEmbedding.sentenceEmbedding(for:)` returns nil when the system has no model for
/// a language, and a bug reported on iOS 27 (Apple forum thread 849965) makes the
/// English one fail to load on iPhone. Then this index finds nothing and the search
/// is the word search alone: no error, no empty promise on screen.
public actor SemanticHistoryIndex {

    /// The one the history screens use.
    public static let shared = SemanticHistoryIndex()

    /// Results further than this are not shown. Cosine distance, 0 (same meaning)
    /// to 2 (opposite).
    ///
    /// NOT MEASURED on Alex's dictations: a starting value, to calibrate with the
    /// bench of 30 reference queries the study describes. Too high lists noise, too
    /// low lists nothing.
    public static let defaultMaxDistance = 0.85

    /// The fewest letters a query needs before meaning is searched: a word or two
    /// typed halfway has no meaning to compare.
    public static let minimumQueryLength = 4

    private struct Entry {
        let text: String
        let language: NLLanguage
        let vector: [Double]?
    }

    private var entries: [UUID: Entry] = [:]
    /// nil once a language's model was asked for and was missing.
    private var models: [NLLanguage: NLEmbedding?] = [:]

    public init() {}

    /// The ids of the records of `records` closest in meaning to `query`, closest
    /// first, at most `limit`, none of `excluding` (the word search already lists
    /// them) and none further than `maxDistance`.
    ///
    /// Stops early, returning [], when the calling task is cancelled: the field has
    /// moved on. The vectors computed until then are kept for the next call.
    public func nearest(to query: String, in records: [TranscriptionRecord],
                        excluding: Set<UUID> = [], limit: Int = 5,
                        maxDistance: Double = SemanticHistoryIndex.defaultMaxDistance) -> [UUID] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minimumQueryLength, limit > 0 else { return [] }

        var queryVectors: [NLLanguage: [Double]] = [:]
        var scored: [(id: UUID, distance: Double)] = []
        for record in records where !excluding.contains(record.id) {
            if Task.isCancelled { return [] }
            guard let entry = entry(for: record), let vector = entry.vector else { continue }

            let queryVector: [Double]
            if let known = queryVectors[entry.language] {
                queryVector = known
            } else if let fresh = model(for: entry.language)?.vector(for: trimmed) {
                queryVectors[entry.language] = fresh
                queryVector = fresh
            } else {
                continue
            }

            let distance = Self.cosineDistance(queryVector, vector)
            if distance <= maxDistance { scored.append((record.id, distance)) }
        }
        return scored.sorted { $0.distance < $1.distance }.prefix(limit).map(\.id)
    }

    /// Computes the vectors of `records` ahead of the first search, so it answers at
    /// once. Cancellable like `nearest`.
    public func prepare(_ records: [TranscriptionRecord]) {
        for record in records {
            if Task.isCancelled { return }
            _ = entry(for: record)
        }
    }

    /// Whether a sentence model exists for `languageCode` on this device.
    public func isAvailable(languageCode: String) -> Bool {
        model(for: Self.language(forCode: languageCode, text: "")) != nil
    }

    // MARK: - Vectors

    private func entry(for record: TranscriptionRecord) -> Entry? {
        if let known = entries[record.id], known.text == record.text { return known }
        guard DictationList.hasWords(record.text) else { return nil }
        let language = Self.language(forCode: record.language, text: record.text)
        let vector = model(for: language)?.vector(for: record.text)
        let entry = Entry(text: record.text, language: language, vector: vector)
        entries[record.id] = entry
        return entry
    }

    private func model(for language: NLLanguage) -> NLEmbedding? {
        if let known = models[language] { return known }
        let loaded = NLEmbedding.sentenceEmbedding(for: language)
        models[language] = loaded
        return loaded
    }

    /// The model's language for a record: its stored code, or for an auto-detected
    /// dictation the language the text reads in, French when unsure (Ouispr's
    /// first language).
    static func language(forCode code: String, text: String) -> NLLanguage {
        switch code {
        case "fr": return .french
        case "en": return .english
        case "es": return .spanish
        case "de": return .german
        default:
            let recognizer = NLLanguageRecognizer()
            recognizer.languageConstraints = [.french, .english, .spanish, .german]
            recognizer.processString(text)
            return recognizer.dominantLanguage ?? .french
        }
    }

    /// 1 − cosine similarity: 0 for the same direction, 2 for opposite ones, 2 when
    /// either vector is empty or null (nothing in common).
    static func cosineDistance(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 2 }
        var dot = 0.0, normA = 0.0, normB = 0.0
        for index in a.indices {
            dot += a[index] * b[index]
            normA += a[index] * a[index]
            normB += b[index] * b[index]
        }
        guard normA > 0, normB > 0 else { return 2 }
        return 1 - dot / (normA.squareRoot() * normB.squareRoot())
    }
}
