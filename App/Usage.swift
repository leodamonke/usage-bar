import Foundation

/// One limit as the company's own tool reports it.
struct Limit: Codable, Equatable { var name: String, used: Double
    var until: Date?
    /// Says "used", as Claude and ChatGPT do on their own pages.
    var percent: String { "\(Int(used.rounded()))%" }
    /// "Resets in 1h 28m", or the day when it is further away
    func resets(_ now: Date) -> String? {
        guard let until else { return nil }
        let m = max(1, Int(until.timeIntervalSince(now) / 60))
        if m < 60 { return "Resets in \(m)m" }
        if m < 24 * 60 { return "Resets in \(m / 60)h \(m % 60)m" }
        return "Resets \(until.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))"
    }
}

/// The last answer we got. It stays on screen, with its age, when a later check fails.
struct Reading: Codable, Equatable { var limits: [Limit], at: Date
    /// A limit that has started over since is no longer true, so it goes.
    func current(_ now: Date) -> [Limit] { limits.filter { ($0.until ?? at + 5 * 3600) > now } }
}

enum Assistant: String, CaseIterable, Codable { case claude, chatgpt
    var title: String { self == .claude ? "Claude" : "ChatGPT" }
    var tool: String { self == .claude ? "claude" : "codex" }
    var toolName: String { self == .claude ? "Claude Code" : "Codex" }
    var signIn: String { self == .claude ? "auth login" : "login" }
    var install: URL { URL(string: self == .claude ? "https://code.claude.com/docs/en/setup" : "https://developers.openai.com/codex/cli")! }
}

