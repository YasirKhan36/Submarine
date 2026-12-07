import AppKit
import EventKit
import UserNotifications

// Opt-in nudges. Both are off until the person turns them on, and neither needs Submarine to be running:
//  - Notifications: one local notification per thing, scheduled for when it surfaces. macOS delivers it.
//  - Calendar: dated tasks mirrored (one way) as all-day events on their due date, with an alert at surface time.
//    Uses macOS Calendar, so it covers iCloud, Google (added under Internet Accounts), Exchange and local calendars.

@MainActor final class Services: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var notifyTasks: Bool { didSet { defaults.set(notifyTasks, forKey: "notifyTasks"); refreshSoon() } }
    @Published var notifyIdeas: Bool { didSet { defaults.set(notifyIdeas, forKey: "notifyIdeas"); refreshSoon() } }
    @Published private(set) var notificationsDenied = false
    @Published var calendarOn: Bool { didSet { defaults.set(calendarOn, forKey: "calendarOn"); refreshSoon() } }
    @Published var calendarID: String? { didSet { defaults.set(calendarID, forKey: "calendarID"); refreshSoon() } }
    @Published private(set) var calendarAccess = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var calendars: [EKCalendar] = []
    @Published private(set) var mirrored = 0

    private let events = EKEventStore()
    private weak var model: SeaModel?
    private var pending: DispatchWorkItem?
    private let notificationPrefix = "submarine-"
    private var notificationGeneration = 0
    private var syncingCalendar = false

    init() {
        notifyTasks = defaults.bool(forKey: "notifyTasks")
        notifyIdeas = defaults.bool(forKey: "notifyIdeas")
        calendarOn = defaults.bool(forKey: "calendarOn")
        calendarID = defaults.string(forKey: "calendarID")
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: events, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.loadCalendars() }
        }
        loadCalendars()
        if notifyTasks || notifyIdeas { checkNotificationPermission() }
    }

    func attach(_ model: SeaModel) {
        self.model = model
        model.onSeaChanged = { [weak self] in self?.refreshSoon() }
        refreshSoon()
    }

    /// Changes arrive in bursts (dragging a fader writes every frame); settle for a moment before touching the system.
    func refreshSoon() {
        guard !syncingCalendar else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func refresh() {
        guard let model else { return }
        scheduleNotifications(model)
        syncCalendar(model)
    }

    // MARK: notifications

    func setNotifications(tasks: Bool, ideas: Bool) {
        guard tasks || ideas else { notifyTasks = false; notifyIdeas = false; return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                self.notificationsDenied = !granted
                self.notifyTasks = granted && tasks
                self.notifyIdeas = granted && ideas
            }
        }
    }

    private func checkNotificationPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let denied = settings.authorizationStatus == .denied
            DispatchQueue.main.async { self.notificationsDenied = denied }
        }
    }

    private func scheduleNotifications(_ model: SeaModel) {
        let things = model.things
        notificationGeneration += 1
        let generation = notificationGeneration
        let prefix = notificationPrefix
        let now = Date()
        let requestsToAdd: [UNNotificationRequest]
        if notifyTasks || notifyIdeas {
            let upcoming = things
                .compactMap { thing -> (Thing, DeadlineMeta?, Date)? in
                    guard thing.kind == .task ? notifyTasks : notifyIdeas else { return nil }
                    let meta = model.deadlineMeta(for: thing)
                    guard !Sea.isUp(thing, meta: meta, now: now), !Sea.isTimeless(thing) else { return nil }
                    let date = Sea.surfacesAt(thing, meta: meta)
                    guard date > now else { return nil }
                    return (thing, meta, date)
                }
                .sorted { $0.2 < $1.2 }
                .prefix(60)                                     // macOS keeps a limited number of pending notifications
            requestsToAdd = upcoming.map { thing, meta, date in
                let content = UNMutableNotificationContent()
                content.title = "“\(thing.title)” surfaced"
                if let due = thing.due {
                    let phrase = Say.due(due, hasTime: Sea.hasTime(thing, meta: meta), now: date)
                    content.body = phrase.prefix(1).uppercased() + phrase.dropFirst() + "."
                } else {
                    content.body = thing.kind == .idea ? "A creature came back up." : "It's back on the surface."
                }
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
                return UNNotificationRequest(identifier: prefix + thing.id.uuidString,
                                             content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            }
        } else {
            requestsToAdd = []
        }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { [weak self] requests in
            DispatchQueue.main.async {
                guard let self, self.notificationGeneration == generation else { return }
                let ours = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
                if !ours.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ours) }
                for request in requestsToAdd {
                    center.add(request)
                }
            }
        }
    }

    func openNotificationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    // MARK: calendar

    func turnOnCalendar() {
        events.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                self.calendarAccess = EKEventStore.authorizationStatus(for: .event)
                self.loadCalendars()
                self.calendarOn = granted
                if granted && self.calendarID == nil { self.useNewSubmarineCalendar() }
            }
        }
    }

    func turnOffCalendar() {
        calendarOn = false
        // Leave the events in place; removing someone's calendar entries without asking would be surprising.
    }

    func loadCalendars() {
        calendarAccess = EKEventStore.authorizationStatus(for: .event)
        guard calendarAccess == .fullAccess else { calendars = []; return }
        calendars = events.calendars(for: .event).filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    var hasGoogle: Bool { calendars.contains { $0.source.title.lowercased().contains("gmail") || $0.source.title.lowercased().contains("google") } }

    func useNewSubmarineCalendar() {
        if let existing = calendars.first(where: { $0.title == "Submarine" }) { calendarID = existing.calendarIdentifier; return }
        let calendar = EKCalendar(for: .event, eventStore: events)
        calendar.title = "Submarine"
        calendar.cgColor = NSColor(red: 0.17, green: 0.53, blue: 0.71, alpha: 1).cgColor
        let sources = events.sources
        calendar.source = events.defaultCalendarForNewEvents?.source
            ?? sources.first { $0.sourceType == .calDAV && $0.title.lowercased().contains("icloud") }
            ?? sources.first { $0.sourceType == .local }
        guard calendar.source != nil else { return }
        do { try events.saveCalendar(calendar, commit: true); calendarID = calendar.calendarIdentifier; loadCalendars() } catch {}
    }

    func openInternetAccounts() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
    }

    private func syncCalendar(_ model: SeaModel) {
        guard !syncingCalendar else { return }
        guard calendarOn, calendarAccess == .fullAccess, let id = calendarID, let calendar = events.calendar(withIdentifier: id) else { mirrored = 0; return }
        syncingCalendar = true
        defer { syncingCalendar = false }
        var count = 0
        var dirty = false
        var newIDs: [UUID: String] = [:]
        var clearedGone = Set<UUID>()
        for thing in model.things {
            let wanted = thing.kind == .task && thing.due != nil
            let existing = thing.calendarEventID.flatMap { events.event(withIdentifier: $0) }
            guard wanted, let due = thing.due else {
                if let existing {
                    if (try? events.remove(existing, span: .thisEvent, commit: false)) != nil { dirty = true }
                }
                if thing.calendarEventID != nil { newIDs[thing.id] = "" }
                continue
            }
            let cal = Calendar.current
            let meta = model.deadlineMeta(for: thing)
            let hasTime = Sea.hasTime(thing, meta: meta)
            let day = cal.startOfDay(for: due)
            let desiredStart = hasTime ? due : day
            let desiredEnd = hasTime ? due.addingTimeInterval(30 * 60) : day
            let leadMins = Sea.leadMinutes(thing, meta: meta)
            let leadPhrase = leadMins == 0
                ? (hasTime ? "at the deadline" : "on the day")
                : "\(Say.lead(leadMins, hasTime: hasTime)) early"
            let desiredNotes = "From Submarine. Surfaces \(leadPhrase)."
            let desiredAlarm = Sea.surfacesAt(thing, meta: meta, calendar: cal)
            if let existing {
                let existingAlarms = existing.alarms ?? []
                let alarmMatches = existingAlarms.count == 1
                    && existingAlarms[0].absoluteDate.map { abs($0.timeIntervalSince(desiredAlarm)) < 1 } == true
                let datesMatch = hasTime
                    ? (abs(existing.startDate.timeIntervalSince(desiredStart)) < 1 && abs(existing.endDate.timeIntervalSince(desiredEnd)) < 1)
                    : (cal.isDate(existing.startDate, inSameDayAs: day) && cal.isDate(existing.endDate, inSameDayAs: day))
                let unchanged = existing.calendar?.calendarIdentifier == calendar.calendarIdentifier
                    && existing.title == thing.title
                    && existing.isAllDay == !hasTime
                    && datesMatch
                    && (existing.notes ?? "") == desiredNotes
                    && alarmMatches
                if unchanged {
                    count += 1
                    if thing.calendarEventID != existing.eventIdentifier { newIDs[thing.id] = existing.eventIdentifier }
                    continue
                }
            }
            let event = existing ?? EKEvent(eventStore: events)
            event.calendar = calendar
            event.title = thing.title
            // Timed deadlines mirror as 30-minute events at the deadline; date-only deadlines mirror as all-day events.
            event.isAllDay = !hasTime
            event.startDate = desiredStart
            event.endDate = desiredEnd
            event.notes = desiredNotes
            event.alarms = [EKAlarm(absoluteDate: desiredAlarm)]
            do {
                try events.save(event, span: .thisEvent, commit: false)
                dirty = true
                count += 1
                if thing.calendarEventID != event.eventIdentifier { newIDs[thing.id] = event.eventIdentifier }
            } catch {}
        }
        // Settled or drifted: take the event out of the calendar and forget its ID so we don't repeat on every sync.
        for gone in model.gone where gone.thing.calendarEventID != nil {
            if let event = events.event(withIdentifier: gone.thing.calendarEventID!) {
                if (try? events.remove(event, span: .thisEvent, commit: false)) != nil {
                    dirty = true
                    clearedGone.insert(gone.id)
                }
            } else {
                clearedGone.insert(gone.id)
            }
        }
        var commitOK = true
        if dirty {
            do { try events.commit() } catch { commitOK = false }
        }
        mirrored = count
        if commitOK && (!newIDs.isEmpty || !clearedGone.isEmpty) {
            model.recordCalendarEvents(newIDs, clearedGone: clearedGone)
        }
    }
}
