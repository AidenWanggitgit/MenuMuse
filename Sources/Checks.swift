import AppKit
import SwiftUI

/// Deterministic checks. They never write to the user's saved faces or require a window.
@MainActor func verifyDynamicStates() {
    var face=Face.templates[1]
    face.parts=[.day,.battery,.tray]
    var r=Reading()
    let original=FaceLayout(face:face,data:r).total
    face.narrow=true
    let compact=FaceLayout(face:face,data:r).total
    precondition(original==135 && compact==110)
    precondition(!face.clearBackground && face.transparent==nil)
    face.clearBackground=true
    let saved=try! JSONEncoder().encode(face)
    let decoded=try! JSONDecoder().decode(Face.self,from:saved)
    precondition(decoded.clearBackground && decoded.narrow && FaceLayout(face:decoded,data:r).total==110)
    face.clearBackground=false
    let plain=Face.templates[1]
    let previous=try! JSONDecoder().decode(Face.self,from:try! JSONEncoder().encode(plain))
    precondition(previous.icons == .outline && !previous.clearBackground)
    for icons in IconStyle.allCases {
        face.icons=icons
        let next=try! JSONDecoder().decode(Face.self,from:try! JSONEncoder().encode(face))
        precondition(next.icons==icons && next.mood==face.mood)
        precondition(Set(moods.map{icons.symbol($0)}).count==moods.count)
        precondition(FaceLayout(face:face,data:r).total==compact)
    }
    precondition(BatteryStatus(r.metrics).mode == .unknown)
    var powerIDs=Set<String>()
    for level in 0...100 {
        r.metrics.batteryPercent=level
        let status=BatteryStatus(r.metrics)
        precondition(status.fraction==Double(level)/100 && status.text=="\(level)%")
        precondition(status.tone == (level<=10 ? .critical : level<=20 ? .caution : .standard))
        powerIDs.insert(FaceLayout(face:face,data:r).fingerprint)
    }
    r.metrics.pluggedIn=true
    precondition(BatteryStatus(r.metrics).mode == .full)
    powerIDs.insert(FaceLayout(face:face,data:r).fingerprint)
    r.metrics.batteryPercent=80
    precondition(BatteryStatus(r.metrics).mode == .connected)
    powerIDs.insert(FaceLayout(face:face,data:r).fingerprint)
    r.metrics.charging=true
    precondition(BatteryStatus(r.metrics).mode == .charging && BatteryStatus(r.metrics).tone == .success)
    powerIDs.insert(FaceLayout(face:face,data:r).fingerprint)
    precondition(powerIDs.count==104)
    face.parts=[.focus,.mood,.battery]
    let start=Date(timeIntervalSinceReferenceDate:100_000)
    func date(_ s:Double)->Date{start.addingTimeInterval(s)}
    for minutes in 1...120{
        let t=Double(60*minutes)
        r.clock.reset(minutes)
        precondition(r.clock.state == .idle && r.clock.fraction==1)
        let initial=FaceLayout(face:face,data:r).fingerprint
        r.clock.toggle(start)
        precondition(r.clock.state == .running && FaceLayout(face:face,data:r).fingerprint != initial)
        r.clock.tick(date(t/2))
        precondition(r.clock.fraction==0.5 && r.clock.tone == .standard)
        r.clock.tick(date(t*0.8))
        precondition(r.clock.tone == .caution)
        r.clock.tick(date(t*0.9))
        precondition(r.clock.tone == .critical)
        precondition(r.clock.tick(date(t)) && r.clock.state == .done && r.clock.tone == .success)
        precondition(!r.clock.tick(date(t+1)) && r.clock.display=="00:00")
    }
    r.clock.reset(25)
    r.clock.toggle(start)
    r.clock.resize(30,at:date(300.25))
    precondition(r.clock.left==1500 && r.clock.running)
    r.clock.toggle(date(301.25))
    precondition(r.clock.state == .paused && r.clock.left==1499)
    r.clock.resize(15,at:date(700))
    precondition(r.clock.state == .paused && r.clock.left==599)
    r.clock.toggle(date(900))
    precondition(!r.clock.tick(date(1498.5)) && r.clock.tick(date(1498.75)))
    r.clock.toggle(date(1500))
    precondition(r.clock.resize(1,at:date(1600)) && r.clock.state == .done)
    r.clock.reset(25)
    r.clock.toggle(start)
    r.clock.tick(date(600))
    let key=FaceLayout(face:face,data:r).fingerprint
    r.clock.resize(30,at:date(900))
    precondition(r.clock.left==900 && r.clock.fraction==0.5 && key != FaceLayout(face:face,data:r).fingerprint)
    r.clock.reset(120)
    precondition(r.clock.display=="120:00")
    for color in tints+[0x000000,0x19082F,0xF26A06,0x112233,0x008C66]{
        precondition(ThemeHex.parse(ThemeHex.string(color))==color && Color(rgb:color).intRGB==color)
    }
    precondition(ThemeHex.parse(" #FaB ")==0xFFAABB && ThemeHex.parse("112233")==0x112233)
    precondition(ThemeHex.parse("FFF",allowShort:false)==nil)
    precondition(ThemeHex.isDark(0) && !ThemeHex.isDark(0xFFFFFF))
    for bad in ["#","  ","#124G65","#088FFFAA","-11111","####","12"]{precondition(ThemeHex.parse(bad)==nil)}
    precondition(Set(moods).count==moods.count && moods.count>=96)
    for name in moods{
        precondition(!name.isEmpty && moodTitle(name) != "自选图案")
    }
    print("PASS: \(Int(original)) -> \(Int(compact)) pt, \(powerIDs.count) power states, 120 durations, resize / pause / resume, HEX, \(moods.count) mood symbols")
}
