import Foundation
import SwiftData
import Testing
@testable import VoiceInkPlusPlus

struct VocabularySyncTests {
    private let firstDate = Date(timeIntervalSinceReferenceDate: 10)
    private let laterDate = Date(timeIntervalSinceReferenceDate: 20)

    @Test func firstExchangeUnionsExistingVocabularyAndPreservesDistinctSpellings() {
        var a = VocabularySyncState()
        a.seedLocal(["Example": firstDate, "example": laterDate])
        var b = VocabularySyncState()
        b.seedLocal(["Example": laterDate, "Second term": laterDate])

        a.merge(b.entries)
        b.merge(a.entries)

        #expect(a.entries == b.entries)
        #expect(a.entries["Example"]?.dateAdded == firstDate)
        #expect(a.entries["example"]?.dateAdded == laterDate)
        #expect(a.entries["Second term"]?.dateAdded == laterDate)
    }

    @Test func aPrunedWordStaysDeletedWhenAnOfflineOrNewMacRejoins() {
        var a = VocabularySyncState()
        a.seedLocal(["Retired": firstDate, "Keep": firstDate])
        var b = VocabularySyncState()
        b.seedLocal(["Retired": firstDate])
        a.captureLocal(["Keep": firstDate])
        a.merge(b.entries)
        b.merge(a.entries)

        #expect(a.entries == b.entries)
        #expect(a.entries["Retired"]?.dateAdded == nil)
        #expect(a.entries["Retired"]?.revision == 1)
        let settled = a
        a.captureLocal(["Keep": firstDate])
        a.merge(b.entries)
        #expect(a == settled)

        b.captureLocal(["Keep": firstDate, "Retired": laterDate])
        a.merge(b.entries)
        #expect(a.entries["Retired"]?.dateAdded == laterDate)
        #expect(a.entries["Retired"]?.revision == 2)
    }

    @Test func concurrentEditsConvergeAndDeletionWinsAnEqualRevision() {
        var a = VocabularySyncState()
        a.seedLocal(["Shared": firstDate])
        var b = VocabularySyncState()
        b.seedLocal([:])
        a.captureLocal(["From first Mac": laterDate])
        b.captureLocal(["From second Mac": laterDate, "Shared": laterDate])
        let oldA = a
        a.merge(b.entries)
        b.merge(oldA.entries)

        #expect(a.entries == b.entries)
        #expect(a.entries.compactMapValues(\.dateAdded).keys.sorted() == ["From first Mac", "From second Mac"])
        #expect(a.entries["Shared"]?.revision == 1)
    }

    @Test func uncheckedSettingStaysOffAndAbsenceIsOn() throws {
        let suite = "VocabularySyncTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(VocabularySyncPreference.enabled(defaults))
        defaults.set(false, forKey: VocabularySyncPreference.key)
        #expect(!VocabularySyncPreference.enabled(defaults))
        defaults.set(true, forKey: VocabularySyncPreference.key)
        #expect(VocabularySyncPreference.enabled(defaults))
    }

    @Test func onlyAnAuthenticatedPairingCommandCanCarryVocabulary() {
        let endpoint = AgentBridgePeerEndpoint(user: "example", host: "192.0.2.1", port: 22,
                                               identityFile: "/Users/example/key")
        let args = AgentBridgeVocabularyTransport.arguments(for: endpoint)
        #expect(args.contains("StrictHostKeyChecking=yes"))
        #expect(args.contains("PreferredAuthentications=publickey"))
        #expect(args.contains("ControlPath=none"))
        #expect(!args.joined().contains("/dev/null"))
        #expect(args.suffix(2) == ["example@192.0.2.1", AgentBridgeVocabularyTransport.remoteCommand])
        #expect(AgentBridgeVocabularyTransport.socketPath.utf8.count < 104)
    }

    @Test func wireRejectsUnversionedOversizedAndMisplacedData() throws {
        let origin = UUID()
        let receiver = UUID()
        var state = VocabularySyncState()
        state.seedLocal(["Line with a comma, and Unicode ∑": firstDate])
        let request = VocabularySyncMessage(operation: .exchange, device: origin,
                                            receiver: receiver, entries: state.entries)
        let bytes = try #require(request.encodedLine())

        #expect(VocabularySyncMessage.decodeLine(bytes) == request)
        #expect(VocabularySyncMessage(operation: .probe, device: origin, entries: state.entries).encodedLine() == nil)
        #expect(VocabularySyncMessage(operation: .exchange, device: origin, entries: state.entries).encodedLine() == nil)
        #expect(VocabularySyncMessage.decodeLine(Data("{\"version\":99,\"operation\":\"unavailable\"}".utf8)) == nil)
        #expect(VocabularySyncMessage.decodeLine(Data(count: VocabularySyncMessage.maximumBytes + 2)) == nil)
    }

