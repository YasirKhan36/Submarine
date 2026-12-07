import Foundation

// Submarine's model. Everything stored on a Thing is something the person told Submarine.
// Where a thing sits in the sea is never stored; `Sea` derives it from these answers and the clock.

enum Kind: String, Codable, CaseIterable, Identifiable {
    case task, idea
    var id: String { rawValue }
    /// What people see. Ideas are called creatures: they're alive, and nobody knows how long they'll last.
    /// (The stored value stays "idea" so older sea files and connected apps keep working.)
    var label: String { self == .task ? "Task" : "Creature" }
}

struct Thing: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: Kind = .task
    var title: String
    var notes: String = ""
    /// 0...1, continuous. More buoyancy = matters more: drawn bigger, rises faster, and comes back sooner.
    /// Without a deadline it sets when the thing surfaces (1 = tomorrow ... 0.25 = three months); at 0.25 and below it
    /// rests in the Still Deep, where time stops and it waits until you go and get it.
    var buoyancy: Double = 0.6
    /// Optional deadline. When set, the thing surfaces `Sea.leadDays` before it.
    var due: Date? = nil
    /// How early to surface before the deadline, if the person chose it. nil = derived from buoyancy.
    var earlyDays: Int? = nil
    /// Held in Daylight by hand, regardless of buoyancy or deadline.
    var pinned: Bool = false
    /// When the deep-clock started for an undated thing.
    var sunkAt: Date = .now
    var created: Date = .now
    /// Last change, by anyone. Lets several writers (the app, the command line, agents) share one sea.
    var updated: Date = .now
    /// Who dropped it in, when it wasn't the person in the app: "Claude", "Claude Code", "Codex", "Command line".
    var source: String? = nil
    /// The mirrored Calendar event, when calendar sync is on.
    var calendarEventID: String? = nil

    init(title: String) { self.title = title }

    private enum CodingKeys: String, CodingKey { case id, kind, title, notes, buoyancy, lift, due, earlyDays, pinned, sunkAt, created, updated, source, calendarEventID }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .task
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        if let b = try c.decodeIfPresent(Double.self, forKey: .buoyancy) { buoyancy = min(1, max(0, b)) }
        else if let lift = try c.decodeIfPresent(Int.self, forKey: .lift) { buoyancy = Sea.buoyancy(legacyLift: lift) }
        due = try c.decodeIfPresent(Date.self, forKey: .due)
        earlyDays = try c.decodeIfPresent(Int.self, forKey: .earlyDays)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        sunkAt = try c.decodeIfPresent(Date.self, forKey: .sunkAt) ?? .now
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? .now
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? created
        source = try c.decodeIfPresent(String.self, forKey: .source)
        calendarEventID = try c.decodeIfPresent(String.self, forKey: .calendarEventID)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(kind, forKey: .kind); try c.encode(title, forKey: .title)
        try c.encode(notes, forKey: .notes); try c.encode(buoyancy, forKey: .buoyancy)
        try c.encodeIfPresent(due, forKey: .due); try c.encodeIfPresent(earlyDays, forKey: .earlyDays)
        try c.encode(pinned, forKey: .pinned); try c.encode(sunkAt, forKey: .sunkAt); try c.encode(created, forKey: .created)
        try c.encode(updated, forKey: .updated); try c.encodeIfPresent(source, forKey: .source); try c.encodeIfPresent(calendarEventID, forKey: .calendarEventID)
    }
}

enum Zone: String, CaseIterable {
    case surface = "Surface", shallows = "Shallows", twilight = "Twilight", midnight = "Midnight", still = "Still Deep"
}

enum Sea {
    /// The thermocline: above it the water keeps time (up to three months); below it is the Still Deep, which doesn't.
    static let thermoclineDays = 90.0
    static let thermoclineBuoyancy = 0.25
    /// How long an undated thing stays down. The exact inverse of the timed depth scale, so buoyancy maps evenly onto
    /// the water above the thermocline: 1 → 1 day, 0.67 → a week, 0.42 → a month, 0.25 → three months.
    /// At or below 0.25 it never comes back on its own: infinity.
    static func riseDays(buoyancy: Double) -> Double {
        let b = min(1, max(0, buoyancy))
        if b <= thermoclineBuoyancy { return .infinity }
        return max(1, pow(thermoclineDays, (1 - b) / (1 - thermoclineBuoyancy)))
    }
    static func buoyancy(riseDays days: Double) -> Double {
        guard days < thermoclineDays else { return thermoclineBuoyancy }
        return min(1, max(thermoclineBuoyancy, 1 - (1 - thermoclineBuoyancy) * log(max(1, days)) / log(thermoclineDays)))
    }
    /// Where something lands when nobody said how much it matters. A creature without a date
    /// rests in the Still Deep until someone goes and gets it. With a date it keeps the date's timing.
    static func defaultBuoyancy(kind: Kind, dated: Bool) -> Double {
        kind == .task ? 0.6 : (dated ? 0.58 : 0.18)
    }
    static func buoyancy(legacyLift lift: Int) -> Double { [0.12, 0.3, 0.48, 0.67, 0.88][min(5, max(1, lift)) - 1] }

