// WindowArranger — locate or launch applications and position their windows from a JSON layout.
//
//   WindowArranger cw              arrange the "cw" layout
//   WindowArranger arrange cw      same
//   WindowArranger cw update       save the current window positions and sizes into the "cw" layout
//   WindowArranger cw list         show every window (title, position, size) of the apps in "cw"
//   WindowArranger close           quit the applications in the "close" section, in order
//
// Everything (layouts, application paths, window positions and sizes, launch delays) lives in
// ~/Documents/WindowArranger.json, which is created with defaults on first run.

import AppKit
import ApplicationServices

let configURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Documents/WindowArranger.json")

// Launched through LaunchServices (`open`, Alfred, Finder) rather than from a terminal.
let launchedAsApp = getppid() == 1

// MARK: - Config

struct Entry: Codable {
    var name: String?
    var path: String
    var title: String?
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var focus: Bool?
}

// A layout is a list of items: a window to place, or { "delaySeconds": n }. A delay pauses
// launching: if any application listed before it had to be launched, WindowArranger waits
// that long before launching the ones after it (e.g. to let AetherSDR start its services).
enum Item: Codable {
    case window(Entry)
    case delay(Double)

    private enum DelayKey: String, CodingKey { case delaySeconds }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DelayKey.self)
        if let d = try c.decodeIfPresent(Double.self, forKey: .delaySeconds) { self = .delay(d) }
        else { self = .window(try Entry(from: decoder)) }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .window(let e): try e.encode(to: encoder)
        case .delay(let d): var c = encoder.container(keyedBy: DelayKey.self); try c.encode(d, forKey: .delaySeconds)
        }
    }
}

// An application for the "close" command, which quits them in the order listed.
struct CloseEntry: Codable {
    var name: String?
    var path: String
}

struct Config: Codable {
    var launchTimeoutSeconds: Double?
    var closeTimeoutSeconds: Double?
    var layouts: [String: [Item]]
    var close: [CloseEntry]?
}

func windowEntries(_ items: [Item]) -> [Entry] {
    items.compactMap { if case .window(let e) = $0 { return e } else { return nil } }
}

let defaultConfig = Config(launchTimeoutSeconds: 30, closeTimeoutSeconds: 15, layouts: [
    "cw": [
        .window(Entry(name: "AetherSDR", path: "/Applications/AetherSDR.app", x: 0, y: 38, width: 1300, height: 860)),
        .delay(4),
        .window(Entry(name: "IQSkimmer", path: "/Applications/IQ Skimmer.app", x: 1300, y: 38, width: 756, height: 860)),
        .window(Entry(name: "PartyHamsLogger", path: "/Applications/PartyHamsLogger.app", x: 0, y: 898, width: 1300, height: 431)),
        .window(Entry(name: "Genius Control", path: "/Applications/Genius Control.app", x: 1300, y: 898, width: 756, height: 431, focus: true)),
    ],
    "wsjt": [
        .window(Entry(name: "AetherSDR", path: "/Applications/AetherSDR.app", x: 0, y: 38, width: 1100, height: 1291)),
        .delay(4),
        .window(Entry(name: "wsjtx-z Wide Graph", path: "/Applications/wsjt-z.app", title: "Wide Graph", x: 0, y: 38, width: 2048, height: 148)),
        .window(Entry(name: "wsjtx-z main", path: "/Applications/wsjt-z.app", title: "SQ9FVE", x: 1100, y: 700, width: 956, height: 629, focus: true)),
        .window(Entry(name: "Genius Control", path: "/Applications/Genius Control.app", x: 1100, y: 938, width: 956, height: 391)),
    ],
], close: [
    CloseEntry(name: "wsjtx-z", path: "/Applications/wsjt-z.app"),
    CloseEntry(name: "IQSkimmer", path: "/Applications/IQ Skimmer.app"),
    CloseEntry(name: "PartyHamsLogger", path: "/Applications/PartyHamsLogger.app"),
    CloseEntry(name: "Genius Control", path: "/Applications/Genius Control.app"),
    CloseEntry(name: "AetherSDR", path: "/Applications/AetherSDR.app"),
])

func loadConfig() -> Config {
    if !FileManager.default.fileExists(atPath: configURL.path) {
        do { try saveConfig(defaultConfig) } catch { fail("Could not create \(configURL.path): \(error.localizedDescription)") }
        say("Created \(configURL.path) with default layouts.")
        return defaultConfig
    }
    do {
        return try JSONDecoder().decode(Config.self, from: Data(contentsOf: configURL))
    } catch {
        fail("Could not read \(configURL.path):\n\(describe(error))")
    }
}

