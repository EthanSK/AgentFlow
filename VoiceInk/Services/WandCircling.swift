import Darwin
import Foundation
import Security
import ImageIO

/// One ledger per recording, retained across pause and resume. Do not hash or
/// repeatedly capture a subject to see if it changed. Explicit shots stay available.
struct CircledAreas {
    private(set) var accepted: [CGRect] = []
    // Only the newest continuous loop can replace its own image. A new
    // session, different target, pause or stale request breaks the chain.
    private var latest: (gesture: Double, finished: Double, path: URL)?
    func replacement(for request: CircledRequest, since: Double) -> URL? {
        guard let first = request.replacing, first >= since, first <= request.started,
              let latest, latest.gesture == first, request.started >= latest.finished,
              let old = accepted.last else { return nil }
        let rect = request.rect, overlap = rect.intersection(old)
        let previousArea = old.width * old.height
        guard !overlap.isNull, overlap.width * overlap.height >= 0.90 * previousArea,
              rect.width * rect.height >= 1.35 * previousArea else { return nil }
        return latest.path
    }
    func allows(_ rect: CGRect) -> Bool {
        let area = rect.width * rect.height
        guard rect.width >= 24, rect.height >= 24, area <= 16_000_000 else { return false }
        return !accepted.contains { old in
            let common = old.intersection(rect)
            let other = old.width * old.height
            let small = min(area,other)
            return !common.isNull && max(area,other) <= 2*small && common.width*common.height >= 0.60*small
        }
    }
    mutating func commit(_ request: CircledRequest, file: URL) {
        // Remember every accepted footprint for deduplication, even after
        // the draft has replaced its image. Shrinking back is not a new target.
        accepted.append(request.rect)
        latest = (request.replacing ?? request.finished, request.finished, file)
    }
}

struct CircledRequest {
    let rect: CGRect
    let started: Double
    let finished: Double
    let replacing: Double?
    init?(_ input: [Double], replacing: Double? = nil) {
        if let replacing, !replacing.isFinite || replacing <= 0 || replacing > (input.first ?? 0) { return nil }
        self.replacing = replacing
        guard input.count == 6, input.allSatisfy(\.isFinite),
              input[1] > input[0], input[1]-input[0] <= 8,
              abs(input[2]) < 1e6, abs(input[3]) < 1e6,
              input[4] >= 24, input[5] >= 24, input[4]*input[5] <= 16_000_000 else { return nil }
        started = input[0]; finished = input[1]
        rect = CGRect(x:input[2],y:input[3],width:input[4],height:input[5])
    }
    func fresh(since: Double, now: Double) -> Bool {
        since > 0 && started >= since && finished <= now && now-finished < 0.6
    }

    // Six doubles are the original request. Revisions prepend a -2 tag and
    // the first gesture's end time. An older peer rejects the negative start.
    static func read(from fd: Int32) -> Self? {
        var fields = [Double](repeating: 0, count: 6)
        guard fields.withUnsafeMutableBytes({ recv(fd, $0.baseAddress, $0.count, MSG_WAITALL) }) == 48 else { return nil }
        guard fields[0] == -2 else { return Self(fields) }
        let gesture = fields[1]
        var tail = [Double](repeating: 0, count: 2)
        guard tail.withUnsafeMutableBytes({ recv(fd, $0.baseAddress, $0.count, MSG_WAITALL) }) == 16 else { return nil }
        return Self(Array(fields.dropFirst(2)) + tail, replacing: gesture)
    }
}

/// The actual hardware edge closes the private connection even if the UI thread
/// is busy. Starting again never revives a pending request.
final class CircleMicrophone: @unchecked Sendable {
    static let shared = CircleMicrophone()
    private let lock = NSLock()
    private var start: Double = 0
    private var channel: Int32 = -1
    func changed(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        if on != (start > 0) {
            start = on ? ProcessInfo.processInfo.systemUptime : 0
            if !on && channel >= 0 { shutdown(channel,SHUT_RDWR) }
        }
    }
    var since: Double { lock.lock(); defer { lock.unlock() }; return start }
    func attach(_ fd: Int32) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard start > 0, channel == -1 else { return false }
        channel = fd
        return true
    }
    func detach(_ fd: Int32) {
        lock.lock(); defer { lock.unlock() }
        if channel == fd { channel = -1 }
    }
    // After sending its PNG, Wand Receiver waits for acceptance on this same
    // stream. A timeout or cancellation while the main queue was busy must not
    // replace the draft. Never apply the gesture admission age to image transfer.
    func awaitingAcceptance(_ fd: Int32, since epoch: Double) -> Bool {
        var byte: UInt8 = 0
        guard recv(fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT) == -1, errno == EAGAIN else { return false }
        lock.lock(); defer { lock.unlock() }
        return start > 0 && start == epoch && channel == fd
    }
    func invalidate() {
        lock.lock(); defer { lock.unlock() }
        if channel >= 0 { shutdown(channel,SHUT_RDWR) }
    }
}

