// Captures the local Codex conversation once for a recording and queues its final prompt.
import AppKit
import ApplicationServices
import Foundation
import SQLite3

struct CodexRecordingTarget: Equatable, Sendable {
    static let preferenceKey = "queueToRecordingStartCodexChat"
    let id: UUID
    let name: String
    let executable: URL

    /// Extraction of CodexRecordingCapture.atStart's existing CLI lookup, shared by
    /// dictation and event metadata without changing either route's authority. — GPT-6.1 Sol
    static func executable(in bundleURL: URL) -> URL? {
        let resources = bundleURL.appendingPathComponent("Contents/Resources")
        return ["codex-cli/CodexCLI.app/Contents/MacOS/codex", "codex"]
            .map { resources.appendingPathComponent($0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// A short-lived CLI producer writes to the owning chat's queue. Never resume a
    /// second writer. A failure or indeterminate receipt must never trigger a paste.
    func enqueue(_ message: String) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = executable
            process.arguments = ["queue", "--thread", id.uuidString.lowercased(), "--message=" + message]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return false }
            let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: deadline)
            process.waitUntilExit()
            deadline.cancel()
            return process.terminationReason == .exit && process.terminationStatus == 0
        }.value
    }
}

enum CodexRecordingRoute: Equatable {
    case detecting, unavailable
    case chat(CodexRecordingTarget)
    case newChat(UUID)

    /// Codex mode keeps the same finished prompt on the clipboard for manual paste.
    /// Copy once, before waiting on the queue, including when detection was inconclusive.
    @MainActor func deliver(_ prompt: String, copy: (String) -> Bool,
                            create: (UUID, String) async -> Bool = { await CodexNewChat.create(id: $0, prompt: $1) },
                            enqueue: (CodexRecordingTarget, String) async -> Bool = { await $0.enqueue($1) })
        async -> (copied: Bool, queued: Bool) {
        let copied = copy(prompt)
        switch self {
        case .chat(let target): return (copied, await enqueue(target, prompt))
        case .newChat(let id): return (copied, await create(id, prompt))
        case .detecting, .unavailable: return (copied, false)
        }
    }
}

struct CodexRecordingCapture {
    let mode: ModeConfig
    let lookup: Task<CodexRecordingTarget?, Never>
    var send: RecordingCodexSend?

    /// Freeze the chosen window, pane and UUID synchronously. After this point
    /// the only permitted lookup checks that same ID at the original instant.
    /// In particular a later focus/title change cannot donate a destination.
    @MainActor static func forSend(_ intent: CodexSendIntent) -> Self? {
        var mode = ModeRuntimeResolver.modeSnapshot(forPasteTargetBundleIdentifier: "com.openai.codex")
            .flatMap { $0.isEnabled && $0.outputMode == .paste ? $0 : nil }
            ?? ModeConfig(name: "Codex", isAIEnhancementEnabled: false)
        mode.customCommand = nil
        if intent == .newChat {
            guard CodexNewChat.executable != nil else { return nil }
            return Self(mode: mode, lookup: Task { nil }, send: RecordingCodexSend(newChatID: UUID()))
        }

        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
            .filter { !$0.isTerminated && CodexConversationContextReader.isSupportedCodexApplication($0, fileManager: .default) }
        guard apps.count == 1, let app = apps.first, let bundle = app.bundleURL,
              let cli = CodexRecordingTarget.executable(in: bundle) else { return nil }
        let pid = app.processIdentifier
        let launch = app.launchDate
        let ax = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(ax, 0.10)
        guard let window = element(ax, kAXFocusedWindowAttribute),
              let title = value(window, kAXTitleAttribute) as? String, !title.isEmpty,
              let focused = element(ax, kAXFocusedUIElementAttribute) else { return nil }
        let pane = conversation(in: window, focused: focused, requireFocus: true)
        let candidates = pane == .main ? localIDs(named: title) : []
        guard let id = pinnedID(pane, mainCandidates: candidates) else { return nil }
        let name: String
        if case .side = pane {
            guard let side = CodexSelectionThreadTitleReader.title(for: id.uuidString.lowercased()) else { return nil }
            name = side
        } else { name = title }
        guard !app.isTerminated, let stillFocused = element(ax, kAXFocusedUIElementAttribute),
              CFEqual(focused, stillFocused), let stillSelected = element(ax, kAXFocusedWindowAttribute),
              CFEqual(window, stillSelected), value(window, kAXTitleAttribute) as? String == title else { return nil }
        let instant = Date()
        return Self(mode: mode, lookup: Task.detached(priority: .userInitiated) {
            guard CodexConversationContextReader.localChatActivity(id, pid: pid, launchedAt: launch, at: instant) == true
                else { return nil }
            return CodexRecordingTarget(id: id, name: name, executable: cli)
        }, send: RecordingCodexSend(currentID: id))
    }

