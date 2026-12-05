import Foundation

struct AgentBridgeVocabularyTransport: Sendable {
    // Keep the socket path under the macOS 104-byte AF_UNIX limit.
    static let relativeSocketPath = "Library/Application Support/VoiceInkPlusPlus/Vocabulary/v.sock"
    static let remoteCommand = "exec /usr/bin/nc -U -w 7 \"$HOME/\(relativeSocketPath)\""

    static var socketPath: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(relativeSocketPath).path
    }

    static func candidates() async -> [String] {
        await Task.detached(priority: .utility) { AgentBridgePeerDirectory.automaticCandidates() }.value
    }

    static func send(_ message: VocabularySyncMessage, to peer: String,
                     expecting expectedEndpoint: AgentBridgePeerEndpoint? = nil) async -> Reply? {
        guard !Task.isCancelled, let data = message.encodedLine() else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                guard VocabularySyncPreference.enabled(), let endpoint = AgentBridgePeerDirectory.endpoint(named: peer),
                      expectedEndpoint == nil || expectedEndpoint == endpoint,
                      case let .exited(status, output, _) = PairedSSHProcess.run(
                        arguments: arguments(for: endpoint), input: data,
                        maximumOutputBytes: VocabularySyncMessage.maximumBytes + 2
                      ), status == 0, output.last == 0x0A,
                      let response = VocabularySyncMessage.decodeLine(output) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: Reply(endpoint: endpoint, message: response))
            }
        }
    }

    struct Reply: Sendable {
        let endpoint: AgentBridgePeerEndpoint
        let message: VocabularySyncMessage
    }

    static func arguments(for endpoint: AgentBridgePeerEndpoint) -> [String] {
        // Vocabulary is private content. Refuse unknown or changed host keys, even
        // though Agent Bridge's generic command route may accept them.
        var args = ["-T", "-p", String(endpoint.port),
                    "-o", "BatchMode=yes",
                    "-o", "PreferredAuthentications=publickey",
                    "-o", "StrictHostKeyChecking=yes",
                    "-o", "ConnectTimeout=5",
                    "-o", "ControlMaster=no",
                    "-o", "ControlPath=none",
                    "-o", "ClearAllForwardings=yes",
                    "-o", "ForwardAgent=no",
                    "-o", "PermitLocalCommand=no",
                    "-o", "UpdateHostKeys=no",
                    "-o", "LogLevel=ERROR"]
        if let identity = endpoint.identityFile {
            args += ["-i", identity, "-o", "IdentitiesOnly=yes"]
        }
        args += ["\(endpoint.user)@\(endpoint.host)", remoteCommand]
        return args
    }
}
