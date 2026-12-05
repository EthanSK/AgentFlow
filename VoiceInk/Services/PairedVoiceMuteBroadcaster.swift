import Foundation
import os

/// Receives this Mac's own capture boundaries from `ChatGPTVoiceCaptureMuteCoordinator`.
/// Both calls are synchronous and must return without waiting on the network: the coordinator
/// invokes them inside the actor turn that orders capture leases, which is what gives the
/// paired requests the same order as the local start/resume/pause/stop intents.
protocol PairedVoiceMuteFanOut: Sendable {
    func captureBegan(localLeaseID: UInt64)
    func captureEnded(localLeaseID: UInt64)
}

/// What the source learned about one delivery. Only `.responded` proves the recipient's Agent
/// Flow processed the request; every other case is logged as not delivered or unknown, never as
/// a successful mute.
enum PairedVoiceMuteDelivery: Equatable, Sendable {
    case responded(PairedVoiceMuteResponse)
    /// The name is not a usable Agent Bridge pairing (missing, or unsafe/invalid fields).
    case notPaired
    /// SSH reported a connection-level failure, so the request never reached the recipient.
    case unreachable
    /// SSH ran but no valid answer came back: the recipient may lack the new Agent Flow, may
    /// have it quit, may be another OS, or may have processed the request before failing.
    case noResponse(exitStatus: Int32)
    /// The bounded deadline expired; the recipient may or may not have processed it.
    case timedOut
    case launchFailed
}

protocol PairedVoiceMuteTransport: Sendable {
    func send(
        _ request: PairedVoiceMuteRequest,
        to recipient: String
    ) async -> PairedVoiceMuteDelivery
}

struct ReadyPairedVoicePeer: Sendable {
    let name: String
    let receiverID: String
}

/// Source side of paired Voice suppression: turns this Mac's capture leases into ordered
/// acquire/renew/release requests for explicit or automatically discovered recipients.
///
/// Every request is sent independently in the background and ordered on the recipient by its
/// sequence number, so a slow or asleep recipient never holds up another recipient, local
/// recording, or transcription. Failed deliveries are not retried: a retried acquire could
/// toggle a call whose first toggle did land, and the recipient's lease expiry already cleans up
/// a release that never arrived. Renewal is a lease keep-alive while capture is live; it reads
/// no ChatGPT or Accessibility state on either Mac.
final class PairedVoiceMuteBroadcaster: PairedVoiceMuteFanOut, @unchecked Sendable {
    static let shared = PairedVoiceMuteBroadcaster(
        recipients: { PairedVoiceMuteSettings.recipients() },
        transport: AgentBridgePairedVoiceMuteTransport(),
        renewalTimer: TaskPairedVoiceMuteLeaseTimer(),
        activity: .shared,
        discover: { found in await AgentBridgePairedVoiceMuteTransport().discoverReadyPeers(found) }
    )

    /// Minted per app launch. A restarted source gets a fresh sequence space, and its previous
    /// instance's leases simply expire on the recipients instead of being misordered.
    let sourceID: String

    private struct Recipient: Sendable {
        let name: String
        var receiverID: String? = nil
    }

    private struct ActiveSession {
        let localLeaseID: UInt64
        let session: String
        let automatic: Bool
        var recipients: [Recipient]
        var discovery: Task<Void, Never>?
        var renewal: PairedVoiceMuteScheduledTimer?
    }

    private let recipientsProvider: @Sendable () -> [String]?
    private let discover: @Sendable (@Sendable (ReadyPairedVoicePeer) -> Void) async -> Void
    private let transport: any PairedVoiceMuteTransport
    private let renewalTimer: any PairedVoiceMuteLeaseTimer
    private let leaseSeconds: Int
    private let activity: PairedVoiceMuteActivity?
    private let lock = NSLock()
    private var sequence: UInt64 = 0
    private var active: ActiveSession?
    private let logger = Logger(
        subsystem: "com.ethansk.VoiceInkPlusPlus",
        category: "PairedVoiceMute"
    )

