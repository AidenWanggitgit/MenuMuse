import Foundation

/// In-memory switches intentionally toggle on every press, like the system UI.
/// No permission checks, UI, preferences or timers are involved in these tests.
private final class TestMenuSwitches: MenuSwitchSource {
    var rows: [SystemIcon]
    var labels: Set<String>?
    var rejected = Set<String>()
    var ignored = Set<String>()
    var failedScans = Set<Int>()
    var scanOverrides: [Int: [SystemIcon]] = [:]
    private(set) var scans = 0
    private(set) var presses: [IconChange] = []

    init(_ rows: [SystemIcon]) { self.rows = rows }

    func scan() throws -> [SystemIcon] {
        scans += 1
        if failedScans.contains(scans) { throw IconAccessError.page }
        return scanOverrides[scans] ?? rows
    }

    func change(_ request: IconChange) throws {
        presses.append(request)
        if rejected.contains(request.name) { throw IconAccessError.inconsistent }
        if ignored.contains(request.name) { return }
        guard let i = rows.firstIndex(where: { $0.name == request.name }) else {
            preconditionFailure("Attempted to press an unknown switch")
        }
        precondition(rows[i].enabled && rows[i].allowed != request.allowed)
        rows[i] = SystemIcon(request.name, !rows[i].allowed)
    }

    func displayedLabels() -> Set<String>? { labels }

    func apply(_ requests: [IconChange]) async -> IconBatch {
        do {
            return try await MenuIconTransaction.run(requests, source: self) { _ in }
        } catch {
            preconditionFailure("Unexpected error in simulated batch: \(error)")
        }
    }
}

