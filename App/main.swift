import AppKit
import ServiceManagement
import SwiftUI

if CommandLine.arguments.contains("--self-test") { Usage.selfTest(); print("ok"); exit(0) }
UsageBar.main()

struct UsageBar: App {
    // not @State: the Command Line Tools alone can't build that macro
    private let model = Model()
    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            let limits = model.shown
            Image(nsImage: rings(limits))
                .accessibilityLabel("Usage Bar")
            if let first = limits.first { Text(first.percent) }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor @Observable final class Model {
    private(set) var usage: [Assistant: Reading] = UserDefaults.standard.data(forKey: "usage").flatMap { try? JSONDecoder().decode([Assistant: Reading].self, from: $0) } ?? [:]
    private(set) var failing: Set<Assistant> = []
    private(set) var checking = false
    private(set) var now = Date.now
    private var checked = Date.distantPast

    init() {
        Task { while true { tick(); try? await Task.sleep(for: .seconds(30)) } }
    }

    /// What the menu bar shows: Claude, or ChatGPT when there is nothing from Claude.
    var shown: [Limit] { Assistant.allCases.lazy.map { self.current($0) }.first { !$0.isEmpty } ?? [] }
    func current(_ a: Assistant) -> [Limit] { usage[a]?.current(now) ?? [] }

    /// Every 5 minutes, or every minute while an account that worked before doesn't answer.
    private func tick() {
        now = .now
        if now.timeIntervalSince(checked) > (failing.contains { usage[$0] != nil } ? 55 : 295) { check() }
    }

    func check() {
        guard !checking else { return }
        checking = true
        Task {
            async let c = Usage.load(.claude), g = Usage.load(.chatgpt)
            let new = [Assistant.claude: await c, .chatgpt: await g]
            checked = .now
            now = checked
            failing = Set(new.filter { $1 == nil }.keys)
            for (a, limits) in new { if let limits { usage[a] = Reading(limits: limits, at: now) } }
            UserDefaults.standard.set(try? JSONEncoder().encode(usage), forKey: "usage")
            checking = false
        }
    }

    var openAtLogin: Bool {
        get { _ = now; return SMAppService.mainApp.status == .enabled }  // macOS keeps this; `now` redraws the tick mark
        set { defer { now = .now }; do { try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { NSAlert(error: error).runModal() } }
    }

    /// Opens Terminal with the company's own sign-in command, which continues in the browser.
    func signIn(_ a: Assistant) {
        guard let tool = Usage.path(a) else { NSWorkspace.shared.open(a.install); return }
        let file = FileManager.default.temporaryDirectory.appending(path: "Sign in to \(a.title).command")
        do {
            try "#!/bin/zsh\n'\(tool)' \(a.signIn)\necho; echo 'Done. You can close this window and open Usage Bar again.'\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch { NSAlert(error: error).runModal() }
    }
}

struct Panel: View {
    @Bindable var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Assistant.allCases, id: \.self) { section($0) }
            HStack {
                Text(model.checking ? "Checking…" : "Updated \(updated)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Check now", systemImage: "arrow.clockwise") { model.check() }.disabled(model.checking)
                Menu("Options", systemImage: "gearshape") {
                    Toggle("Open at login", isOn: $model.openAtLogin)
                    Divider()
                    Button("Quit Usage Bar") { NSApp.terminate(nil) }
                }
                .menuIndicator(.hidden).fixedSize()
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).menuStyle(.borderlessButton)
        }
        .padding(16)
        .frame(width: 270)
        .onAppear { model.check() }
    }

    private var updated: String { model.usage.values.map(\.at).max()?.formatted(date: .omitted, time: .shortened) ?? "never" }

    @ViewBuilder private func section(_ a: Assistant) -> some View {
        let limits = model.current(a)
        VStack(alignment: .leading, spacing: 10) {
            Text(a.title).font(.headline)
            ForEach(limits, id: \.name) { l in
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(l.name); Spacer(); Text("\(l.percent) used").monospacedDigit() }
                    ProgressView(value: min(max(l.used, 0), 100), total: 100).tint(l.used >= 90 ? .red : l.used >= 75 ? .orange : .accentColor)
                    if let r = l.resets(model.now) { Text(r).font(.caption).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
            }
            if model.failing.contains(a) {
                if !limits.isEmpty, let at = model.usage[a]?.at {
                    Text("Can't check right now. Numbers from \(at.formatted(date: .omitted, time: .shortened)).").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button(Usage.path(a) == nil ? "Get \(a.toolName)…" : "Sign in…") { model.signIn(a) }
                    Text(Usage.path(a) == nil ? "Needs the free \(a.toolName) tool" : "Opens Terminal, then your browser").font(.caption).foregroundStyle(.secondary)
                }
            } else if limits.isEmpty { Text("Checking…").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// Outer ring: the first limit (5 hours). Inner ring: the second (week).
func rings(_ limits: [Limit]) -> NSImage {
    let image = NSImage(size: .init(width: 18, height: 18), flipped: false) { box in
        for (i, radius) in [7.6, 4.2].enumerated() {
            let center = NSPoint(x: box.midX, y: box.midY)
            func arc(_ part: Double, _ alpha: Double) {
                let p = NSBezierPath()
                p.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * part, clockwise: true)
                p.lineWidth = 2.2
                p.lineCapStyle = part < 1 ? .round : .butt
                NSColor.black.withAlphaComponent(alpha).setStroke()
                p.stroke()
            }
            arc(1, 0.3)
            if i < limits.count, limits[i].used > 0 { arc(min(limits[i].used, 100) / 100, 1) }
        }
        return true
    }
    image.isTemplate = true
    return image
}
