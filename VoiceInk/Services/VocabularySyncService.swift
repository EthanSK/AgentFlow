import AppKit
import Foundation
import OSLog
import SwiftData

/// Reconciles the vocabulary and its replication state in the app's normal SwiftData context.
/// Nothing on the recording or transcription path waits for pairing discovery or SSH.
@MainActor
final class VocabularySyncService {
    static let shared = VocabularySyncService()

    private let endpointID = UUID()
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "com.ethansk.VoiceInkPlusPlus", category: "VocabularySync")
    private var context: ModelContext?
    private var socket: PrivatePairedSocket?
    private var saveObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var retryTimer: Timer?
    private var syncTask: Task<Void, Never>?
    private var retryAfterCurrentPass = false

    init(defaults: UserDefaults = .standard, context: ModelContext? = nil) {
        self.defaults = defaults
        self.context = context
    }

    func start(context: ModelContext) {
        guard self.context == nil else { return }
        self.context = context
        saveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: context, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.localVocabularyMayHaveChanged() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.requestSync() }
        }
        preferenceChanged()
    }

    func preferenceChanged() {
        guard context != nil else { return }
        guard VocabularySyncPreference.enabled(defaults) else {
            socket?.stop()
            socket = nil
            retryTimer?.invalidate()
            retryTimer = nil
            retryAfterCurrentPass = false
            syncTask?.cancel()
            return
        }
        if socket == nil {
            // Seed the local baseline even if no paired Mac is currently reachable. Otherwise
            // an early offline deletion on an upgraded Mac would have no prior presence to remove.
            _ = reconcile()
            let listener = PrivatePairedSocket(path: AgentBridgeVocabularyTransport.socketPath,
                                                maximumRequestBytes: VocabularySyncMessage.maximumBytes) { [weak self] line in
                await self?.reply(to: line) ?? VocabularySyncMessage.unavailableLine
            }
            do {
                try listener.start()
                socket = listener
                logger.info("Paired vocabulary endpoint listening")
            } catch {
                logger.error("Paired vocabulary endpoint unavailable")
            }
        }
        if retryTimer == nil {
            // Edits and wake start an immediate pass. This background retry covers a peer
            // reconnecting, launching Agent Flow, or coming back online without a local event.
            retryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.requestSync() }
            }
            retryTimer?.tolerance = 10
        }
        requestSync()
    }

    private func localVocabularyMayHaveChanged() {
        guard VocabularySyncPreference.enabled(defaults),
              let result = reconcile(), result.localChange else { return }
        requestSync()
    }

    private func requestSync() {
        guard VocabularySyncPreference.enabled(defaults), context != nil else { return }
        guard syncTask == nil else {
            retryAfterCurrentPass = true
            return
        }
        syncTask = Task {
            await syncPairedPeers()
            syncTask = nil
            if retryAfterCurrentPass {
                retryAfterCurrentPass = false
                requestSync()
            }
        }
    }

    private struct Peer: Sendable {
        let name: String
        let id: UUID
        let endpoint: AgentBridgePeerEndpoint
    }

    private func syncPairedPeers() async {
        let candidates = await AgentBridgeVocabularyTransport.candidates()
        guard !Task.isCancelled, VocabularySyncPreference.enabled(defaults), !candidates.isEmpty else { return }
        let id = endpointID
        let ready = await withTaskGroup(of: Peer?.self) { group in
            for candidate in candidates {
                group.addTask {
                    let probe = VocabularySyncMessage(operation: .probe, device: id)
                    guard let reply = await AgentBridgeVocabularyTransport.send(probe, to: candidate),
                          reply.message.operation == .ready, reply.message.receiver == id,
                          let peerID = reply.message.device, peerID != id else { return nil }
                    return Peer(name: candidate, id: peerID, endpoint: reply.endpoint)
                }
            }
            var peers: [Peer] = []
            var seen = Set<UUID>()
            for await result in group {
                if let result, seen.insert(result.id).inserted { peers.append(result) }
            }
            return peers
        }
        guard !Task.isCancelled, VocabularySyncPreference.enabled(defaults), !ready.isEmpty,
              let state = reconcile()?.state else { return }

        await withTaskGroup(of: VocabularySyncMessage?.self) { group in
            let entries = state.entries
            for peer in ready {
                group.addTask {
                    let request = VocabularySyncMessage(operation: .exchange, device: id,
                                                        receiver: peer.id, entries: entries)
                    guard let reply = await AgentBridgeVocabularyTransport.send(
                        request, to: peer.name, expecting: peer.endpoint
                    ), reply.message.operation == .snapshot,
                       reply.message.receiver == id, reply.message.device == peer.id else { return nil }
                    return reply.message
                }
            }
            for await response in group {
                guard !Task.isCancelled, VocabularySyncPreference.enabled(defaults) else {
                    group.cancelAll()
                    break
                }
                if let entries = response?.entries, let result = reconcile(incoming: entries) {
                    logger.info("Paired vocabulary sync completed terms=\(result.count, privacy: .public)")
                }
            }
        }
    }

    func reply(to line: Data?) -> Data {
        guard VocabularySyncPreference.enabled(defaults), context != nil,
              let line, let request = VocabularySyncMessage.decodeLine(line),
              let source = request.device, source != endpointID else {
            return VocabularySyncMessage.unavailableLine
        }
        if request.operation == .probe {
            return VocabularySyncMessage(operation: .ready, device: endpointID, receiver: source).encodedLine()
                ?? VocabularySyncMessage.unavailableLine
        }
        guard request.operation == .exchange, request.receiver == endpointID,
              let entries = request.entries, let result = reconcile(incoming: entries) else {
            return VocabularySyncMessage.unavailableLine
        }
        return VocabularySyncMessage(operation: .snapshot, device: endpointID, receiver: source,
                                     entries: result.state.entries).encodedLine()
            ?? VocabularySyncMessage.unavailableLine
    }

    private struct Reconciliation {
        let state: VocabularySyncState
        let localChange: Bool
        let count: Int
    }

    private func reconcile(incoming: [String: VocabularySyncEntry]? = nil) -> Reconciliation? {
        guard let context, !context.hasChanges else { return nil }
        do {
            let words = try context.fetch(FetchDescriptor<VocabularyWord>())
            let ledgerItems = try context.fetch(FetchDescriptor<VocabularySyncLedger>())
            guard ledgerItems.count <= 1 else { return nil }
            let dates = Dictionary(words.map { ($0.word, $0.dateAdded) }, uniquingKeysWith: min)
            let ledger = ledgerItems.first
            var state: VocabularySyncState
            if let ledger {
                state = try JSONDecoder().decode(VocabularySyncState.self, from: ledger.data)
            } else {
                state = VocabularySyncState()
                state.seedLocal(dates)
            }
            let previous = state
            state.captureLocal(dates)
            let localChange = state != previous || ledger == nil
            if let incoming { state.merge(incoming) }
            let desired = state.entries.compactMapValues(\.dateAdded)
            if state != previous || ledger == nil {
                // A corrupt or oversized state cannot partially update just the dictionary.
                let snapshot = VocabularySyncMessage(operation: .snapshot, device: endpointID,
                                                     receiver: endpointID, entries: state.entries)
                guard snapshot.encodedLine() != nil else { return nil }
                let bytes = try JSONEncoder().encode(state)
                if let ledger {
                    ledger.data = bytes
                } else {
                    context.insert(VocabularySyncLedger(data: bytes))
                }
                for word in words where desired[word.word] == nil { context.delete(word) }
                for (word, date) in desired where dates[word] == nil {
                    context.insert(VocabularyWord(word: word, dateAdded: date))
                }
                try context.save()
            }
            return Reconciliation(state: state, localChange: localChange, count: desired.count)
        } catch {
            context.rollback()
            logger.error("Paired vocabulary reconciliation did not commit")
            return nil
        }
    }
}