// Written by hand so each window is one line and the file stays easy to edit.
func saveConfig(_ c: Config) throws {
    func q(_ s: String) -> String {
        let enc = JSONEncoder(); enc.outputFormatting = .withoutEscapingSlashes
        return String(data: try! enc.encode(s), encoding: .utf8)!
    }
    func n(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }

    var s = "{\n  \"launchTimeoutSeconds\": \(n(c.launchTimeoutSeconds ?? 30)),\n"
    s += "  \"closeTimeoutSeconds\": \(n(c.closeTimeoutSeconds ?? 15)),\n  \"layouts\": {\n"
    let names = c.layouts.keys.sorted()
    for (i, layout) in names.enumerated() {
        s += "    \(q(layout)): [\n"
        let entries = c.layouts[layout]!
        for (j, item) in entries.enumerated() {
            var parts: [String] = []
            switch item {
            case .delay(let d):
                parts.append("\"delaySeconds\": \(n(d))")
            case .window(let e):
                if let v = e.name { parts.append("\"name\": \(q(v))") }
                parts.append("\"path\": \(q(e.path))")
                if let v = e.title { parts.append("\"title\": \(q(v))") }
                parts += ["\"x\": \(n(e.x))", "\"y\": \(n(e.y))", "\"width\": \(n(e.width))", "\"height\": \(n(e.height))"]
                if let v = e.focus { parts.append("\"focus\": \(v)") }
            }
            s += "      { " + parts.joined(separator: ", ") + " }" + (j < entries.count - 1 ? "," : "") + "\n"
        }
        s += "    ]" + (i < names.count - 1 ? "," : "") + "\n"
    }
    s += "  }"
    if let close = c.close {
        s += ",\n  \"close\": [\n"
        for (j, e) in close.enumerated() {
            let parts = (e.name.map { ["\"name\": \(q($0))"] } ?? []) + ["\"path\": \(q(e.path))"]
            s += "    { " + parts.joined(separator: ", ") + " }" + (j < close.count - 1 ? "," : "") + "\n"
        }
        s += "  ]"
    }
    s += "\n}\n"
    try s.write(to: configURL, atomically: true, encoding: .utf8)
}

func describe(_ error: Error) -> String {
    switch error {
    case DecodingError.keyNotFound(let key, let ctx):
        return "missing \"\(key.stringValue)\" at \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
    case DecodingError.typeMismatch(_, let ctx), DecodingError.valueNotFound(_, let ctx):
        return "wrong value at \(ctx.codingPath.map(\.stringValue).joined(separator: ".")): \(ctx.debugDescription)"
    case DecodingError.dataCorrupted(let ctx):
        return ctx.underlyingError.map { "\($0.localizedDescription) \(($0 as NSError).userInfo["NSDebugDescription"] ?? "")" } ?? ctx.debugDescription
    default:
        return error.localizedDescription
    }
}

// MARK: - Messages

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/WindowArranger.log")

// Every message also goes to ~/Library/Logs/WindowArranger.log (useful when run from Alfred).
func log(_ msg: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(CommandLine.arguments.dropFirst().joined(separator: " ")): \(msg)\n"
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.write(to: logURL, atomically: true, encoding: .utf8)
    }
}

func say(_ msg: String, alert: Bool = false) {
    print(msg)
    log(msg)
    guard alert && launchedAsApp else { return }
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = "Window Arranger"
    a.informativeText = msg
    a.runModal()
}

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    if launchedAsApp { say(msg, alert: true) } else { log(msg) }
    exit(1)
}

// MARK: - Applications and windows

func canonical(_ path: String) -> String {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
}

// Matched by bundle path, not bundle id: wsjt-z.app and wsjtx.app share one id.
func runningApp(_ path: String) -> NSRunningApplication? {
    let target = canonical(path)
    return NSWorkspace.shared.runningApplications.first { $0.bundleURL.map { canonical($0.path) } == target }
}

func spin(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}

// Standard (non-dialog) windows, front to back.
func allWindows(of pid: pid_t) -> [AXUIElement] {
    attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
}

func isStandard(_ w: AXUIElement) -> Bool {
    attribute(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole as String
}

func title(_ w: AXUIElement) -> String { attribute(w, kAXTitleAttribute) as? String ?? "" }

// One window per entry. Entries with "title" take the first window (of any kind) whose title
// contains it, ignoring case. The others take the remaining standard windows front to back
// (or any remaining window if the app has no standard ones), so dialogs are skipped.
func match(_ entries: [Int], in layout: [Entry], pid: pid_t) -> [Int: AXUIElement] {
    var wins = allWindows(of: pid)
    var result: [Int: AXUIElement] = [:]
    for i in entries where layout[i].title != nil {
        if let k = wins.firstIndex(where: { title($0).localizedCaseInsensitiveContains(layout[i].title!) }) {
            result[i] = wins.remove(at: k)
        }
    }
    let rest = wins.contains(where: isStandard) ? wins.filter(isStandard) : wins
    for (i, w) in zip(entries.filter { layout[$0].title == nil }, rest) {
        result[i] = w
    }
    return result
}

func place(_ w: AXUIElement, _ e: Entry) {
    AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    var p = CGPoint(x: e.x, y: e.y), s = CGSize(width: e.width, height: e.height)
    let pv = AXValueCreate(.cgPoint, &p)!, sv = AXValueCreate(.cgSize, &s)!
    // Position, size, position again: some apps clamp the size to the screen at the old position.
    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv)
    AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, sv)
    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pv)
    AXUIElementPerformAction(w, kAXRaiseAction as CFString)
}