    init(
        sourceID: String = UUID().uuidString.lowercased(),
        recipients: @escaping @Sendable () -> [String]?,
        transport: any PairedVoiceMuteTransport,
        renewalTimer: any PairedVoiceMuteLeaseTimer,
        leaseSeconds: Int = PairedVoiceMuteRequest.defaultLeaseSeconds,
        activity: PairedVoiceMuteActivity? = nil,
        discover: @escaping @Sendable (@Sendable (ReadyPairedVoicePeer) -> Void) async -> Void = { _ in }
    ) {
        self.sourceID = sourceID.lowercased()
        self.recipientsProvider = recipients
        self.discover = discover
        self.transport = transport
        self.renewalTimer = renewalTimer
        self.activity = activity
        self.leaseSeconds = min(
            max(leaseSeconds, PairedVoiceMuteRequest.leaseSecondsRange.lowerBound),
            PairedVoiceMuteRequest.leaseSecondsRange.upperBound
        )
    }

    func captureBegan(localLeaseID: UInt64) {
        // Read once per capture and keep for this session, so changing the list mid-recording
        // still releases exactly the Macs that were asked to mute.
        let selection = recipientsProvider()
        let session = UUID().uuidString.lowercased()
        var outgoing: [(recipient: String, request: PairedVoiceMuteRequest)] = []

        lock.lock()
        // Carry an already discovered peer into a rapid automatic successor. The
        // new acquire revalidates that receiver, so no restore/mute gap is inserted.
        let carried = active.flatMap { $0.automatic ? $0.recipients : nil } ?? []
        let recipients = selection?.map { Recipient(name: $0) } ?? carried
        if let previous = active {
            // The local coordinator lets a newer capture supersede one that was never released.
            // A recipient still on the list has that older session replaced by the new acquire;
            // one removed from the list is released now rather than waiting for expiry.
            previous.renewal?.cancel()
            previous.discovery?.cancel()
            for recipient in previous.recipients
            where !recipients.contains(where: { $0.name.caseInsensitiveCompare(recipient.name) == .orderedSame }) {
                outgoing.append((
                    recipient: recipient.name,
                    request: nextRequestLocked(.release, session: previous.session, receiverID: recipient.receiverID)
                ))
            }
            active = nil
        }
        if selection == nil || !recipients.isEmpty {
            for recipient in recipients {
                outgoing.append((
                    recipient: recipient.name,
                    request: nextRequestLocked(.acquire, session: session, receiverID: recipient.receiverID)
                ))
            }
            active = ActiveSession(
                localLeaseID: localLeaseID,
                session: session,
                automatic: selection == nil,
                recipients: recipients,
                discovery: selection == nil ? startDiscovery(session: session) : nil,
                renewal: recipients.isEmpty ? nil : scheduleRenewal(session: session)
            )
        }
        lock.unlock()

        dispatch(outgoing)
    }

    func captureEnded(localLeaseID: UInt64) {
        var outgoing: [(recipient: String, request: PairedVoiceMuteRequest)] = []
        lock.lock()
        if let current = active, current.localLeaseID == localLeaseID {
            current.renewal?.cancel()
            current.discovery?.cancel()
            // Send release even when the acquire's outcome was unknown: a recipient that never
            // got the acquire answers `unknownSession`, which is harmless.
            for recipient in current.recipients {
                outgoing.append((
                    recipient: recipient.name,
                    request: nextRequestLocked(.release, session: current.session, receiverID: recipient.receiverID)
                ))
            }
            active = nil
        }
        lock.unlock()
        dispatch(outgoing)
    }

    private func renewActiveSession(_ session: String) {
        var outgoing: [(recipient: String, request: PairedVoiceMuteRequest)] = []
        lock.lock()
        if var current = active, current.session == session {
            for recipient in current.recipients {
                outgoing.append((
                    recipient: recipient.name,
                    request: nextRequestLocked(.renew, session: session, receiverID: recipient.receiverID)
                ))
            }
            current.renewal = scheduleRenewal(session: session)
            active = current
        }
        lock.unlock()
        dispatch(outgoing)
    }