    /// How early a dated thing surfaces: what the person chose, or by default more buoyant = earlier (0 days ... 2 weeks).
    static func leadDays(_ thing: Thing) -> Int { thing.earlyDays ?? Int((14 * pow(thing.buoyancy, 1.8)).rounded()) }

    /// The natural stops for stepping with the arrow keys (days; 0 = the surface, now; infinity = the Still Deep).
    static let stops: [Double] = [.infinity, 60, 30, 14, 7, 3, 1, 0]

    static func surfacesAt(_ thing: Thing) -> Date {
        if let due = thing.due { return due.addingTimeInterval(-Double(leadDays(thing)) * 86_400) }
        let rise = riseDays(buoyancy: thing.buoyancy)
        return rise.isFinite ? thing.sunkAt.addingTimeInterval(rise * 86_400) : .distantFuture
    }

    /// Up in Daylight: pinned there, or its time has come. Nothing ever sinks again on its own.
    static func isUp(_ thing: Thing, now: Date = .now) -> Bool {
        thing.pinned || now >= surfacesAt(thing)
    }

    /// Below the thermocline: an undated thing resting with no clock, or a far deadline moored until it's three months off.
    static func isStill(_ thing: Thing, now: Date = .now) -> Bool {
        !isUp(thing, now: now) && daysUntilUp(thing, now: now) >= thermoclineDays
    }

    /// One step above the Still Deep on the buoyancy scale. Timeless like it (it never comes back on its own), but an
    /// idea here is a floater: it roams up through the rising water as high as two weeks deep, and shies away from
    /// a pointer that comes too close.
    static let floaterBuoyancy = 0.2
    static let floaterCeilingDays = 14.0
    static func isFloater(_ thing: Thing) -> Bool {
        thing.kind == .idea && isTimeless(thing) && thing.buoyancy > floaterBuoyancy
    }

    /// Resting in the Still Deep with no clock at all (as opposed to a far deadline waiting at the mooring).
    static func isTimeless(_ thing: Thing) -> Bool {
        !thing.pinned && thing.due == nil && !riseDays(buoyancy: thing.buoyancy).isFinite
    }

    static func daysUntilUp(_ thing: Thing, now: Date = .now) -> Double {
        isUp(thing, now: now) ? 0 : max(0, surfacesAt(thing).timeIntervalSince(now) / 86_400)
    }

    static func daysUntilDue(_ thing: Thing, now: Date = .now) -> Double? {
        thing.due.map { $0.timeIntervalSince(now) / 86_400 }
    }

    static func calendarDays(from start: Date, to end: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }

