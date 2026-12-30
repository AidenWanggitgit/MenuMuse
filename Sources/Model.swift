import SwiftUI
import AppKit
import Combine

enum Part: String, Codable, CaseIterable, Identifiable {
    case focus, signature, tray, battery, network, cpu, memory, day, time, mood, counter, empty
    var id: Self { self }
    var name: String {
        switch self {
        case .focus: return "专注钟"
        case .signature: return "个签"
        case .tray: return "工具夹"
        case .battery: return "电量"
        case .network: return "网速"
        case .cpu: return "CPU"
        case .memory: return "内存"
        case .day: return "日期"
        case .time: return "时钟"
        case .mood: return "心情"
        case .counter: return "计数器"
        case .empty: return "留空"
        }
    }
    var icon: String {
        switch self {
        case .focus: return "timer"
        case .signature: return "pencil.line"
        case .tray: return "square.grid.2x2.fill"
        case .battery: return "battery.100"
        case .network: return "arrow.down.left"
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .day: return "calendar"
        case .time: return "clock"
        case .mood: return "cat.fill"
        case .counter: return "number"
        case .empty: return "minus"
        }
    }
    var details: String {
        switch self {
        case .focus: return "专注计时器可在下方或应用收纳面板中开启。"
        case .signature: return "点按表盘打开收纳的应用。"
        case .tray: return "点按即可打开工具夹。在「工具夹」中添加应用。"
        case .battery: return "随电量与供电状态更新，低电量时提醒。"
        case .memory,.cpu,.network: return "实时显示 Mac 状态。网速统计 Wi-Fi 和以太网。"
        case .day,.time: return "显示本机日期或时间，点击表盘打开应用收纳。"
        case .mood: return "选择下方图案。"
        case .counter: return "在收纳面板的更多菜单可加减次数，适合记录今天完成的小事。"
        case .empty: return "隐藏这个位置，给菜单栏留出空间。"
        }
    }
}
enum Style: String, Codable, CaseIterable {
    case orbit = "星环", blocks = "模块", airy = "轻盈"
}
enum IconStyle:String, Codable, CaseIterable {
    case outline="轻线", classic="经典实心"
    func symbol(_ name:String)->String {
        guard self == .outline && name.hasSuffix(".fill") else{return name}
        return String(name.dropLast(5))
    }
}
enum Lettering: String, Codable, CaseIterable {
    case rounded = "圆润", normal = "标准", mono = "等宽"
    var design: Font.Design { self == .rounded ? .rounded : self == .mono ? .monospaced : .default }
}
struct Face: Codable, Equatable, Identifiable {
    var id = UUID()
    var style: Style
    var label: String
    var tint: Int
    var parts: [Part]
    var signature: String
    var mood = "cat.fill"
    var font: Lettering = .rounded
    var radius = 10.0
    var alpha = 1.0
    var narrow = false
    // Missing in 0.3 archives. An unset flag keeps the user's original plate.
    var transparent:Bool? = nil
    var savedIconStyle:IconStyle? = nil
    var icons:IconStyle {
        get{savedIconStyle ?? .outline}
        set{savedIconStyle=newValue}
    }
    var clearBackground:Bool {
        get{transparent == true}
        set{transparent=newValue}
    }
    static var templates: [Face] {[
        Face(style: .orbit, label: "星环", tint: 0xA5F982, parts: [.focus,.signature,.tray], signature: "写论文"),
        Face(style: .blocks, label: "模块", tint: 0x85E8FC, parts: [.network,.signature,.cpu], signature: "KnowFlow", font: .mono, radius: 5),
        Face(style: .airy, label: "轻盈", tint: 0xFFDB96, parts: [.mood,.signature,.battery], signature: "正在放空", alpha: 0.82)
    ]}
    var accent: Color { Color(rgb: tint) }
    var valid: Bool {
        let filled = parts.filter{$0 != .empty}
        return parts.count == 3 && !filled.isEmpty && Set(filled).count == filled.count
            && (0...0xffffff).contains(tint) && (0...11).contains(radius)
            && (0.25...1).contains(alpha) && signature.count <= 10 && label.count <= 16
    }
    mutating func put(_ item: Part, into slot: Int) {
        guard parts.indices.contains(slot) else { return }
        if item == .empty && parts.filter({$0 != .empty}).count == 1 && parts[slot] != .empty { return }
        if item != .empty, let from = parts.firstIndex(of: item) { parts.swapAt(slot,from) }
        else { parts[slot] = item }
    }
}
extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255)/255, green: Double(rgb >> 8 & 255)/255, blue: Double(rgb & 255)/255)
    }
    var intRGB: Int {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        func v(_ d: CGFloat) -> Int { max(0, min(255,Int((d*255).rounded()))) }
        return v(c.redComponent) << 16 | v(c.greenComponent) << 8 | v(c.blueComponent)
    }
    var onColor: Color {
        ThemeHex.isDark(intRGB) ? .white : Color(rgb:0x0A0C10)
    }
}
enum ThemeHex {
    static func string(_ rgb:Int) -> String { String(format:"#%06X",rgb & 0xFFFFFF) }
    static func parse(_ string:String,allowShort:Bool=true) -> Int? {
        var s=string.trimmingCharacters(in:.whitespacesAndNewlines)
        if s.hasPrefix("#"){s.removeFirst()}
        if allowShort && s.count==3{s=s.map{String(repeating:String($0),count:2)}.joined()}
        guard s.utf8.count==6,s.allSatisfy({$0.isHexDigit}) else{return nil}
        return Int(s,radix:16)
    }
    static func isDark(_ v:Int) -> Bool {
        func linear(_ shift:Int) -> Double {
            let c=Double((v>>shift)&255)/255
            return c<=0.04045 ? c/12.92 : pow((c+0.055)/1.055,2.4)
        }
        return 0.2126*linear(16)+0.7152*linear(8)+0.0722*linear(0) < 0.19
    }
}
struct Preferences: Codable {
    var faces = Face.templates
    var chosen = 0
    var minutes = 25
    var count = 0
    var allowsFold = false
    var valid: Bool {
        (1...12).contains(faces.count) && faces.indices.contains(chosen) && faces.allSatisfy(\.valid)
           && (1...120).contains(minutes) && (0...9999).contains(count)
    }
}
let tints = [0xA5F982,0x85E8FC,0xADBFFF,0xD4B0FF,0xFFAACD,0xFFDB96,0xFFFFFF]
let positions = ["左侧","中间","右侧"]
enum Pane: String, CaseIterable {case faces = "表盘设计", icons = "图标收纳", tray = "工具夹", settings = "菜单栏"}
enum PopupPage: String, CaseIterable {
    case faces = "表盘", tray = "工具", metrics = "状态", focus = "专注", mood = "心情", extra = "更多"
}
enum ClockState:String {case idle="待开始", running="专注中", paused="已暂停", done="已完成"}
struct FocusClock: Equatable {
    var total = 1500
    var left = 1500
    var end: Date?
    private var pausedTime:TimeInterval?
    var running: Bool { end != nil }
    var state:ClockState {running ? .running : left==0 ? .done : pausedTime != nil ? .paused : .idle}
    var fraction:Double {min(1,max(0,Double(left)/Double(max(total,1))))}
    var actionTitle:String {
        switch state {
        case .idle:return "开始专注"
        case .running:return "暂停专注"
        case .paused:return "继续专注"
        case .done:return "再来一次"
        }
    }
    mutating func reset(_ minutes: Int) {
        total = min(120,max(1,minutes))*60
        left = total; end = nil; pausedTime=nil
    }
    // Retain elapsed time when editing a running or paused interval.
    @discardableResult mutating func resize(_ minutes:Int, at now:Date)->Bool {
        if tick(now) { reset(minutes);return true }
        let previous=state
        guard previous == .running || previous == .paused else{reset(minutes);return false}
        let preciseLeft=end?.timeIntervalSince(now) ?? pausedTime ?? Double(left)
        let elapsed=max(0,Double(total)-preciseLeft)
        total=min(120,max(1,minutes))*60
        let remaining=max(0,Double(total)-elapsed)
        left=Int(ceil(remaining))
        pausedTime=previous == .paused && remaining>0 ? remaining : nil
        end=previous == .running && remaining>0 ? now.addingTimeInterval(remaining) : nil
        return remaining==0
    }
    @discardableResult mutating func tick(_ now: Date) -> Bool {
        guard let e = end else {return false}
        left = min(total,max(0,Int(ceil(e.timeIntervalSince(now)))))
        if left == 0 {end=nil;pausedTime=nil;return true}
        return false
    }
    mutating func toggle(_ now: Date) {
        if let e=end {
            if tick(now){return}
            pausedTime=min(Double(total),e.timeIntervalSince(now));end=nil
        }
        else {
            if left<=0 {left=total}
            end = now.addingTimeInterval(pausedTime ?? Double(left))
            pausedTime=nil
        }
    }
    var display: String { String(format:"%02d:%02d",left/60,left%60) }
}
struct Reading {
    var now=Date()
    var metrics=MetricsReading()
    var clock=FocusClock()
    var count=0
    static func percent(_ v:Double?) -> String {v.map{"\(Int($0.rounded()))%"} ?? "—"}
    static func rate(_ v:Double?, compact:Bool = false) -> String {
        guard let v else {return "—"}
        let index = v<1000 ? 0 : v<1e6 ? 1 : v<1e9 ? 2 : 3
        let x = v/pow(1000,Double(index))
        return String(format:(index>0 && x < 10 ? "%.1f" : "%.0f"),x)
            + (compact ? ["B","K","M","G"][index] : [" B/s"," KB/s"," MB/s"," GB/s"][index])
    }
    func value(_ part:Part,_ face:Face) -> String {
        switch part {
        case .signature:return face.signature.isEmpty ? "MenuMuse" : face.signature
        case .cpu:return Self.percent(metrics.cpuPercent)
        case .memory:return Self.percent(metrics.memoryPercent)
        case .battery:return BatteryStatus(metrics).text
        case .network:return Self.rate(metrics.downBytesPerSecond,compact:true)
        case .day: let c=Calendar.current;return "\(c.component(.month,from:now))/\(c.component(.day,from:now))"
        case .time:let c=Calendar.current;return String(format:"%02d:%02d",c.component(.hour,from:now),c.component(.minute,from:now))
        case .counter:return String(count)
        case .focus:return clock.display
        default:return ""
        }
    }
}