    private func startDiscovery(session: String) -> Task<Void, Never> {
        let discover = discover
        return Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            await discover { [weak self] peer in self?.joinDiscoveredPeer(peer, session: session) }
        }
    }

    private func joinDiscoveredPeer(_ peer: ReadyPairedVoicePeer, session: String) {
        let receiverID = peer.receiverID.lowercased()
        guard receiverID != sourceID else { return }
        lock.lock()
        // A probe is read-only. If recording ended before it answered, there is
        // nothing to release and no acquire is ever sent to this peer.
        guard var current = active, current.session == session,
              !current.recipients.contains(where: { $0.receiverID == receiverID }) else {
            lock.unlock()
            return
        }
        if let index = current.recipients.firstIndex(where: { $0.name.caseInsensitiveCompare(peer.name) == .orderedSame }) {
            // The same pairing now answers from a restarted receiver. Its old
            // instance no longer has a hold, and cannot accept a delayed acquire.
            current.recipients.remove(at: index)
        }
        guard current.recipients.count < PairedVoiceMuteSettings.maximumRecipients else {
            lock.unlock()
            return
        }
        current.recipients.append(Recipient(name: peer.name, receiverID: receiverID))
        if current.renewal == nil { current.renewal = scheduleRenewal(session: session) }
        active = current
        let request = nextRequestLocked(.acquire, session: session, receiverID: receiverID)
        lock.unlock()
        dispatch([(recipient: peer.name, request: request)])
    }

    /// Caller holds `lock`. Assigning the sequence here, in intent order, is what lets the
    /// recipient discard a late release or a late acquire regardless of SSH arrival order.
    private func nextRequestLocked(
        _ operation: PairedVoiceMuteRequest.Operation,
        session: String,
        receiverID: String?
    ) -> PairedVoiceMuteRequest {
        sequence &+= 1
        return PairedVoiceMuteRequest(
            operation: operation,
            source: sourceID,
            sequence: sequence,
            session: session,
            leaseSeconds: leaseSeconds,
            receiverID: receiverID
        )
    }

    private func scheduleRenewal(session: String) -> PairedVoiceMuteScheduledTimer {
        renewalTimer.schedule(after: TimeInterval(leaseSeconds) / 3) { [weak self] in
            self?.renewActiveSession(session)
        }
    }

    private func dispatch(_ outgoing: [(recipient: String, request: PairedVoiceMuteRequest)]) {
        guard !outgoing.isEmpty else { return }
        let transport = self.transport
        let logger = self.logger
        let activity = self.activity
        for item in outgoing {
            // Register before spawning: a normal quit must wait for the final bounded release
            // even if its background task has not started yet. This never delays recording.
            let operation = activity?.beginOperation()
            guard activity == nil || operation != nil else { continue }
            let priority: TaskPriority = item.request.operation == .acquire ? .userInitiated : .utility
            Task.detached(priority: priority) {
                defer { if let operation { activity?.finishOperation(operation) } }
                let delivery = await transport.send(item.request, to: item.recipient)
                Self.log(delivery, request: item.request, recipient: item.recipient, logger: logger)
            }
        }
    }

    /// Recipient names belong to the private Agent Bridge pairing, so they are logged as
    /// private values; the public sequence and session prefix correlate source and recipient
    /// logs. Hosts, users and key paths are never handed to the logger at all.
    private static func log(
        _ delivery: PairedVoiceMuteDelivery,
        request: PairedVoiceMuteRequest,
        recipient: String,
        logger: Logger
    ) {
        let operation = request.operation.rawValue
        let sequence = request.sequence
        let session = String(request.session.prefix(8))
        switch delivery {
        case .responded(let response):
            let speaker = response.speakerConfirmed.map { $0 ? "confirmed" : "unconfirmed" } ?? "notReported"
            logger.notice("Paired Voice mute \(operation, privacy: .public) seq=\(sequence, privacy: .public) session=\(session, privacy: .public) recipient=\(recipient, privacy: .private) status=\(response.status.rawValue, privacy: .public) mic=\(response.detail ?? "none", privacy: .public) speaker=\(speaker, privacy: .public)")
        case .notPaired:
            logger.error("Paired Voice mute \(operation, privacy: .public) seq=\(sequence, privacy: .public) session=\(session, privacy: .public) recipient=\(recipient, privacy: .private) is not a usable Agent Bridge pairing; nothing was sent")
        case .unreachable:
            logger.error("Paired Voice mute \(operation, privacy: .public) seq=\(sequence, privacy: .public) session=\(session, privacy: .public) recipient=\(recipient, privacy: .private) was unreachable; the request was not delivered")
        case .noResponse(let status):
            logger.error("Paired Voice mute \(operation, privacy: .public) seq=\(sequence, privacy: .public) session=\(session, privacy: .public) recipient=\(recipient, privacy: .private) gave no Agent Flow answer exit=\(status, privacy: .public); remote outcome unknown")
        case .timedOut:
            logger.error("Paired Voice mute \(operation, privacy: .public) seq=\(sequence, privacy: .public) session=\(session, privacy: .public) recipient=\(recipient, privacy: .private) timed out; remote outcome unknown")
        case .launchFailed:
            logger.error("Paired Voice mute \(operation, privacy: .public) seq=\(sequence, privacy: .public) session=\(session, privacy: .public) recipient=\(recipient, privacy: .private) could not start SSH; nothing was sent")
        }
    }
}