    static func deadline(on date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .hour, value: 17, to: calendar.startOfDay(for: date))!
    }

    /// The timed water only: 0 = just under the surface, 1 = the thermocline (three months). Log scale so days and months both read.
    static func depth(days: Double) -> Double { min(1, log1p(max(0, days)) / log1p(thermoclineDays)) }
    static func days(depth: Double) -> Double { expm1(min(1, max(0, depth)) * log1p(thermoclineDays)) }

    /// The whole column as one number. 0 ... 1 is the timed water (see `depth(days:)`). Past 1 is the Still Deep:
    /// 1 ... mooringEnd is the mooring, where far deadlines wait (ordered by how far off they are), and below that
    /// timeless things rest, ordered only by buoyancy, down to 2 at the floor.
    static let mooringEnd = 1.14
    static func fathom(_ thing: Thing, now: Date = .now) -> Double {
        if isUp(thing, now: now) { return 0 }
        let d = daysUntilUp(thing, now: now)
        if d < thermoclineDays { return depth(days: d) }
        if !isTimeless(thing) { return fathom(days: d) }   // the mooring: three months ... about three years
        return mooringEnd + (2 - mooringEnd) * min(1, max(0, (thermoclineBuoyancy - thing.buoyancy) / thermoclineBuoyancy))
    }

    /// Where a thing that comes back in `d` days rests, for anything with a clock (a deadline or a timed rise).
    static func fathom(days d: Double) -> Double {
        d < thermoclineDays ? depth(days: d) : 1 + (mooringEnd - 1) * min(1, log(d / thermoclineDays) / log(12))
    }

    static func zone(days: Double) -> Zone {
        switch days {
        case ...0: .surface
        case ..<7: .shallows
        case ..<30: .twilight
        case ..<thermoclineDays: .midnight
        default: .still
        }
    }

    /// How close a deadline is, 0 (far) ... 1 (due within a day). Drives the weather above a buoy.
    static func storm(_ thing: Thing, now: Date = .now) -> Double? {
        guard let days = daysUntilDue(thing, now: now) else { return nil }
        return min(1, max(0, 1 - (days - 1) / 9))
    }

    /// Whether a dated task's cloud rains: due tomorrow, due today, or overdue (by calendar days).
    static func isRaining(_ thing: Thing, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due = thing.due else { return false }
        return calendarDays(from: now, to: due, calendar: calendar) <= 1
    }

    /// Relative urgency on the surface: approaching/overdue deadlines first, then buoyancy.
    static func urgency(_ thing: Thing, now: Date = .now) -> Double {
        (storm(thing, now: now) ?? 0) * 2 + thing.buoyancy
    }

    /// Whether a thing can be sunk below the surface right now. Things due today or overdue stay on the surface.
    static func canSink(_ thing: Thing, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due = thing.due else { return true }
        return calendarDays(from: now, to: due, calendar: calendar) > 0 && due > now
    }

    // MARK: Y -> X. Moving a thing never stores a position; it rewrites the answer that would put it there.

    /// Y -> X anywhere in the column: let go at this fathom (see `fathom`), rewrite the answer that puts it there.
    static func place(_ thing: inout Thing, atFathom f: Double, now: Date = .now) {
        if f < 1 { sink(&thing, toDays: days(depth: f), now: now); return }
        thing.pinned = false
        if let untilDue = daysUntilDue(thing, now: now) {
            // A deadline still comes back for its deadline: the deepest it can go is "on the day".
            let target = thermoclineDays * pow(12, min(1, (f - 1) / (mooringEnd - 1)))
            thing.earlyDays = max(0, Int((untilDue - target).rounded()))
        } else {
            let frac = min(1, max(0, (f - mooringEnd) / (2 - mooringEnd)))
            thing.buoyancy = thermoclineBuoyancy * (1 - frac)
            thing.sunkAt = now
        }
    }

    static func sink(_ thing: inout Thing, toDays target: Double, now: Date = .now) {
        thing.pinned = false
        if let untilDue = daysUntilDue(thing, now: now) {
            thing.earlyDays = max(0, Int((untilDue - target).rounded()))
        } else {
            thing.buoyancy = buoyancy(riseDays: target)     // exactly where it was let go; no snapping
            thing.sunkAt = now
        }
    }

    static func surface(_ thing: inout Thing) { thing.pinned = true }

    /// Let a thing back down: undated things restart their clock; deadline-surfaced things lower earlyDays closer to the due day.
    static func letSink(_ thing: inout Thing, now: Date = .now, calendar: Calendar = .current) {
        thing.pinned = false
        guard let due = thing.due else {
            thing.sunkAt = now
            return
        }
        guard canSink(thing, now: now, calendar: calendar) else { return }
        if now >= surfacesAt(thing) {
            let calDays = calendarDays(from: now, to: due, calendar: calendar)
            var early = min(max(0, leadDays(thing) - 1), max(0, calDays - 1))
            while early > 0 && now >= due.addingTimeInterval(-Double(early) * 86_400) {
                early -= 1
            }
            thing.earlyDays = early
        }
    }
}

// MARK: Words

enum Say {
    static func span(_ days: Double) -> String {
        let d = Int(days.rounded())
        switch days {
        case ..<0.5: return "now"
        case ..<1.5: return "tomorrow"
        case ..<7: return "in \(d) days"
        case ..<30: let w = Int((days / 7).rounded()); return w == 1 ? "in a week" : "in \(w) weeks"
        case ..<330: let m = Int((days / 30).rounded()); return m == 1 ? "in a month" : "in \(m) months"
        case ..<3650: return "in a year or so"
        default: return "when you go and get it"
        }
    }

    /// Due-date phrasing using calendar days (startOfDay to startOfDay), so "due tomorrow" always says tomorrow.
    static func due(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = Sea.calendarDays(from: now, to: date, calendar: calendar)
        if days < 0 { return "overdue" }
        if days == 0 { return "due today" }
        if days == 1 { return "due tomorrow" }
        return "due \(span(Double(days)))"
    }

    /// Keep the year when omitting it would make a confirmed date ambiguous or change it on re-entry.
    static func shortDate(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let omitYear = sameYear && date >= calendar.startOfDay(for: now)
        let format: Date.FormatString = omitYear
            ? "\(month: .abbreviated) \(day: .defaultDigits)"
            : "\(month: .abbreviated) \(day: .defaultDigits), \(year: .extended(minimumLength: 4))"
        return date.formatted(.verbatim(format, locale: Locale(identifier: "en_US_POSIX"),
                                        timeZone: calendar.timeZone, calendar: calendar))
    }

