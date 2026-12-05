import Foundation

enum VocabularySyncPreference {
    static let key = "VIPPAgentBridgeVocabularySyncEnabled"

    static func enabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) == nil || defaults.bool(forKey: key)
    }
}

struct VocabularySyncEntry: Codable, Equatable, Sendable {
    let revision: UInt64
    let writer: UUID?
    // A nil date marks a deletion. Keep these records so an offline Mac cannot resurrect
    // a term it still has when it rejoins. An intentional local re-add gets a new revision.
    let dateAdded: Date?

    func supersedes(_ previous: Self) -> Bool {
        if revision != previous.revision { return revision > previous.revision }
        if (dateAdded == nil) != (previous.dateAdded == nil) { return dateAdded == nil }
        if writer != previous.writer {
            return (writer?.uuidString ?? "") > (previous.writer?.uuidString ?? "")
        }
        return (dateAdded ?? .distantFuture) < (previous.dateAdded ?? .distantFuture)
    }
}

struct VocabularySyncState: Codable, Equatable, Sendable {
    let device: UUID
    private(set) var entries: [String: VocabularySyncEntry] = [:]

    init(device: UUID = UUID()) { self.device = device }

    mutating func captureLocal(_ vocabulary: [String: Date]) {
        let revision = (entries.values.map(\.revision).max() ?? 0) + 1
        // Only a local presence change creates a new revision. A remote projection is
        // committed alongside the ledger, so it cannot become an outgoing local edit.
        for (word, date) in vocabulary where entries[word]?.dateAdded == nil {
            entries[word] = .init(revision: revision, writer: device, dateAdded: date)
        }
        for word in entries.keys where vocabulary[word] == nil && entries[word]?.dateAdded != nil {
            entries[word] = .init(revision: revision, writer: device, dateAdded: nil)
        }
    }

    mutating func seedLocal(_ vocabulary: [String: Date]) {
        entries = vocabulary.mapValues { .init(revision: 0, writer: nil, dateAdded: $0) }
    }

    mutating func merge(_ incoming: [String: VocabularySyncEntry]) {
        for (word, remote) in incoming {
            if let local = entries[word], !remote.supersedes(local) { continue }
            entries[word] = remote
        }
    }
}

struct VocabularySyncMessage: Codable, Equatable, Sendable {
    enum Operation: String, Codable, Sendable { case probe, ready, exchange, snapshot, unavailable }

    static let maximumBytes = 1024 * 1024
    private static let maximumEntries = 8_192
    private static let maximumTermBytes = 4_096
    private static let maximumRevision: UInt64 = 1 << 60
    static let unavailable = Self(operation: .unavailable)
    static let unavailableLine = Data("{\"version\":1,\"operation\":\"unavailable\"}\n".utf8)

    let version: Int
    let operation: Operation
    let device: UUID?
    let receiver: UUID?
    let entries: [String: VocabularySyncEntry]?

    init(operation: Operation, device: UUID? = nil, receiver: UUID? = nil,
         entries: [String: VocabularySyncEntry]? = nil) {
        version = 1
        self.operation = operation
        self.device = device
        self.receiver = receiver
        self.entries = entries
    }

    func encodedLine() -> Data? {
        guard isValid, var data = try? JSONEncoder().encode(self),
              data.count <= Self.maximumBytes else { return nil }
        data.append(0x0A)
        return data
    }

    static func decodeLine(_ data: Data) -> Self? {
        guard data.count <= maximumBytes + 1,
              let message = try? JSONDecoder().decode(Self.self, from: data),
              message.isValid else { return nil }
        return message
    }

    private var isValid: Bool {
        guard version == 1 else { return false }
        switch operation {
        case .unavailable:
            return device == nil && receiver == nil && entries == nil
        case .probe:
            return device != nil && receiver == nil && entries == nil
        case .ready:
            return device != nil && receiver != nil && entries == nil
        case .exchange, .snapshot:
            guard device != nil, receiver != nil, let entries,
                  entries.count <= Self.maximumEntries else { return false }
            return entries.allSatisfy { word, entry in
                !word.isEmpty && word.utf8.count <= Self.maximumTermBytes
                    && !word.utf8.contains(0)
                    && entry.revision <= Self.maximumRevision
                    && ((entry.revision == 0 && entry.writer == nil && entry.dateAdded != nil)
                        || (entry.revision > 0 && entry.writer != nil))
                    && (entry.dateAdded?.timeIntervalSinceReferenceDate.isFinite ?? true)
            }
        }
    }
}