    static func pinnedID(_ pane: Pane, mainCandidates: [UUID]) -> UUID? {
        switch pane {
        case .main: mainCandidates.count == 1 ? mainCandidates.first : nil
        case .side(let id): id
        case .unknown: nil
        }
    }

    @MainActor static func atStart(frontmost app: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> Self? {
        guard UserDefaults.standard.bool(forKey: CodexRecordingTarget.preferenceKey),
              let app,
              CodexConversationContextReader.isSupportedCodexApplication(app, fileManager: .default),
              let bundleURL = app.bundleURL,
              let mode = ModeRuntimeResolver.modeSnapshot(forPasteTargetBundleIdentifier: app.bundleIdentifier),
              mode.isEnabled, mode.outputMode == .paste, mode.autoSendKey != .none else { return nil }
        let pid = app.processIdentifier
        let launchedAt = app.launchDate
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.15)
        let window = element(application, kAXFocusedWindowAttribute)
        let name = window.flatMap { value($0, kAXTitleAttribute) as? String }
        let focused = element(application, kAXFocusedUIElementAttribute)
        let instant = Date()
        return Self(mode: mode, lookup: Task.detached(priority: .userInitiated) {
            guard let window, let name, !name.isEmpty else { return nil }
            let id: UUID
            let chatName: String
            let pane = conversation(in: window, focused: focused)
            guard value(window, kAXTitleAttribute) as? String == name else { return nil }
            switch pane {
            case .main:
                let candidates = localIDs(named: name)
                func activeChat(at date: Date) -> UUID? {
                    singleActiveChat(candidates, activity: {
                        CodexConversationContextReader.localChatActivity($0, pid: pid, launchedAt: launchedAt, at: date)
                    })
                }
                if let match = activeChat(at: instant) {
                    id = match
                } else {
                    // Codex can report the newly opened chat several seconds after its
                    // composer is visible. Only confirm the single original candidate,
                    // while its original title and pane still agree. Never retarget.
                    guard candidates.count == 1 else { return nil }
                    var confirmed: UUID?
                    for delay in [1, 2, 3] {
                        try? await Task.sleep(for: .seconds(delay))
                        guard !Task.isCancelled,
                              value(window, kAXTitleAttribute) as? String == name else { return nil }
                        if let match = activeChat(at: Date()), conversation(in: window, focused: element(application, kAXFocusedUIElementAttribute)) == .main,
                           value(window, kAXTitleAttribute) as? String == name {
                            confirmed = match
                            break
                        }
                    }
                    guard let confirmed else { return nil }
                    id = confirmed
                }
                chatName = name
            case .side(let sideID):
                guard CodexConversationContextReader.localChatActivity(sideID, pid: pid, launchedAt: launchedAt, at: instant) == true,
                      let sideName = CodexSelectionThreadTitleReader.title(for: sideID.uuidString.lowercased()) else { return nil }
                id = sideID
                chatName = sideName
            case .unknown: return nil
            }
            guard let cli = CodexRecordingTarget.executable(in: bundleURL) else { return nil }
            return CodexRecordingTarget(id: id, name: chatName, executable: cli)
        })
    }

    private static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func element(_ source: AXUIElement, _ key: String) -> AXUIElement? {
        guard let result = value(source, key), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }

    /// Codex's window title names its main conversation. A nearer side tab wins
    /// over the main landmark. With no focused composer, require a single main
    /// Conversation region. Prune the transcript so cost does not grow with speech.
    enum Pane: Equatable { case main, side(UUID), unknown }

    static func sidePane(identifier: String?) -> Pane {
        let prefix = "app-shell-tab-panel-sidechat:"
        guard let identifier, identifier.hasPrefix(prefix),
              let id = UUID(uuidString: String(identifier.dropFirst(prefix.count))) else { return .unknown }
        return .side(id)
    }

    private static func isCodexConversation(_ node: AXUIElement) -> Bool {
        value(node, kAXDescriptionAttribute) as? String == "Conversation"
            && (value(node, "AXDOMClassList") as? [String])?.contains("thread-scroll-container") == true
    }

    private static func conversation(in window: AXUIElement, focused: AXUIElement?, requireFocus: Bool = false) -> Pane {
        var node = focused
        var inConversation = false
        var pane = Pane.unknown
        let editor = focused.flatMap { value($0, "AXDOMClassList") as? [String] }?.contains("ProseMirror") == true
        var inComposer = false
        for _ in 0..<60 {
            guard let current = node else { break }
            if CFEqual(current, window) { if (inConversation || inComposer) && pane != .unknown { return pane }; break }
            if editor && !inComposer {
                // The desktop composer is a sibling of the Conversation region.
                inComposer = (value(current, "AXDOMClassList") as? [String])?.contains {
                    $0.hasPrefix("ComposerLayoutBody-")
                } == true
            }
            let subrole = value(current, kAXSubroleAttribute) as? String
            if subrole == "AXTabPanel" || value(current, kAXRoleAttribute) as? String == "AXTabPanel" {
                guard inConversation || inComposer else { return .unknown }
                pane = sidePane(identifier: value(current, "AXDOMIdentifier") as? String)
                guard pane != .unknown else { return .unknown }
            }
            if subrole == "AXLandmarkMain" && pane == .unknown { pane = .main }
            if isCodexConversation(current) { inConversation = true }
            node = element(current, kAXParentAttribute)
        }
        guard !requireFocus else { return .unknown }
        var pending = [(window, false)]
        var seen = 0
        var found = false
        while let (item, insideMain) = pending.popLast() {
            seen += 1
            guard seen <= 1200, let role = value(item, kAXRoleAttribute) as? String else { return .unknown }
            guard ["AXWindow", "AXGroup", "AXWebArea", "AXScrollArea", "AXSplitGroup", "AXTabPanel"].contains(role) else { continue }
            let subrole = value(item, kAXSubroleAttribute) as? String
            let isMain = insideMain || subrole == "AXLandmarkMain"
            if role == "AXTabPanel" || subrole == "AXTabPanel" { return .unknown }
            if value(item, kAXDescriptionAttribute) as? String == "Conversation" {
                guard isMain, !found, isCodexConversation(item) else { return .unknown }
                found = true
                continue
            }
            if ["AXLandmarkNavigation", "AXLandmarkBanner"].contains(subrole ?? "") { continue }
            guard let children = value(item, kAXChildrenAttribute) as? [AXUIElement] else { return .unknown }
            pending.append(contentsOf: children.map { ($0, isMain) })
        }
        return found ? .main : .unknown
    }

    static func singleActiveChat(_ candidates: [UUID], activity: (UUID) -> Bool?) -> UUID? {
        var match: UUID?
        for id in candidates {
            guard let active = activity(id) else { return nil }
            if active {
                guard match == nil else { return nil }
                match = id
            }
        }
        return match
    }

    static func localIDs(named title: String, databaseURL: URL = FileManager.default
        .homeDirectoryForCurrentUser.appendingPathComponent(".codex/state_5.sqlite")) -> [UUID] {
        var database: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return []
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        let sql = "SELECT id FROM threads WHERE archived = 0 AND COALESCE(NULLIF(name,''), title) = ?1 LIMIT 9"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        return title.withCString { pointer in
            guard sqlite3_bind_text(statement, 1, pointer, -1, nil) == SQLITE_OK else { return [] }
            var ids: [UUID] = []
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                guard ids.count < 8, let raw = sqlite3_column_text(statement, 0),
                      let id = UUID(uuidString: String(cString: raw)) else { return [] }
                ids.append(id)
                status = sqlite3_step(statement)
            }
            return status == SQLITE_DONE ? ids : []
        }
    }
}