    /// Relative past time ("just now", "5 min ago", "yesterday", "3 days ago"). Never says "now ago" or "tomorrow ago".
    static func ago(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        if seconds < 3600 {
            let m = Int(seconds / 60)
            return "\(m) min ago"
        }
        let calDays = Sea.calendarDays(from: date, to: now, calendar: calendar)
        if seconds < 86_400 && calDays == 0 {
            let h = Int(seconds / 3600)
            return h == 1 ? "1 hour ago" : "\(h) hours ago"
        }
        let days = max(1, calDays)
        if days == 1 { return "yesterday" }
        if days < 30 { return "\(days) days ago" }
        if days < 365 {
            let m = max(1, Int((Double(days) / 30).rounded()))
            return m == 1 ? "a month ago" : "\(m) months ago"
        }
        return "over a year ago"
    }

    /// Instrument shorthand for gauges and rulers: Now, 3d, 2w, 4m, 1y.
    static func gauge(_ days: Double) -> String {
        switch days {
        case ..<0.5: return "Now"
        case ..<7: return "\(max(1, Int(days.rounded())))d"
        case ..<30: return "\(Int((days / 7).rounded()))w"
        case ..<330: return "\(Int((days / 30).rounded()))m"
        case ..<3650: return "1y"
        default: return "Still"
        }
    }

    /// Buoyancy in the sea's own words: the zone an undated thing at this buoyancy would sink to.
    static func buoyancyZone(_ buoyancy: Double, kind: Kind = .task) -> String {
        if kind == .idea && buoyancy > Sea.floaterBuoyancy && buoyancy <= Sea.thermoclineBuoyancy { return "Floater" }
        return Sea.zone(days: Sea.riseDays(buoyancy: buoyancy)).rawValue
    }

    /// Buoyancy as importance/weight, for dated tasks whose depth is set by their deadline rather than an undated zone.
    static func buoyancyLevel(_ buoyancy: Double) -> String {
        switch buoyancy {
        case ..<0.25: return "Low"
        case ..<0.55: return "Medium"
        case ..<0.80: return "High"
        default: return "Very high"
        }
    }