@MainActor final class Studio:ObservableObject {
    static let key="MenuMuse.preferences.1"
    @Published var prefs: Preferences {
        didSet {
            if let data=try? JSONEncoder().encode(prefs){UserDefaults.standard.set(data,forKey:Self.key)}
            refresh?()
        }
    }
    @Published var readout=Reading()
    @Published var pane: Pane = .faces
    @Published var slot=1
    @Published var page: PopupPage = .tray
    @Published var collapsed=false
    var refresh:(()->Void)?
    var showEditor:(()->Void)?
    var dismissEditor:(()->Void)?
    var closePopup:(()->Void)?
    var sampler=SystemMetrics()
    var current:Face {
        get{prefs.faces[prefs.chosen]}
        set{prefs.faces[prefs.chosen] = newValue}
    }
    init(){
        if let data=UserDefaults.standard.data(forKey: Self.key),
           let p=try? JSONDecoder().decode(Preferences.self,from:data),p.valid {prefs=p}
        else {prefs=Preferences()}
        readout.clock.reset(prefs.minutes)
        readout.metrics=sampler.sample()
        readout.count=prefs.count
    }
    func choose(_ i:Int) {
        guard prefs.faces.indices.contains(i) else {return}
        slot=1; prefs.chosen=i
    }
    func duplicate(dynamic:Bool=false) {
        guard prefs.faces.count < 12 else { return }
        var settings=prefs, copy=current
        copy.id=UUID();copy.label="我的表盘 \(prefs.faces.count-2)"
        if dynamic {
            copy.label="专注与电量"
            copy.parts=[.focus,.mood,.battery]
            copy.narrow=true
            slot=1
        }
        settings.faces.append(copy); settings.chosen=settings.faces.count-1
        prefs=settings
    }
    func removeCopy(){
        guard prefs.chosen>=3 else{return}
        var p=prefs;p.faces.remove(at:p.chosen);p.chosen=0;prefs=p
    }
    func switchTimer(){ readout.clock.toggle(Date());refresh?() }
    func setDuration(_ minutes:Int) {
        let m=min(120,max(1,minutes))
        if m==prefs.minutes && readout.clock.state != .done {return}
        prefs.minutes=m
        if readout.clock.resize(m,at:Date()){NSSound.beep()}
        refresh?()
    }
    func resetTimer(){ readout.clock.reset(prefs.minutes);refresh?() }
    func setCount(_ n:Int){readout.count=min(9999,max(0,n));prefs.count=readout.count}
    func tick(_ takeSample:Bool) {
        var r=readout
        let now=Date()
        let newMinute = !Calendar.current.isDate(now,equalTo:r.now,toGranularity:.minute)
        guard takeSample || newMinute || r.clock.running else{return}
        r.now=now
        if r.clock.tick(now){NSSound.beep()}
        if takeSample {r.metrics=sampler.sample()}
        readout=r; refresh?()
    }
    func openEditor(_ p:Pane){
        pane=p;closePopup?();showEditor?()
    }
    func setFold(_ value:Bool) {collapsed=prefs.allowsFold && value; refresh?()}
}
