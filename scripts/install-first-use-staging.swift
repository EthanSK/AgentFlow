import Darwin
import Foundation

// A first-use install publishes a new app exclusively. It never owns an
// installed copy, so recovery only reconciles its temporary build payload.
struct FirstInstallStaging {
    let destination: URL
    let applications: [URL]
    let state: URL

    func run(reconcileOnly: Bool = false, build: (URL) throws -> Void) throws {
        let lock = try acquireLock()
        defer { close(lock) }
        try reconcile()
        if reconcileOnly { return }

        let parent = destination.deletingLastPathComponent()
        guard !exists(destination) else { throw StagingFailure("Agent Flow is already installed.") }
        let root = try allocate(near: parent)
        let identity = try directoryIdentity(root)
        let transaction = Transaction(root: root.path, destination: destination.path, identity: identity)
        do {
            try JSONEncoder().encode(transaction).write(to: journal, options: [.atomic])
        } catch {
            // No worker has received the location yet.
            _ = rmdir(root.path)
            throw error
        }

        do {
            let payload = root.appendingPathComponent("payload.noindex", isDirectory: true)
            try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            let candidate = payload.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
            try buildWithWorkerLock { try build(candidate) }
            let finishedWorker = try acquireLock(named: "worker.lock")
            defer { close(finishedWorker) }
            try validateRoot(root, near: parent, expected: identity)
            try validateContents(root)
            _ = try directoryIdentity(candidate)
            // A different installer can land between the worker's final check
            // and this rename. Darwin's exclusive rename preserves that app.
            guard renamex_np(candidate.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
                throw systemFailure("Could not publish the first Agent Flow install")
            }
        } catch {
            do { try reconcile() }
            catch { report("Staging preserved for recovery: \(error)") }
            throw error
        }
        try reconcile()
    }

    private func allocate(near parent: URL) throws -> URL {
        if let root = try? nativeReplacementDirectory(near: parent),
           (try? validateRoot(root, near: parent)) != nil {
            return root
        }
        for base in [FileManager.default.temporaryDirectory, state] {
            let resolved = base.resolvingSymlinksInPath()
            guard let baseInfo = try? directoryIdentity(resolved),
                  let parentInfo = try? directoryIdentity(parent.resolvingSymlinksInPath()),
                  baseInfo.device == parentInfo.device, outsideApplications(resolved) else { continue }
            let template = resolved.appendingPathComponent("agent-flow-install.XXXXXX").path
            var bytes = Array(template.utf8CString)
            let root = bytes.withUnsafeMutableBufferPointer { buffer in
                mkdtemp(buffer.baseAddress!).map { URL(fileURLWithPath: String(cString: $0), isDirectory: true) }
            }
            if let root, (try? validateRoot(root, near: parent)) != nil { return root }
        }
        throw StagingFailure("No temporary staging directory is available outside Applications on the destination filesystem.")
    }

    private func reconcile() throws {
        guard exists(journal) else { return }
        let worker = try acquireLock(named: "worker.lock")
        defer { close(worker) }
        guard let attributes = fileStatus(journal), attributes.st_uid == getuid(),
              (attributes.st_mode & S_IFMT) == S_IFREG else {
            throw StagingFailure("The first-install staging record is foreign: \(journal.path)")
        }
        let transaction = try JSONDecoder().decode(Transaction.self, from: Data(contentsOf: journal))
        guard transaction.destination == destination.path else {
            throw StagingFailure("A first-install record belongs to a different destination: \(journal.path)")
        }
        let root = URL(fileURLWithPath: transaction.root, isDirectory: true)
        if exists(root) {
            try validateRoot(root, near: destination.deletingLastPathComponent(), expected: transaction.identity)
            try validateContents(root)
            // The lock also belongs to the build worker. An interrupted caller
            // can remove its payload here only after that worker exits.
            try removeOwnedPayload(from: root)
        }
        try FileManager.default.removeItem(at: journal)
    }

    private func removeOwnedPayload(from root: URL) throws {
        let payload = root.appendingPathComponent("payload.noindex")
        let candidate = payload.appendingPathComponent(destination.lastPathComponent)
        if exists(candidate) { try FileManager.default.removeItem(at: candidate) }
        if exists(payload), rmdir(payload.path) != 0 {
            throw systemFailure("Could not remove the empty first-install payload")
        }
        // A foreign file arriving after validation still makes rmdir refuse.
        guard rmdir(root.path) == 0 else {
            throw systemFailure("Could not remove the empty first-install directory")
        }
    }

    private func validateRoot(_ root: URL, near parent: URL, expected: DirectoryIdentity? = nil) throws {
        let identity = try directoryIdentity(root)
        let destinationIdentity = try directoryIdentity(parent.resolvingSymlinksInPath())
        guard outsideApplications(root), identity.device == destinationIdentity.device,
              let attributes = fileStatus(root), attributes.st_uid == getuid(),
              attributes.st_mode & 0o077 == 0, expected == nil || expected == identity else {
            throw StagingFailure("Unsafe or unowned first-install staging: \(root.path)")
        }
    }

    private func validateContents(_ root: URL) throws {
        let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
        if entries.isEmpty { return }
        let payload = root.appendingPathComponent("payload.noindex")
        guard entries == [payload.lastPathComponent], (try? directoryIdentity(payload)) != nil else {
            throw StagingFailure("Unrecognized files in first-install staging: \(root.path)")
        }
        let contents = try FileManager.default.contentsOfDirectory(atPath: payload.path)
        if contents.isEmpty { return }
        let candidate = payload.appendingPathComponent(destination.lastPathComponent)
        guard contents == [candidate.lastPathComponent], (try? directoryIdentity(candidate)) != nil else {
            throw StagingFailure("Unrecognized files in first-install payload: \(payload.path)")
        }
    }