    static func whereIs(_ thing: Thing, now: Date = .now, calendar: Calendar = .current) -> String {
        let up = Sea.isUp(thing, now: now)
        var parts = [up ? "Surface" : Sea.isFloater(thing) ? "Out exploring" : Sea.isTimeless(thing) ? "Resting in the Still Deep" : "Surfaces \(span(Sea.daysUntilUp(thing, now: now)))"]
        if let dueDate = thing.due { parts.append(due(dueDate, now: now, calendar: calendar)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: Quick capture parsing ("Rent due fri", "Call mum !", "~ synth idea in 2w")

struct Capture: Equatable {
    nonisolated(unsafe) private static var formatterCache: (Calendar, [DateFormatter])?
    /// DateFormatter is expensive to make; the capture box parses on every keystroke.
    private static func formatters(_ calendar: Calendar) -> [DateFormatter] {
        if let (cal, cached) = formatterCache, cal == calendar { return cached }
        let made = ["MMM d", "MMMM d", "yyyy-MM-dd", "d MMM", "d MMMM", "MMM d yyyy", "MMM d, yyyy", "MMMM d yyyy", "MMMM d, yyyy", "M/d", "M/d/yyyy"].map { format -> DateFormatter in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.isLenient = false
            f.dateFormat = format
            return f
        }
        formatterCache = (calendar, made)
        return made
    }

    var title: String
    var due: Date?
    var kind: Kind?
    var pinned: Bool
    /// Everything after the first "Title: description" separator (": ", " — ", " – "). It keeps the title short
    /// enough to read in the sea; the rest becomes the one-line description shown when you click it.
    var description: String = ""
    var inlineDue: InlineDue?

    /// Retains the identity of shorthand while its date is being edited. An ordinary
    /// title containing "due", "by" or "in" is still literal until its date parses.
    struct InlineDue: Equatable {
        let lead: [String]
        let inDescription: Bool

        func isPresent(in text: String) -> Bool {
            var words = text.split(separator: " ")
            if words.first == "~" { words.removeFirst() }
            let split = Capture.splitTitle(words.joined(separator: " "))
            let phrase = inDescription ? split.description : split.title
            return phrase.split(separator: " ").map(String.init).starts(with: lead)
        }
    }

    /// Lead-ins that are part of a title rather than a title of their own ("Re: budget numbers").
    private static let titlePrefixes: Set<String> = ["re", "fw", "fwd", "note", "todo", "ps", "aside", "update", "question"]

    /// Splits "Title: description" at the first separator. Never on a plain hyphen ("Anne - Marie", "Q3 - Q4"),
    /// and never after a lead-in like "Re:". Nothing is dropped: without a clean split the text stays the title.
    static func splitTitle(_ text: String) -> (title: String, description: String) {
        let separators = [": ", " — ", " – "]
        let hits = separators.compactMap { sep in text.range(of: sep).map { ($0, sep) } }
        guard let first = hits.min(by: { $0.0.lowerBound < $1.0.lowerBound }) else { return (text, "") }
        let head = text[..<first.0.lowerBound].trimmingCharacters(in: .whitespaces)
        let tail = text[first.0.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !head.isEmpty, !tail.isEmpty, !titlePrefixes.contains(head.lowercased()) else { return (text, "") }
        return (head, tail)
    }

    /// A title is long when it no longer reads at a glance on a buoy.
    static func isLongTitle(_ title: String) -> Bool {
        title.split(whereSeparator: \.isWhitespace).count > 5 || title.count > 32
    }

    private static func dueMarker(in words: [String], now: Date, calendar: Calendar) -> (index: Int, date: Date)? {
        for marker in ["due", "by", "in"] {
            guard let index = words.lastIndex(where: { $0.lowercased() == marker }), index > 0 else { continue }
            let rest = words[(index + 1)...].joined(separator: " ")
            let phrase = marker == "in" ? "in " + rest : rest
            if let date = date(from: phrase, now: now, calendar: calendar) {
                return (index, date)
            }
        }
        return nil
    }

    static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> Capture {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var kind: Kind?
        var pinned = false
        if words.first == "~" { kind = .idea; words.removeFirst() }
        if words.last == "!" { pinned = true; words.removeLast() }
        // Title and description first, so a date phrase can never swallow the description after it.
        let split = splitTitle(words.joined(separator: " "))
        var head = split.title.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var tail = split.description.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var due: Date?
        var inlineDue: InlineDue?
        // A trailing "due|by <when>" or "in <n><unit>", on the title or else at the end of the description. The
        // date words must be the whole rest of that part, so nothing after them is lost.
        if let match = dueMarker(in: head, now: now, calendar: calendar) {
            inlineDue = InlineDue(lead: Array(head.prefix(through: match.index)), inDescription: false)
            due = match.date; head.removeSubrange(match.index...)
        } else if let match = dueMarker(in: tail, now: now, calendar: calendar) {
            inlineDue = InlineDue(lead: Array(tail.prefix(through: match.index)), inDescription: true)
            due = match.date; tail.removeSubrange(match.index...)
        }
        return Capture(title: head.joined(separator: " "), due: due, kind: kind, pinned: pinned,
                       description: tail.joined(separator: " "), inlineDue: inlineDue)
    }

    static func strippingKindToken(_ text: String) -> String {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard words.first == "~" else { return text }
        words.removeFirst()
        return words.joined(separator: " ")
    }

    static func strippingPinnedToken(_ text: String) -> String {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard words.last == "!" else { return text }
        words.removeLast()
        return words.joined(separator: " ")
    }

    static func strippingDueToken(_ text: String, now: Date = .now, calendar: Calendar = .current) -> String {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let hasTilde = words.first == "~"
        if hasTilde { words.removeFirst() }
        let hasBang = words.last == "!"
        if hasBang { words.removeLast() }
        let split = splitTitle(words.joined(separator: " "))
        var head = split.title.split(separator: " ").map(String.init)
        var tail = split.description.split(separator: " ").map(String.init)
        if let match = dueMarker(in: head, now: now, calendar: calendar) {
            head.removeSubrange(match.index...)
        } else if let match = dueMarker(in: tail, now: now, calendar: calendar) {
            tail.removeSubrange(match.index...)
        } else { return text }
        if hasTilde { head.insert("~", at: 0) }
        var result = head.joined(separator: " ")
        if !tail.isEmpty { result += ": " + tail.joined(separator: " ") }
        if hasBang { result += " !" }
        return result
    }

    static func date(from phrase: String, now: Date = .now, calendar: Calendar = .current) -> Date? {
        let p = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        let today = calendar.startOfDay(for: now)
        let endOf = { (day: Date) -> Date in Sea.deadline(on: day, calendar: calendar) }
        if p == "today" { return endOf(today) }
        if p == "tomorrow" || p == "tmr" { return endOf(calendar.date(byAdding: .day, value: 1, to: today)!) }
        // "3d", "2w", "1m", "3 days": the same spans as "in 3d", typed the way the quick picks read.
        if p.first?.isNumber == true, !p.hasPrefix("in "), let span = date(from: "in " + p, now: now, calendar: calendar) { return span }
        if p.hasPrefix("in ") {
            let spec = p.dropFirst(3).replacingOccurrences(of: " ", with: "")
            let digits = spec.prefix { $0.isNumber }
            guard let n = Int(digits), n > 0 else { return nil }
            let unit = spec.dropFirst(digits.count)
            let component: Calendar.Component
            switch unit {
            case "d", "day", "days": component = .day
            case "w", "wk", "week", "weeks": component = .weekOfYear
            case "m", "mo", "month", "months": component = .month
            default: return nil
            }
            return calendar.date(byAdding: component, value: n, to: endOf(today))
        }
        let isNext = p.hasPrefix("next ")
        let bare = isNext ? p.dropFirst(5).trimmingCharacters(in: .whitespaces) : p
        // A whole weekday name only: "fri" or "friday", never the start of "fri: bring the card" or "monster".
        let names = [["sun", "sunday"], ["mon", "monday"], ["tue", "tues", "tuesday"], ["wed", "weds", "wednesday"],
                     ["thu", "thur", "thurs", "thursday"], ["fri", "friday"], ["sat", "saturday"]]
        if let i = names.firstIndex(where: { $0.contains(bare) }) {
            let current = calendar.component(.weekday, from: today) - 1
            var ahead = (i - current + 7) % 7
            if ahead == 0 { ahead = 7 }
            else if isNext { ahead += 7 }
            return endOf(calendar.date(byAdding: .day, value: ahead, to: today)!)
        }
        // Strip English ordinal suffixes on day numbers ("dec 4th" -> "dec 4", "1st jan" -> "1 jan").
        let normalized = phrase
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"(?<=\b\d{1,2})(?:st|nd|rd|th)\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        // DateFormatter can accept different separators and shorter years even with leniency disabled.
        let numericFormat: String?
        if normalized.contains("-") || normalized.contains("/") {
            switch normalized {
            case _ where normalized.range(of: #"^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}$"#, options: .regularExpression) != nil:
                numericFormat = "yyyy-MM-dd"
            case _ where normalized.range(of: #"^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$"#, options: .regularExpression) != nil:
                numericFormat = "M/d/yyyy"
            case _ where normalized.range(of: #"^[0-9]{1,2}/[0-9]{1,2}$"#, options: .regularExpression) != nil:
                numericFormat = "M/d"
            default: return nil
            }
        } else {
            numericFormat = nil
        }
        let endsWithYear = normalized.range(of: #"\b[0-9]{4}$"#, options: .regularExpression) != nil
        for f in formatters(calendar) {
            let format = f.dateFormat ?? ""
            let explicitYear = format.contains("yyyy")
            if let numericFormat {
                guard format == numericFormat else { continue }
            } else {
                guard !format.contains("-"), !format.contains("/"), explicitYear == endsWithYear else { continue }
            }
            guard let parsed = f.date(from: normalized) else { continue }
            var parts = calendar.dateComponents([.year, .month, .day], from: parsed)
            if explicitYear {
                guard let year = parts.year, (1000...9999).contains(year) else { return nil }
                return endOf(parsed)
            }
            let currentYear = calendar.component(.year, from: today)
            // A skipped Gregorian leap year can leave eight years between February 29ths.
            for year in currentYear...(currentYear + 8) {
                parts.year = year
                if parts.isValidDate(in: calendar), let candidate = calendar.date(from: parts), candidate >= today {
                    return endOf(candidate)
                }
            }
            return nil
        }
        return nil
    }
}

// MARK: Storage. One JSON file the person owns, shared by every writer.

/// Something settled (done) or let drift. Kept in "Recently settled" for 30 days, then gone for good.
struct Gone: Codable, Identifiable, Equatable {
    enum How: String, Codable { case settled, drifted }
    var thing: Thing
    var how: How
    var at: Date
    var id: UUID { thing.id }
}

struct SeaFile: Codable {
    static let keepGoneDays = 30.0
    var version = 2
    var things: [Thing] = []
    var gone: [Gone] = []

    init(things: [Thing] = [], gone: [Gone] = []) { self.things = things; self.gone = gone }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        things = try c.decode([Thing].self, forKey: .things)
        gone = try c.decodeIfPresent([Gone].self, forKey: .gone) ?? []
    }

    func thing(_ id: UUID) -> Thing? { things.first { $0.id == id } }

    mutating func add(_ thing: Thing) { var t = thing; t.updated = .now; things.append(t) }

    @discardableResult mutating func update(_ id: UUID, _ change: (inout Thing) -> Void) -> Thing? {
        guard let i = things.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = things[i]; change(&copy)
        if copy != things[i] { copy.updated = .now; things[i] = copy }
        return things[i]
    }

    /// Settle or let drift: it leaves the sea and waits in Recently settled.
    @discardableResult mutating func remove(_ id: UUID, how: Gone.How, now: Date = .now) -> Thing? {
        guard let i = things.firstIndex(where: { $0.id == id }) else { return nil }
        let thing = things.remove(at: i)
        gone.removeAll { $0.id == id }
        gone.insert(Gone(thing: thing, how: how, at: now), at: 0)
        return thing
    }

    /// Bring something back from Recently settled. It comes back on the surface.
    @discardableResult mutating func restore(_ id: UUID) -> Thing? {
        guard let i = gone.firstIndex(where: { $0.id == id }) else { return nil }
        var thing = gone.remove(at: i).thing
        Sea.surface(&thing); thing.calendarEventID = nil; thing.updated = .now
        things.append(thing)
        return thing
    }

    mutating func deleteForever(_ id: UUID) { gone.removeAll { $0.id == id } }

    mutating func purge(now: Date = .now) {
        gone.removeAll { now.timeIntervalSince($0.at) > SeaFile.keepGoneDays * 86_400 }
    }

    /// Find by exact title, id prefix, or (if it's the only match) part of the title.
    func find(_ query: String, in list: [Thing]? = nil) -> [Thing] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let pool = list ?? things
        guard !q.isEmpty else { return [] }
        let exact = pool.filter { $0.title.lowercased() == q || $0.id.uuidString.lowercased().hasPrefix(q) }
        if !exact.isEmpty { return exact }
        return pool.filter { $0.title.lowercased().contains(q) }
    }
}

struct FileStamp: Equatable {
    let ino: UInt64
    let mtimeSec: Int
    let mtimeNsec: Int
    let size: Int64

    static func of(_ url: URL) -> FileStamp? {
        var st = stat()
        guard stat(url.path, &st) == 0 else { return nil }
        return FileStamp(ino: st.st_ino, mtimeSec: st.st_mtimespec.tv_sec, mtimeNsec: st.st_mtimespec.tv_nsec, size: st.st_size)
    }
}

struct Store {
    let url: URL
    var folder: URL { url.deletingLastPathComponent() }

    static func defaultFolder(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let home = environment["SUBMARINE_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: (home as NSString).expandingTildeInPath)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Submarine")
    }
    static func defaultURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        defaultFolder(environment: environment).appendingPathComponent("sea.json")
    }

    func loadFile() throws -> SeaFile {
        guard FileManager.default.fileExists(atPath: url.path) else { return SeaFile() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var file = try decoder.decode(SeaFile.self, from: Data(contentsOf: url))
        file.purge()
        return file
    }

    func load() throws -> [Thing] { try loadFile().things }

    /// Read, change, write, all under a lock, so the app, the command line, and agents never overwrite each other.
    @discardableResult
    func transact<T>(beforeWrite: () throws -> Void = {}, _ body: (inout SeaFile) throws -> T) throws -> (result: T, file: SeaFile) {
        let out = try transactStamped(beforeWrite: beforeWrite, body)
        return (out.result, out.file)
    }

    /// Same as `transact`, also returning the post-write file stamp captured while still holding the lock.
    /// `beforeWrite` runs under the same lock just before the sea file is written; if it throws, the sea file is untouched.
    @discardableResult
    func transactStamped<T>(beforeWrite: () throws -> Void = {}, _ body: (inout SeaFile) throws -> T) throws -> (result: T, file: SeaFile, stamp: FileStamp?) {
        try withSeaLock {
            var file = try loadFile()
            let result = try body(&file)
            file.purge()
            try beforeWrite()
            try Self.encoder().encode(file).write(to: url, options: .atomic)
            return (result, file, FileStamp.of(url))
        }
    }

    func withSeaLock<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.appendingPathComponent(".sea.lock").path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            guard errno == EINTR else { throw CocoaError(.fileLocking) }
        }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

// MARK: Command line (also what the smoke tests drive)

enum CommandLineTool {
    static let commands = ["--add", "--list", "--check", "--settle", "--drift", "--gone", "--restore", "--help",
                           "--mcp", "--connect", "--disconnect", "--connections"]

    /// Returns an exit code, or nil when the arguments are not a CLI invocation.
    static func run(_ arguments: [String], output: (String) -> Void = { print($0) }) -> Int32? {
        let args = arguments.filter { !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
        guard let command = args.first, commands.contains(command) else { return nil }
        if command == "--mcp" { return MCPServer(store: Store(url: Store.defaultURL())).run() }
        if ["--connect", "--disconnect", "--connections"].contains(command) { return Connections.commandLine(args, output: output) }
        let store = Store(url: Store.defaultURL())
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        do {
            switch command {
            case "--add":
                guard let text = value("--add"), !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                    output("Usage: submarine --add \"Title[: description] [due fri|in 2w]\" [--description TEXT] [--creature] [--buoyancy 0-1] [--surface] [--early N]")
                    return 2
                }
                let capture = Capture.parse(text)
                guard !capture.title.isEmpty else { output("Nothing to add."); return 2 }
                var thing = Thing(title: capture.title)
                thing.kind = (args.contains("--idea") || args.contains("--creature")) ? .idea : (capture.kind ?? .task)
                thing.due = capture.due
                if let b = value("--buoyancy").flatMap(Double.init) { thing.buoyancy = min(1, max(0, b)) }
                else if let lift = value("--lift").flatMap(Int.init) { thing.buoyancy = Sea.buoyancy(legacyLift: lift) }
                else if thing.kind == .idea { thing.buoyancy = Sea.defaultBuoyancy(kind: .idea, dated: thing.due != nil) }
                if let early = value("--early").flatMap(Int.init) { thing.earlyDays = max(0, early) }
                // Like the hatch: a plain task with no deadline and no buoyancy given lands on the surface; ideas sink.
                let plainTask = thing.kind == .task && thing.due == nil && value("--buoyancy") == nil && value("--lift") == nil
                thing.pinned = capture.pinned || args.contains("--surface") || plainTask
                thing.source = "Command line"
                // Both given: keep both rather than drop either. Written with the task, so a failure saves neither.
                let description = Store.cleanDescription([capture.description, value("--description") ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                try store.transact(beforeWrite: description.isEmpty ? {} : store.descriptionWrite(description, for: thing.id)) { $0.add(thing) }
                output("\(thing.kind.label): \(thing.title) — \(Say.whereIs(thing))")
            case "--list":
                let sorted = try store.load().sorted { Sea.fathom($0) < Sea.fathom($1) }
                if args.contains("--json") {
                    let descriptions: [UUID: String]
                    do {
                        descriptions = try store.readDescriptions()
                    } catch {
                        descriptions = [:]
                        FileHandle.standardError.write(Data("Couldn’t read descriptions.\n".utf8))
                    }
                    let rows = sorted.map { t -> [String: Any] in
                        var r = row(t)
                        if let d = descriptions[t.id] { r["description"] = d }
                        return r
                    }
                    let data = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
                    output(String(decoding: data, as: UTF8.self))
                } else if sorted.isEmpty {
                    output("The sea is empty.")
                } else {
                    for t in sorted {
                        let zone = Sea.zone(days: Sea.daysUntilUp(t)).rawValue.padding(toLength: 11, withPad: " ", startingAt: 0)
                        output("\(zone) \(t.kind.label.padding(toLength: 8, withPad: " ", startingAt: 0)) \(t.title) — \(Say.whereIs(t))")
                    }
                }
            case "--settle", "--drift":
                guard let query = value(command), !query.isEmpty else { output("Usage: submarine \(command) <title or id>"); return 2 }
                let removed: Thing?? = try store.transact { file -> Thing?? in
                    let matches = file.find(query)
                    guard matches.count == 1 else { return .some(nil) }
                    return .some(file.remove(matches[0].id, how: command == "--settle" ? .settled : .drifted))
                }.result
                guard let thing = removed ?? nil else { output("Nothing (or more than one thing) matches \"\(query)\"."); return 1 }
                output(command == "--settle" ? "Settled: \(thing.title)" : "Let drift: \(thing.title)")
            case "--gone":
                let file = try store.loadFile()
                if file.gone.isEmpty { output("Nothing recently settled.") }
                for g in file.gone { output("\(g.how == .settled ? "Settled" : "Drifted") \(Say.ago(g.at)): \(g.thing.title)") }
            case "--restore":
                guard let query = value("--restore") else { output("Usage: submarine --restore <title or id>"); return 2 }
                let restored = try store.transact { file -> Thing? in
                    let matches = file.find(query, in: file.gone.map(\.thing))
                    return matches.count == 1 ? file.restore(matches[0].id) : nil
                }.result
                guard let restored else { output("Nothing (or more than one thing) in Recently settled matches \"\(query)\"."); return 1 }
                output("Back on the surface: \(restored.title)")
            case "--check":
                let things = try store.load()
                let up = things.filter { Sea.isUp($0) }
                output("Sea file: \(store.url.path)")
                output("\(things.count) things · \(up.count) in Daylight · \(things.count - up.count) in the Deep")
            default:
                output("""
                submarine --add "text [due fri|in 2w|dec 18] [!]" [--creature] [--buoyancy 0-1] [--surface] [--early N]
                submarine --list [--json]
                submarine --settle <title|id>    submarine --drift <title|id>
                submarine --gone    submarine --restore <title|id>
                submarine --connections    submarine --connect|--disconnect claude|codex|claude-code
                submarine --check
                """)
            }
            return 0
        } catch {
            output("Submarine couldn't read or write \(store.url.path): \(error.localizedDescription)")
            return 1
        }
    }

    static func row(_ t: Thing) -> [String: Any] {
        var row: [String: Any] = [
            "id": t.id.uuidString, "kind": t.kind.rawValue, "title": t.title, "buoyancy": (t.buoyancy * 100).rounded() / 100,
            "up": Sea.isUp(t), "zone": Sea.zone(days: Sea.daysUntilUp(t)).rawValue,
            "surfacesInDays": Sea.isTimeless(t) ? NSNull() : (Sea.daysUntilUp(t) * 10).rounded() / 10 as Any,
            "still": Sea.isStill(t), "pinned": t.pinned, "where": Say.whereIs(t),
        ]
        if let due = t.due {
            row["due"] = ISO8601DateFormatter().string(from: due)
            row["earlyDays"] = Sea.leadDays(t)
            row["raining"] = t.kind == .task && Sea.isUp(t) && Sea.isRaining(t)
        }
        if let source = t.source { row["source"] = source }
        if !t.notes.isEmpty { row["notes"] = t.notes }
        return row
    }
}