func frame(_ w: AXUIElement) -> CGRect? {
    guard let pv = attribute(w, kAXPositionAttribute), let sv = attribute(w, kAXSizeAttribute) else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p)
    AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

func label(_ e: Entry) -> String {
    (e.name ?? URL(fileURLWithPath: e.path).deletingPathExtension().lastPathComponent) + (e.title.map { " \"\($0)\"" } ?? "")
}

// macOS only reports windows on the current Space (desktop). Activating an app whose windows are
// elsewhere switches to that Space, so bring forward any running app in the layout that shows none.
func bringToCurrentSpace(_ layout: [Entry]) {
    for g in groups(layout) {
        guard let app = runningApp(g.path), allWindows(of: app.processIdentifier).isEmpty else { continue }
        app.activate()
        let until = Date().addingTimeInterval(2)
        while Date() < until && allWindows(of: app.processIdentifier).isEmpty { spin(0.1) }
    }
}

// Entry indexes grouped by application, in layout order.
func groups(_ layout: [Entry]) -> [(path: String, entries: [Int])] {
    var out: [(path: String, entries: [Int])] = []
    for (i, e) in layout.enumerated() {
        let p = canonical(e.path)
        if let k = out.firstIndex(where: { $0.path == p }) { out[k].entries.append(i) } else { out.append((p, [i])) }
    }
    return out
}

// MARK: - Commands

func arrange(_ name: String, _ items: [Item], timeout: Double) {
    let layout = windowEntries(items)
    let apps = groups(layout)
    var problems: [String] = []
    var launched: Set<String> = []
    var launchedSinceDelay = false

    // Launch in layout order; a delay item waits only if something before it was just launched.
    for item in items {
        switch item {
        case .delay(let seconds):
            if launchedSinceDelay && seconds > 0 {
                log("Waiting \(seconds) s before launching the next applications.")
                spin(seconds)
            }
            launchedSinceDelay = false
        case .window(let e):
            let path = canonical(e.path)
            guard !launched.contains(path), runningApp(path) == nil else { continue }
            guard FileManager.default.fileExists(atPath: path) else {
                if !problems.contains(where: { $0.hasSuffix(path) }) { problems.append("\(label(e)): not found at \(path)") }
                continue
            }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg) { _, _ in }
            launched.insert(path)
            launchedSinceDelay = true
        }
    }

    bringToCurrentSpace(layout)

    // Wait until every application is running and shows as many windows as its entries need.
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        let ready = apps.allSatisfy { g in
            guard FileManager.default.fileExists(atPath: g.path) else { return true }
            guard let app = runningApp(g.path) else { return false }
            if app.isHidden { app.unhide() }
            return match(g.entries, in: layout, pid: app.processIdentifier).count == g.entries.count
        }
        if ready { break }
        spin(0.3)
    }
    if !launched.isEmpty { spin(1.5) } // let new apps finish restoring their own window geometry

    func placeAll(_ only: Set<String>?) -> [String] {
        var missing: [String] = []
        for g in apps where only == nil || only!.contains(g.path) {
            guard FileManager.default.fileExists(atPath: g.path) else { continue }
            guard let app = runningApp(g.path) else {
                missing.append("\(label(layout[g.entries[0]])): did not start within \(Int(timeout)) s")
                continue
            }
            let matched = match(g.entries, in: layout, pid: app.processIdentifier)
            for i in g.entries {
                if let w = matched[i] { place(w, layout[i]) } else { missing.append("\(label(layout[i])): no window found") }
            }
        }
        return missing
    }
    problems += placeAll(nil)
    if !launched.isEmpty { spin(1.0); _ = placeAll(launched) } // second pass for apps that moved themselves

    if let focus = layout.first(where: { $0.focus == true }) ?? layout.first, let app = runningApp(focus.path) {
        app.activate()
    }

    if problems.isEmpty {
        say("Arranged \"\(name)\".")
    } else {
        say("Layout \"\(name)\":\n" + problems.joined(separator: "\n"), alert: true)
    }
}