/// One Agent Bridge pairing resolved to the endpoint Agent Bridge itself would use.
struct AgentBridgePeerEndpoint: Hashable, Sendable {
    let user: String
    let host: String
    let port: Int
    let identityFile: String?
}

/// Read-only view of Agent Bridge's documented INI pairing file (`~/.agent-bridge/config`).
///
/// Agent Bridge stays the owner of pairing, keys and endpoint policy; this mirrors its
/// `cfg_get`/`cfg_identity_file` rules exactly instead of inventing a second peer registry:
/// case-insensitive section names, first value wins, `identity_file` before legacy `key`,
/// and `internet_host`/`internet_port` replacing LAN `host`/`port` when configured
/// (Tailscale-first, no fallback). Values that could be parsed as SSH options are refused.
enum AgentBridgePeerDirectory {
    static var defaultConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".agent-bridge/config")
    }

    static let maximumConfigBytes = 256 * 1024

    private static func readConfig(_ configURL: URL) -> String? {
        guard let data = try? Data(contentsOf: configURL, options: .mappedIfSafe),
              data.count <= maximumConfigBytes else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func automaticCandidates(configURL: URL = defaultConfigURL) -> [String] {
        guard let text = readConfig(configURL) else { return [] }
        let localNameURL = configURL.deletingLastPathComponent().appendingPathComponent("machine-name")
        let pinnedName = try? String(contentsOf: localNameURL, encoding: .utf8)
        let localName = ProcessInfo.processInfo.environment["AGENT_BRIDGE_MACHINE_NAME"]
            ?? pinnedName?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? Host.current().localizedName
        return automaticCandidates(configText: text, localName: localName,
                                   homeDirectory: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    static func automaticCandidates(configText: String, localName: String?, homeDirectory: String) -> [String] {
        let (names, sections) = pairings(in: configText)
        var seen: Set<AgentBridgePeerEndpoint> = []
        var candidates: [String] = []
        for name in names {
            let key = name.lowercased()
            guard key != localName?.lowercased(), !PairedVoiceMuteSettings.reservedLocalAliases.contains(key),
                  let fields = sections[key], let peer = endpoint(values: fields, homeDirectory: homeDirectory)
            else { continue }
            let host = peer.host.lowercased()
            let aliasKey = AgentBridgePeerEndpoint(user: peer.user, host: host, port: peer.port,
                                                   identityFile: peer.identityFile)
            guard host != "localhost", host != "::1", !host.hasPrefix("127."),
                  seen.insert(aliasKey).inserted else { continue }
            candidates.append(name)
            if candidates.count == PairedVoiceMuteSettings.maximumRecipients { break }
        }
        return candidates
    }

    static func endpoint(
        named name: String,
        configURL: URL = defaultConfigURL,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> AgentBridgePeerEndpoint? {
        guard let text = readConfig(configURL) else { return nil }
        return endpoint(named: name, configText: text, homeDirectory: homeDirectory)
    }

    static func endpoint(
        named name: String,
        configText: String,
        homeDirectory: String
    ) -> AgentBridgePeerEndpoint? {
        guard PairedVoiceMuteSettings.isValidMachineName(name) else { return nil }
        guard let values = pairings(in: configText).sections[name.lowercased()] else { return nil }
        return endpoint(values: values, homeDirectory: homeDirectory)
    }

    private static func pairings(in configText: String) -> (names: [String], sections: [String: [String: String]]) {
        var names: [String] = []
        var sections: [String: [String: String]] = [:]
        var currentSection: String?
        // `isNewline`, not a "\n" separator: Swift treats CRLF as one Character, so a "\n" split
        // would leave a CRLF file as a single line and hide every pairing in it.
        for rawLine in configText.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }) {
            let line = String(rawLine)
            if line.hasPrefix("["), line.hasSuffix("]"), line.count > 2 {
                let name = String(line.dropFirst().dropLast())
                let key = name.lowercased()
                currentSection = PairedVoiceMuteSettings.isValidMachineName(name) ? key : nil
                if currentSection != nil, sections[key] == nil {
                    names.append(name)
                    sections[key] = [:]
                }
                continue
            }
            guard let section = currentSection, let separator = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<separator])
            let value = String(line[line.index(after: separator)...])
            if sections[section]?[key] == nil { sections[section]?[key] = value }
        }
        return (names, sections)
    }

    private static func endpoint(values: [String: String], homeDirectory: String) -> AgentBridgePeerEndpoint? {
        let internetHost = values["internet_host"].flatMap { $0.isEmpty ? nil : $0 }
        let hostValue: String?
        let portValue: String?
        if let internetHost {
            hostValue = internetHost
            portValue = values["internet_port"]
        } else {
            hostValue = values["host"]
            portValue = values["port"]
        }
        guard let host = hostValue, isSafeHost(host),
              let user = values["user"], isSafeUser(user) else {
            return nil
        }
        let port: Int
        if let portValue, !portValue.isEmpty {
            guard let parsed = Int(portValue), (1...65_535).contains(parsed) else { return nil }
            port = parsed
        } else {
            port = 22
        }

        var identity: String?
        if let keyPath = [values["identity_file"], values["key"]]
            .compactMap({ $0 })
            .first(where: { !$0.isEmpty }),
           keyPath != "(system default)" {
            // Same rule as Agent Bridge's `${keypath/#\~/$HOME}`: only a leading `~` expands.
            let expanded: String = keyPath.hasPrefix("~")
                ? homeDirectory + String(keyPath.dropFirst())
                : keyPath
            guard expanded.hasPrefix("/"),
                  !expanded.contains(where: { $0 == "\n" || $0 == "\0" }) else {
                return nil
            }
            identity = expanded
        }
        return AgentBridgePeerEndpoint(user: user, host: host, port: port, identityFile: identity)
    }

    private static func isSafeHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253, !host.hasPrefix("-") else { return false }
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:_%")
        return host.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func isSafeUser(_ user: String) -> Bool {
        guard !user.isEmpty, user.count <= 64, !user.hasPrefix("-") else { return false }
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return user.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}

