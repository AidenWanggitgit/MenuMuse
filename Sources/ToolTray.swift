import AppKit
import SwiftUI
import UniformTypeIdentifiers

// App launch shortcuts are deliberately independent of other processes' status items.
struct TrayShortcut: Identifiable {
    let url: URL
    let name: String
    var id: String { url.path }

    init(_ url: URL) {
        self.url = url.standardizedFileURL
        let shortNames = [
            "wpsoffice":"WPS", "WeChat": "微信", "Visual Studio Code": "VS Code", "TencentMeeting": "腾讯会议",
            "Notes": "备忘录", "Screenshot": "截屏", "Terminal": "终端",
            "Calendar": "日历", "Calculator": "计算器", "Preview": "预览",
            "BaiduNetdisk_mac": "百度网盘", "QQMusic": "QQ 音乐", "Google Chrome": "Chrome", "NNWork": "新网办公",
            "System Settings": "系统设置", "Activity Monitor": "活动监视器"
        ]
        let filename = url.deletingPathExtension().lastPathComponent
        let displayName = FileManager.default.displayName(atPath: url.path)
        name = shortNames[filename] ?? (displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName)
    }

    static func valid(_ url: URL) -> Bool {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              let executable = Bundle(url: url)?.executableURL else { return false }
        return FileManager.default.isExecutableFile(atPath: executable.path)
    }

    // The curated set is intentionally narrower than all launchable applications.
    static let menuAppNames = [
        "wpsoffice", "WeChat", "QQ", "ChatGPT", "Clash Verge", "AdGuard Mini",
        "BaiduNetdisk_mac", "TencentMeeting", "NNWork", "QQMusic",
        "Antigravity", "Antigravity Tools", "Skydive"
    ]

    static func suggested() -> [TrayShortcut] {
        menuAppNames.lazy.map { URL(fileURLWithPath: "/Applications/\($0).app") }
            .filter { valid($0) }.map { TrayShortcut($0) }
    }
}

@MainActor final class TrayLibrary: ObservableObject {
    static let shared = TrayLibrary()
    private let key = "MenuMuse.toolTray.paths.v1"
    private let defaults: UserDefaults
    private var picker: NSOpenPanel?
    @Published private(set) var items: [TrayShortcut]
    @Published var notice: String?
    @Published var lastAdded: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.stringArray(forKey: key) {
            var seen = Set<String>()
            items = saved.map { TrayShortcut(URL(fileURLWithPath: $0)) }
                .filter { $0.url.pathExtension.lowercased() == "app" && seen.insert($0.id).inserted }
        } else {
            items = TrayShortcut.suggested()
        }
    }

    private func save(_ next: [TrayShortcut]) {
        notice = nil
        items = next
        defaults.set(next.map(\.id), forKey: key)
    }

    func reset() { save(TrayShortcut.suggested()) }
    func remove(_ item: TrayShortcut) { save(items.filter { $0.id != item.id }) }

    func containsShortcut(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let path = url.standardizedFileURL.path
        if items.contains(where: { $0.id == path }) { return true }
        let realPath = url.resolvingSymlinksInPath().path
        return items.contains { $0.url.resolvingSymlinksInPath().path == realPath }
    }

    @discardableResult
    func ensureShortcut(_ url: URL) -> Bool {
        guard TrayShortcut.valid(url) else { return false }
        if !containsShortcut(url) {
            // Only manual additions from the tray should trigger its lastAdded page jump.
            save(items + [TrayShortcut(url)])
        }
        return true
    }

    func move(_ item: TrayShortcut, by step: Int) {
        guard let i = items.firstIndex(where: { $0.id == item.id }),
              items.indices.contains(i + step) else { return }
        var next = items
        next.swapAt(i, i + step)
        save(next)
    }

    func add(_ urls: [URL]) {
        var next = items
        var seen = Set(items.map(\.id))
        var invalid = false
        for url in urls {
            guard TrayShortcut.valid(url) else { invalid = true; continue }
            let item = TrayShortcut(url)
            if seen.insert(item.id).inserted { next.append(item) }
        }
        if next.count != items.count {
            save(next)
            lastAdded = next.last?.id
        } else {
            notice = "这些应用已经在工具夹中"
        }
        if invalid { notice = "已跳过不可用的应用" }
    }

    func chooseApps() {
        if let picker {
            picker.makeKeyAndOrderFront(nil)
            return
        }
        let panel = NSOpenPanel()
        panel.title = "添加应用到工具夹"
        panel.prompt = "添加"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true
        // Keep the panel and completion alive even if a transient popover closes.
        picker = panel
        NSApp.activate()
        panel.begin { [weak self] result in
            guard let self else { return }
            let urls = self.picker?.urls ?? []
            self.picker = nil
            if result == .OK { self.add(urls) }
        }
    }

    func launch(_ item: TrayShortcut) {
        guard TrayShortcut.valid(item.url) else {
            notice = "找不到「\(item.name)」，请重新添加"
            return
        }
        notice = nil
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: item.url, configuration: configuration) { [weak self] _, error in
            if error != nil {
                DispatchQueue.main.async { [weak self] in
                    self?.notice = "无法打开「\(item.name)」，请检查应用是否可用"
                }
            }
        }
    }
}