/// “Agent Flow circling” is independent of fire or preview. Only the current
/// recording card can accept a private crop. Its timestamp and prose anchor are
/// frozen before the Receiver reads any pixels.
@MainActor
final class WandCircling {
    static let shared = WandCircling()
    private weak var owner: RecordingSession?
    private var began = 0.0
    private var ticket: UUID?
    private let server = CircleServer()
    func refresh(_ session: RecordingSession) {
        guard session.admitsCircling else {
            if session === owner { end(session) }
            return
        }
        guard owner !== session else { return }
        if let previous = owner { end(previous) }
        owner = session
        began = ProcessInfo.processInfo.systemUptime
        server.open()
    }
    func end(_ session: RecordingSession) {
        guard session === owner else { return }
        CirclingAcknowledgement.shared.clear()
        owner = nil; ticket = nil; began = 0
        CircleMicrophone.shared.invalidate()
        server.stop()
    }
    struct Ticket {
        let id = UUID()
        let request: CircledRequest, previous: URL?, instant: Date, anchor: String, mic: Double
    }
    func reserve(_ request: CircledRequest) -> Ticket? {
        let now = ProcessInfo.processInfo.systemUptime, mic = CircleMicrophone.shared.since
        guard mic > 0, ticket == nil, let owner, owner.admitsCircling,
              request.fresh(since:max(began,mic),now:now) else { return nil }
        let previous = owner.circledAreas.replacement(for:request,since:max(began,mic))
        if request.replacing != nil {
            guard previous != nil else { return nil }
        } else if !owner.circledAreas.allows(request.rect) { return nil }
        let hold = Ticket(request:request,previous:previous,instant:Date(timeIntervalSinceNow:request.finished-now),
                          anchor:owner.partialTranscript,mic:mic)
        ticket = hold.id
        return hold
    }
    func finish(_ hold: Ticket, file: URL?) -> Bool {
        guard ticket == hold.id else { return false }
        ticket = nil
        guard let file, let owner, owner.admitsCircling, CircleMicrophone.shared.since == hold.mic,
              let image = LiveSelectionReference(screenshotURL:file) else { return false }
        if let previous = hold.previous {
            guard owner.circledAreas.replacement(for:hold.request,since:max(began,hold.mic)) == previous,
                  owner.replaceCircledScreenshot(previous, with:image) else { return false }
        } else {
            owner.recordLiveSelection(image.timed(at:hold.instant),spokenAnchor:hold.anchor,focusReturn:.deferred)
            guard owner.liveSelectionReferences.contains(where:{ $0.referencesScreenshot(file) }) else { return false }
        }
        owner.circledAreas.commit(hold.request,file:file)
        CirclingAcknowledgement.shared.show(sessionID:owner.id)
        ScreenshotFeedback.circled()
        return true
    }
}

