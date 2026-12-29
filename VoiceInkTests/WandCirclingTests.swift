import AppKit
import Darwin
import Foundation
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

struct WandCirclingTests {
    // Anonymous sockets exercise the real wire format without a microphone,
    // files, permissions, a screenshot or either running application.
    private func decode(_ words: [Double]) throws -> CircledRequest? {
        var pair = [Int32](repeating: -1, count: 2)
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { close(pair[0]); close(pair[1]) }
        let sent = words.withUnsafeBytes { send(pair[1], $0.baseAddress, $0.count, 0) }
        try #require(sent == words.count * MemoryLayout<Double>.size)
        try #require(shutdown(pair[1], SHUT_WR) == 0)
        return CircledRequest.read(from: pair[0])
    }

    @Test func originalAndRevisionHeadersRemainDistinctAndRejectIncompleteInput() throws {
        let fields: [Double] = [12, 14, -90, 40, 200, 100]
        let original = try #require(try decode(fields))
        #expect(original.replacing == nil)
        let revision = try #require(try decode([-2, 12] + fields))
        #expect(revision.started == original.started && revision.finished == original.finished)
        #expect(revision.rect == original.rect)
        #expect(revision.replacing == 12)
        for id in [Double.nan, .infinity, 0, -1, 12.1] {
            #expect(try decode([-2, id] + fields) == nil)
        }
        #expect(try decode(Array(fields.dropLast())) == nil)
        #expect(try decode([-2, 12] + Array(fields.dropLast())) == nil)
    }

    @Test func failedExpansionCanRetryButAnOlderLapCannotOverwriteANewerOne() throws {
        var areas = CircledAreas()
        let original = URL(fileURLWithPath: "/first.png")
        let second = URL(fileURLWithPath: "/second.png")
        let region = try #require(CircledRequest([10, 12, 0, 0, 200, 100]))
        areas.commit(region, file: original)
        let expansion = try #require(CircledRequest([12, 14, -20, -10, 240, 120], replacing: 12))
        #expect(areas.replacement(for: expansion, since: 9) == original)
        // A failed transfer never commits an area. Retry the same bounds on
        // another lap, with the original gesture ID and speech position.
        let retry = try #require(CircledRequest([14, 16, -20, -10, 240, 120], replacing: 12))
        #expect(areas.replacement(for: retry, since: 9) == original)
        #expect(areas.accepted == [region.rect])
        areas.commit(retry, file: second)
        let stale = try #require(CircledRequest([15, 17, -60, -50, 320, 240], replacing: 12))
        #expect(areas.replacement(for: stale, since: 9) == nil)
        let next = try #require(CircledRequest([16, 18, -60, -50, 320, 240], replacing: 12))
        #expect(areas.replacement(for: next, since: 9) == second)
        #expect(areas.replacement(for: next, since: 12.01) == nil)
        #expect(!areas.allows(region.rect) && !areas.allows(retry.rect))
    }

    @Test func cancellationBeforeAcknowledgementRejectsAnAlreadyTransferredCrop() throws {
        let gate = CircleMicrophone()
        var pair = [Int32](repeating: -1, count: 2)
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { gate.detach(pair[0]); close(pair[0]); close(pair[1]) }
        gate.changed(true)
        let epoch = gate.since
        #expect(!gate.awaitingAcceptance(pair[0], since: epoch))
        try #require(gate.attach(pair[0]))
        #expect(gate.awaitingAcceptance(pair[0], since: epoch))
        #expect(!gate.awaitingAcceptance(pair[0], since: epoch - 1))
        #expect(!gate.awaitingAcceptance(pair[1], since: epoch))
        var byte: UInt8 = 7
        try #require(send(pair[1], &byte, 1, 0) == 1)
        #expect(!gate.awaitingAcceptance(pair[0], since: epoch))
        byte = 0
        try #require(recv(pair[0], &byte, 1, MSG_DONTWAIT) == 1)
        #expect(byte == 7)
        #expect(gate.awaitingAcceptance(pair[0], since: epoch))
        try #require(shutdown(pair[1], SHUT_WR) == 0)
        #expect(!gate.awaitingAcceptance(pair[0], since: epoch))
    }