func capture(_ name: String, _ config: inout Config) {
    var layout = windowEntries(config.layouts[name]!)
    var missing: [String] = []
    bringToCurrentSpace(layout)
    for g in groups(layout) {
        guard let app = runningApp(g.path) else { missing.append(label(layout[g.entries[0]]) + " (not running)"); continue }
        let matched = match(g.entries, in: layout, pid: app.processIdentifier)
        for i in g.entries {
            guard let w = matched[i], let f = frame(w) else { missing.append(label(layout[i]) + " (no window)"); continue }
            layout[i].x = f.minX; layout[i].y = f.minY
            layout[i].width = f.width; layout[i].height = f.height
        }
    }
    // Put the updated windows back in place, keeping delay items where they are.
    var next = layout.makeIterator()
    config.layouts[name] = config.layouts[name]!.map { item in
        if case .window = item { return .window(next.next()!) } else { return item }
    }
    do { try saveConfig(config) } catch { fail("Could not write \(configURL.path): \(error.localizedDescription)") }
    say("Saved current window positions into \"\(name)\"."
        + (missing.isEmpty ? "" : "\nKept old values for: " + missing.joined(separator: ", ")), alert: true)
}

// Every window of every application in the layout, with its title and frame, to help write "title" entries.
func list(_ name: String, _ layout: [Entry]) {
    var lines: [String] = []
    bringToCurrentSpace(layout)
    for g in groups(layout) {
        let label0 = label(layout[g.entries[0]])
        guard let app = runningApp(g.path) else { lines.append("\(label0): not running"); continue }
        let wins = allWindows(of: app.processIdentifier)
        lines.append("\(URL(fileURLWithPath: g.path).lastPathComponent): \(wins.count) window(s)")
        for w in wins {
            let f = frame(w) ?? .zero
            let kind = attribute(w, kAXSubroleAttribute) as? String ?? "?"
            lines.append("  \"\(title(w))\" [\(kind)] x \(Int(f.minX)) y \(Int(f.minY)) width \(Int(f.width)) height \(Int(f.height))")
        }
    }
    say("Windows in \"\(name)\":\n" + lines.joined(separator: "\n"), alert: true)
}

// Quit the applications in the "close" section one at a time, in order, waiting for each to exit
// before the next. A normal quit, as from the app's menu: nothing is forced.
func closeApps(_ list: [CloseEntry], timeout: Double) {
    var closed: [String] = [], problems: [String] = []
    for e in list {
        let name = e.name ?? URL(fileURLWithPath: e.path).deletingPathExtension().lastPathComponent
        guard let app = runningApp(e.path) else { continue }
        log("Quitting \(name).")
        app.terminate()
        let until = Date().addingTimeInterval(timeout)
        while Date() < until && !app.isTerminated { spin(0.2) }
        if app.isTerminated {
            closed.append(name)
        } else {
            problems.append("\(name) did not quit within \(Int(timeout)) s (it may be asking something).")
        }
    }
    let summary = closed.isEmpty ? "Nothing to close." : "Closed " + closed.joined(separator: ", ") + "."
    if problems.isEmpty { say(summary) } else { say(summary + "\n" + problems.joined(separator: "\n"), alert: true) }
}

// MARK: - Main

// Accept separate arguments or a single string such as "arrange cw" (from Alfred's {query}).
var args = CommandLine.arguments.dropFirst()
    .filter { !$0.hasPrefix("-psn") }
    .flatMap { $0.split(whereSeparator: \.isWhitespace).map { String($0).lowercased() } }
// "cw update" (or "update cw") saves the current window positions; "capture" is an older alias.
var command = "arrange"
for word in ["update", "capture"] where args.contains(word) { command = "update" }
if args.contains("list") { command = "list" }
if args.contains("close") { command = "close" }
args.removeAll { ["arrange", "update", "capture", "list", "close"].contains($0) }

var config = loadConfig()
if command == "close" {
    guard let list = config.close, !list.isEmpty else {
        fail("There is no \"close\" section in \(configURL.path).")
    }
    closeApps(list, timeout: config.closeTimeoutSeconds ?? 15)
    exit(0)
}
let available = config.layouts.keys.sorted().joined(separator: ", ")
guard let layoutName = args.first else {
    fail("Give a layout name, e.g. \"cw\" or \"cw update\".\nLayouts in \(configURL.path): \(available)")
}
guard let key = config.layouts.keys.first(where: { $0.lowercased() == layoutName }) else {
    fail("No layout \"\(layoutName)\" in \(configURL.path).\nLayouts: \(available)")
}

let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
guard AXIsProcessTrustedWithOptions(prompt) else {
    fail("Window Arranger needs Accessibility permission.\nTurn it on in System Settings → Privacy & Security → Accessibility, then run it again.")
}

if command == "update" {
    capture(key, &config)
} else if command == "list" {
    list(key, windowEntries(config.layouts[key]!))
} else {
    arrange(key, config.layouts[key]!, timeout: config.launchTimeoutSeconds ?? 30)
}