/// One client at a time. Nothing on the microphone or main queue waits for
/// signing checks, ScreenCaptureKit, a socket read or an image write.
private final class CircleServer: @unchecked Sendable {
    private let queue = DispatchQueue(label:"agentflow.wand.circling",qos:.utility)
    private let path = FileManager.default.temporaryDirectory.appendingPathComponent("af-circling-v1.sock").path
    private var source: DispatchSourceRead?
    private var occupied = false
    func open() { queue.async { self.listenForWand() } }
    func stop() { queue.async {
        guard let current = self.source else { return }
        self.source = nil; current.cancel(); unlink(self.path)
    }}
    private func listenForWand() {
        guard source == nil else { return }
        let fd = socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un()
        guard path.utf8.count < MemoryLayout.size(ofValue:addr.sun_path),
              fcntl(fd,F_SETFD,FD_CLOEXEC) == 0, fcntl(fd,F_SETFL,O_NONBLOCK) == 0 else { close(fd); return }
        addr.sun_family = sa_family_t(AF_UNIX); addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of:&addr.sun_path) { $0.copyBytes(from:Array(path.utf8)+[0]) }
        var metadata = stat()
        if lstat(path,&metadata) == 0 {
            guard metadata.st_uid == geteuid(), metadata.st_mode & S_IFMT == S_IFSOCK else { close(fd); return }
            unlink(path)
        }
        let bound = withUnsafePointer(to:&addr) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.bind(fd,$0,socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path,0o600) == 0, Darwin.listen(fd,2) == 0 else { close(fd); return }
        let listener = DispatchSource.makeReadSource(fileDescriptor:fd,queue:queue)
        listener.setCancelHandler { close(fd) }
        listener.setEventHandler { [weak self] in
            guard let self, self.source?.handle == UInt(fd) else { return }
            let client = Darwin.accept(fd,nil,nil)
            guard client >= 0 else { return }
            guard !self.occupied, fcntl(client,F_SETFL,0) == 0, prepareCircleChannel(client),
                  CircleMicrophone.shared.attach(client) else { close(client); return }
            self.occupied = true
            DispatchQueue.global(qos:.utility).async {
                self.receive(client)
                CircleMicrophone.shared.detach(client)
                close(client)
                self.queue.async { self.occupied = false }
            }
        }
        source = listener; listener.resume()
    }
    private func receive(_ fd:Int32) {
        guard signedPeer(fd,bundle:"com.ethansk.wand-receiver") != nil else { return }
        guard let request = CircledRequest.read(from: fd) else { return }
        let hold = DispatchQueue.main.sync { WandCircling.shared.reserve(request) }
        guard let hold else { return }
        let file = readImage(fd)
        let accepted = DispatchQueue.main.sync {
            let pending = CircleMicrophone.shared.awaitingAcceptance(fd, since: hold.mic)
            // finish(nil) also releases the reservation on a failed transfer.
            return WandCircling.shared.finish(hold, file: pending ? file : nil)
        }
        if accepted {
            var ok:UInt8 = 2
            _ = send(fd,&ok,1,0)
        } else if let file { try? FileManager.default.removeItem(at:file) }
    }
    private func readImage(_ fd:Int32) -> URL? {
        var allow: UInt8 = 1, length: UInt32 = 0
        guard send(fd,&allow,1,0) == 1, recv(fd,&length,4,MSG_WAITALL) == 4 else { return nil }
        let n = Int(UInt32(bigEndian:length))
        guard (1...32*1024*1024).contains(n) else { return nil }
        var png = Data(count:n)
        guard png.withUnsafeMutableBytes({recv(fd,$0.baseAddress,n,MSG_WAITALL)}) == n,
              let source = CGImageSourceCreateWithData(png as CFData,nil),
              CGImageSourceGetType(source) as String? == "public.png", CGImageSourceGetCount(source) == 1 else { return nil }
        let dir = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("AgentFlow/Circling",isDirectory:true)
        let url = dir.appendingPathComponent("Circled-\(UUID().uuidString).png")
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try png.write(to:url,options:.withoutOverwriting)
            return url
        } catch { return nil }
    }
}
/// Validate the opposite end of this connected local stream, before sending any
/// request or image. A process name or a PID from a notification is insufficient.
private func signedPeer(_ fd: Int32, bundle: String) -> pid_t? {
    var uid = uid_t(), gid = gid_t(), token = audit_token_t()
    var size = socklen_t(MemoryLayout.size(ofValue: token))
    guard getpeereid(fd,&uid,&gid) == 0, uid == geteuid(),
          getsockopt(fd,SOL_LOCAL,LOCAL_PEERTOKEN,&token,&size) == 0,
          size == MemoryLayout.size(ofValue:token) else { return nil }
    let bytes = withUnsafeBytes(of:token) { Data($0) }
    let none = SecCSFlags(rawValue:0)
    var own: SecCode?, installed: SecStaticCode?, info: CFDictionary?, peer: SecCode?, requirement: SecRequirement?
    guard SecCodeCopySelf(none,&own) == errSecSuccess, let own,
          SecCodeCopyStaticCode(own,none,&installed) == errSecSuccess, let installed,
          SecCodeCopySigningInformation(installed,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
          let team = (info as? [String:Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
          !team.isEmpty, team.allSatisfy({$0.isLetter || $0.isNumber}),
          SecCodeCopyGuestWithAttributes(nil,[kSecGuestAttributeAudit:bytes] as CFDictionary,none,&peer) == errSecSuccess,
          let peer else { return nil }
    let rule = "anchor apple generic and identifier \"\(bundle)\" and certificate leaf[subject.OU] = \"\(team)\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    var pid: pid_t = 0; size = socklen_t(MemoryLayout<pid_t>.size)
    guard SecRequirementCreateWithString(rule as CFString,none,&requirement) == errSecSuccess, let requirement,
          SecCodeCheckValidity(peer,none,requirement) == errSecSuccess,
          getsockopt(fd,SOL_LOCAL,LOCAL_PEERPID,&pid,&size) == 0, pid > 0 else { return nil }
    return pid
}

private func prepareCircleChannel(_ fd: Int32) -> Bool {
    var yes: Int32 = 1, limit = timeval(tv_sec:3,tv_usec:0)
    let width = socklen_t(MemoryLayout.size(ofValue:limit))
    return fcntl(fd,F_SETFD,FD_CLOEXEC) == 0 &&
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,4) == 0 &&
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&limit,width) == 0 &&
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&limit,width) == 0
}