private struct TrayTileStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.13 : (hovered ? 0.065 : 0)))
            )
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

@MainActor private struct TrayContents: View {
    let compact: Bool
    @ObservedObject private var store = TrayLibrary.shared
    @State private var editing = false
    @State private var page = 0
    @State private var confirmReset = false

    private var count: Int { max(1, (store.items.count + 5) / 6) }
    private var current: Int { min(page, count - 1) }

    private func smallButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 23, height: 23)
                .contentShape(Rectangle())
        }
        .buttonStyle(TrayTileStyle())
        .accessibilityLabel(title)
        .help(title)
    }

    private var header: some View {
        HStack(spacing: 5) {
            Text("收纳应用").font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 2)
            if count > 1 {
                smallButton("chevron.left", "上一页") { page = max(0, current - 1) }
                    .disabled(current == 0)
                Text("\(current + 1) / \(count)")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize()
                smallButton("chevron.right", "下一页") { page = min(count - 1, current + 1) }
                    .disabled(current == count - 1)
            }
            smallButton("plus", "添加应用") { store.chooseApps() }
            Button(editing ? "完成" : "整理") {
                editing.toggle()
                confirmReset = false
                store.notice = nil
            }
            .buttonStyle(.link)
            .font(.system(size: 12, weight: .medium))
            .padding(.leading, 2)
        }
    }

    private func controls(_ item: TrayShortcut) -> some View {
        HStack(spacing: 3) {
            smallButton("chevron.left", "将\(item.name)前移") {
                if let index = store.items.firstIndex(where: { $0.id == item.id }), index > 0 {
                    store.move(item, by: -1)
                    page = (index - 1) / 6
                }
            }.disabled(item.id == store.items.first?.id)
            smallButton("minus.circle", "从工具夹移除\(item.name)") {
                store.remove(item)
                page = current
            }.foregroundStyle(.red)
            smallButton("chevron.right", "将\(item.name)后移") {
                if let index = store.items.firstIndex(where: { $0.id == item.id }) {
                    store.move(item, by: 1)
                    page = (index + 1) / 6
                }
            }.disabled(item.id == store.items.last?.id)
        }
    }

    private func tile(_ item: TrayShortcut) -> some View {
        VStack(spacing: 0) {
            Button { store.launch(item) } label: {
                VStack(spacing: 3) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.id))
                        .resizable().scaledToFit()
                        .frame(width: compact ? 34 : 40, height: compact ? 34 : 40)
                    Text(item.name)
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .lineLimit(1).truncationMode(.tail)
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TrayTileStyle())
            .disabled(editing)
            .help(item.id)
            if editing { controls(item) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            header
            if store.items.isEmpty {
                Button("选取应用…") { store.chooseApps() }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 3) {
                    ForEach(Array(store.items.dropFirst(current * 6).prefix(6))) { tile($0) }
                }
            }
            if let notice = store.notice {
                HStack {
                    Text(notice).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                    Spacer()
                    smallButton("xmark", "关闭提示") { store.notice = nil }
                }
            }
            if editing || store.items.isEmpty {
                HStack {
                    if confirmReset {
                        Text("重置工具夹布局？").foregroundStyle(.secondary)
                        Spacer()
                        Button("取消") { confirmReset = false }
                        Button("重置") { store.reset(); page = 0; confirmReset = false }
                    } else {
                        Text("只改变快捷入口").foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复默认") { confirmReset = true }
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
            }
        }
        .onChange(of: store.lastAdded) { _, id in
            if let id, let i = store.items.firstIndex(where: { $0.id == id }) { page = i / 6 }
        }
        .onChange(of: store.items.count) { _, _ in page = current }
    }
}

struct ToolTrayView: View {
    var body: some View { TrayContents(compact: true) }
}

struct ToolTrayEditor: View {
    var body: some View { TrayContents(compact: false) }
}