/// A single-use delivery right belongs to the fresh recording, never a preference,
/// a retry in History, the currently focused field or the next capture.
@MainActor
final class RecordingCodexSend {
    private let currentID: UUID?
    let newChatID: UUID?
    private var claimed = false

    init(currentID: UUID) { self.currentID = currentID; newChatID = nil }
    init(newChatID: UUID) { currentID = nil; self.newChatID = newChatID }

    func claim() -> Bool {
        guard !claimed else { return false }
        claimed = true
        return true
    }

    func destination(_ candidate: CodexRecordingRoute?) -> CodexRecordingRoute {
        if let newChatID { return candidate == .newChat(newChatID) ? .newChat(newChatID) : .unavailable }
        guard case .chat(let chat) = candidate, chat.id == currentID else { return .unavailable }
        return .chat(chat)
    }
}

/// Agent Bridge creates one local, persistent Codex thread and queues its first
/// turn by ID. Never open a composer, press Return, or retry an uncertain result.
enum CodexNewChat {
    static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Applications"), URL(fileURLWithPath: "/Applications")]
            .map { $0.appendingPathComponent("Agent Bridge.app/Contents/Resources/bin/agent-bridge") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    struct Receipt: Decodable {
        struct Result: Decodable {
            let threadId: UUID
            let queued: Bool
            let queueOnly: Bool
            let messageId: String
            let alias: String
            let cwd: String
        }
        let version: Int
        let id: UUID
        let state: String
        let result: Result
    }

    static func create(id: UUID, prompt: String) async -> Bool {
        guard let executable else { return false }
        return await Task.detached(priority: .userInitiated) {
            run(id: id, prompt: prompt, executable: executable, home: FileManager.default.homeDirectoryForCurrentUser)
        }.value
    }

    static func run(id: UUID, prompt: String, executable: URL, home: URL) -> Bool {
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, prompt.utf16.count <= 48_000
            else { return false }
        let token = id.uuidString.lowercased()
        let workspace = home.appendingPathComponent("Agent Workspace/Agent Flow/" + token, isDirectory: true)
        let request: [String: Any] = [
            "version": 1, "id": token, "operation": "create", "expiresAt": Date().timeIntervalSince1970 + 45,
            "arguments": ["cwd": workspace.path, "sandbox": "workspace-write", "prompt": prompt]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: request), data.count <= 65_536 else { return false }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["control", "local", "codex"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [home.appendingPathComponent("bin").path, home.appendingPathComponent(".local/bin").path,
                       "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        process.environment = env
        do {
            let manager = FileManager.default
            let parent = workspace.deletingLastPathComponent()
            let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
            try manager.createDirectory(at: parent, withIntermediateDirectories: true, attributes: permissions)
            guard parent.resolvingSymlinksInPath().path == parent.path else { return false }
            // A fresh leaf also refuses duplicate invocation for this recording.
            try manager.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: permissions)
            process.currentDirectoryURL = workspace
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 50, execute: timeout)
            defer { timeout.cancel() }
            do { try input.fileHandleForWriting.write(contentsOf: data) }
            catch { try? input.fileHandleForWriting.close(); return false }
            try input.fileHandleForWriting.close()
            let bytes = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationReason == .exit, process.terminationStatus == 0,
                  bytes.count <= 524_288, let reply = try? JSONDecoder().decode(Receipt.self, from: bytes),
                  reply.version == 1, reply.id == id, reply.state == "accepted",
                  reply.result.queued, reply.result.queueOnly, reply.result.cwd == workspace.path,
                  reply.result.alias == "control-" + token, reply.result.messageId == "msg-" + token
                else { return false }
            return true
        } catch { return false }
    }
}