/// Asks the official command line tools, which use the person's own sign-in. We never see or store a password or token.
enum Usage {
    static func path(_ a: Assistant) -> String? {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin", "\(home)/.bun/bin"]
            .map { "\($0)/\(a.tool)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Nil when signed out or when the tool answers in a way we don't know. Never a guess.
    static func load(_ a: Assistant) async -> [Limit]? {
        guard let tool = path(a) else { return nil }
        let limits: [Limit] = await Task.detached {
            switch a {
            case .claude:
                return parseClaude(run(tool, ["-p", "/usage", "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence"], input: ""))
            case .chatgpt:
                let hello = #"{"id":0,"method":"initialize","params":{"clientInfo":{"name":"usagebar","title":"Usage Bar","version":"1.0"}}}"#
                return parseCodex(run(tool, ["app-server"], input: [hello, #"{"method":"initialized"}"#, #"{"id":1,"method":"account/rateLimits/read"}"#].joined(separator: "\n") + "\n",
                                      until: "\"id\":1,"))
            }
        }.value
        return limits.isEmpty ? nil : limits
    }

    static func parseClaude(_ text: String) -> [Limit] {
        text.split(separator: "\n").compactMap { line in
            guard let m = line.firstMatch(of: #/^Current (session|week)(?: \((.+?)\))?: (\d+(?:\.\d+)?)% used(?:.*?resets (.+?)(?: \((.*)\))?$)?/#) else { return nil }
            let name = m.1 == "session" ? "5 hours" : m.2 == nil || m.2 == "all models" ? "Week" : "Week, \(m.2!)"
            return Limit(name: name, used: Double(m.3)!, until: m.4.flatMap { date(String($0), m.5.flatMap { $0 }.map { String($0) }) })
        }
    }

    /// "Dec 26 at 11:10pm" or "Jan 1, 2027 at 2pm"
    static func date(_ text: String, _ zone: String?) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone.flatMap { TimeZone(identifier: $0) } ?? .current
        f.defaultDate = Calendar.current.dateInterval(of: .year, for: .now)?.start  // fills in the year when it is left out
        for format in ["MMM d, yyyy 'at' h:mma", "MMM d, yyyy 'at' ha", "MMM d 'at' h:mma", "MMM d 'at' ha"] {
            f.dateFormat = format
            guard let d = f.date(from: text) else { continue }
            // "Jan 1" read in December means next year
            return !format.contains("y") && d.timeIntervalSinceNow < -180 * 86400 ? Calendar.current.date(byAdding: .year, value: 1, to: d) : d
        }
        return nil
    }

    static func parseCodex(_ text: String) -> [Limit] {
        struct Reply: Decodable { let id: Int?; let result: R? }
        struct R: Decodable { let rateLimits: L }
        struct L: Decodable { let primary: W?; let secondary: W? }
        struct W: Decodable { let usedPercent: Double; let windowDurationMins: Int?; let resetsAt: Double? }
        for line in text.split(separator: "\n") {
            guard let r = try? JSONDecoder().decode(Reply.self, from: Data(line.utf8)), r.id == 1, let l = r.result?.rateLimits else { continue }
            return [l.primary, l.secondary].compactMap { $0 }.map { w in
                let name = switch w.windowDurationMins { case 300: "5 hours"; case 10080: "Week"; case 43200: "Month"; case let m?: "\(m / 60) hours"; case nil: "Limit" }
                let date = w.resetsAt.map { Date(timeIntervalSince1970: $0) }
                return Limit(name: name, used: w.usedPercent, until: date)
            }
        }
        return []
    }

    /// Runs a tool with text on stdin. Stops at `until`, when it exits, or after 30 seconds.
    private static func run(_ tool: String, _ args: [String], input: String, until: String? = nil) -> String {
        let p = Process(), out = Pipe(), feed = Pipe()
        p.executableURL = URL(filePath: tool)
        p.arguments = args
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.environment = ProcessInfo.processInfo.environment.merging(["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]) { $1 }
        p.standardOutput = out
        p.standardInput = feed
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        // read on the side, so a tool that hangs can never block the next check
        let done = DispatchSemaphore(value: 0), lock = NSLock()
        nonisolated(unsafe) var data = Data()
        out.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            lock.withLock { data.append(chunk) }
            if chunk.isEmpty || until.map({ u in lock.withLock { data.last == 10 && String(decoding: data, as: UTF8.self).contains(u) } }) == true { h.readabilityHandler = nil; done.signal() }
        }
        try? feed.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        if until == nil { try? feed.fileHandleForWriting.close() }
        let late = done.wait(timeout: .now() + 30) == .timedOut
        out.fileHandleForReading.readabilityHandler = nil
        p.terminate()
        if late { kill(p.processIdentifier, SIGKILL) }
        return lock.withLock { String(decoding: data, as: UTF8.self) }
    }

    static func selfTest() {
        let c = parseClaude("You are using your subscription\n\nCurrent session: 17% used · 15m of 5h · resets Dec 26 at 11:10pm (America/Toronto)\nCurrent week (all models): 31% used · day 2 of 7 · resets Jan 1, 2027 at 2pm (America/Toronto)\nLast 24h · 80 requests")
        precondition(c == [Limit(name: "5 hours", used: 17, until: date("Dec 26 at 11:10pm", "America/Toronto")), Limit(name: "Week", used: 31, until: ISO8601DateFormatter().date(from: "2027-01-01T19:00:00Z"))], "\(c)")
        precondition(c[0].until != nil)
        let g = parseCodex(#"{"id":0,"result":{}}"# + "\n" + #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":4,"windowDurationMins":300,"resetsAt":null},"secondary":{"usedPercent":50,"windowDurationMins":10080,"resetsAt":null}}}}"#)
        precondition(g == [Limit(name: "5 hours", used: 4), Limit(name: "Week", used: 50)])
        precondition(parseClaude("Please run /login").isEmpty && parseCodex("oops").isEmpty)
        let now = Date(timeIntervalSince1970: 0)
        precondition(Reading(limits: [Limit(name: "a", used: 1, until: now - 1), Limit(name: "b", used: 2, until: now + 9)], at: now).current(now).map(\.name) == ["b"])
        precondition(Limit(name: "a", used: 1, until: now + 5280).resets(now) == "Resets in 1h 28m" && Limit(name: "a", used: 1, until: now + 5).resets(now) == "Resets in 1m")
    }
}
