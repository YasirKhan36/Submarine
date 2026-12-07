import Foundation

// How other apps reach the sea.
//  - MCPServer: `submarine --mcp`, a stdio Model Context Protocol server for Claude Desktop, Codex and Claude Code.
//    Agents tell Submarine things, Submarine places them, and removals go to Recently settled.
//  - Connections: finds those apps on this Mac and connects or disconnects them with one switch.

// MARK: - MCP server

final class MCPServer {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    let store: Store
    private var client = "an agent"

    init(store: Store) { self.store = store }

    func run() -> Int32 {
        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty, let data = line.data(using: .utf8),
                  let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            if let reply = handle(message) { send(reply) }
        }
        return 0
    }

    private func send(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        FileHandle.standardOutput.write(data)
    }

    func handle(_ message: [String: Any]) -> [String: Any]? {
        guard let id = message["id"] else { return nil }          // notifications need no reply
        let method = message["method"] as? String ?? ""
        let params = message["params"] as? [String: Any] ?? [:]
        func result(_ value: [String: Any]) -> [String: Any] { ["jsonrpc": "2.0", "id": id, "result": value] }
        switch method {
        case "initialize":
            if let info = params["clientInfo"] as? [String: Any], let name = info["name"] as? String {
                client = Connections.displayName(forClient: name)
                Connections.recordUse(by: client)
            }
            return result([
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "submarine", "version": Self.version],
                "instructions": """
                Submarine is the person's sea of tasks (buoys) and creatures (ideas). The surface is what to think about now; deeper is later. \
                You tell Submarine facts (buoyancy 0-1 = how much it matters, an optional due date and how early to surface), \
                and it decides where things sit. Only act when the person asks you to.
                """,
            ])
        case "ping":
            return result([:])
        case "tools/list":
            return result(["tools": MCPServer.tools])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            do {
                let text = try call(name, args)
                return result(["content": [["type": "text", "text": text]], "isError": false])
            } catch let problem as ToolProblem {
                return result(["content": [["type": "text", "text": problem.message]], "isError": true])
            } catch {
                return result(["content": [["type": "text", "text": "Submarine couldn't update the sea: \(error.localizedDescription)"]], "isError": true])
            }
        default:
            return ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]]
        }
    }

    struct ToolProblem: Error { let message: String }

    /// "creature" is the name people see; "idea" is the stored value and what older clients send. Both mean .idea.
    private func kindArg(_ value: Any?) -> Kind? {
        switch (value as? String)?.lowercased() {
        case "task": .task
        case "idea", "creature": .idea
        default: nil
        }
    }

    private func call(_ name: String, _ a: [String: Any]) throws -> String {
        switch name {
        case "drop_in":
            guard let title = (a["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { throw ToolProblem(message: "drop_in needs a title.") }
            var t = Thing(title: title)
            t.kind = kindArg(a["kind"]) ?? .task
            let parsedDue = try due(a["due"])     // before the default: a dated creature keeps its date's timing
            t.due = parsedDue?.date
            t.buoyancy = (a["buoyancy"] as? Double).map { min(1, max(0, $0)) } ?? Sea.defaultBuoyancy(kind: t.kind, dated: t.due != nil)
            var leadMinutes: Int? = nil
            if let earlyMins = a["early_minutes"] as? Int {
                leadMinutes = min(Sea.maxLeadMinutes, max(0, earlyMins))
                t.earlyDays = nil
            } else if let early = a["early_days"] as? Int {
                t.earlyDays = min(Sea.maxLeadDays, max(0, early))
            }
            t.pinned = (a["surface_now"] as? Bool) ?? (t.kind == .task && t.due == nil && a["buoyancy"] == nil)
            if let notes = a["notes"] as? String { t.notes = notes }
            t.source = client
            let d = Store.cleanDescription(a["description"] as? String ?? "")
            let deadlineMeta: DeadlineMeta? = t.due.flatMap { dueDate in
                let hasTime = parsedDue?.hasTime == true
                return (hasTime || leadMinutes != nil) ? DeadlineMeta(due: dueDate, hasTime: hasTime, leadMinutes: leadMinutes) : nil
            }
            let beforeWrite: () throws -> Void = {
                if !d.isEmpty { try self.store.descriptionWrite(d, for: t.id)() }
                if let deadlineMeta { try self.store.deadlineWrite(deadlineMeta, for: t.id)() }
            }
            try store.transact(beforeWrite: beforeWrite) { $0.add(t) }
            return "Dropped in \(t.kind.label.lowercased()) \"\(t.title)\" (id \(short(t))): \(Say.whereIs(t, meta: deadlineMeta))."
        case "sea":
            let deadlines = (try? store.readDeadlines()) ?? [:]
            let things = try store.load().sorted { Sea.fathom($0, meta: deadlines[$0.id]) < Sea.fathom($1, meta: deadlines[$1.id]) }
            let which = a["where"] as? String ?? "all"
            let kind = kindArg(a["kind"])
            let shown = things.filter { t in
                (kind == nil || t.kind == kind) && (which == "all" || (which == "surface") == Sea.isUp(t, meta: deadlines[t.id]))
            }
            if shown.isEmpty { return things.isEmpty ? "The sea is empty." : "Nothing matches." }
            let descriptions = try? store.readDescriptions()
            var lines = shown.map { t in
                let about = descriptions?[t.id].map { " (\($0))" } ?? ""
                return "- [\(short(t))] \(t.kind.label): \(t.title)\(about) — \(Say.whereIs(t, meta: deadlines[t.id]))"
            }
            if descriptions == nil { lines.append("Couldn’t read descriptions.") }
            return lines.joined(separator: "\n")
        case "get":
            let t = try one(a["thing"])
            let deadlines = (try? store.readDeadlines()) ?? [:]
            let meta = deadlines[t.id]
            var lines = ["\(t.kind.label): \(t.title) (id \(t.id.uuidString))"]
            if let descriptions = try? store.readDescriptions() {
                if let description = descriptions[t.id] { lines.append("Description: \(description)") }
            } else {
                lines.append("Couldn’t read descriptions.")
            }
            lines += [Say.whereIs(t, meta: meta),
                         "Buoyancy \(String(format: "%.2f", t.buoyancy)) (\(Say.buoyancyZone(t.buoyancy, kind: t.kind)))"]
            if t.due != nil {
                let hasTime = Sea.hasTime(t, meta: meta)
                let mins = Sea.leadMinutes(t, meta: meta)
                if mins == 0 {
                    lines.append(hasTime ? "Surfaces at the deadline" : "Surfaces on the day")
                } else {
                    lines.append("Surfaces \(Say.lead(mins, hasTime: hasTime)) before the deadline")
                }
            }
            if let s = t.source { lines.append("Dropped in by \(s)") }
            if !t.notes.isEmpty { lines.append("Details:\n\(t.notes)") }
            return lines.joined(separator: "\n")
        case "tell":
            let target = try one(a["thing"])
            let newDue: (date: Date, hasTime: Bool)?? = a.keys.contains("due") ? Optional(try due(a["due"])) : nil
            let description = a["description"] as? String
            // The deadline's metadata is worked out under the sea lock, from the thing and its sidecar entry as they stand
            // then: another writer may have changed the deadline while this call waited for the lock.
            var normalizedMeta: DeadlineMeta?
            var metaChanged = false
            let updated: Thing = try store.transact(beforeWrite: {
                if let description {
                    do {
                        try store.descriptionWrite(description, for: target.id)()
                    } catch {
                        throw ToolProblem(message: "Couldn’t save the description for item \(target.id). The task was unchanged.")
                    }
                }
                if metaChanged {
                    try store.deadlineWrite(normalizedMeta, for: target.id)()
                }
            }) { file in
                guard let current = file.things.first(where: { $0.id == target.id }) else {
                    throw ToolProblem(message: "That thing is no longer in the sea.")
                }
                let existingMeta = try store.loadDeadlinesLocked()[target.id]
                var preview = current
                var nextMeta: DeadlineMeta? = existingMeta?.reconciled(with: current)
                if let b = a["buoyancy"] as? Double {
                    preview.buoyancy = min(1, max(0, b))
                    if preview.due == nil && !preview.pinned { preview.sunkAt = .now }
                }
                if let newDue {
                    preview.due = newDue?.date
                    if let resolved = newDue {
                        if resolved.hasTime {
                            nextMeta = DeadlineMeta(due: resolved.date, hasTime: true, leadMinutes: nextMeta?.leadMinutes)
                        } else if nextMeta?.hasTime == false, let lead = nextMeta?.leadMinutes {
                            nextMeta = DeadlineMeta(due: resolved.date, hasTime: false, leadMinutes: lead)
                        } else {
                            nextMeta = nil
                        }
                    } else {
                        preview.earlyDays = nil
                        preview.sunkAt = .now
                        nextMeta = nil
                    }
                }
                if let earlyMins = a["early_minutes"] as? Int, let d = preview.due {
                    preview.earlyDays = nil
                    nextMeta = DeadlineMeta(due: d, hasTime: nextMeta?.hasTime == true, leadMinutes: min(Sea.maxLeadMinutes, max(0, earlyMins)))
                } else if let early = a["early_days"] as? Int {
                    preview.earlyDays = min(Sea.maxLeadDays, max(0, early))
                    if let d = preview.due, nextMeta?.hasTime == true {
                        nextMeta = DeadlineMeta(due: d, hasTime: true, leadMinutes: nil)
                    } else {
                        nextMeta = nil
                    }
                }
                let preSinkMeta = nextMeta
                if let up = a["surface_now"] as? Bool {
                    if up { Sea.surface(&preview) } else { Sea.letSink(&preview, meta: &nextMeta) }
                }
                normalizedMeta = nextMeta?.reconciled(with: preview)
                metaChanged = normalizedMeta != existingMeta
                guard let changed = file.update(target.id, { t in
                        if let title = a["title"] as? String, !title.isEmpty { t.title = title }
                        if let k = kindArg(a["kind"]) { t.kind = k }
                        if let b = a["buoyancy"] as? Double { t.buoyancy = min(1, max(0, b)); if t.due == nil && !t.pinned { t.sunkAt = .now } }
                        if let newDue {
                            t.due = newDue?.date
                            if newDue == nil { t.earlyDays = nil; t.sunkAt = .now }
                        }
                        if a["early_minutes"] as? Int != nil {
                            t.earlyDays = nil
                        } else if let early = a["early_days"] as? Int {
                            t.earlyDays = min(Sea.maxLeadDays, max(0, early))
                        }
                        if let up = a["surface_now"] as? Bool {
                            var m = preSinkMeta
                            up ? Sea.surface(&t) : Sea.letSink(&t, meta: &m)
                        }
                }) else { throw ToolProblem(message: "That thing is no longer in the sea.") }
                return changed
            }.result
            return "Updated \"\(updated.title)\": \(Say.whereIs(updated, meta: normalizedMeta))."
        case "add_note":
            let target = try one(a["thing"])
            guard let note = (a["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { throw ToolProblem(message: "add_note needs a note.") }
            let stamp = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: .now) }()
            try store.transact { file in
                file.update(target.id) { t in t.notes += (t.notes.isEmpty ? "" : "\n") + "[\(stamp)] \(note)" }
            }
            return "Added a note to \"\(target.title)\"."
        case "settle", "let_drift":
            let target = try one(a["thing"])
            try store.transact { $0.remove(target.id, how: name == "settle" ? .settled : .drifted) }
            return "\(name == "settle" ? "Settled" : "Let drift"): \"\(target.title)\". It's in Recently settled for 30 days if the person wants it back."
        default:
            throw ToolProblem(message: "Unknown tool \(name).")
        }
    }

    private func short(_ t: Thing) -> String { String(t.id.uuidString.prefix(8)).lowercased() }

    private func one(_ query: Any?) throws -> Thing {
        guard let q = query as? String, !q.isEmpty else { throw ToolProblem(message: "Say which thing: its title or id.") }
        let matches = try store.loadFile().find(q)
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty { throw ToolProblem(message: "Nothing in the sea matches \"\(q)\".") }
        throw ToolProblem(message: "More than one thing matches \"\(q)\": " + matches.map { "\($0.title) [\(short($0))]" }.joined(separator: ", ") + ". Use the id.")
    }

    /// Accepts ISO dates/timestamps ("2026-12-18", "2026-12-18T15:00:00Z") or the same phrases as the hatch
    /// ("fri 3pm", "tomorrow", "in 2h", "dec 18 14:30"). "none" clears.
    private func due(_ value: Any?) throws -> (date: Date, hasTime: Bool)? {
        guard let text = value as? String, !text.isEmpty, text.lowercased() != "none" else { return nil }
        if let date = ISO8601DateFormatter().date(from: text) { return (date, true) }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFrac.date(from: text) { return (date, true) }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        if let day = f.date(from: text) { return (Sea.deadline(on: day), false) }
        if let resolved = Capture.deadline(from: text) { return resolved }
        throw ToolProblem(message: "Couldn't read the deadline \"\(text)\". Try 2026-12-18, fri 3pm, tomorrow, or in 2h.")
    }

    static let thingParam: [String: Any] = ["type": "string", "description": "The thing's title (or part of it) or its id."]
    static let tools: [[String: Any]] = [
        ["name": "drop_in", "description": "Drop a task or a creature (an idea) into the person's Submarine sea. Submarine decides where it sits from what you tell it.",
         "inputSchema": ["type": "object", "required": ["title"], "properties": [
            "title": ["type": "string", "description": "A short title, two to five words, that reads at a glance on a buoy (\"Renew passport\", \"Email Prof Chen\"). Say what it is about in description, and anything longer in notes."],
            "description": ["type": "string", "description": "One line under the title, shown when the person clicks the buoy (\"ask about the thesis extension\"). Up to 120 characters."],
            "kind": ["type": "string", "enum": ["task", "creature", "idea"], "description": "task (default), or creature for an idea (\"idea\" also works). A creature with no deadline rests in the Still Deep by default."],
            "buoyancy": ["type": "number", "minimum": 0, "maximum": 1, "description": "How much it matters. 1 = comes back tomorrow, 0.67 ≈ a week, 0.42 ≈ a month, 0.26 ≈ three months. 0.25 or less rests in the Still Deep with no return date, until the person goes and gets it; for a creature, just above 0.2 up to 0.25 makes it a floater, a curious one that wanders up for a look around. Omit for the default."],
            "due": ["type": "string", "description": "Optional deadline (with optional time): 2026-12-18, fri 3pm, tomorrow 14:30, in 2h, dec 18."],
            "early_days": ["type": "integer", "minimum": 0, "description": "Surface this many days before the deadline. Omit to let buoyancy decide."],
            "early_minutes": ["type": "integer", "minimum": 0, "description": "Surface this many minutes before a timed deadline (e.g. 30, 60, 180, or 0 for at the deadline)."],
            "surface_now": ["type": "boolean", "description": "Keep it on the surface now."],
            "notes": ["type": "string", "description": "Details: longer notes, context, links. Shown in the inspector."],
         ]]],
        ["name": "sea", "description": "See what's in the sea: what's on the surface now and what comes back when.",
         "inputSchema": ["type": "object", "properties": [
            "where": ["type": "string", "enum": ["all", "surface", "deep"]],
            "kind": ["type": "string", "enum": ["task", "creature", "idea"]],
         ]]],
        ["name": "get", "description": "Everything about one thing, including its description and details.",
         "inputSchema": ["type": "object", "required": ["thing"], "properties": ["thing": thingParam]]],
        ["name": "tell", "description": "Change what the person told Submarine about a thing (title, description, kind, buoyancy, deadline, how early to surface, keep on surface). Submarine re-places it.",
         "inputSchema": ["type": "object", "required": ["thing"], "properties": [
            "thing": thingParam, "title": ["type": "string", "description": "A short title, two to five words."],
            "description": ["type": "string", "description": "One line under the title. An empty string removes it."], "kind": ["type": "string", "enum": ["task", "creature", "idea"]],
            "buoyancy": ["type": "number", "minimum": 0, "maximum": 1], "due": ["type": "string", "description": "A deadline with optional time, or \"none\" to remove the deadline."],
            "early_days": ["type": "integer", "minimum": 0], "early_minutes": ["type": "integer", "minimum": 0], "surface_now": ["type": "boolean"],
         ]]],
        ["name": "add_note", "description": "Append a dated note to a thing (for exploring an idea, or recording progress).",
         "inputSchema": ["type": "object", "required": ["thing", "note"], "properties": ["thing": thingParam, "note": ["type": "string"]]]],
        ["name": "settle", "description": "Mark a task done. It goes to Recently settled for 30 days. Only when the person asks.",
         "inputSchema": ["type": "object", "required": ["thing"], "properties": ["thing": thingParam]]],
        ["name": "let_drift", "description": "Let a task or creature go without doing it. It goes to Recently settled for 30 days. Only when the person asks.",
         "inputSchema": ["type": "object", "required": ["thing"], "properties": ["thing": thingParam]]],
    ]
}

// MARK: - Connections

enum Host: String, CaseIterable, Identifiable {
    case claude, codex, claudeCode = "claude-code"
    var id: String { rawValue }
    var name: String { switch self { case .claude: "Claude"; case .codex: "Codex"; case .claudeCode: "Claude Code" } }
    var label: String { self == .claude ? "Claude Desktop" : name }
    var blurb: String {
        switch self {
        case .claude: "The Claude desktop app. Claude will ask you to install Submarine; click Install."
        case .codex: "Codex in the ChatGPT app, the Codex app, and the Codex command line share one setting."
        case .claudeCode: "Connect the Claude Code command line."
        }
    }
}

enum Connections {
    static var environment: [String: String] { ProcessInfo.processInfo.environment }
    static var home: URL { URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory()) }
    static var folder: URL { Store.defaultFolder() }
    static var launcher: URL { folder.appendingPathComponent("bin/submarine-mcp") }
    private static var fm: FileManager { .default }
    private static func exists(_ path: String) -> Bool { fm.fileExists(atPath: (path as NSString).expandingTildeInPath) }
    private static func homePath(_ rel: String) -> URL { home.appendingPathComponent(rel) }

    // MARK: detection

    static func appInstalled(_ names: [String]) -> Bool {
        names.contains { exists("/Applications/\($0).app") || exists(homePath("Applications/\($0).app").path) }
    }
    static func claudeBinary() -> String? {
        ["~/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "~/.claude/local/claude"]
            .map { ($0 as NSString).expandingTildeInPath.replacingOccurrences(of: NSHomeDirectory(), with: home.path) }
            .first { fm.isExecutableFile(atPath: $0) }
    }

    static func isInstalled(_ host: Host) -> Bool {
        switch host {
        case .claude: appInstalled(["Claude"])
        case .codex: appInstalled(["ChatGPT", "Codex"]) || exists(homePath(".codex").path)
        case .claudeCode: claudeBinary() != nil || exists(homePath(".claude").path)
        }
    }

    static var claudeSupport: URL { homePath("Library/Application Support/Claude") }
    static var codexConfig: URL { homePath(".codex/config.toml") }
    static var claudeCodeConfig: URL { homePath(".claude.json") }

    static func isConnected(_ host: Host) -> Bool {
        switch host {
        case .claude:
            let extensions = claudeSupport.appendingPathComponent("Claude Extensions")
            let installed = (try? fm.contentsOfDirectory(atPath: extensions.path))?.contains { $0.lowercased().contains("submarine") } == true
            return installed || mcpServers(in: claudeSupport.appendingPathComponent("claude_desktop_config.json"))?["submarine"] != nil
        case .codex:
            return (try? String(contentsOf: codexConfig, encoding: .utf8))?.contains("[mcp_servers.submarine]") == true
        case .claudeCode:
            return mcpServers(in: claudeCodeConfig)?["submarine"] != nil
        }
    }

    private static func mcpServers(in url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url), let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return json["mcpServers"] as? [String: Any]
    }

    // MARK: the launcher every connection points at

    /// A tiny script at a fixed path. It finds Submarine.app wherever it lives, so moving or updating the app
    /// never breaks a connection.
    static func installLauncher() throws {
        try fm.createDirectory(at: launcher.deletingLastPathComponent(), withIntermediateDirectories: true)
        let current = Bundle.main.executablePath ?? CommandLine.arguments[0]
        var lines = ["#!/bin/sh", "# Starts Submarine's MCP server. Written by Submarine.app; safe to delete (it will be recreated)."]
        if let custom = environment["SUBMARINE_HOME"], !custom.isEmpty { lines.append("export SUBMARINE_HOME=\(quote(custom))") }
        lines += [
            "for exe in \(quote(current)) \"$HOME/Applications/Submarine.app/Contents/MacOS/submarine\" \"/Applications/Submarine.app/Contents/MacOS/submarine\"; do",
            "  [ -x \"$exe\" ] && exec \"$exe\" --mcp \"$@\"",
            "done",
            "app=$(/usr/bin/mdfind 'kMDItemCFBundleIdentifier == \"local.submarine\"' 2>/dev/null | /usr/bin/head -n 1)",
            "[ -n \"$app\" ] && [ -x \"$app/Contents/MacOS/submarine\" ] && exec \"$app/Contents/MacOS/submarine\" --mcp \"$@\"",
            "echo 'Submarine.app was not found. Reinstall it, then reconnect from its Connections tab.' >&2",
            "exit 1",
        ]
        try (lines.joined(separator: "\n") + "\n").write(to: launcher, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
    }
    private static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: connect / disconnect

    struct Outcome { let message: String; let needsRestart: Bool }

    @discardableResult
    static func connect(_ host: Host, openClaude: Bool = true) throws -> Outcome {
        try installLauncher()
        switch host {
        case .claude:
            let bundle = try buildExtension()
            if openClaude { try runTool("/usr/bin/open", ["-a", "Claude", bundle.path]) }
            return Outcome(message: "Claude is asking to install Submarine. Click Install, then start a new chat.", needsRestart: false)
        case .codex:
            try fm.createDirectory(at: codexConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
            var text = (try? String(contentsOf: codexConfig, encoding: .utf8)) ?? ""
            if !text.contains("[mcp_servers.submarine]") {
                try backup(codexConfig)
                if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
                text += "\n" + codexBlock
                try text.write(to: codexConfig, atomically: true, encoding: .utf8)
            }
            return Outcome(message: "Connected. Restart the ChatGPT or Codex app (and any open Codex sessions) to see Submarine.", needsRestart: true)
        case .claudeCode:
            if let claude = claudeBinary() {
                _ = try? runTool(claude, ["mcp", "remove", "--scope", "user", "submarine"])
                try runTool(claude, ["mcp", "add", "--scope", "user", "submarine", "--", launcher.path])
            } else {
                try editJSON(claudeCodeConfig) { json in
                    var servers = json["mcpServers"] as? [String: Any] ?? [:]
                    servers["submarine"] = ["type": "stdio", "command": launcher.path, "args": [String](), "env": [String: String]()]
                    json["mcpServers"] = servers
                }
            }
            return Outcome(message: "Connected. Open a new Claude Code session to use Submarine.", needsRestart: true)
        }
    }

    @discardableResult
    static func disconnect(_ host: Host) throws -> Outcome {
        switch host {
        case .claude:
            // Claude manages its own extensions; also clear a manual entry if one exists.
            let config = claudeSupport.appendingPathComponent("claude_desktop_config.json")
            if mcpServers(in: config)?["submarine"] != nil {
                try editJSON(config) { json in
                    var servers = json["mcpServers"] as? [String: Any] ?? [:]; servers["submarine"] = nil; json["mcpServers"] = servers
                }
            }
            return Outcome(message: "To finish, remove Submarine in Claude → Settings → Extensions.", needsRestart: false)
        case .codex:
            guard var text = try? String(contentsOf: codexConfig, encoding: .utf8), text.contains(codexStart) else {
                return Outcome(message: "Codex wasn't connected by Submarine.", needsRestart: false)
            }
            try backup(codexConfig)
            if let start = text.range(of: codexStart), let end = text.range(of: codexEnd, range: start.upperBound..<text.endIndex) {
                var lower = start.lowerBound
                if lower > text.startIndex, text[text.index(before: lower)] == "\n" { lower = text.index(before: lower) }
                text.removeSubrange(lower..<end.upperBound)
            }
            try text.write(to: codexConfig, atomically: true, encoding: .utf8)
            return Outcome(message: "Disconnected from Codex.", needsRestart: true)
        case .claudeCode:
            if let claude = claudeBinary() { try runTool(claude, ["mcp", "remove", "--scope", "user", "submarine"]) }
            else {
                try editJSON(claudeCodeConfig) { json in
                    var servers = json["mcpServers"] as? [String: Any] ?? [:]; servers["submarine"] = nil; json["mcpServers"] = servers
                }
            }
            return Outcome(message: "Disconnected from Claude Code.", needsRestart: true)
        }
    }

    static let codexStart = "# >>> Submarine (added by Submarine.app; remove it from Submarine's Connections tab)"
    static let codexEnd = "# <<< Submarine"
    static var codexBlock: String {
        "\(codexStart)\n[mcp_servers.submarine]\ncommand = \"\(launcher.path)\"\nargs = []\n\(codexEnd)\n"
    }

    /// A Claude Desktop Extension (.mcpb): a zip with a manifest and the launcher. Opening it shows Claude's Install dialog.
    static func buildExtension() throws -> URL {
        let stage = folder.appendingPathComponent("extension-build")
        try? fm.removeItem(at: stage)
        try fm.createDirectory(at: stage.appendingPathComponent("server"), withIntermediateDirectories: true)
        try fm.copyItem(at: launcher, to: stage.appendingPathComponent("server/submarine-mcp"))
        let manifest: [String: Any] = [
            "manifest_version": "0.2", "name": "submarine", "display_name": "Submarine", "version": MCPServer.version,
            "description": "Your Submarine sea: drop in tasks and creatures, see what's surfacing, add notes.",
            "author": ["name": "Submarine"],
            "server": ["type": "binary", "entry_point": "server/submarine-mcp",
                       "mcp_config": ["command": "${__dirname}/server/submarine-mcp", "args": [String](), "env": [String: String]()]],
            "tools": MCPServer.tools.map { ["name": $0["name"]!, "description": $0["description"]!] },
            "compatibility": ["platforms": ["darwin"]],
        ]
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: stage.appendingPathComponent("manifest.json"))
        let bundle = folder.appendingPathComponent("Submarine.mcpb")
        try? fm.removeItem(at: bundle)
        try runTool("/usr/bin/zip", ["-q", "-r", "-X", bundle.path, "manifest.json", "server"], cwd: stage)
        try? fm.removeItem(at: stage)
        return bundle
    }

    private static func backup(_ url: URL) throws {
        guard fm.fileExists(atPath: url.path) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        var target = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).submarine-backup-\(stamp)")
        var n = 1
        while fm.fileExists(atPath: target.path) { n += 1; target = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).submarine-backup-\(stamp)-\(n)") }
        try fm.copyItem(at: url, to: target)
    }

    private static func editJSON(_ url: URL, _ change: (inout [String: Any]) -> Void) throws {
        var json: [String: Any] = [:]
        if let data = try? Data(contentsOf: url) {
            guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
            }
            json = parsed
        }
        try backup(url)
        change(&json)
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }

    @discardableResult
    private static func runTool(_ path: String, _ args: [String], cwd: URL? = nil) throws -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        let out = Pipe(); p.standardOutput = out; p.standardError = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard p.terminationStatus == 0 else { throw NSError(domain: "Submarine", code: Int(p.terminationStatus), userInfo: [NSLocalizedDescriptionKey: text]) }
        return text
    }

    // MARK: proof it works

    /// Start the launcher and do the MCP handshake. True when Submarine answers with its tools.
    static func selfTest() -> Bool {
        guard fm.isExecutableFile(atPath: launcher.path) else { return false }
        let p = Process(); p.executableURL = launcher
        let input = Pipe(), output = Pipe(); p.standardInput = input; p.standardOutput = output; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return false }
        let hello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"submarine-self-test","version":"1"}}}"#
            + "\n" + #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"# + "\n"
        input.fileHandleForWriting.write(Data(hello.utf8)); try? input.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(20_000) }
        if p.isRunning { p.terminate() }
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains("drop_in")
    }

    static var usageFile: URL { folder.appendingPathComponent("connections.json") }

    static func displayName(forClient raw: String) -> String {
        let n = raw.lowercased()
        if n.contains("self-test") { return "Self-test" }
        if n.contains("claude-code") || n.contains("claude code") { return "Claude Code" }
        if n.contains("claude") { return "Claude" }
        if n.contains("codex") || n.contains("openai") || n.contains("chatgpt") { return "Codex" }
        return raw
    }

    static func recordUse(by client: String) {
        guard client != "Self-test" else { return }
        var seen = lastSeen().mapValues { ISO8601DateFormatter().string(from: $0) }
        seen[client] = ISO8601DateFormatter().string(from: .now)
        if let data = try? JSONSerialization.data(withJSONObject: ["seen": seen], options: [.prettyPrinted, .sortedKeys]) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: usageFile, options: .atomic)
        }
    }

    static func lastSeen() -> [String: Date] {
        guard let data = try? Data(contentsOf: usageFile), let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let seen = json["seen"] as? [String: String] else { return [:] }
        return seen.compactMapValues { ISO8601DateFormatter().date(from: $0) }
    }

    static func lastUse(_ host: Host) -> Date? { lastSeen()[host.name] }

    // MARK: command line

    static func commandLine(_ args: [String], output: (String) -> Void) -> Int32 {
        let command = args[0]
        if command == "--connections" {
            for host in Host.allCases {
                let state = !isInstalled(host) ? "not on this Mac" : isConnected(host) ? "connected" : "not connected"
                let used = lastUse(host).map { " · last used \(Say.ago($0))" } ?? ""
                output("\(host.label): \(state)\(used)")
            }
            output("Launcher: \(selfTest() ? "answering" : "not installed or not answering") (\(launcher.path))")
            return 0
        }
        guard args.count > 1 else { output("Usage: submarine \(command) claude|codex|claude-code"); return 2 }
        guard let host = Host(rawValue: args[1]) else {
            output("Unknown app \"\(args[1])\". Use claude, codex, or claude-code.")
            return 2
        }
        do {
            let outcome = command == "--connect" ? try connect(host, openClaude: !args.contains("--no-open")) : try disconnect(host)
            output("\(host.label): \(outcome.message)")
            return 0
        } catch {
            output("Couldn't change the connection: \(error.localizedDescription)")
            return 1
        }
    }
}