    @Test @MainActor func receiverAppliesOnlyTheCurrentExchangeAndRespectsOptOut() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: VocabularyWord.self, WordReplacement.self,
                                           VocabularySyncLedger.self, configurations: configuration)
        let context = container.mainContext
        context.insert(VocabularyWord(word: "Local", dateAdded: firstDate))
        context.insert(WordReplacement(originalText: "keep", replacementText: "untouched", isEnabled: false))
        try context.save()
        let suite = "VocabularySyncReceiverTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = VocabularySyncService(defaults: defaults, context: context)
        let sender = UUID()
        let probe = try #require(VocabularySyncMessage(operation: .probe, device: sender).encodedLine())
        let ready = try #require(VocabularySyncMessage.decodeLine(service.reply(to: probe)))
        #expect(ready.operation == .ready)
        #expect(ready.receiver == sender)
        let receiver = try #require(ready.device)

        var remote = VocabularySyncState()
        remote.seedLocal(["Remote": firstDate])
        let stale = VocabularySyncMessage(operation: .exchange, device: sender,
                                          receiver: UUID(), entries: remote.entries)
        let request = VocabularySyncMessage(operation: .exchange, device: sender,
                                            receiver: receiver, entries: remote.entries)
        let bytes = try #require(request.encodedLine())
        #expect(VocabularySyncMessage.decodeLine(service.reply(to: stale.encodedLine()))?.operation == .unavailable)

        defaults.set(false, forKey: VocabularySyncPreference.key)
        #expect(VocabularySyncMessage.decodeLine(service.reply(to: bytes))?.operation == .unavailable)
        #expect(try context.fetch(FetchDescriptor<VocabularyWord>()).map(\.word) == ["Local"])

        defaults.set(true, forKey: VocabularySyncPreference.key)
        let snapshot = try #require(VocabularySyncMessage.decodeLine(service.reply(to: bytes)))
        #expect(snapshot.operation == .snapshot)
        #expect(snapshot.entries?.keys.sorted() == ["Local", "Remote"])
        #expect(try context.fetch(FetchDescriptor<VocabularyWord>()).map(\.word).sorted() == ["Local", "Remote"])
        #expect(try context.fetch(FetchDescriptor<WordReplacement>()).map(\.isEnabled) == [false])
        let ledger = try #require(context.fetch(FetchDescriptor<VocabularySyncLedger>()).first?.data)

        #expect(VocabularySyncMessage.decodeLine(service.reply(to: bytes)) == snapshot)
        #expect(try context.fetch(FetchDescriptor<VocabularySyncLedger>()).map(\.data) == [ledger])
    }

    @Test @MainActor func legacyDictionaryMigratesWithoutChangingVocabularyOrReplacements() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "dictionary.store")
        let original = Schema([VocabularyWord.self, WordReplacement.self])
        try seedLegacyDictionary(at: url, schema: original)

        let updated = Schema([VocabularyWord.self, WordReplacement.self, VocabularySyncLedger.self])
        let configuration = ModelConfiguration("dictionary", schema: updated, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: updated, configurations: configuration)
        let context = container.mainContext
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        let rules = try context.fetch(FetchDescriptor<WordReplacement>())
        #expect(words.map(\.word) == ["Example"])
        #expect(rules.map(\.originalText) == ["original"])
        #expect(rules.map(\.replacementText) == ["replacement"])
        #expect(rules.map(\.isEnabled) == [false])
        #expect(try context.fetchCount(FetchDescriptor<VocabularySyncLedger>()) == 0)
    }

    @MainActor private func seedLegacyDictionary(at url: URL, schema: Schema) throws {
        let configuration = ModelConfiguration("dictionary", schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let context = container.mainContext
        context.insert(VocabularyWord(word: "Example", dateAdded: firstDate))
        context.insert(WordReplacement(originalText: "original", replacementText: "replacement",
                                       dateAdded: firstDate, isEnabled: false))
        try context.save()
    }

    @Test func navigationUsesVocabularyWhileOlderInternalRequestsStillResolve() {
        #expect(ViewType.primaryItems.contains(.vocabulary))
        #expect(ViewType.primaryItems.allSatisfy { $0.rawValue != "Dictionary" })
        #expect(ViewType.destination(named: "Vocabulary") == .vocabulary)
        #expect(ViewType.destination(named: "Dictionary") == .vocabulary)
        #expect(ViewType.secondaryItems.contains(.settings))
    }
}