    private func outsideApplications(_ location: URL) -> Bool {
        let paths = [location.standardizedFileURL.path, location.resolvingSymlinksInPath().path]
        let roots = applications.flatMap { [$0.standardizedFileURL.path, $0.resolvingSymlinksInPath().path] }
        return !paths.contains { path in
            roots.contains { root in
                let foldedPath = path.lowercased()
                let foldedRoot = root.lowercased()
                return foldedPath == foldedRoot || foldedPath.hasPrefix(foldedRoot + "/")
            }
        }
    }

    private func buildWithWorkerLock(_ build: () throws -> Void) throws {
        let worker = try acquireLock(named: "worker.lock")
        defer { close(worker) }
        try build()
    }

    private func acquireLock(named name: String = "lock") throws -> Int32 {
        if !exists(state) {
            do {
                try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            } catch {
                if !exists(state) { throw error }
            }
        }
        guard let attributes = fileStatus(state), (attributes.st_mode & S_IFMT) == S_IFDIR,
              attributes.st_uid == getuid(), (attributes.st_mode & 0o077) == 0 else {
            throw StagingFailure("Unsafe first-install state directory: \(state.path)")
        }
        // Both locks survive worker exec. Reopening the worker lock detects a
        // build descendant that outlives its shell while the coordinator is alive.
        let descriptor = open(state.appendingPathComponent(name).path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw systemFailure("Could not open the first-install lock") }
        var attributesOnDisk = stat()
        guard fstat(descriptor, &attributesOnDisk) == 0,
              attributesOnDisk.st_uid == getuid(), (attributesOnDisk.st_mode & S_IFMT) == S_IFREG,
              flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw StagingFailure("Another first-install worker is active or the installer lock is unavailable.")
        }
        return descriptor
    }

    private var journal: URL { state.appendingPathComponent("transaction.json") }
}

enum FirstInstallCommand {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count == 4, ["build", "reconcile"].contains(arguments[0]) else {
            report("Usage: install-first-use-staging.swift <build|reconcile> <home> <app> <installer>")
            exit(2)
        }
        let home = URL(fileURLWithPath: arguments[1], isDirectory: true)
        let caches = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let destination = URL(fileURLWithPath: arguments[2])
        let staging = FirstInstallStaging(
            destination: destination,
            applications: [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")],
            state: caches.appendingPathComponent("com.ethansk.agentflow.first-install"))
        do {
            try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
            try staging.run(reconcileOnly: arguments[0] == "reconcile") { candidate in
                try runBuildWorker([arguments[3], "--build-staged-app", candidate.path])
            }
        } catch {
            report(String(describing: error))
            exit(1)
        }
    }
}

private func runBuildWorker(_ arguments: [String]) throws {
    let command = "/bin/bash"
    var argv: [UnsafeMutablePointer<CChar>?] = ([command] + arguments).map { strdup($0) } + [nil]
    var environment: [UnsafeMutablePointer<CChar>?] = ProcessInfo.processInfo.environment.map {
        strdup("\($0.key)=\($0.value)")
    } + [nil]
    defer {
        argv.dropLast().forEach { free($0) }
        environment.dropLast().forEach { free($0) }
    }
    var pid: pid_t = 0
    let result = posix_spawn(&pid, command, nil, nil, &argv, &environment)
    guard result == 0 else { throw systemFailure("Could not start the staging worker", code: result) }
    var status: Int32 = 0
    var waited: pid_t
    repeat { waited = waitpid(pid, &status, 0) } while waited < 0 && errno == EINTR
    guard waited == pid && status == 0 else { throw StagingFailure("The staging worker did not complete.") }
}

private func nativeReplacementDirectory(near destination: URL) throws -> URL {
    #if AGENT_FLOW_STAGING_FIXTURE
    if let location = ProcessInfo.processInfo.environment["AGENT_FLOW_FIXTURE_NATIVE_DIRECTORY"] {
        return URL(fileURLWithPath: location, isDirectory: true)
    }
    if ProcessInfo.processInfo.environment["AGENT_FLOW_FIXTURE_NATIVE_FAILURE"] == "1" {
        throw StagingFailure("Fixture native failure")
    }
    #endif
    return try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                       appropriateFor: destination, create: true)
}

private struct Transaction: Codable {
    let root: String
    let destination: String
    let identity: DirectoryIdentity
}

private struct DirectoryIdentity: Codable, Equatable {
    let device: Int32
    let inode: UInt64
}

private func directoryIdentity(_ url: URL) throws -> DirectoryIdentity {
    guard let info = fileStatus(url), (info.st_mode & S_IFMT) == S_IFDIR else {
        throw StagingFailure("Expected a real directory at \(url.path)")
    }
    return DirectoryIdentity(device: info.st_dev, inode: info.st_ino)
}

private func exists(_ path: URL) -> Bool { fileStatus(path) != nil }

private func fileStatus(_ path: URL) -> stat? {
    var result = stat()
    return lstat(path.path, &result) == 0 ? result : nil
}

private func systemFailure(_ message: String, code: Int32 = errno) -> StagingFailure {
    StagingFailure("\(message): \(String(cString: strerror(code)))")
}

private struct StagingFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func report(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

FirstInstallCommand.main()