/// Delivers one request over the recipient's existing Agent Bridge SSH pairing.
///
/// The remote side runs one constant command: the system `nc` connected to the recipient
/// Agent Flow's owner-only socket. The request travels on SSH stdin, so no request byte, name
/// or identifier is ever interpolated into a remote shell string or process arguments, and no
/// generic remote command can be expressed. This is a deterministic utility call over the
/// pairing; it is not an agent message and never wakes or spawns an agent.
struct AgentBridgePairedVoiceMuteTransport: PairedVoiceMuteTransport {
    static let sshExecutable = "/usr/bin/ssh"
    /// Bounded network timeouts, not padding: an unreachable Mac fails within these limits in
    /// the background and never delays recording, stop, paste or transcription.
    static let connectTimeoutSeconds = 5
    static let processDeadlineSeconds: TimeInterval = 10
    static let maximumOutputBytes = 8 * 1024

    /// `$HOME` is expanded by the recipient's own login shell for the paired account, which is
    /// the same home its Agent Flow binds under. Allow its existing five-second Voice
    /// resolution deadline to return the result before `nc` closes an idle socket.
    static let remoteCommand =
        "exec /usr/bin/nc -U -w 7 \"$HOME/\(PairedVoiceMuteReceiver.relativeSocketPath)\""

