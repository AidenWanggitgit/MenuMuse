import AppKit
import ApplicationServices

// The batch only targets named app switches inside the system's Menu Bar pane.
// No app preferences, global mouse events or hard-coded screen positions.
struct SystemIcon: Equatable, Sendable {
    let name: String
    let allowed: Bool
    let enabled: Bool
    let stillVisible: Bool
    init(_ name: String, _ allowed: Bool, enabled: Bool = true, stillVisible: Bool = false) {
        self.name=name
        self.allowed=allowed
        self.enabled=enabled
        self.stillVisible=stillVisible
    }
}

enum IconAccessError: LocalizedError {
    case permission, unsupported, page, empty, notFound, inconsistent, failed
    var errorDescription: String? {
        switch self {
        case .permission: return "请在「隐私与安全性 → 辅助功能」中允许 MenuMuse，再点同步。"
        case .unsupported: return "批量管理菜单栏图标需要 macOS 26 或更高版本。"
        case .page: return "未找到「菜单栏」设置页。打开系统设置中的「菜单栏」后重试。"
        case .empty: return "没有读到「允许在菜单栏显示」列表。请保持该页面打开并重试。"
        case .notFound: return "未找到唯一的应用开关"
        case .inconsistent: return "设置已变化，请同步后重试"
        case .failed: return "系统未确认更改，请重新同步"
        }
    }
}

struct IconChange: Sendable, Equatable {
    let name: String
    let allowed: Bool
}

struct IconBatch: Sendable {
    var items: [SystemIcon]
    var prior: [String:Bool] = [:]
    var verified: [String] = []
    var failures: [String:String] = [:]
    var visibilityChecked = false
}