func verifyIconBatches() async {
    func set(_ name: String, _ state: Bool) -> IconChange {
        IconChange(name: name, allowed: state)
    }

    // Three switches: every possible initial state and every assignment of
    // leave untouched / disable / enable. Reapply each assignment unchanged.
    let names = ["云盘", "Clips", "Meeting"]
    var combinations = 0
    for bits in 0..<8 {
        let before = names.indices.map { SystemIcon(names[$0], bits & (1 << $0) != 0) }
        for assignment in 0..<27 {
            var requests = [IconChange](), presses = [IconChange]()
            var expected = before
            var code = assignment
            for i in names.indices {
                let mode = code % 3
                code /= 3
                if mode == 0 { continue }
                let request = set(names[i], mode == 2)
                requests.append(request)
                if before[i].allowed != request.allowed { presses.append(request) }
                expected[i] = SystemIcon(names[i], request.allowed)
            }
            let source = TestMenuSwitches(before)
            for _ in 0..<2 {
                let result = await source.apply(requests)
                precondition(source.rows == expected && result.items == expected)
                precondition(source.presses == presses)
                precondition(result.verified == requests.map(\.name) && result.failures.isEmpty)
                precondition(!result.visibilityChecked)
            }
            combinations += 1
        }
    }

    // Protect the app itself, control software, empty names and ambiguous
    // rows even if the request uses one exact spelling.
    let blocked = ["", " \n ", "MenuMuse", " menumuse Beta ", "Codex Computer Use",
                   "Clips", " CLIPS ", "Café", " CAFE\u{301} "]
    let guarded = TestMenuSwitches(blocked.map { SystemIcon($0, true) } + [
        SystemIcon("Disabled", true, enabled: false), SystemIcon("OK", true)
    ])
    let protectedNames = blocked + ["Disabled", "Missing"]
    let denied = await guarded.apply(protectedNames.map { set($0, false) } + [set("OK", false)])
    precondition(guarded.presses == [set("OK", false)])
    precondition(denied.verified == ["OK"] && Set(denied.failures.keys) == Set(protectedNames))
    precondition(denied.items.map(\.name) == ["Disabled", "OK"])

    let repeated = TestMenuSwitches([SystemIcon("A", true), SystemIcon("B", true)])
    let conflicting = await repeated.apply([set("A", false), set(" a ", true),
                                            set("B", false), set("B", false)])
    precondition(repeated.presses.isEmpty && conflicting.verified.isEmpty)
    precondition(Set(conflicting.failures.keys) == ["A", " a ", "B"])

    // A rejected switch does not block the others. Restoring one selected
    // item must preserve other hidden switches and previously disabled items.
    let mixed = TestMenuSwitches([SystemIcon("A", true), SystemIcon("B", true),
                                 SystemIcon("C", true), SystemIcon("D", false)])
    mixed.rejected = ["B"]
    let partial = await mixed.apply([set("A", false), set("B", false), set("C", false)])
    precondition(partial.verified == ["A", "C"])
    precondition(partial.failures == ["B": IconAccessError.inconsistent.localizedDescription])
    precondition(mixed.rows.map(\.allowed) == [false, true, false, false])
    let restore = await mixed.apply([set("C", true)])
    precondition(restore.verified == ["C"] && restore.failures.isEmpty)
    precondition(mixed.rows.map(\.allowed) == [false, true, true, false])
    precondition(mixed.presses == [set("A", false), set("B", false), set("C", false), set("C", true)])

    // A matching menu label overrides a seemingly successful hide. A longer
    // app name sharing a prefix must not count as the same menu item.
    let visible = TestMenuSwitches([SystemIcon("Cloud", true), SystemIcon("Mail", true)])
    visible.labels = [" CLOUD，正在同步", "MailBox", "Mail Pro"]
    let checked = await visible.apply([set("Cloud", false), set("Mail", false)])
    precondition(checked.visibilityChecked && checked.verified == ["Mail"])
    precondition(checked.items == [SystemIcon("Cloud", false, stillVisible: true), SystemIcon("Mail", false)])
    precondition(checked.failures.count == 1 && checked.failures["Cloud"] != nil)
    let remains = await visible.apply([set("Cloud", false)])
    precondition(remains.verified.isEmpty && remains.failures == checked.failures)
    precondition(visible.presses.count == 2)
    let reenabled = await visible.apply([set("Cloud", true)])
    precondition(reenabled.verified == ["Cloud"] && reenabled.failures.isEmpty)
    for suffix in ["", "，状态", ", active", " · active", " — active", "：状态", ": active"] {
        precondition(MenuIconRules.reportsVisible("Cloud", labels: ["Cloud" + suffix]))
    }

    // Verify a stale read is retried without replaying the press. A switch
    // that never adopts the requested value must not be reported as success.
    let slow = TestMenuSwitches([SystemIcon("A", true), SystemIcon("B", true)])
    slow.scanOverrides[2] = slow.rows
    slow.ignored = ["B"]
    let stale = await slow.apply([set("A", false), set("B", false)])
    precondition(slow.scans == 3 && slow.presses.count == 2)
    precondition(stale.verified == ["A"] && stale.failures == ["B": IconAccessError.failed.localizedDescription])
    let missing = TestMenuSwitches([SystemIcon("A", true)])
    missing.scanOverrides = [2: [], 3: []]
    let gone = await missing.apply([set("A", false)])
    precondition(gone.verified.isEmpty && gone.failures == ["A": IconAccessError.notFound.localizedDescription])

    for badScan in [2, 3] {
        let unreadable = TestMenuSwitches([SystemIcon("A", true), SystemIcon("B", true)])
        unreadable.failedScans = [badScan]
        unreadable.scanOverrides[2] = unreadable.rows
        let failed = await unreadable.apply([set("A", false), set("B", true)])
        precondition(failed.verified.isEmpty && failed.items.isEmpty)
        precondition(Set(failed.failures.keys) == ["A", "B"])
        precondition(unreadable.presses == [set("A", false)])
    }
    let unavailable = TestMenuSwitches([SystemIcon("A", true)])
    unavailable.failedScans = [1]
    do {
        _ = try await MenuIconTransaction.run([set("A", false)], source: unavailable) { _ in }
        preconditionFailure("A failed initial scan must stop the batch")
    } catch IconAccessError.page {
        precondition(unavailable.presses.isEmpty)
    } catch {
        preconditionFailure("Unexpected initial scan error: \(error)")
    }
    print("PASS: \(combinations) icon assignments applied twice, guarded names, selective restore, partial failures, visibility and readback")
}
