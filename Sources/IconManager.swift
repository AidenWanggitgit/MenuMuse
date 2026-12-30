import AppKit
import ApplicationServices
import SwiftUI

struct MenuAppRow: Identifiable {
    let name: String
    let url: URL?
    let icon: NSImage
    let setting: SystemIcon?
    var id: String { name }
    var selectable: Bool { setting?.enabled ?? true }
    var detail: String {
        guard let s=setting else {return "待同步"}
        if !s.enabled {return "系统不可调"}
        if s.stillVisible {return "仍在显示"}
        return s.allowed ? "允许显示" : "已关闭"
    }
}

enum IconFilter:String, CaseIterable {
    case all="全部", allowed="允许显示", hidden="已关闭", exceptions="需处理"
}

@MainActor final class MenuIconManager:ObservableObject {
    static let shared=MenuIconManager()
    static let settingsURL=URL(string:"x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!
    @Published private(set) var rows:[MenuAppRow]=[]
    @Published private(set) var authorized=false
    @Published private(set) var busy=false
    @Published private(set) var loaded=false
    @Published private(set) var info=""
    @Published private(set) var errors:[String:String]=[:]
    @Published private(set) var canUndo=false
    @Published var selected=Set<String>()
    @Published var filter=IconFilter.all
    @Published var search=""
    private var awaiting=false
    private var catalog:TrayCatalog?
    private let access=MenuIconAccess()
    private var previous:[IconChange]=[]
    private var available:Bool {ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26}
    var supported:Bool {available}
    var filtered:[MenuAppRow] {
        let keyword=search.trimmingCharacters(in:.whitespacesAndNewlines)
        return rows.filter{ row in
            if !keyword.isEmpty && !row.name.localizedCaseInsensitiveContains(keyword){return false}
            switch filter {
            case .all:return true
            case .allowed:return row.setting?.allowed==true
            case .hidden:return row.setting?.allowed==false && row.setting?.stillVisible != true
            case .exceptions:return row.setting?.stillVisible==true || !row.selectable || row.url==nil || errors[row.id] != nil
            }
        }
    }
    var selectedRows:[MenuAppRow]{rows.filter{selected.contains($0.id) && $0.selectable}}
    var visibleIDs:Set<String>{Set(filtered.filter(\.selectable).map(\.id))}
    var allSelected:Bool{!visibleIDs.isEmpty && visibleIDs.isSubset(of:selected)}
    func selectPage(){
        let ids=visibleIDs
        if allSelected {selected.subtract(ids)} else {selected.formUnion(ids)}
    }
    func toggle(_ id:String){
        if !selected.insert(id).inserted { selected.remove(id) }
    }
    private func makeRow(_ name:String, _ url:URL?, _ setting:SystemIcon?)->MenuAppRow {
        let icon=url.map{NSWorkspace.shared.icon(forFile:$0.path)} ?? NSImage(systemSymbolName:"app.dashed",accessibilityDescription:nil) ?? NSImage()
        return MenuAppRow(name:name,url:url,icon:icon,setting:setting)
    }
    private func prepare(){
        if catalog == nil {catalog=TrayCatalog()}
        if !loaded,let catalog {
            rows=catalog.suggestions.map{makeRow($0.name,$0.url,nil)}
        }
    }
    func appear(){
        guard !busy else{return}
        prepare()
        checkTrust()
        if !available {info=IconAccessError.unsupported.localizedDescription}
        else if authorized && !loaded {sync()}
    }
    func checkTrust(){
        authorized=AXIsProcessTrusted()
        if !authorized && loaded {
            loaded=false;filter = .all;prepare()
            info="已暂停同步，未更改系统设置。"
        }
    }
    func requestAccess(){
        guard available else{return}
        checkTrust()
        if authorized {sync(); return}
        awaiting=true
        info="开启权限后回到 MenuMuse，先同步列表，再应用你的选择。"
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _=AXIsProcessTrustedWithOptions(options)
        if let link=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"){
            NSWorkspace.shared.open(link)
        }
    }
    func returned(){
        if busy {return}
        checkTrust()
        if authorized && awaiting {
            awaiting=false
            sync()
        }
    }
    func sync(){run([])}
    func apply(allow:Bool){
        guard loaded else{return}
        let chosen=selectedRows
        // Never hide an orphaned helper that cannot be launched from the tray.
        let eligible=chosen.filter{allow || $0.url != nil}
        guard !eligible.isEmpty else{info="未匹配到可打开的应用，已保留原来的图标。";return}
        run(eligible.map{IconChange(name:$0.name,allowed:allow)})
    }
    func undo(){
        guard !previous.isEmpty,loaded else{return}
        run(previous,undo:true)
    }
    private func run(_ plan:[IconChange],undo:Bool=false) {
        guard !busy,available else{return}
        checkTrust()
        guard authorized else{info=IconAccessError.permission.localizedDescription;return}
        busy=true;errors=[:]
        info=plan.isEmpty ? "正在读取系统菜单栏…" : "正在应用 \(plan.count) 项并核对结果…"
        Task {
            defer{
                busy=false
                // Refocus our editor only if the user is still at the pane we opened.
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier=="com.apple.systempreferences",
                   NSApp.windows.contains(where:{$0.title=="MenuMuse" && $0.isVisible}) {
                    NSApp.activate(ignoringOtherApps:true)
                }
            }
            do {
                let pid=try await showSettings()
                let agent=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.MenuBarAgent").first?.processIdentifier
                let report=try await access.sync(settingsPID:pid,barPID:agent,requests:plan)
                finish(report,plan:plan,undo:undo)
            } catch {
                info=error.localizedDescription
                checkTrust()
            }
        }
    }
    private func showSettings() async throws -> pid_t {
        guard NSWorkspace.shared.open(Self.settingsURL) else{throw IconAccessError.page}
        for _ in 0..<28 {
            try await Task.sleep(nanoseconds:100_000_000)
            if let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.systempreferences")
                .first(where:{$0.isFinishedLaunching && !$0.isTerminated}) {
                return app.processIdentifier
            }
        }
        throw IconAccessError.page
    }
    private func finish(_ report:IconBatch,plan:[IconChange],undo:Bool) {
        guard !report.items.isEmpty else{
            info="无法核对最后状态，部分开关可能已变更。请重新同步。"
            errors=report.failures
            return
        }
        let old=rows
        let priorURLs=Set(old.filter{selected.contains($0.id)}.compactMap(\.url))
        if plan.isEmpty { catalog=TrayCatalog() }
        rows=report.items.map{s in makeRow(s.name,catalog?.match(s.name),s)}
        let valid=Set(rows.filter(\.selectable).map(\.id))
        selected.formIntersection(valid)
        if !loaded {
            for row in rows where row.selectable {
                if let url=row.url,priorURLs.contains(url){selected.insert(row.id)}
            }
        }
        loaded=true
        errors=report.failures
        let persistent=rows.filter{$0.setting?.stillVisible==true}.count
        if plan.isEmpty {
            info="已同步 \(rows.count) 个应用"
            if persistent>0 {info+="，\(persistent) 个图标仍在显示"}
            if !report.visibilityChecked {info+=" · 仅核对系统开关"}
            return
        }
        var inverse:[IconChange]=[]
        var additions=0
        for request in plan {
            guard let row=rows.first(where:{$0.name==request.name}),let current=row.setting,
                  current.allowed==request.allowed else {continue}
            if let oldValue=report.prior[row.id],oldValue != current.allowed {
                inverse.append(IconChange(name:row.id,allowed:oldValue))
            }
            if !current.allowed && !undo,let url=row.url {
                let tray=TrayLibrary.shared
                let existing=tray.containsShortcut(url)
                if !tray.ensureShortcut(url) {errors[row.name]="未能添加快捷入口"}
                else if !existing {additions+=1}
            }
        }
        if undo {previous=plan.filter{errors[$0.name] != nil}}
        else if !inverse.isEmpty {previous=inverse}
        canUndo = !previous.isEmpty
        let ok=Set(report.verified).subtracting(errors.keys)
        if !undo {selected.subtract(ok)}
        let verb=undo ? "已撤销" : plan.first?.allowed==true ? "已允许显示" : "已关闭显示"
        info="\(verb) \(ok.count) 项"
        if additions>0 {info+=" · 新增 \(additions) 个入口"}
        if !errors.isEmpty { info+=" · \(errors.count) 项需处理" }
        if !report.visibilityChecked {info+=" · 仅核对系统开关"}
        if filtered.isEmpty && search.isEmpty {filter = .all}
    }
}
