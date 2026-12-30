import AppKit

/// A local snapshot. Reading the application bundles does not launch their executables.
@MainActor struct TrayCatalog {
    let suggestions: [(name: String, url: URL)]
    private let matches: [String: Set<URL>]

    init() {
        let fm = FileManager.default
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]
        var candidates = TrayLibrary.shared.items.map(\.url)
        for root in roots {
            let top = Self.children(in: root)
            for url in top {
                if url.pathExtension.lowercased() == "app" {
                    candidates.append(url)
                } else if let flags = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
                          flags.isDirectory == true, flags.isPackage != true, flags.isSymbolicLink != true {
                    // Some vendors install their apps in one enclosing folder.
                    candidates += Self.children(in: url).filter { $0.pathExtension.lowercased() == "app" }
                }
            }
        }
        var running: [(url: URL, name: String)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            guard let url = app.bundleURL, !app.isTerminated else { continue }
            running.append((url, app.localizedName ?? ""))
        }
        self.init(installed: candidates, running: running)
    }

    private static func children(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []
    }

    private static func key(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
            .filter { !$0.isWhitespace }
        return folded.hasSuffix(".app") ? String(folded.dropLast(4)) : folded
    }

    // Keep distinct applications with the same display name separate. In particular,
    // don't use substring matching for QQ / QQ Music or Antigravity / Antigravity Tools.
    init(installed: [URL], running: [(url: URL, name: String)]) {
        var byName: [String: Set<URL>] = [:]
        var seen: Set<URL> = []
        var known: [(key: String, name: String, url: URL)] = []
        let preferred = TrayShortcut.menuAppNames.map { Self.key($0) }

        func register(_ name: String, _ url: URL) {
            let key = Self.key(name)
            if !key.isEmpty { byName[key, default: []].insert(url) }
        }

        let all = installed.map { (url: $0, name: "") } + running
        for candidate in all {
            let url = candidate.url.standardizedFileURL.resolvingSymlinksInPath()
            guard url.isFileURL, url.pathExtension.lowercased() == "app",
                  !url.path.contains(".app/Contents/"), url != Bundle.main.bundleURL else { continue }
            if seen.contains(url) { register(candidate.name, url); continue }
            guard TrayShortcut.valid(url), let bundle = Bundle(url: url) else { continue }
            seen.insert(url)
            let fileName = url.deletingPathExtension().lastPathComponent
            let shortName = TrayShortcut(url).name
            for name in [candidate.name, fileName, shortName, FileManager.default.displayName(atPath: url.path)] {
                register(name, url)
            }
            for field in ["CFBundleDisplayName", "CFBundleName"] {
                if let name = bundle.object(forInfoDictionaryKey: field) as? String { register(name, url) }
                if let name = bundle.infoDictionary?[field] as? String { register(name, url) }
            }
            let key = Self.key(fileName)
            guard preferred.contains(key) else { continue }
            var title = shortName
            if key == "wpsoffice" {
                register("WPS Office", url)
                if bundle.bundleIdentifier == "com.kingsoft.wpsoffice.mac.edu" {
                    title = "WPS Office 教育版"
                } else if let localized = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
                          !localized.isEmpty {
                    title = localized
                }
            } else if key == "qqmusic" { title = "QQ音乐" }
            register(title, url)
            known.append((key, title, url))
        }
        self.matches = byName
        self.suggestions = preferred.compactMap { key in
            let found = known.filter { $0.key == key }
            guard found.count == 1, let app = found.first,
                  byName[Self.key(app.name)]?.count == 1 else { return nil }
            return (app.name, app.url)
        }
    }

    func match(_ systemName: String) -> URL? {
        guard let candidates = matches[Self.key(systemName)], candidates.count == 1 else { return nil }
        return candidates.first
    }
}