    @Test func ordinaryWatchedScreenshotsAndOtherReferencesCannotReplaceACrop() throws {
        let old = URL(fileURLWithPath: "/first.png"), new = URL(fileURLWithPath: "/second.png")
        let initial = try #require(LiveSelectionReference(screenshotURL: old))
        let changed = try #require(LiveSelectionReference(screenshotURL: new))
        let watched = try #require(LiveSelectionReference(screenshotURL: new, feedback: .macOS))
        let elsewhere = try #require(URL(string: "https://example.invalid/first.png"))
        let selected = try #require(LiveSelectionReference("more text"))
        let typed = try #require(LiveSelectionReference(typedText: "typed later"))
        let other = try #require(LiveSelectionReference(telegramSelectionImageURL: new))
        #expect(initial.enlargingScreenshot(elsewhere, with: changed) == nil)
        #expect(initial.enlargingScreenshot(old, with: initial) == nil)
        #expect(watched.enlargingScreenshot(new, with: initial) == nil)
        for reference in [watched, selected, typed, other] {
            #expect(initial.enlargingScreenshot(old, with: reference) == nil)
        }
    }

    @Test @MainActor func inactiveDraftKeepsTheOriginalAndDoesNotAcknowledgeAReplacement() throws {
        let session = RecordingSession()
        session.microphoneOff = true
        let old = URL(fileURLWithPath: "/first.png"), new = URL(fileURLWithPath: "/second.png")
        let initial = try #require(LiveSelectionReference(screenshotURL: old))
        let changed = try #require(LiveSelectionReference(screenshotURL: new))
        session.recordLiveSelection(initial, spokenAnchor: "before", focusReturn: .deferred)
        session.recordLiveSelection(try #require(LiveSelectionReference("after")), focusReturn: .deferred)
        let before = session.liveSelectionReferences
        let pulse = session.contextAcceptancePulse
        try #require(before.count == 2)
        #expect(!session.replaceCircledScreenshot(old, with: changed))
        #expect(session.liveSelectionReferences == before)
        #expect(session.contextAcceptancePulse == pulse)
    }

    @Test @MainActor func acknowledgementsBelongToOneRecordingAndClearOnEnd() throws {
        let banner = CirclingAcknowledgement()
        let first = UUID(), second = UUID()
        #expect(banner.event == nil)
        banner.show(sessionID: first)
        let initial = try #require(banner.event)
        #expect(initial.sessionID == first)
        banner.show(sessionID: first)
        let revised = try #require(banner.event)
        #expect(revised.sessionID == first && revised.id != initial.id)
        banner.clear()
        #expect(banner.event == nil)
        banner.show(sessionID: second)
        #expect(banner.event?.sessionID == second)
        banner.clear()
        #expect(banner.event == nil)
    }

    @Test @MainActor func acceptedCropDoesNotResizeTheRecorderOrFollowAnUnrelatedSession() throws {
        let session = RecordingSession()
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let layout = MiniRecorderPlacement(screenFrame: screen, visibleFrame: screen, display: nil)
        let recorder = Recorder(), assistant = AssistantSession()
        let banner = CirclingAcknowledgement.shared
        defer { banner.clear() }

        // Render only the synthetic controls, never the desktop. This panel is
        // never ordered onscreen. No speech, screenshot or sound is requested.
        func render(_ name: String, sessionID: UUID, width: CGFloat) throws -> CGSize {
            let card = MiniRecorderView(stateProvider: session, liveTranscriptHeight: 56,
                liveTranscriptWidth: width, placement: (layout, sessionID),
                recorder: recorder, assistantSession: assistant, onRecordButtonTapped: {},
                onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in })
            let host = NSHostingView(rootView: card)
            let size = host.fittingSize
            try #require(size.width > 0 && size.height > 0)
            let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.close() }
            panel.contentView = host
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            #expect(!panel.isVisible)
            if let directory = ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] {
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                let folder = URL(fileURLWithPath: directory, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try png.write(to: folder.appendingPathComponent("circle-\(Int(width))-\(name).png"), options: .atomic)
            }
            return size
        }
        try #require(session.showsLiveWaveform)
        for width: CGFloat in [480, 640] {
            banner.show(sessionID: session.id)
            let acknowledged = try render("accepted", sessionID: session.id, width: width)
            let unrelated = try render("unrelated", sessionID: UUID(), width: width)
            banner.clear()
            let cleared = try render("cleared", sessionID: session.id, width: width)
            #expect(acknowledged == cleared && unrelated == cleared)
        }
    }

    @Test func neverAdmitEarlierOrStaleMotion() throws {
        let event = try #require(CircledRequest([100,103,-140,40,200,70]))
        #expect(event.fresh(since:99,now:103.25))
        #expect(!event.fresh(since:100.01,now:103.25))
        #expect(!event.fresh(since:0,now:103.25))
        #expect(!event.fresh(since:99,now:104))
        #expect(!event.fresh(since:99,now:102.8))
        #expect(CircledRequest([100,102,0,0,20,50]) == nil)
        #expect(CircledRequest([100,102,.nan,0,100,50]) == nil)
    }
    @Test func deduplicateForWholeRecordingRatherThanJustLastRegion() throws {
        var areas = CircledAreas()
        let first = CGRect(x:-40,y:100,width:200,height:100)
        areas.commit(try #require(CircledRequest([10,12,-40,100,200,100])),file:URL(fileURLWithPath:"/a.png"))
        #expect(!areas.allows(first.offsetBy(dx:40,dy:20)))
        #expect(!areas.allows(first.insetBy(dx:-9,dy:-5)))
        let next = first.offsetBy(dx:220,dy:0)
        #expect(areas.allows(next))
        areas.commit(try #require(CircledRequest([14,16,180,100,200,100])),file:URL(fileURLWithPath:"/b.png"))
        #expect(!areas.allows(first))
        #expect(CircledAreas().allows(first))
    }
    @Test func onlyTheSameContinuousLargerOutlineCanReplaceTheLatestCrop() throws {
        var ledger = CircledAreas()
        let file = URL(fileURLWithPath:"/first.png"), second = URL(fileURLWithPath:"/second.png")
        let request = try #require(CircledRequest([10,12,0,0,200,100]))
        ledger.commit(request,file:file)
        let larger = try #require(CircledRequest([13,14,-20,-10,240,120],replacing:12))
        #expect(ledger.replacement(for:larger,since:9) == file)
        #expect(ledger.replacement(for:larger,since:12.1) == nil)
        for input in [[13.0,14,-10,-5,220,110],[13,14,50,0,300,145]] {
            let minorOrMoved = try #require(CircledRequest(input,replacing:12))
            #expect(ledger.replacement(for:minorOrMoved,since:9) == nil)
        }
        #expect(ledger.accepted == [request.rect])
        ledger.commit(larger,file:second)
        #expect(ledger.accepted == [request.rect,larger.rect])
        #expect(ledger.replacement(for:larger,since:9) == nil)
        let another = try #require(CircledRequest([15,16,500,0,160,100]))
        ledger.commit(another,file:file)
        let stale = try #require(CircledRequest([17,18,-200,-200,1200,600],replacing:12))
        #expect(ledger.replacement(for:stale,since:9) == nil)
        #expect(CircledRequest([13,14,0,0,300,100],replacing:14) == nil)
    }
    @Test func largerCropKeepsSpeechPositionAndOtherFiles() throws {
        let old = URL(fileURLWithPath:"/first.png"), new = URL(fileURLWithPath:"/second.png")
        let time = Date(timeIntervalSince1970:400)
        let initial = try #require(LiveSelectionReference(screenshotURL:old)).timed(at:time).anchored(after:"before")
        let changed = try #require(LiveSelectionReference(screenshotURL:new))
        let revision = try #require(initial.enlargingScreenshot(old,with:changed))
        #expect(revision == changed.timed(at:time).anchored(after:"before"))
        #expect(initial.referencesScreenshot(old))
        #expect(revision.enlargingScreenshot(old,with:changed) == nil)
    }
    @Test func pauseCutsOffTransferAndResumeCreatesANewEpoch() throws {
        let gate = CircleMicrophone()
        var pair = [Int32](repeating:-1,count:2)
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { close(pair[0]); close(pair[1]) }
        #expect(!gate.attach(pair[0]))
        gate.changed(true)
        let session = gate.since
        #expect(gate.attach(pair[0]))
        gate.changed(false)
        var byte: UInt8 = 0
        #expect(recv(pair[1],&byte,1,MSG_DONTWAIT) == 0)
        gate.changed(true)
        #expect(gate.since > session)
        #expect(!gate.attach(pair[0]))
        gate.detach(pair[0])
    }
}
