import Foundation
import Testing
@testable import VoiceInkPlusPlus

struct WandCirclingTests {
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
    @Test func deduplicateForWholeRecordingRatherThanJustLastRegion() {
        var areas = CircledAreas()
        let first = CGRect(x:-40,y:100,width:200,height:100)
        areas.add(first)
        #expect(!areas.allows(first.offsetBy(dx:40,dy:20)))
        #expect(!areas.allows(first.insetBy(dx:-9,dy:-5)))
        let next = first.offsetBy(dx:220,dy:0)
        #expect(areas.allows(next))
        areas.add(next)
        #expect(!areas.allows(first))
        #expect(CircledAreas().allows(first))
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
