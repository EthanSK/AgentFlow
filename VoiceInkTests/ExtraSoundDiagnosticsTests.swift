import Foundation
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
@MainActor
struct ExtraSoundDiagnosticsTests {
    private func withFolder(_ body: (URL, UserDefaults) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "ExtraSoundDiagnosticsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        try body(folder, defaults)
    }

    private func request(_ folder: URL, build: String, until: Date) throws {
        let data = try JSONSerialization.data(withJSONObject: ["build": build, "expiresAt": until.timeIntervalSince1970])
        try data.write(to: folder.appending(path: "request.json"))
    }

    @Test func publicInstallStaysOffWithoutAnInstallerRequest() throws {
        try withFolder { folder, defaults in
            let logs = LogExporter(defaults: defaults, extraFolder: folder, build: "test", observeWake: false)
            logs.recordSound(role: "start", place: 0.5, outcome: "accepted", seconds: 0.4)
            #expect(logs.extraUntil == nil)
            #expect(logs.extraCount == 0)
            #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "sounds.json").path))
        }
    }

    @Test func relaunchKeepsTheOriginalDeadlineAndSavedOutcomes() throws {
        try withFolder { folder, defaults in
            let now = Date(), until = now.addingTimeInterval(10800)
            try request(folder, build: "test", until: until)
            let first = LogExporter(defaults: defaults, extraFolder: folder, build: "test", now: { now }, observeWake: false)
            first.recordSound(role: "stop", place: 0.2, outcome: "gong accepted", seconds: 1.8)
            let second = LogExporter(defaults: defaults, extraFolder: folder, build: "test", now: { now.addingTimeInterval(3600) }, observeWake: false)
            #expect(second.extraUntil?.timeIntervalSince1970 == until.timeIntervalSince1970)
            #expect(second.extraCount == 1)
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.appending(path: "sounds.json").path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
            first.stopExtraDiagnostics()
            second.stopExtraDiagnostics()
        }
    }

    @Test func expiryAndWakeClearOwnedFilesAndDisableFurtherCollection() throws {
        try withFolder { folder, defaults in
            var now = Date()
            try request(folder, build: "test", until: now.addingTimeInterval(10))
            let unrelated = folder.appending(path: "keep.txt")
            try Data("keep".utf8).write(to: unrelated)
            let logs = LogExporter(defaults: defaults, extraFolder: folder, build: "test", now: { now }, observeWake: false)
            logs.recordSound(role: "start", place: 0.5, outcome: "accepted", seconds: 0.5)
            now = now.addingTimeInterval(11)
            logs.refreshExtraDiagnostics()
            logs.recordSound(role: "stop", place: 1, outcome: "accepted", seconds: 4)
            #expect(logs.extraUntil == nil)
            #expect(logs.extraCount == 0)
            #expect(!logs.extraClearFailed)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["keep.txt"])
        }
    }

    @Test func stopAndClearSurvivesRelaunchAndDoesNotRenewThisBuild() throws {
        try withFolder { folder, defaults in
            try request(folder, build: "test", until: Date().addingTimeInterval(10800))
            let logs = LogExporter(defaults: defaults, extraFolder: folder, build: "test", observeWake: false)
            logs.recordSound(role: "stop", place: 0.8, outcome: "accepted", seconds: 2)
            logs.stopExtraDiagnostics()
            let relaunched = LogExporter(defaults: defaults, extraFolder: folder, build: "test", observeWake: false)
            #expect(relaunched.extraUntil == nil)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        }
    }

    @Test func anotherBuildAndOverdueRequestsCannotKeepCollecting() throws {
        try withFolder { folder, defaults in
            for (build, until) in [("old", Date().addingTimeInterval(10800)),
                                   ("test", Date().addingTimeInterval(-1)),
                                   ("test", Date(timeIntervalSince1970: 1e50))] {
                try request(folder, build: build, until: until)
                try Data("[]".utf8).write(to: folder.appending(path: "sounds.json"))
                let logs = LogExporter(defaults: defaults, extraFolder: folder, build: "test", observeWake: false)
                #expect(logs.extraUntil == nil)
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
            }
        }
    }

    @Test func savedDetailsStayBoundedAndContainOnlySoundMetadata() throws {
        try withFolder { folder, defaults in
            try request(folder, build: "test", until: Date().addingTimeInterval(10800))
            let logs = LogExporter(defaults: defaults, extraFolder: folder, build: "test", observeWake: false)
            for _ in 0..<300 {
                logs.recordSound(role: "stop", place: 0.8, outcome: "gong accepted", seconds: 2)
            }
            let data = try Data(contentsOf: folder.appending(path: "sounds.json"))
            let rows = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            #expect(rows.count == 256 && logs.extraCount == 256)
            #expect(data.count < 64000)
            #expect(rows.allSatisfy { Set($0.keys) == ["at", "role", "place", "outcome", "seconds"] })
            logs.stopExtraDiagnostics()
        }
    }
}