enum MenuIconRules {
    static func key(_ name: String) -> String {
        name.trimmingCharacters(in:.whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping.lowercased()
    }
    static let headers = Set(["允许在菜单栏显示","允许在菜单栏中显示","允許在選單列顯示","允許在選單列中顯示",
                              "允許在選單列上顯示","Allow in the Menu Bar","Allow in Menu Bar",
                              "Allow to Show in Menu Bar","Allow in the menu bar"].map(key))
    static let windows = Set(["菜单栏","選單列","Menu Bar"].map(key))
    static func managed(_ name:String)->Bool {
        let s=key(name)
        return !s.isEmpty && !s.hasPrefix("menumuse") && s != "codex computer use"
    }
    static func unique(_ source:[SystemIcon]) -> [SystemIcon] {
        let grouped=Dictionary(grouping:source,by:{ key($0.name) })
        return source.filter { managed($0.name) && grouped[key($0.name)]?.count == 1 }
    }
    static func reportsVisible(_ name:String, labels:Set<String>) -> Bool {
        let test=key(name)
        return labels.contains { item in
            let value=key(item)
            return value==test || ["，",", "," · "," — ","：",": "].contains(where:{value.hasPrefix(test+$0)})
        }
    }
    static func result(_ item:SystemIcon, desired:Bool) -> String? {
        if !desired && item.stillVisible { return "开关已关闭，图标仍显示" }
        if item.allowed != desired { return IconAccessError.failed.localizedDescription }
        return nil
    }
}

// Isolate AX calls from the main run loop. Read the current value again for each
// operation, then re-resolve the entire list after a possibly asynchronous change.
protocol MenuSwitchSource {
    func scan() throws -> [SystemIcon]
    func change(_ request:IconChange) throws
    func displayedLabels() -> Set<String>?
}

enum MenuIconTransaction {
    static func run(_ requests:[IconChange], source:MenuSwitchSource,
                    delay: (Double) async -> Void) async throws -> IconBatch {
        let initial=MenuIconRules.unique(try source.scan())
        var report=IconBatch(items:initial,prior:Dictionary(uniqueKeysWithValues:initial.map{($0.name,$0.allowed)}))
        var attempts=[IconChange]()
        let counts=Dictionary(grouping:requests,by:{ MenuIconRules.key($0.name) })
        for req in requests {
            let key=MenuIconRules.key(req.name)
            guard counts[key]?.count==1,MenuIconRules.managed(req.name),
                  let initialItem=initial.first(where:{$0.name==req.name}),initialItem.enabled else {
                report.failures[req.name]=IconAccessError.notFound.localizedDescription
                continue
            }
            do {
                if initialItem.allowed != req.allowed {
                    try source.change(req)
                    await delay(0.14)
                }
                attempts.append(req)
            } catch {
                report.failures[req.name]=error.localizedDescription
            }
        }
        if !requests.isEmpty {
            await delay(0.45)
            do {
                report.items=MenuIconRules.unique(try source.scan())
                if attempts.contains(where:{ a in !report.items.contains(where:{$0.name==a.name && $0.allowed==a.allowed}) }) {
                    await delay(0.55)
                    report.items=MenuIconRules.unique(try source.scan())
                }
            } catch {
                report.items=[]
                for item in attempts { report.failures[item.name]=IconAccessError.failed.localizedDescription }
                return report
            }
        }
        if let labels=source.displayedLabels(){
            report.visibilityChecked=true
            report.items=report.items.map { item in
                SystemIcon(item.name,item.allowed,enabled:item.enabled,
                    stillVisible:!item.allowed && MenuIconRules.reportsVisible(item.name,labels:labels))
            }
        }
        for req in attempts {
            guard let current=report.items.first(where:{$0.name==req.name}) else {
                report.failures[req.name]=IconAccessError.notFound.localizedDescription
                continue
            }
            if let problem=MenuIconRules.result(current,desired:req.allowed) {
                report.failures[req.name]=problem
            } else { report.verified.append(current.name) }
        }
        return report
    }
}

private struct AXControl {
    let node: AXUIElement
    func get(_ name:String) -> CFTypeRef? {
        var result:CFTypeRef?
        guard AXUIElementCopyAttributeValue(node,name as CFString,&result) == .success else {return nil}
        return result
    }
    func string(_ attr:String)->String? {
        (get(attr) as? String)?.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func list(_ attr:String)->[AXControl] {
        (get(attr) as? [AXUIElement] ?? []).map {AXControl(node:$0)}
    }
    var children:[AXControl]{list(kAXChildrenAttribute)}
    var role:String {string(kAXRoleAttribute) ?? ""}
    var label:String {
        for attr in [kAXTitleAttribute,kAXDescriptionAttribute,"AXLabel",kAXValueAttribute]{
            if let s=string(attr),!s.isEmpty{return s}
        }
        if let t=get(kAXTitleUIElementAttribute),CFGetTypeID(t)==AXUIElementGetTypeID(){
            let target=AXControl(node:t as! AXUIElement)
            return target.string(kAXValueAttribute) ?? target.string(kAXTitleAttribute) ?? ""
        }
        return ""
    }
    var checked:Bool?{
        if let value=get(kAXValueAttribute) as? NSNumber {
            if value.intValue==0 || value.intValue==1{return value.boolValue}
        }
        switch string(kAXValueAttribute)?.lowercased(){
        case "1","true","on","开":return true
        case "0","false","off","关":return false
        default:return nil
        }
    }
    var enabled:Bool{(get(kAXEnabledAttribute) as? NSNumber)?.boolValue ?? false}
    var isSwitch:Bool {
        let r=role
        return r=="AXSwitch" || r==kAXCheckBoxRole || (r==kAXButtonRole && string(kAXSubroleAttribute)=="AXSwitch")
    }
    static func app(_ pid:pid_t)->AXControl{
        let root=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root,0.8)
        return AXControl(node:root)
    }
}

private struct SettingsSwitches:MenuSwitchSource {
    let settings:pid_t
    let barAgent:pid_t?
    private func collect()->[(SystemIcon,AXControl)] {
        let app=AXControl.app(settings)
        let matches=app.list(kAXWindowsAttribute).filter{w in
            MenuIconRules.windows.contains(MenuIconRules.key(w.string(kAXTitleAttribute) ?? ""))
        }
        guard matches.count==1,let win=matches.first,win.list("AXSheets").isEmpty else{return []}
        var result=[(SystemIcon,AXControl)]()
        var inside=false,finished=false,remaining=650
        func visit(_ el:AXControl,_ depth:Int) {
            guard !finished,depth<=14,remaining>0 else{return}
            remaining-=1
            let role=el.role
            if role==kAXToolbarRole || role==kAXScrollBarRole || role==kAXTextFieldRole ||
                role==kAXOutlineRole || role=="AXSheet" {return}
            if role==kAXListRole && el.string(kAXIdentifierAttribute)=="com.apple.settings.sidebar.collectionView" {return}
            if role=="AXHeading" || role==kAXStaticTextRole || role=="AXGroup" {
                let label=MenuIconRules.key(el.label)
                if MenuIconRules.headers.contains(label){inside=true;if role != "AXGroup" {return}}
                if inside && role=="AXHeading"{finished=true;return}
            }
            if inside && el.isSwitch {
                let name=el.label
                if let value=el.checked,!name.isEmpty{
                    result.append((SystemIcon(name,value,enabled:el.enabled),el))
                }
                return
            }
            if inside && !result.isEmpty && role==kAXButtonRole {finished=true;return}
            for child in el.children {visit(child,depth+1)}
        }
        visit(win,0)
        return result
    }
    func scan() throws -> [SystemIcon]{
        guard AXIsProcessTrusted() else {throw IconAccessError.permission}
        let rows=collect()
        guard !rows.isEmpty else {throw IconAccessError.empty}
        return rows.map{$0.0}
    }
    func change(_ request:IconChange) throws {
        guard AXIsProcessTrusted() else{throw IconAccessError.permission}
        let targets=collect().filter { MenuIconRules.key($0.0.name)==MenuIconRules.key(request.name) }
        guard targets.count==1,let (item,button)=targets.first,MenuIconRules.managed(request.name),
              item.enabled,button.enabled,button.isSwitch,button.label==request.name else{throw IconAccessError.notFound}
        guard let state=button.checked else{throw IconAccessError.inconsistent}
        if state == request.allowed{return}
        guard AXUIElementPerformAction(button.node,kAXPressAction as CFString) == .success else{
            throw IconAccessError.failed
        }
    }
    func displayedLabels() -> Set<String>? {
        guard let pid=barAgent,AXIsProcessTrusted() else{return nil}
        let app=AXControl.app(pid)
        var labels=Set<String>()
        var remaining=200
        func visit(_ target:AXControl,_ depth:Int){
            guard remaining>0,depth<5 else{return}
            remaining-=1
            let role=target.role
            if role==kAXButtonRole || role==kAXMenuBarItemRole || role=="AXMenuExtra" {
                if !target.label.isEmpty {labels.insert(target.label)}
                return
            }
            if role==kAXMenuRole || role==kAXMenuItemRole{return}
            for child in target.children{visit(child,depth+1)}
        }
        visit(app,0)
        if !labels.contains(where:{$0.hasPrefix("MenuMuse")}) {
            for win in app.list(kAXWindowsAttribute){visit(win,0)}
            if let menu=app.get(kAXExtrasMenuBarAttribute), CFGetTypeID(menu)==AXUIElementGetTypeID() {
                visit(AXControl(node:menu as! AXUIElement),0)
            }
        }
        // A known item distinguishes an unreadable/partial tree from an empty list.
        return labels.contains(where:{$0.hasPrefix("MenuMuse")}) ? labels : nil
    }
}

actor MenuIconAccess {
    func sync(settingsPID:pid_t,barPID:pid_t?,requests:[IconChange]) async throws ->IconBatch{
        let source=SettingsSwitches(settings:settingsPID,barAgent:barPID)
        guard AXIsProcessTrusted() else{throw IconAccessError.permission}
        for i in 0..<18 {
            if let first=try? source.scan(),!first.isEmpty{break}
            if i==17 {throw IconAccessError.empty}
            try await Task.sleep(nanoseconds:220_000_000)
        }
        return try await MenuIconTransaction.run(requests,source:source){s in
            try? await Task.sleep(nanoseconds:UInt64(s*1_000_000_000))
        }
    }
}
