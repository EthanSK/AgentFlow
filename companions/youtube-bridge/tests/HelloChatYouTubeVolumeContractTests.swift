// Decode the actual shared notification/Codable envelope only; no notification is posted. — GPT-6.1 Sol
import Foundation
@main enum HelloChatYouTubeVolumeContractTests {
 static func main() throws {
  var checks=0
  func check(_ value:Bool,_ message:String) { precondition(value,message);checks += 1 }
  let id=UUID().uuidString,now=BridgeNotification.now()
  func decode(_ value:Any)->HelloChatVideoNotification.Request? {
   HelloChatVideoNotification.decodeRequest(Notification(name:HelloChatVideoNotification.request,userInfo:["requestId":id,"action":"setVolume","issuedAt":now,"volumePercent":value]))
  }
  for value in 0...100 { check(decode(value)?.volumePercent==value,"Integer percentage") }
  for value:Any in [-1,101,30.5,true,"30",NSNull(),Double.nan,Double.infinity] { check(decode(value)==nil,"Invalid percentage refused") }
  for action in ["pause","play"] {
   let request=HelloChatVideoNotification.decodeRequest(Notification(name:HelloChatVideoNotification.request,userInfo:["requestId":id,"action":action,"issuedAt":now]))
   check(request?.action.rawValue==action && request?.volumePercent==nil,"Old directional envelope stays compatible")
  }
  var message=BridgeMessage(type:"hellochat-video-result");message.requestId=id;message.videoAction="setVolume";message.protocolVersion=1
  message.volumePercent=30;message.confirmed=true;message.changed=false;message.playing=false;message.paused=true;message.muted=true
  let decoded=try JSONDecoder().decode(BridgeMessage.self,from:JSONEncoder().encode(message))
  check(decoded.volumePercent==30 && decoded.confirmed==true && decoded.muted==true,"Exact result fields survive native Codable relay")
  check(HelloChatVideoNotification.isFresh(issuedAt:now-2500,now:now),"Existing inclusive native window")
  check(!HelloChatVideoNotification.isFresh(issuedAt:now-2501,now:now),"No enlarged request lifetime")
  // Relative volume: one exact integer delta, never combined with an absolute level. — Claude Opus 5.5
  func relative(_ fields:[String:Any])->HelloChatVideoNotification.Request? {
   HelloChatVideoNotification.decodeRequest(Notification(name:HelloChatVideoNotification.request,userInfo:["requestId":id,"action":"adjustVolume","issuedAt":now].merging(fields){$1}))
  }
  for delta in -100...100 {
   let request=relative(["volumeDeltaPercent":delta])
   check(request?.action == .adjustVolume && request?.volumeDeltaPercent==delta && request?.volumePercent==nil,"Integer delta")
  }
  for value:Any in [-101,101,10.5,true,"10",NSNull(),Double.nan,Double.infinity,-Double.infinity,Int.max,Int.min] { check(relative(["volumeDeltaPercent":value])==nil,"Invalid delta refused") }
  check(relative([:])==nil,"Missing delta refused")
  check(relative(["volumeDeltaPercent":10,"volumePercent":30])==nil,"Absolute and relative together refused")
  check(relative(["volumeDeltaPercent":10,"issuedAt":true])==nil,"Boolean clock refused")
  check(decode(30)?.volumeDeltaPercent==nil,"Absolute envelope carries no delta")
  check(HelloChatVideoNotification.decodeRequest(Notification(name:HelloChatVideoNotification.request,userInfo:["requestId":id,"action":"setVolume","issuedAt":now,"volumePercent":30,"volumeDeltaPercent":10]))?.volumeDeltaPercent==nil,"A stray delta never rides on setVolume")
  var adjust=BridgeMessage(type:"hellochat-video-command");adjust.requestId=id;adjust.videoAction="adjustVolume";adjust.volumeDeltaPercent = -10
  let adjusted=try JSONDecoder().decode(BridgeMessage.self,from:JSONEncoder().encode(adjust))
  check(adjusted.volumeDeltaPercent == -10 && adjusted.volumePercent==nil,"Delta survives native Codable relay")
  var result=BridgeMessage(type:"hellochat-video-result");result.requestId=id;result.videoAction="adjustVolume";result.previousVolumePercent=40;result.volumePercent=30
  let relayed=try JSONDecoder().decode(BridgeMessage.self,from:JSONEncoder().encode(result))
  check(relayed.previousVolumePercent==40 && relayed.volumePercent==30,"Previous level survives native Codable relay")
  let old=try JSONDecoder().decode(BridgeMessage.self,from:Data(#"{"type":"hellochat-video-result","videoAction":"setVolume","volumePercent":30}"#.utf8))
  check(old.previousVolumePercent==nil && old.volumeDeltaPercent==nil,"Old payloads decode unchanged")
  check(HelloChatVideoNotification.hostRelativeVolumeCapability != HelloChatVideoNotification.relayRelativeVolumeCapability,"Host and relay advertise separately")
  // The Mouse namespace is separate; legacy nil senders and the exact two fixed deltas survive. — GPT-6.1 Sol
  let up = AgenticMouseYouTubeNotification.volumeIncreaseFivePercent
  let down = AgenticMouseYouTubeNotification.volumeDecreaseFivePercent
  for (name, delta) in [(up, 0.05), (down, -0.05)] {
    let legacy = AgenticMouseYouTubeVolume.decode(Notification(name: name), now: now)
    check(legacy?.delta == delta && legacy?.wantsReceipt == false, "Legacy one-shot remains supported")
    let info: [String: Any] = ["protocolVersion": 1, "requestId": id, "issuedAt": now]
    let request = AgenticMouseYouTubeVolume.decode(Notification(name: name, userInfo: info), now: now)
    check(request?.delta == delta && request?.wantsReceipt == true && request?.issuedAt == now, "Exact correlated envelope")
    for extra: [String: Any] in [["protocolVersion": true], ["issuedAt": true], ["issuedAt": 1.5],
      ["issuedAt": "123"], ["requestId": "bad"], ["unexpected": 5], ["protocolVersion": 2]] {
      check(AgenticMouseYouTubeVolume.decode(Notification(name: name, userInfo: info.merging(extra) { $1 }), now: now) == nil,
        "Malformed or extended Mouse envelope refused")
    }
  }
  for spelling in [id.lowercased(), id.uppercased()] {
    let value = AgenticMouseYouTubeVolume.decode(Notification(name: up,
      userInfo: ["protocolVersion": 1, "requestId": spelling, "issuedAt": now]), now: now)
    check(value?.requestId == spelling, "Reply correlation preserves the exact caller UUID spelling")
  }
  check(AgenticMouseYouTubeVolume.decode(Notification(name: HelloChatVideoNotification.request), now: now) == nil,
    "Foreign owner is not a Mouse volume request")
  print("Actual shared YouTube absolute/relative volume contract: \(checks) checks passed")
 }
}