    private let configURL: URL

    init(configURL: URL = AgentBridgePeerDirectory.defaultConfigURL) {
        self.configURL = configURL
    }

    func send(
        _ request: PairedVoiceMuteRequest,
        to recipient: String
    ) async -> PairedVoiceMuteDelivery {
        await exchange(request.encodedLine(), with: recipient,
                       priority: request.operation == .acquire ? .userInitiated : .utility)
    }

    func discoverReadyPeers(_ found: @Sendable (ReadyPairedVoicePeer) -> Void) async {
        // Probe in parallel and deliver each result as it comes back. A sleeping
        // peer cannot hold up a ready Mac or any part of local capture.
        let candidates = AgentBridgePeerDirectory.automaticCandidates(configURL: configURL)
        await withTaskGroup(of: ReadyPairedVoicePeer?.self) { group in
            for candidate in candidates {
                _ = group.addTaskUnlessCancelled {
                    let delivery = await exchange(PairedVoiceMuteMessage.statusLine(), with: candidate,
                                                  priority: .userInitiated)
                    return Self.readyPeer(named: candidate, from: delivery)
                }
            }
            for await peer in group {
                if let peer, !Task.isCancelled { found(peer) }
            }
        }
    }

    static func readyPeer(named name: String, from delivery: PairedVoiceMuteDelivery) -> ReadyPairedVoicePeer? {
        guard case .responded(let response) = delivery, response.status == .ready, response.detail == "ready",
              let id = response.receiverID, UUID(uuidString: id) != nil else { return nil }
        return ReadyPairedVoicePeer(name: name, receiverID: id.lowercased())
    }

    private func exchange(_ input: Data, with recipient: String, priority: DispatchQoS.QoSClass) async -> PairedVoiceMuteDelivery {
        let configURL = self.configURL
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: priority).async {
                guard let endpoint = AgentBridgePeerDirectory.endpoint(
                    named: recipient,
                    configURL: configURL
                ) else {
                    continuation.resume(returning: .notPaired)
                    return
                }
                continuation.resume(returning: Self.run(
                    arguments: Self.sshArguments(for: endpoint),
                    input: input
                ))
            }
        }
    }

    /// Mirrors Agent Bridge's own SSH options (host-key policy, identity, endpoint) and adds
    /// `BatchMode` so a GUI app can never block on a password or host prompt. The user's
    /// `~/.ssh/config` still applies, which keeps Agent Bridge's Tailscale proxy setup working.
    static func sshArguments(for endpoint: AgentBridgePeerEndpoint) -> [String] {
        var arguments = [
            "-T",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=\(connectTimeoutSeconds)",
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null",
            "-o", "LogLevel=ERROR",
            "-p", String(endpoint.port),
        ]
        if let identity = endpoint.identityFile {
            arguments += ["-i", identity, "-o", "IdentitiesOnly=yes"]
        }
        arguments += ["\(endpoint.user)@\(endpoint.host)", remoteCommand]
        return arguments
    }

    /// Same client-side connection-failure phrases Agent Bridge uses to decide a request never
    /// left this Mac. Anything else after a failed run is an unknown remote outcome.
    static func isConnectionFailure(_ stderr: String) -> Bool {
        [
            "ssh: connect to host",
            "ssh: Could not resolve hostname",
            "ssh_exchange_identification:",
            "kex_exchange_identification:",
            "Host key verification failed",
            "Permission denied (publickey",
            "No route to host",
            "Network is unreachable",
            "Name or service not known",
        ].contains { stderr.contains($0) }
    }

    static func classify(
        exitStatus: Int32,
        stdout: Data,
        stderr: String
    ) -> PairedVoiceMuteDelivery {
        if let response = PairedVoiceMuteResponse.decodeLastLine(from: stdout) {
            return .responded(response)
        }
        if exitStatus == 255, isConnectionFailure(stderr) {
            return .unreachable
        }
        return .noResponse(exitStatus: exitStatus)
    }

    private static func run(arguments: [String], input: Data) -> PairedVoiceMuteDelivery {
        switch PairedSSHProcess.run(arguments: arguments, input: input, maximumOutputBytes: maximumOutputBytes) {
        case .launchFailed: return .launchFailed
        case .timedOut: return .timedOut
        case let .exited(status, output, error):
            return classify(exitStatus: status, stdout: output, stderr: String(decoding: error, as: UTF8.self))
        }
    }
}

