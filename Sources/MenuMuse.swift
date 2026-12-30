import AppKit
import SwiftUI

@main @MainActor final class MenuMuse: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let identifier = "studio.menumuse.mac"
    private var model: Studio!
    private var item: NSStatusItem!
    private var divider: NSStatusItem?
    private let popup = NSPopover()
    private var window: NSWindow?
    private var timer: Timer?
    private var powerWatcher:PowerWatcher?
    private var tickCount=0
    private var faceCache: Face?
    private var lastText = ""
    private var pending = false
    private var lastCollapsed:Bool?
    static func main() {
        if CommandLine.arguments.contains("--self-test"){
            verifyModel();return
        }
        let app=NSApplication.shared
        if let other=NSRunningApplication.runningApplications(withBundleIdentifier:identifier).first(where:{$0.processIdentifier != ProcessInfo.processInfo.processIdentifier}){
            DistributedNotificationCenter.default().postNotificationName(.init("studio.menumuse.present"),object:nil,userInfo:nil,deliverImmediately:true)
            other.activate(options:[])
            return
        }
        let delegate=MenuMuse()
        app.setActivationPolicy(.accessory)
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        buildMenu()
        model=Studio()
        let host=NSHostingController(rootView:QuickPanel(studio:model))
        host.sizingOptions=[.preferredContentSize]
        popup.contentViewController=host
        popup.behavior = .transient
        popup.animates=false
        model.showEditor={ [weak self] in self?.openStudio() }
        model.closePopup={ [weak self] in self?.popup.performClose(nil) }
        model.dismissEditor={ [weak self] in self?.window?.orderOut(nil) }
        model.refresh={ [weak self] in self?.schedule() }
        powerWatcher=PowerWatcher { [weak self] in
            DispatchQueue.main.async { [weak self] in self?.model?.tick(true) }
        }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(reopen),name:.init("studio.menumuse.present"),object:nil,suspensionBehavior:.deliverImmediately)
        NotificationCenter.default.addObserver(self,selector:#selector(screensChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(screensChanged),name:NSWorkspace.didWakeNotification,object:nil)
        let t=Timer(timeInterval:1,target:self,selector:#selector(tick),userInfo:nil,repeats:true)
        t.tolerance=0.1;RunLoop.main.add(t,forMode:.common);timer=t
        update()
        openStudio()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        reopen();return true
    }
    func applicationWillTerminate(_ notification:Notification) {
        timer?.invalidate()
        powerWatcher=nil
        if let d=divider{NSStatusBar.system.removeStatusItem(d)}
        if let item{NSStatusBar.system.removeStatusItem(item)}
    }
    @objc private func reopen(){ model?.setFold(false);openStudio() }
    @objc private func screensChanged(){
        model?.tick(true);model?.setFold(false);lastCollapsed=nil;faceCache=nil;schedule()
    }
    func buildMenu(){
        let bar=NSMenu()
        let root=NSMenuItem()
        bar.addItem(root)
        let app=NSMenu(title:"MenuMuse")
        app.addItem(withTitle:"编辑表盘…",action:#selector(editFace),keyEquivalent:",").target=self
        app.addItem(withTitle:"图标收纳…",action:#selector(editIcons),keyEquivalent:"").target=self
        app.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        app.addItem(.separator())
        app.addItem(withTitle:"退出 MenuMuse",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        root.submenu=app
        let entry=NSMenuItem();bar.addItem(entry)
        let edit=NSMenu(title:"编辑")
        for (title,key,sel) in [("撤销","z","undo:"),("重做","Z","redo:"),("剪切","x","cut:"),("复制","c","copy:"),("粘贴","v","paste:"),("全选","a","selectAll:")]{
            edit.addItem(withTitle:title,action:NSSelectorFromString(sel),keyEquivalent:key)
        }
        entry.submenu=edit
        NSApp.mainMenu=bar
    }
    @objc private func editFace(){model.openEditor(.faces)}
    @objc private func editIcons(){model.openEditor(.icons)}
    @objc private func editTray(){model.openEditor(.tray)}
    @objc private func editSettings(){model.openEditor(.settings)}
    func openStudio(){
        guard model != nil else{return}
        let height=(NSScreen.main?.visibleFrame.height ?? 700)-24
        let size = NSSize(width:708,height:min(645,height))
        if window==nil{
            let w=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
            w.title="MenuMuse"
            w.titlebarAppearsTransparent=true;w.titleVisibility = .hidden
            w.isReleasedWhenClosed=false;w.delegate=self
            w.isMovableByWindowBackground=true;w.tabbingMode = .disallowed
            let view=NSHostingView(rootView:EditorView(studio:model).environment(\.locale,Locale(identifier:"zh_CN")).ignoresSafeArea())
            view.sizingOptions=[]
            w.contentView=view
            w.setContentSize(size)
            w.center()
            window=w
        }
        if let w=window,w.frame.size != size {
            let old=w.frame
            let target=NSRect(x:old.midX-size.width/2,y:old.maxY-size.height,width:size.width,height:size.height)
            w.setFrame(w.constrainFrameRect(target,to:w.screen),display:true)
        }
        if window?.isMiniaturized==true {window?.deminiaturize(nil)}
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc private func tick(){
        tickCount+=1
        let monitor: Set<Part>=[.network,.memory,.cpu,.battery]
        let needs = popup.isShown || window?.isVisible == true || !monitor.isDisjoint(with:model.current.parts)
        model.tick(needs && tickCount.isMultiple(of:2))
    }
    func schedule(){
        if pending{return}
        pending=true
        DispatchQueue.main.async{ [weak self] in self?.pending=false;self?.update() }
    }
    func update(){
        if item==nil{
            item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
            item.autosaveName="MenuMuse.Face"
            if let button=item.button {
                button.target=self;button.action=#selector(tap(_:))
                button.sendAction(on:[.leftMouseUp,.rightMouseUp])
                button.imagePosition = .imageOnly
                button.imageScaling = .scaleNone
            }
        }
        guard let b=item?.button else{return}
        adjustDivider()
        let f=model.current,r=model.readout
        let l=FaceLayout(face:f,data:r)
        guard f != faceCache || lastText != l.fingerprint else{return}
        let renderer=ImageRenderer(content:FaceView(face:f,data:r).environment(\.colorScheme,.dark))
        renderer.scale=2
        guard let im=renderer.nsImage else {b.title="MenuMuse";b.imagePosition = .noImage;return}
        im.isTemplate=false
        im.size=NSSize(width:l.total,height:21)
        b.title="";b.imagePosition = .imageOnly
        b.image=im
        let width=l.total+8
        if item.length != width{item.length=width}
        let summary=f.parts.compactMap { part -> String? in
            switch part{
            case .battery:return "电量 "+BatteryStatus(r.metrics).description
            case .focus:return r.clock.description
            case .mood:return "心情 "+moodTitle(f.mood)
            default:return nil
            }
        }
        b.setAccessibilityLabel((["MenuMuse 表盘 · 收纳应用"]+summary).joined(separator:"，"))
        b.toolTip=(summary+["MenuMuse  ·  点按打开应用收纳，右键编辑表盘"]).joined(separator:"\n")
        faceCache=f;lastText=l.fingerprint
    }
    private func adjustDivider(){
        guard model.prefs.allowsFold else{
            if let d=divider{NSStatusBar.system.removeStatusItem(d);divider=nil}
            lastCollapsed=nil;return
        }
        if divider==nil{
            let d=NSStatusBar.system.statusItem(withLength:20)
            d.autosaveName="MenuMuse.Fold"
            d.button?.action=#selector(toggleFold)
            d.button?.target=self;d.button?.imagePosition = .imageOnly
            d.button?.alignment = .right
            divider=d
        }
        guard let d=divider,lastCollapsed != model.collapsed else{return}
        let fold=model.collapsed
        let minWidth=NSScreen.screens.map{$0.frame.width}.min() ?? 1024
        d.length=fold ? max(20,floor(minWidth/2)-40) : 20
        d.button?.image=NSImage(systemSymbolName:fold ? "chevron.left":"chevron.right",accessibilityDescription:fold ? "展开图标":"收起图标")
        d.button?.toolTip=fold ? "点按展开 · 也可以重新打开 MenuMuse":"⌘ 拖动需收起的图标到左侧，然后点按"
        lastCollapsed=fold
    }
    @objc private func toggleFold(){model.setFold(!model.collapsed)}
    @objc private func tap(_ b:NSStatusBarButton){
        let right = NSEvent.pressedMouseButtons & 2 != 0 || NSApp.currentEvent?.type == .rightMouseUp || NSEvent.modifierFlags.contains(.control)
        if right { editFace();return }
        if popup.isShown { popup.performClose(nil);return }
        model.page = .tray
        // Every position in the face opens the same app grid.
        popup.show(relativeTo:b.bounds,of:b,preferredEdge:.minY)
        popup.contentViewController?.view.window?.makeKey()
    }
    static func verifyModel(){
        let batches=DispatchSemaphore(value:0)
        Task.detached { await verifyIconBatches();batches.signal() }
        precondition(batches.wait(timeout:.now()+10) == .success)
        verifyDynamicStates()
        var p=Preferences()
        var count=0
        for i in p.faces.indices {
            for slot in 0..<3 { for part in Part.allCases {
                var f=p.faces[i]
                f.put(part,into:slot)
                precondition(f.valid && f.parts[slot]==part)
                let l=FaceLayout(face:f,data:Reading())
                var x=l.padding
                for j in l.visible {
                    precondition(l.at(x:x+l.width(j)/2)==j)
                    x+=l.width(j)+l.gap
                }
                count+=1
            }}
        }
        p.faces[0].signature="Test"
        let pdata=try! JSONEncoder().encode(p)
        let copy=try! JSONDecoder().decode(Preferences.self,from:pdata)
        precondition(copy.valid && copy.faces==p.faces)
        var clock=FocusClock();let d=Date();clock.toggle(d)
        clock.toggle(d.addingTimeInterval(9))
        precondition(clock.left==1491 && !clock.running)
        clock.toggle(d.addingTimeInterval(18))
        precondition(clock.tick(d.addingTimeInterval(1509)))
        precondition(clock.left==0 && !clock.running)
        print("PASS: \(count) combinations, hit testing, persistence, timer")
    }
}