enum PairedSSHProcess {
    enum Result {
        case exited(Int32, Data, Data)
        case timedOut
        case launchFailed
    }

    static func run(arguments: [String], input: Data, maximumOutputBytes: Int) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: AgentBridgePairedVoiceMuteTransport.sshExecutable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // A GUI app's PATH omits Homebrew, where a Tailscale `ProxyCommand` helper may live.
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let output = PairedVoiceMuteBoundedBuffer(limit: maximumOutputBytes)
        let errorOutput = PairedVoiceMuteBoundedBuffer(limit: AgentBridgePairedVoiceMuteTransport.maximumOutputBytes)
        let drainGroup = DispatchGroup()
        drain(outputPipe.fileHandleForReading, into: output, group: drainGroup)
        drain(errorPipe.fileHandleForReading, into: errorOutput, group: drainGroup)

        let termination = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in termination.signal() }
        do {
            try process.run()
        } catch {
            try? inputPipe.fileHandleForWriting.close()
            try? outputPipe.fileHandleForWriting.close()
            try? errorPipe.fileHandleForWriting.close()
            return .launchFailed
        }

        // A failed SSH can close stdin before this write. Suppress SIGPIPE and use a
        // background writer so a vocabulary-sized payload cannot block the process deadline.
        _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let sendInput: @Sendable () -> Void = {
            try? inputPipe.fileHandleForWriting.write(contentsOf: input)
            try? inputPipe.fileHandleForWriting.close()
        }
        if input.count <= 4_096 {
            sendInput()
        } else {
            DispatchQueue.global(qos: .utility).async(execute: sendInput)
        }

        let deadline = AgentBridgePairedVoiceMuteTransport.processDeadlineSeconds
        guard termination.wait(timeout: .now() + deadline) == .success else {
            process.terminate()
            if termination.wait(timeout: .now() + 0.5) != .success, process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
                _ = termination.wait(timeout: .now() + 0.5)
            }
            _ = drainGroup.wait(timeout: .now() + 1)
            return .timedOut
        }
        _ = drainGroup.wait(timeout: .now() + 1)
        // The caller may classify SSH diagnostics, but never logs their contents.
        return .exited(process.terminationStatus, output.data(), errorOutput.data())
    }

    private static func drain(
        _ handle: FileHandle,
        into buffer: PairedVoiceMuteBoundedBuffer,
        group: DispatchGroup
    ) {
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            defer {
                try? handle.close()
                group.leave()
            }
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { return }
                buffer.append(chunk)
            }
        }
    }
}

/// Keeps only the first `limit` bytes but keeps draining, so a chatty remote shell can neither
/// grow memory without bound nor stall SSH on a full pipe.
private final class PairedVoiceMuteBoundedBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var storage = Data()

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        let room = limit - storage.count
        guard room > 0 else { return }
        storage.append(chunk.prefix(room))
    }

    func data() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
