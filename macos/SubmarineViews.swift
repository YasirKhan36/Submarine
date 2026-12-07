import AppKit
import ServiceManagement
import SpriteKit
import SwiftUI

// MARK: - Shared state for the popup, the window, and both seas

@MainActor final class SeaModel: ObservableObject {
    struct LastGone {
        let thing: Thing
        let how: Gone.How
        var stack: BuoyStackSettlement? = nil
        /// The buoy that rode on top, so the toast can name both.
        var rider: Thing? = nil
    }
    struct Arrival { let external: Bool; var captureSource: SeaScene.Mode? = nil; let generation = UUID(); var consumed: Set<Int> = [] }

    private struct PendingPatch {
        var kind: Kind?
        var title: String?
        var notes: String?
        var buoyancy: Double?
        var due: Date??
        var earlyDays: Int??
        var pinned: Bool?
        var sunkAt: Date?

        mutating func recordDiff(from old: Thing, to new: Thing) {
            if new.kind != old.kind { kind = new.kind }
            if new.title != old.title { title = new.title }
            if new.notes != old.notes { notes = new.notes }
            if new.buoyancy != old.buoyancy { buoyancy = new.buoyancy }
            if new.due != old.due { due = .some(new.due) }
            if new.earlyDays != old.earlyDays { earlyDays = .some(new.earlyDays) }
            if new.pinned != old.pinned { pinned = new.pinned }
            if new.sunkAt != old.sunkAt { sunkAt = new.sunkAt }
        }

        func apply(to thing: inout Thing) {
            if let kind { thing.kind = kind }
            if let title { thing.title = title }
            if let notes { thing.notes = notes }
            if let buoyancy { thing.buoyancy = buoyancy }
            if let due { thing.due = due }
            if let earlyDays { thing.earlyDays = earlyDays }
            if let pinned { thing.pinned = pinned }
            if let sunkAt { thing.sunkAt = sunkAt }
        }
    }

    let floaterOutings = FloaterOutings()
    @Published private(set) var things: [Thing] = [] {
        didSet { floaterOutings.sync(Set(things.lazy.filter(Sea.isFloater).map(\.id))) }
    }
    @Published private(set) var gone: [Gone] = []
    @Published private(set) var buoyStacks: [BuoyStack] = []
    /// One-line descriptions, by id (see Descriptions.swift for why they live beside the sea file).
    @Published private(set) var descriptions: [UUID: String] = [:]
    private var pendingDescriptions: [UUID: String] = [:]
    private var descriptionWriteFailed = false
    private var lastDescriptionsStamp: FileStamp?
    /// Optional clock-time and sub-day lead metadata, by id (see Deadlines.swift).
    @Published private(set) var deadlines: [UUID: DeadlineMeta] = [:]
    private var lastDeadlinesStamp: FileStamp?
    /// Per-task dismissed weather clouds (persisted in UserDefaults so sea.json stays untouched for v1.0.0 writers).
    static let showWeatherCloudsKey = "showWeatherClouds"
    static let hiddenCloudsKey = "hiddenCloudIDs"
    @Published var showWeatherClouds: Bool = {
        UserDefaults.standard.object(forKey: SeaModel.showWeatherCloudsKey) as? Bool ?? true
    }() {
        didSet { UserDefaults.standard.set(showWeatherClouds, forKey: Self.showWeatherCloudsKey) }
    }
    @Published private(set) var hiddenClouds: Set<UUID> = {
        let raw = UserDefaults.standard.stringArray(forKey: SeaModel.hiddenCloudsKey) ?? []
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }()

    func isCloudHidden(_ id: UUID) -> Bool {
        !showWeatherClouds || hiddenClouds.contains(id)
    }

    func setCloudHidden(_ hidden: Bool, for id: UUID) {
        setCloudsHidden(hidden, for: [id])
    }

    func setCloudsHidden(_ hidden: Bool, for ids: [UUID]) {
        guard !ids.isEmpty else { return }
        var next = hiddenClouds
        for id in ids {
            if hidden { next.insert(id) } else { next.remove(id) }
        }
        let known = Set(things.map(\.id)).union(gone.map(\.id))
        if !known.isEmpty { next = next.intersection(known) }
        guard next != hiddenClouds else { return }
        hiddenClouds = next
        UserDefaults.standard.set(next.map(\.uuidString).sorted(), forKey: Self.hiddenCloudsKey)
    }
    @Published var selectedID: UUID? {
        didSet {
            if oldValue != selectedID { flushPendingWrites() }
            if selectedID != nil && captureOpen { captureOpen = false }
        }
    }
    struct CaptureState {
        var text: String; var detail: String; var kind: Kind; var buoyancy: Double
        var keepUp: Bool; var touched: Bool; var due: Date?; var hasTime: Bool
        var earlyDays: Int?; var leadMinutes: Int?
        var dateText: String; var dateBad: Bool; var inlineDue: Capture.InlineDue?
        var draftID: UUID; var draftStamp: Date
    }
    var captureState: CaptureState?
    var hasCaptureInput: Bool {
        guard captureOpen, let state = captureState else { return false }
        return [state.text, state.detail, state.dateText].contains {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
    @Published var captureOwner: SeaScene.Mode = .popup
    @Published var captureOpen = false {
        didSet {
            if !captureOpen {
                draft = nil
                draftMeta = nil
                captureState = nil
                if captureCalendarOpen { captureCalendarOpen = false }
            }
        }
    }
    @Published var captureCalendarOpen = false
    /// The thing being typed in the hatch. Not @Published: only the sea reads it (every frame), and publishing
    /// it re-rendered the whole popup on every keystroke.
    var draft: Thing?
    var draftMeta: DeadlineMeta?
    /// Full-window Sonar Find filter (highlights matching buoys & creatures in the sea without mutating anything).
    @Published var sonarQuery: String = ""
    /// Monotonic counter incremented on manual Sonar Ping button taps (read by SeaScene).
    var sonarPingSeq: Int = 0
    /// Read-only Optical Tide Scrub peek offset in days (0 = now, up to 90d). Non-published to avoid SwiftUI churn.
    var previewDaysOffset: Double = 0
    var previewScrubbing: Bool = false
    @Published var lastGone: LastGone?
    @Published var hatch: [CGPoint] = [CGPoint(x: 180, y: 300), CGPoint(x: 200, y: 200)]
    @Published var problem: String?
    @Published var popupVisible = false
    @Published var windowVisible = false
    /// New things waiting to be released by a submarine. external = true means it came from outside (an agent, the command line):
    /// the submarine hears it on the radio first.
    var arrivals: [UUID: Arrival] = [:]
    var pendingSettles: [UUID] = []
    var pendingDrifts: [UUID] = []
    var openWindow: () -> Void = {}
    @Published var windowTab: WindowRoot.Tab = .sea
    func showSeaTab() { windowTab = .sea }
    func showConnectionsTab() { windowTab = .connections }
    /// Settings → "Show the welcome again".
    var showWelcome: () -> Void = {}
    var onSeaChanged: () -> Void = {}
    let store: Store
    private var clearGone: DispatchWorkItem?
    private var watcher: DispatchSourceFileSystemObject?
    private var reloadSoon: DispatchWorkItem?
    private var writeSoon: DispatchWorkItem?
    private var descriptionWriteSoon: DispatchWorkItem?
    private var pendingPatches: [UUID: PendingPatch] = [:]
    private var faderEditID: UUID?
    private var faderCue: SoundEffects.Cue?
    private var lastFileStamp: FileStamp?
    private var lastStacksStamp: FileStamp?
    private var hasLoadedOnce = false

    init(store: Store) {
        self.store = store
        reload()
        watch()
    }

    var selected: Thing? { things.first { $0.id == selectedID } }

    /// After a failed read nothing is written, so a damaged sea file is never replaced by an empty one.
    private var readOnly = false

    func reload() {
        if !pendingPatches.isEmpty {
            flushPendingWrites()
            return
        }
        let stamp = FileStamp.of(store.url)
        if hasLoadedOnce && stamp != nil && stamp == lastFileStamp {
            if FileStamp.of(store.buoyStacksURL) != lastStacksStamp { refreshBuoyStacks() }
            if FileStamp.of(store.descriptionsURL) != lastDescriptionsStamp { refreshDescriptions() }
            if FileStamp.of(store.deadlinesURL) != lastDeadlinesStamp { refreshDeadlines(notifyOnChange: true) }
            return
        }
        do {
            let file = try store.loadFile()
            lastFileStamp = stamp
            let known = Set(things.map(\.id))
            if hasLoadedOnce {
                for t in file.things where !known.contains(t.id) && arrivals[t.id] == nil {
                    arrivals[t.id] = Arrival(external: true)
                }
            }
            let firstLoad = !hasLoadedOnce
            hasLoadedOnce = true
            let changed = file.things != things || file.gone != gone
            if file.things != things { things = file.things }
            if file.gone != gone { gone = file.gone }
            if !descriptionWriteFailed { problem = nil }; readOnly = false
            refreshBuoyStacks()
            refreshDescriptions()
            let deadlinesChanged = refreshDeadlines(notifyOnChange: false)
            if firstLoad || changed || deadlinesChanged { onSeaChanged() }
        } catch { problem = "Couldn't read \(store.url.path). Fix or move it; Submarine won't write over it."; readOnly = true }
    }

    func markArrivalShown(_ id: UUID, generation: UUID, scene: SeaScene.Mode) {
        guard var arrival = arrivals[id], arrival.generation == generation else { return }
        guard arrival.consumed.insert(scene.hatchIndex).inserted else { return }
        arrivals[id] = arrival
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.retireArrival(id, generation: generation)
        }
    }

    private func retireArrival(_ id: UUID, generation: UUID) {
        guard let arrival = arrivals[id], arrival.generation == generation else { return }
        if let source = arrival.captureSource,
           !arrival.consumed.contains(source.hatchIndex),
           (source == .popup ? popupVisible : windowVisible) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.retireArrival(id, generation: generation)
            }
        } else {
            arrivals.removeValue(forKey: id)
        }
    }

    /// Watch the sea's folder: agents and the command line write to the same file.
    private func watch() {
        try? FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let fd = open(store.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reloadSoon?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.reload()
                }
                self.reloadSoon = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    /// Every change is a locked read-change-write of the shared file, so nothing an agent just wrote is lost.
    @discardableResult private func apply(beforeWrite: () throws -> Void = {}, _ body: (inout SeaFile) -> Void, notify: Bool = true) -> Bool {
        guard !readOnly else { return false }
        writeSoon?.cancel()
        writeSoon = nil
        let patches = pendingPatches
        pendingPatches.removeAll()
        do {
            let known = Set(things.map(\.id))
            var committedCue: SoundEffects.Cue?
            let out = try store.transactStamped(beforeWrite: beforeWrite) { file in
                for (id, patch) in patches {
                    file.update(id) { thing in
                        let meta = deadlines[id]
                        let before = Sea.isUp(thing, meta: meta)
                        patch.apply(to: &thing)
                        let after = Sea.isUp(thing, meta: meta)
                        if id == faderEditID && before != after { committedCue = after ? .lift : .sink }
                    }
                }
                body(&file)
            }
            if let committedCue { faderCue = committedCue }
            lastFileStamp = out.stamp
            if hasLoadedOnce {
                for t in out.file.things where !known.contains(t.id) && arrivals[t.id] == nil {
                    arrivals[t.id] = Arrival(external: true)
                }
            }
            things = out.file.things; gone = out.file.gone
            if !descriptionWriteFailed { problem = nil }
            refreshBuoyStacks()
            if notify { onSeaChanged() }
            return true
        } catch {
            if !patches.isEmpty { pendingPatches = patches }
            problem = "Couldn't save to \(store.url.path)"
            return false
        }
    }

    @discardableResult func flushPendingWrites() -> Bool {
        writeSoon?.cancel()
        writeSoon = nil
        descriptionWriteSoon?.cancel()
        descriptionWriteSoon = nil
        flushDescriptions()
        if !pendingPatches.isEmpty { apply { _ in } }
        if descriptionWriteFailed { problem = "Couldn't save the description. Check \(store.descriptionsURL.path)." }
        return pendingDescriptions.isEmpty && pendingPatches.isEmpty
    }

    func description(_ id: UUID) -> String { descriptions[id] ?? "" }

    /// Shown at once; written to disk after typing pauses, like title and details edits.
    func setDescriptionDebounced(_ id: UUID, _ text: String) {
        let clean = Store.cleanDescription(text)
        guard description(id) != clean else { return }
        descriptions[id] = clean.isEmpty ? nil : clean
        pendingDescriptions[id] = clean
        descriptionWriteSoon?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushDescriptions() }
        descriptionWriteSoon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func flushDescriptions() {
        descriptionWriteSoon?.cancel()
        descriptionWriteSoon = nil
        guard !pendingDescriptions.isEmpty, !readOnly else { return }
        let pending = pendingDescriptions
        pendingDescriptions.removeAll()
        do {
            try store.setDescriptions(pending)
            if descriptionWriteFailed { problem = nil }
            descriptionWriteFailed = false
            refreshDescriptions()
        } catch {
            descriptionWriteFailed = true
            pendingDescriptions.merge(pending) { _, new in new }
            problem = "Couldn't save the description. Check \(store.descriptionsURL.path)."
        }
    }

    private func refreshDescriptions() {
        let stamp = FileStamp.of(store.descriptionsURL)
        defer { lastDescriptionsStamp = stamp }
        do {
            var loaded = try store.readDescriptions()
            // What's still being typed wins over what's on disk.
            for (id, text) in pendingDescriptions { loaded[id] = text.isEmpty ? nil : text }
            if loaded != descriptions { descriptions = loaded }
        } catch {
            problem = "Couldn't read descriptions. Check \(store.descriptionsURL.path)."
        }
    }

    func deadlineMeta(for id: UUID) -> DeadlineMeta? {
        if id == draft?.id { return draftMeta }
        return deadlines[id]
    }

    func deadlineMeta(for thing: Thing) -> DeadlineMeta? {
        deadlineMeta(for: thing.id)?.reconciled(with: thing)
    }

    @discardableResult private func refreshDeadlines(notifyOnChange: Bool = false) -> Bool {
        let stamp = FileStamp.of(store.deadlinesURL)
        defer { lastDeadlinesStamp = stamp }
        do {
            let loaded = try store.readDeadlines()
            guard loaded != deadlines else { return false }
            deadlines = loaded
            if notifyOnChange { onSeaChanged() }
            return true
        } catch {
            problem = "Couldn't read deadlines. Check \(store.deadlinesURL.path)."
            return false
        }
    }

    func isCapturing(in mode: SeaScene.Mode) -> Bool { captureOpen && captureOwner == mode }

    func openCapture(_ mode: SeaScene.Mode = .popup) { selectedID = nil; captureOwner = mode; captureOpen = true }

    func closeCapture(in mode: SeaScene.Mode) {
        if isCapturing(in: mode) { captureOpen = false }
    }

    // SwiftUI, the popup panel, and the SpriteKit view can each receive Escape.
    @discardableResult func escapeCapture(in mode: SeaScene.Mode) -> Bool {
        guard isCapturing(in: mode) else { return false }
        if captureCalendarOpen {
            withAnimation(.spring(response: 0.24)) { captureCalendarOpen = false }
        } else {
            withAnimation(.spring(response: 0.3)) { captureOpen = false }
        }
        return true
    }

    func triggerSonarPing() { sonarPingSeq &+= 1 }

    /// Set when the popup asks the full window to glide to an item and highlight it (read by the window's sea).
    @Published var revealID: UUID?
    /// A double-click in the popup: open the full window on this buoy or creature, selected.
    func openInWindow(_ id: UUID) {
        guard let thing = things.first(where: { $0.id == id }) else { return }
        captureOpen = false
        previewDaysOffset = 0; previewScrubbing = false
        let q = sonarQuery.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty && !thing.title.localizedCaseInsensitiveContains(q) && !thing.notes.localizedCaseInsensitiveContains(q)
            && !description(id).localizedCaseInsensitiveContains(q) { sonarQuery = "" }
        windowTab = .sea
        selectedID = id
        revealID = id
        openWindow()
    }
    /// Development aid only (see -HoldCapture): text the hatch starts with.
    var heldCaptureText: String?

    /// Saves the thing, its description, and optional deadline metadata under one lock: a failure leaves nothing saved,
    /// so the hatch can keep the draft and a retry can't create a duplicate.
    @discardableResult func add(_ thing: Thing, description: String = "", deadlineMeta: DeadlineMeta? = nil, fromHatch source: SeaScene.Mode? = nil) -> Bool {
        let clean = Store.cleanDescription(description)
        let activeMeta = deadlineMeta?.matches(thing) == true ? deadlineMeta : nil
        arrivals[thing.id] = Arrival(external: false, captureSource: source)
        let beforeWrite: () throws -> Void = { [store] in
            if !clean.isEmpty { try store.descriptionWrite(clean, for: thing.id)() }
            if let activeMeta { try store.deadlineWrite(activeMeta, for: thing.id)() }
        }
        let saved = apply(beforeWrite: beforeWrite, { $0.add(thing) }, notify: false)
        guard saved else {
            arrivals.removeValue(forKey: thing.id)
            return false
        }
        if !clean.isEmpty {
            descriptions[thing.id] = clean
            lastDescriptionsStamp = FileStamp.of(store.descriptionsURL)
        }
        if let activeMeta {
            deadlines[thing.id] = activeMeta
            lastDeadlinesStamp = FileStamp.of(store.deadlinesURL)
        }
        onSeaChanged()
        return true
    }

    @discardableResult func update(_ id: UUID, _ change: (inout Thing) -> Void) -> Bool {
        guard let current = things.first(where: { $0.id == id }) else { return false }
        var copy = current; change(&copy)
        guard copy != current else { return false }
        var changed = false
        let saved = apply { file in
            file.update(id) { thing in
                let previous = thing
                change(&thing)
                changed = thing != previous
            }
        }
        return saved && changed
    }

    /// Updates a thing and its optional `DeadlineMeta` together under the sea lock.
    @discardableResult func updateWithDeadline(_ id: UUID, _ change: (inout Thing, inout DeadlineMeta?) -> Void) -> Bool {
        guard let current = things.first(where: { $0.id == id }) else { return false }
        let currentMeta = deadlineMeta(for: current)
        var copy = current
        var copyMeta = currentMeta
        change(&copy, &copyMeta)
        guard copy != current || copyMeta?.reconciled(with: copy) != currentMeta else { return false }
        // The change itself is worked out under the lock, from the thing and its sidecar entry as they stand then:
        // the command line or an agent may have moved the deadline since this window last read them.
        var normalizedMeta: DeadlineMeta?
        var metaChanged = false
        var changed = false
        let saved = apply(beforeWrite: { [store] in
            if metaChanged { try store.deadlineWrite(normalizedMeta, for: id)() }
        }, { file in
            let onDisk: DeadlineMeta?
            if let all = try? store.loadDeadlinesLocked() { onDisk = all[id] } else { onDisk = deadlines[id] }
            file.update(id) { thing in
                let previous = thing
                var meta = onDisk?.reconciled(with: thing)
                change(&thing, &meta)
                normalizedMeta = meta?.reconciled(with: thing)
                metaChanged = normalizedMeta != onDisk
                changed = thing != previous || metaChanged
            }
        }, notify: false)
        guard saved else { return false }
        if metaChanged {
            deadlines[id] = normalizedMeta
            lastDeadlinesStamp = FileStamp.of(store.deadlinesURL)
        }
        if changed { onSeaChanged() }
        return changed
    }

    func setSurfaced(_ up: Bool, for id: UUID) {
        moveWithSurfaceCueWithDeadline(id) { thing, meta in
            if up {
                Sea.surface(&thing)
            } else if Sea.canSink(thing, meta: meta) {
                Sea.letSink(&thing, meta: &meta)
            }
        }
    }

    /// Compare the two states inside the locked update, where another writer's changes are visible.
    func moveWithSurfaceCue(_ id: UUID, playCue: Bool = true, change: (inout Thing) -> Void) {
        moveWithSurfaceCueWithDeadline(id, playCue: playCue) { thing, _ in change(&thing) }
    }

    func moveWithSurfaceCueWithDeadline(_ id: UUID, playCue: Bool = true, change: (inout Thing, inout DeadlineMeta?) -> Void) {
        let now = Date()
        var cue: SoundEffects.Cue?
        let saved = updateWithDeadline(id) { thing, meta in
            let wasUp = Sea.isUp(thing, meta: meta, now: now)
            change(&thing, &meta)
            let up = Sea.isUp(thing, meta: meta, now: now)
            cue = up == wasUp ? nil : (up ? .lift : .sink)
        }
        if saved, playCue, let cue { SoundEffects.shared.play(cue) }
    }

    func finishBuoyancyEdit(_ id: UUID, wasUp: Bool) {
        let saved = flushPendingWrites()
        if saved, faderEditID == id, let cue = faderCue { SoundEffects.shared.play(cue) }
        faderEditID = nil
        faderCue = nil
    }

    func updateFader(_ id: UUID, _ change: (inout Thing) -> Void) {
        if faderEditID != id { faderEditID = id; faderCue = nil }
        updateDebounced(id, change)
    }

    /// Update in-memory state immediately for typing/fader dragging, debouncing the disk write.
    func updateDebounced(_ id: UUID, _ change: (inout Thing) -> Void) {
        guard let idx = things.firstIndex(where: { $0.id == id }) else { return }
        let current = things[idx]
        var copy = current; change(&copy)
        guard copy != current else { return }
        pendingPatches[id, default: PendingPatch()].recordDiff(from: current, to: copy)
        things[idx] = copy
        writeSoon?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushPendingWrites() }
        writeSoon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func refreshBuoyStacks() {
        let stamp = FileStamp.of(store.buoyStacksURL)
        defer { lastStacksStamp = stamp }
        do {
            let stacks = try store.readBuoyStacks()
            if buoyStacks != stacks { buoyStacks = stacks }
        } catch {
            buoyStacks = []
            problem = "Couldn't read buoy stacks. Check \(store.buoyStacksURL.path)."
        }
    }

    func stackDrag(_ stack: BuoyStack) -> BuoyStackDrag? {
        guard let top = things.first(where: { $0.id == stack.top }),
              let bottom = things.first(where: { $0.id == stack.bottom }),
              stack.surfaced(top, bottom, topMeta: deadlineMeta(for: top), bottomMeta: deadlineMeta(for: bottom), now: .now) else { return nil }
        return BuoyStackDrag(stack: stack, top: top, bottom: bottom)
    }

    @discardableResult
    private func changeStack(_ body: () throws -> Void) -> Bool {
        flushPendingWrites()
        guard !readOnly else { return false }
        do {
            try body()
            reload()
            return true
        } catch BuoyStackError.changed {
            reload()
            problem = "The buoys changed before the drop. Try again."
        } catch {
            problem = "Couldn't save the buoy stack."
        }
        return false
    }

    func linkBuoys(top: Thing, bottom: Thing) -> Bool {
        changeStack { try store.linkBuoys(top: top, bottom: bottom) }
    }

    func peelBuoy(_ drag: BuoyStackDrag) -> Bool {
        changeStack { try store.peelBuoy(drag) }
    }

    func settleBuoyStack(_ drag: BuoyStackDrag) -> Bool {
        var receipt: BuoyStackSettlement?
        guard changeStack({ receipt = try store.settleBuoyStack(drag) }), let receipt else { return false }
        if let selectedID, drag.stack.members.contains(selectedID) { self.selectedID = nil }
        showUndo(LastGone(thing: drag.bottom, how: .settled, stack: receipt, rider: drag.top))
        if popupVisible || windowVisible { SoundEffects.shared.play(.settle) }
        NotificationCenter.default.post(name: Tips.didSettle, object: nil)
        return true
    }

    func remove(_ id: UUID, how: Gone.How) {
        guard things.contains(where: { $0.id == id }) else { return }
        var removed: Thing?
        guard apply({ removed = $0.remove(id, how: how) }), let thing = removed else { return }
        if selectedID == id { selectedID = nil }
        // A delayed removal can finish after the popup has closed.
        if popupVisible || windowVisible {
            SoundEffects.shared.play(how == .settled ? .settle : .drift)
        }
        if how == .settled { NotificationCenter.default.post(name: Tips.didSettle, object: nil) }
        showUndo(LastGone(thing: thing, how: how))
    }

    private func showUndo(_ action: LastGone) {
        lastGone = action
        clearGone?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lastGone = nil }
        clearGone = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    func undo() {
        guard let last = lastGone else { return }
        if let stack = last.stack {
            let saved = changeStack {
                try store.undoBuoyStack(stack)
                for id in stack.stack.members { arrivals[id] = Arrival(external: false) }
            }
            if saved {
                lastGone = nil
                clearGone?.cancel()
                clearGone = nil
                SoundEffects.shared.play(.restore)
            }
        } else {
            restore(last.thing.id)
        }
    }

    /// From Recently settled: it comes back on the surface, released by the submarine.
    func restore(_ id: UUID) {
        // Reconcile a removed partner before a single restore can make the pair live again.
        refreshBuoyStacks()
        let previousArrival = arrivals[id]
        var restored = false
        let saved = apply { file in
            restored = file.restore(id) != nil
            if restored { arrivals[id] = Arrival(external: false) }
        }
        guard saved && restored else {
            if restored { arrivals[id] = previousArrival }
            return
        }
        if lastGone?.thing.id == id {
            lastGone = nil
            clearGone?.cancel()
            clearGone = nil
        }
        SoundEffects.shared.play(.restore)
    }

    func deleteForever(_ id: UUID) { apply { $0.deleteForever(id) } }
    func emptyRecentlySettled() { apply { $0.gone.removeAll() } }

    /// Calendar bookkeeping: remember which event mirrors which thing ("" clears) and forget removed gone event IDs.
    /// Does not fire onSeaChanged so calendar sync never triggers itself.
    func recordCalendarEvents(_ ids: [UUID: String], clearedGone: Set<UUID> = []) {
        apply({ file in
            for (id, event) in ids { file.update(id) { $0.calendarEventID = event.isEmpty ? nil : event } }
            for i in file.gone.indices where clearedGone.contains(file.gone[i].id) {
                file.gone[i].thing.calendarEventID = nil
            }
        }, notify: false)
    }

    /// Settle from a button: the visible sea plays the bird; with no sea on screen it just goes.
    func requestSettle(_ id: UUID) {
        if !pendingSettles.contains(id) { pendingSettles.append(id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, let idx = self.pendingSettles.firstIndex(of: id) else { return }
            self.pendingSettles.remove(at: idx)
            self.remove(id, how: .settled)
        }
    }

    /// Let drift from a button: the visible sea plays the drift-out animation; with no sea on screen it just goes.
    func requestDrift(_ id: UUID) {
        if !pendingDrifts.contains(id) { pendingDrifts.append(id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, let idx = self.pendingDrifts.firstIndex(of: id) else { return }
            self.pendingDrifts.remove(at: idx)
            self.remove(id, how: .drifted)
        }
    }
}

// MARK: - The sea view (SpriteKit inside SwiftUI)

struct SeaSpriteView: NSViewRepresentable {
    let mode: SeaScene.Mode
    @ObservedObject var model: SeaModel
    var paused: Bool = false
    var hidden: Bool = false

    func makeNSView(context: Context) -> SeaView {
        let view = SeaView()
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 60
        view.allowsTransparency = false
        view.isPaused = paused
        view.isHidden = hidden
        let size = mode == .popup ? SeaScene.popupSize : CGSize(width: 600, height: 560)
        view.presentScene(SeaScene(mode: mode, model: model, size: size))
        return view
    }
    static func dismantleNSView(_ view: SeaView, coordinator: ()) {
        (view.scene as? SeaScene)?.setOutingVisibility(false)
    }

    func updateNSView(_ view: SeaView, context: Context) {
        if paused || hidden { (view.scene as? SeaScene)?.setOutingVisibility(false) }
        if view.isPaused != paused { view.isPaused = paused }
        if view.isHidden != hidden { view.isHidden = hidden }
    }
}

// MARK: - Palette and small instruments

enum Ink {
    static let sidebar = Color(red: 0.036, green: 0.078, blue: 0.118)            // #09141E deep hull navy
    static let sidebarDeep = Color(red: 0.024, green: 0.056, blue: 0.090)        // subtle keel depth gradient
    static let hull = Color(red: 0.050, green: 0.102, blue: 0.148)               // #0D1A26 deep hull navy
    static let hullDeep = Color(red: 0.034, green: 0.074, blue: 0.114)
    static let glass = Color(red: 0.036, green: 0.080, blue: 0.120).opacity(0.96)
    static let teal = Color(red: 0.361, green: 0.722, blue: 0.698)               // #5CB8B2 sea-glass teal
    static let brass = Color(red: 0.910, green: 0.702, blue: 0.302)              // #E8B34D warm hull brass
    static let bloom = Color(red: 0.73, green: 0.58, blue: 0.97)
    static let seafoam = Color(red: 0.42, green: 0.83, blue: 0.72)
    static let coral = Color(red: 0.88, green: 0.36, blue: 0.24)                 // maritime buoy signal vermilion
    static let deepIndigo = Color(red: 0.045, green: 0.075, blue: 0.195)         // Still Deep midnight indigo
    static let ivory = Color(red: 0.975, green: 0.953, blue: 0.902)
    static let hairline = Color(red: 1.0, green: 0.957, blue: 0.878).opacity(0.11)
    static let specularRim = Color(red: 1.0, green: 0.965, blue: 0.895).opacity(0.18)
    static let card = Color(red: 1.0, green: 0.957, blue: 0.878).opacity(0.045)
    static let inset = Color(red: 0.018, green: 0.046, blue: 0.078).opacity(0.60)
    static let dim = Color(red: 0.96, green: 0.93, blue: 0.88).opacity(0.62)
    static let buttonText = Color(red: 0.04, green: 0.08, blue: 0.12)

    static let sidebarFill = LinearGradient(colors: [sidebar, sidebarDeep], startPoint: .top, endPoint: .bottom)
    static let hullFill = LinearGradient(colors: [hull, hullDeep], startPoint: .top, endPoint: .bottom)

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func sourceColor(_ source: String) -> Color {
        let s = source.lowercased()
        if s.contains("claude") { return Color(red: 0.85, green: 0.43, blue: 0.31) }   // warm terracotta
        if s.contains("codex") { return seafoam }                                    // seafoam
        return brass                                                                 // command line / default
    }
}

/// Tiny custom tapered buoy and bioluminescent creature marks matching `Emblem` and the sea artwork.
struct KindMark: View {
    let kind: Kind
    let color: Color
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w / 2
            if kind == .task {
                // Tapered maritime spar/bell buoy silhouette
                var mast = Path()
                mast.move(to: CGPoint(x: cx - 1.5, y: h * 0.46))
                mast.addLine(to: CGPoint(x: cx - 0.85, y: h * 0.18))
                mast.addLine(to: CGPoint(x: cx + 0.85, y: h * 0.18))
                mast.addLine(to: CGPoint(x: cx + 1.5, y: h * 0.46))
                ctx.stroke(mast, with: .color(color), lineWidth: 1.0)
                // Top brass lantern finial
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.35, y: h * 0.04, width: 2.7, height: 2.3)), with: .color(color))
                // Tapered chamfered float hull
                var hull = Path()
                hull.move(to: CGPoint(x: cx - 2.6, y: h * 0.46))
                hull.addLine(to: CGPoint(x: cx + 2.6, y: h * 0.46))
                hull.addLine(to: CGPoint(x: cx + 3.9, y: h * 0.72))
                hull.addLine(to: CGPoint(x: cx + 2.3, y: h * 0.92))
                hull.addLine(to: CGPoint(x: cx - 2.3, y: h * 0.92))
                hull.addLine(to: CGPoint(x: cx - 3.9, y: h * 0.72))
                hull.closeSubpath()
                ctx.fill(hull, with: .color(color.opacity(0.24)))
                ctx.stroke(hull, with: .color(color), lineWidth: 1.1)
                // Horizontal maritime signal band
                var band = Path()
                band.move(to: CGPoint(x: cx - 3.3, y: h * 0.69))
                band.addLine(to: CGPoint(x: cx + 3.3, y: h * 0.69))
                ctx.stroke(band, with: .color(color), lineWidth: 1.3)
            } else {
                // Bioluminescent sea-angel creature mark
                var body = Path()
                body.move(to: CGPoint(x: cx, y: h * 0.08))
                body.addQuadCurve(to: CGPoint(x: cx + 2.4, y: h * 0.46), control: CGPoint(x: cx + 2.5, y: h * 0.18))
                body.addQuadCurve(to: CGPoint(x: cx, y: h * 0.92), control: CGPoint(x: cx + 1.9, y: h * 0.78))
                body.addQuadCurve(to: CGPoint(x: cx - 2.4, y: h * 0.46), control: CGPoint(x: cx - 1.9, y: h * 0.78))
                body.addQuadCurve(to: CGPoint(x: cx, y: h * 0.08), control: CGPoint(x: cx - 2.5, y: h * 0.18))
                body.closeSubpath()
                ctx.fill(body, with: .color(color))
                // Translucent side wings
                var wingL = Path()
                wingL.move(to: CGPoint(x: cx - 1.6, y: h * 0.36))
                wingL.addQuadCurve(to: CGPoint(x: cx - 4.7, y: h * 0.56), control: CGPoint(x: cx - 4.4, y: h * 0.24))
                wingL.addQuadCurve(to: CGPoint(x: cx - 1.5, y: h * 0.62), control: CGPoint(x: cx - 3.6, y: h * 0.68))
                wingL.closeSubpath()
                ctx.fill(wingL, with: .color(color.opacity(0.68)))
                var wingR = Path()
                wingR.move(to: CGPoint(x: cx + 1.6, y: h * 0.36))
                wingR.addQuadCurve(to: CGPoint(x: cx + 4.7, y: h * 0.56), control: CGPoint(x: cx + 4.4, y: h * 0.24))
                wingR.addQuadCurve(to: CGPoint(x: cx + 1.5, y: h * 0.62), control: CGPoint(x: cx + 3.6, y: h * 0.68))
                wingR.closeSubpath()
                ctx.fill(wingR, with: .color(color.opacity(0.68)))
            }
        }
        .frame(width: 11, height: 11)
    }
}

/// Task | Creature as one joined switch inside the capture rail: both words always showing, the chosen one filled
/// in its own colour, the fill sliding between them.
struct RailKindSwitch: View {
    @Binding var kind: Kind
    @Namespace private var fill
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Kind.allCases) { k in
                let active = kind == k
                Button { withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) { kind = k } } label: {
                    HStack(spacing: 4) {
                        KindMark(kind: k, color: active ? Ink.buttonText : Ink.dim)
                        Text(k.label).font(Ink.rounded(11.5, .semibold)).lineLimit(1).fixedSize()
                    }
                    .foregroundStyle(active ? Ink.buttonText : Ink.ivory.opacity(0.62))
                    .padding(.horizontal, 8).frame(height: 24)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 6).fill(k == .task ? Ink.brass : Ink.bloom)
                                .matchedGeometryEffect(id: "kind", in: fill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .help("Tasks are things to do. Creatures are ideas.")
    }
}

/// A small explanation that appears just below something after a brief hover, in the sea's own style. Quicker and
/// easier to read than a system tooltip, for the words that name a state (Float, Still Deep, Buoyancy…).
/// The hovered view only reports where it is; the window draws the bubble once, on top of everything (see
/// `HintLayer`), so nothing later in a stack can cover it and no scroll view can clip it.
struct HintModifier: ViewModifier {
    let text: String
    /// An optional coloured heading above the text (the Buoyancy bar names the band it's over).
    var title: String? = nil
    var titleColor: Color? = nil
    var suppressed: Bool = false
    var aboveClearance: CGFloat = 6
    @State private var hovering = false
    @State private var shown = false
    @State private var isSuppressed = false
    @State private var showWork: DispatchWorkItem?
    @State private var exitWork: DispatchWorkItem?
    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                if inside {
                    exitWork?.cancel()
                    exitWork = nil
                    guard !isSuppressed, !shown else { return }
                    showWork?.cancel()
                    let work = DispatchWorkItem {
                        guard hovering, !isSuppressed else { return }
                        withAnimation(.easeOut(duration: 0.14)) { shown = true }
                    }
                    showWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
                } else {
                    showWork?.cancel()
                    showWork = nil
                    guard shown else { return }
                    exitWork?.cancel()
                    let work = DispatchWorkItem {
                        guard !hovering else { return }
                        withAnimation(.easeIn(duration: 0.1)) { shown = false }
                    }
                    exitWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
                }
            }
            .onAppear { isSuppressed = suppressed }
            .onChange(of: suppressed) { _, nowSuppressed in
                isSuppressed = nowSuppressed
                if nowSuppressed {
                    showWork?.cancel(); showWork = nil
                    exitWork?.cancel(); exitWork = nil
                    if shown { withAnimation(.easeIn(duration: 0.08)) { shown = false } }
                }
            }
            .simultaneousGesture(TapGesture().onEnded {
                showWork?.cancel(); showWork = nil
                exitWork?.cancel(); exitWork = nil
                if shown { shown = false }
            })
            .onDisappear {
                showWork?.cancel(); showWork = nil
                exitWork?.cancel(); exitWork = nil
                hovering = false
                shown = false
            }
            .anchorPreference(key: HintKey.self, value: .bounds) {
                shown && !suppressed ? [HintKey.Item(text: text, title: title, titleColor: titleColor, bounds: $0, aboveClearance: aboveClearance)] : []
            }
            .accessibilityHint(title.map { "\($0). \(text)" } ?? text)
    }
}

struct HintKey: PreferenceKey {
    struct Item { let text: String; var title: String? = nil; var titleColor: Color? = nil; let bounds: Anchor<CGRect>; let aboveClearance: CGFloat }
    static let defaultValue: [Item] = []
    static func reduce(value: inout [Item], nextValue: () -> [Item]) { value += nextValue() }
}

/// Draws the hovered hint, if any, just below its view (or above it near the bottom), kept inside the window.
struct HintLayer: ViewModifier {
    private let width: CGFloat = 220
    func body(content: Content) -> some View {
        content.overlayPreferenceValue(HintKey.self) { items in
            GeometryReader { box in
                if let item = items.last {
                    let r = box[item.bounds]
                    let bubbleW = min(width + 20, max(120, box.size.width - 24))
                    let innerW = max(100, bubbleW - 20)
                    let x = min(max(12, r.minX), max(12, box.size.width - bubbleW - 12))
                    let below = r.maxY + 76 < box.size.height
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = item.title {
                            Text(title)
                                .font(Ink.rounded(11, .semibold)).foregroundStyle(item.titleColor ?? Ink.ivory)
                                .lineLimit(1)
                        }
                        Text(item.text)
                            .font(Ink.rounded(11, .medium)).foregroundStyle(Ink.ivory)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                        .frame(width: innerW, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Ink.glass, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.brass.opacity(0.28), lineWidth: 0.8))
                        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                        .frame(width: bubbleW, height: below ? nil : max(0, r.minY - item.aboveClearance), alignment: .bottomLeading)
                        .offset(x: x, y: below ? r.maxY + 6 : 0)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

extension View {
    func hint(_ text: String, title: String? = nil, titleColor: Color? = nil, suppressed: Bool = false, aboveClearance: CGFloat = 6) -> some View {
        modifier(HintModifier(text: text, title: title, titleColor: titleColor, suppressed: suppressed, aboveClearance: aboveClearance))
    }
}

/// Buoyancy: one continuous control, the sea laid on its side. The left quarter is the Still Deep (no return date), then up to the right
/// the shallows (back tomorrow), and past the waterline notch is the surface (now). No numbers: the depth gauge
/// beside it says when. The thumb is a little float that swells as buoyancy rises.
struct BuoyancyFader: View {
    @Binding var buoyancy: Double
    @Binding var surfaced: Bool
    /// nil fills the space it's given.
    var width: CGFloat? = 132
    var allowSink: Bool = true
    var hasDeadline: Bool = false
    /// Optional deadline metadata so live hover/drag readouts mirror timed/date-only auto lead accurately.
    var deadline: Date? = nil
    var hasTime: Bool = false
    var created: Date = .now
    /// True when the user chose an explicit surfacing lead time instead of Auto.
    var manualLead: Bool = false
    /// Ideas get one more step just above the Still Deep: the Floater band.
    var showFloater: Bool = false
    /// Vertical clearance for a hint drawn above the fader; it has to clear the short label riding above the track.
    var hintAboveClearance: CGFloat = 18
    var onInspect: ((String?, Color?) -> Void)? = nil
    var onPlacementEnded: ((Bool) -> Void)? = nil
    private let waterShare: CGFloat = 0.80
    @State private var dragBand: Int? = nil
    @State private var isDragging = false
    @State private var hoverX: CGFloat? = nil
    /// Where the pointer is while dragging (it can run past the thumb's clamp); the short label follows it.
    @State private var dragX: CGFloat? = nil
    /// Where the pointer last was on the track (and the track's length then). The band is worked out from it on every
    /// render, so it follows a deadline typed while the pointer rests; it's kept after the pointer leaves, so the hint
    /// holds its words through its short exit fade instead of flicking back to the general copy.
    @State private var lastPointer: (x: CGFloat, water: CGFloat)? = nil
    private var currentBand: Band? { lastPointer.map { band(atX: $0.x, water: $0.water) } }
    /// For a creature with no date, the deep end of the track is two real sections you can aim at: the Still Deep,
    /// then the Floaters, each given its own share of the track. Everything else maps buoyancy straight along it.
    private var sections: Bool { showFloater && !hasDeadline }
    private static let stillEnd = 0.15, floaterEnd = 0.32
    static let stillTextTint = Color(red: 0.64, green: 0.78, blue: 0.96)
    private func track(_ b: Double) -> Double {
        guard sections else { return b }
        let f = Sea.floaterBuoyancy, t = Sea.thermoclineBuoyancy
        if b <= f { return b / f * Self.stillEnd }
        if b <= t { return Self.stillEnd + (b - f) / (t - f) * (Self.floaterEnd - Self.stillEnd) }
        return Self.floaterEnd + (b - t) / (1 - t) * (1 - Self.floaterEnd)
    }
    private func buoyancy(atTrack p: Double) -> Double {
        guard sections else { return p }
        let f = Sea.floaterBuoyancy, t = Sea.thermoclineBuoyancy
        if p <= Self.stillEnd { return p / Self.stillEnd * f }
        if p <= Self.floaterEnd { return f + 0.0001 + (p - Self.stillEnd) / (Self.floaterEnd - Self.stillEnd) * (t - f - 0.0001) }
        return t + (p - Self.floaterEnd) / (1 - Self.floaterEnd) * (1 - t)
    }
    /// What a spot on the track means. `short` rides above the track with the pointer, `name` and `detail`
    /// fill the hint below, and `readout` is the one-line form a parent can show beside the "Buoyancy" heading.
    struct Band: Equatable {
        let short: String
        let name: String
        let detail: String
        let color: Color
        var compact: String? = nil
        var readout: String { compact ?? name }
    }
    private func band(atX x: CGFloat, water: CGFloat) -> Band {
        if !allowSink { return Band(short: "Now", name: "Surface", detail: "Due now, so it stays up.", color: Ink.brass, compact: "Surface · due now") }
        if x > water + 3 { return Band(short: "Now", name: "Surface", detail: "Stays up on the water right now.", color: Ink.brass, compact: "Surface · now") }
        let p = Double(min(1, max(0, (x - 4) / max(1, water - 8))))
        let b = buoyancy(atTrack: p)
        if hasDeadline {
            if manualLead {
                return Band(short: "Manual", name: "Manual lead", detail: "Surfaces at the time you set.", color: Ink.dim)
            }
            if hasTime, let due = deadline {
                var sample = Thing(title: "")
                sample.due = due
                sample.buoyancy = b
                sample.created = created
                let meta = DeadlineMeta(due: due, hasTime: true, leadMinutes: nil)
                let mins = Sea.autoLeadMinutes(sample, meta: meta)
                if mins == 0 { return Band(short: "Due", name: "At deadline", detail: "Surfaces right at its deadline.", color: Ink.teal) }
                let lead = Say.gauge(Double(mins) / 1440)
                return Band(short: lead, name: "Early lead", detail: "Surfaces \(Say.lead(mins, hasTime: true)) before its deadline.", color: Ink.teal,
                            compact: "Surfaces \(Say.lead(mins, hasTime: true)) early")
            }
            let d = Int((14 * pow(b, 1.8)).rounded())
            if d == 0 { return Band(short: "Due", name: "On the day", detail: "Surfaces the morning it's due.", color: Ink.teal) }
            return Band(short: "\(d)d", name: "Early lead", detail: d == 1 ? "Surfaces the day before it's due." : "Surfaces \(d) days before it's due.", color: Ink.teal,
                    compact: "Surfaces \(d)d early")
        }
        if b <= Sea.thermoclineBuoyancy {
            if showFloater && b > Sea.floaterBuoyancy {
                return Band(short: "Float", name: "Floater", detail: "A curious drifter, wanders up for a look.", color: Ink.bloom)
            }
            return Band(short: "Still", name: "Still Deep", detail: "The deep abyss, stays still till you fetch it.", color: Self.stillTextTint)
        }
        let days = min(Sea.thermoclineDays - 0.01, Sea.riseDays(buoyancy: b))
        return Band(short: Say.gauge(days), name: Sea.zone(days: days).rawValue,
                    detail: "Rises back to the surface \(Say.span(days)).", color: Ink.teal,
                    compact: "\(Sea.zone(days: days).rawValue) · \(Say.span(days))")
    }
    private var hintCopy: String {
        if !allowSink { return "Due now, so it stays up." }
        if hasDeadline {
            return manualLead
                ? "Manual surfacing time set. Drag past the line to float now."
                : "Further right surfaces earlier. Drag past the line to float now."
        }
        return showFloater
            ? "Far left: the Still Deep. Violet: curious floaters. Past the brass tick it comes back, sooner further right."
            : "Left of the brass tick: the Still Deep. Further right comes back sooner."
    }
    @State private var dragOnSurface: Bool? = nil
    @State private var dragInStill: Bool? = nil
    @State private var startedOnSurface: Bool? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, water = w * waterShare, mid = geo.size.height / 2
            let thermoX = 4 + CGFloat(track(Sea.thermoclineBuoyancy)) * (water - 8)
            let inStill = !hasDeadline && !surfaced && buoyancy <= Sea.thermoclineBuoyancy
            let inFloater = sections && inStill && buoyancy > Sea.floaterBuoyancy
            let thumb: CGFloat = surfaced ? 14.5 : (9.5 + CGFloat(buoyancy) * 6.5)
            let pocketCenter = water + (w - water) / 2 + 1.5
            let x = surfaced ? pocketCenter : (4 + CGFloat(track(buoyancy)) * (water - 8))
            ZStack(alignment: .topLeading) {
                // Track: for undated items shows Still Deep indigo (0..0.25) -> thermocline -> Rising Water teal;
                // for dated items shows smooth lead-time gradient without a timeless threshold.
                Capsule()
                    .fill(LinearGradient(stops: hasDeadline ? [
                        .init(color: Color(red: 0.045, green: 0.145, blue: 0.275), location: 0.0),
                        .init(color: Color(red: 0.085, green: 0.345, blue: 0.465), location: 0.55),
                        .init(color: Ink.teal, location: 1.0)
                    ] : sections ? [
                        // Still Deep indigo | Floater violet | thermocline | rising water
                        .init(color: Color(red: 0.020, green: 0.036, blue: 0.115), location: 0.0),
                        .init(color: Ink.deepIndigo, location: Self.stillEnd - 0.01),
                        .init(color: Color(red: 0.120, green: 0.085, blue: 0.250), location: Self.stillEnd + 0.01),   // as deep as its neighbours,
                        .init(color: Color(red: 0.175, green: 0.120, blue: 0.335), location: Self.floaterEnd - 0.012), // just violet instead of blue
                        .init(color: Color(red: 0.055, green: 0.215, blue: 0.355), location: Self.floaterEnd + 0.03),
                        .init(color: Color(red: 0.105, green: 0.405, blue: 0.515), location: 0.72),
                        .init(color: Ink.teal, location: 1.0)
                    ] : [
                        .init(color: Color(red: 0.020, green: 0.036, blue: 0.115), location: 0.0),
                        .init(color: Ink.deepIndigo, location: Sea.thermoclineBuoyancy - 0.015),
                        .init(color: Color(red: 0.055, green: 0.215, blue: 0.355), location: Sea.thermoclineBuoyancy + 0.04),
                        .init(color: Color(red: 0.105, green: 0.405, blue: 0.515), location: 0.68),
                        .init(color: Ink.teal, location: 1.0)
                    ], startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.black.opacity(0.38), Ink.hairline], startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
                    .frame(width: water, height: 7).offset(y: mid - 3.5)

                // Where the Still Deep ends and the Floaters begin (undated ideas only)
                if sections {
                    let floatX = 4 + CGFloat(track(Sea.floaterBuoyancy)) * (water - 8)
                    RoundedRectangle(cornerRadius: 0.5)
                        .fill(Ink.bloom.opacity(inFloater ? 0.85 : 0.5))
                        .frame(width: 1.3, height: 11)
                        .offset(x: floatX - 0.65, y: mid - 5.5)
                }
                // Engraved Thermocline tick at buoyancy = 0.25 (undated items only)
                if !hasDeadline {
                    RoundedRectangle(cornerRadius: 0.5)
                        .fill(Ink.brass.opacity(inStill ? 0.78 : 0.46))
                        .frame(width: 1.3, height: 11)
                        .offset(x: thermoX - 0.65, y: mid - 5.5)
                }

                // Waterline brass divider
                RoundedRectangle(cornerRadius: 0.8)
                    .fill(LinearGradient(colors: [Ink.ivory.opacity(0.92), Ink.brass], startPoint: .top, endPoint: .bottom))
                    .frame(width: 1.8, height: 15)
                    .shadow(color: Ink.brass.opacity(surfaced ? 0.55 : 0.18), radius: 2)
                    .offset(x: water + 1, y: mid - 7.5)

                // Surface pocket (subtle resting sun icon when submerged; docked beacon thumb sits cleanly here when surfaced)
                let hoveringSurface = !isDragging && (hoverX.map { $0 > water + 3 } ?? false)
                Image(systemName: "sun.max.fill").font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Ink.brass.opacity(surfaced ? 0.24 : (hoveringSurface ? 0.85 : 0.48)))
                    .frame(width: w - water - 3, height: geo.size.height)
                    .offset(x: water + 3)

                // Subtle inspection tick along the water track while hovering
                if !isDragging, let hx = hoverX, hx <= water + 3, allowSink {
                    let clampedX = min(max(4, hx), water - 4)
                    RoundedRectangle(cornerRadius: 0.5)
                        .fill(Ink.ivory.opacity(0.52))
                        .frame(width: 1.2, height: 11)
                        .offset(x: clampedX - 0.6, y: mid - 5.5)
                        .allowsHitTesting(false)
                }

                // Tactile float thumb (always visible; docks smoothly onto the surface pocket with warm brass/vermilion rim)
                ZStack {
                    Circle()
                        .fill(RadialGradient(
                            colors: surfaced
                                ? [Ink.ivory, Ink.brass]
                                : (inFloater
                                    ? [Color(red: 0.80, green: 0.76, blue: 0.96), Color(red: 0.36, green: 0.29, blue: 0.62)]
                                    : inStill
                                    ? [Color(red: 0.76, green: 0.86, blue: 0.98), Color(red: 0.26, green: 0.44, blue: 0.68)]
                                    : [Ink.ivory, Ink.teal]),
                            center: UnitPoint(x: 0.65, y: 0.30),
                            startRadius: 0,
                            endRadius: thumb * 0.75
                        ))
                        .overlay(
                            Ellipse()
                                .stroke(surfaced ? Ink.coral.opacity(0.88) : Color(red: 0.10, green: 0.30, blue: 0.40).opacity(0.68), lineWidth: 1.25)
                                .frame(height: thumb * 0.28)
                        )
                        .overlay(Circle().stroke(Ink.ivory.opacity(surfaced ? 0.75 : 0.48), lineWidth: 0.8))
                        .shadow(color: (surfaced ? Ink.brass : Ink.teal).opacity(surfaced ? 0.62 : 0.50), radius: surfaced ? 4.5 : 3.2)
                    if surfaced {
                        Circle()
                            .fill(Ink.ivory)
                            .frame(width: 3.2, height: 3.2)
                            .offset(y: -thumb * 0.22)
                    }
                }
                .frame(width: thumb, height: thumb)
                .offset(x: x - thumb / 2, y: mid - thumb / 2)

                // The pointer's spot in plain words (2d, 3w, Float, Still, Now), riding just above the track with the
                // hover hairline, or with the thumb while dragging. Plain ivory text: no pill, no colour; the hint below names the band.
                if let px = (isDragging ? dragX : hoverX), let label = currentBand?.short {
                    // Same surface threshold as the band itself, so the words and their place never disagree.
                    let along = isDragging ? x : (allowSink && px <= water + 3 ? min(max(4, px), water - 4) : pocketCenter)
                    Text(label)
                        .font(Ink.rounded(10, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Ink.ivory)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 0)   // centred on the hairline or thumb; a few points may overhang the track's ends
                        .offset(x: along, y: -13)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Every part is placed with offsets, which don't size the stack: without this frame the hit area stopped at
            // the end of the track, and the thumb docked in the surface pocket couldn't be grabbed.
            .frame(width: w, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    hoverX = loc.x
                    if !isDragging {
                        let info = band(atX: loc.x, water: water)
                        lastPointer = (loc.x, water)
                        onInspect?(info.readout, info.color)
                    }
                case .ended:
                    hoverX = nil
                    if !isDragging { onInspect?(nil, nil) }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        isDragging = true
                        let info = band(atX: v.location.x, water: water)
                        lastPointer = (v.location.x, water)
                        dragX = v.location.x
                        onInspect?(info.readout, info.color)
                        let prevUp = dragOnSurface ?? surfaced
                        if onPlacementEnded != nil && startedOnSurface == nil {
                            startedOnSurface = prevUp
                        }
                        let up = !allowSink || v.location.x > water + 3
                        dragOnSurface = up
                        if up != prevUp {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            surfaced = up
                        }
                        if !up {
                            let nextB = buoyancy(atTrack: Double(min(1, max(0, (v.location.x - 4) / (water - 8)))))
                            if !hasDeadline {
                                let prevStill = dragInStill ?? (!prevUp && buoyancy <= Sea.thermoclineBuoyancy)
                                let nowStill = nextB <= Sea.thermoclineBuoyancy
                                if prevStill != nowStill {
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                }
                                dragInStill = nowStill
                                if showFloater {
                                    let band = nextB > Sea.floaterBuoyancy ? 1 : 0
                                    if let prev = dragBand, prev != band, nowStill {
                                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                    }
                                    dragBand = band
                                }
                            }
                            buoyancy = nextB
                        } else {
                            dragInStill = false
                            dragBand = nil
                        }
                    }
                    .onEnded { v in
                        isDragging = false
                        dragX = nil
                        // Hover events pause during a drag: pick up where the pointer was let go, not where it last hovered.
                        let inside = v.location.x >= 0 && v.location.x <= w && v.location.y >= 0 && v.location.y <= geo.size.height
                        hoverX = inside ? v.location.x : nil
                        if let startedOnSurface { onPlacementEnded?(startedOnSurface) }
                        startedOnSurface = nil
                        dragOnSurface = nil
                        dragInStill = nil
                        dragBand = nil
                        if let hx = hoverX {
                            let info = band(atX: hx, water: water)
                            lastPointer = (hx, water)
                            onInspect?(info.readout, info.color)
                        } else {
                            onInspect?(nil, nil)
                        }
                    }
            )
            .onDisappear {
                isDragging = false
                dragX = nil
                hoverX = nil
                onInspect?(nil, nil)
            }
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: surfaced)
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: sections)
        }
        .frame(width: width, height: 22)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .hint(currentBand?.detail ?? hintCopy, title: currentBand?.name, titleColor: currentBand?.color,
              suppressed: isDragging, aboveClearance: hintAboveClearance)
    }
}

/// A soft nautical button with a warm 1px top highlight and gentle press.
struct BevelButtonStyle: ButtonStyle {
    var tint: Color = Ink.teal
    var enabled = true
    var height: CGFloat = 30
    var capsule = false
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        let corner: CGFloat = capsule ? height / 2 : 8
        configuration.label
            .font(Ink.rounded(12, .semibold))
            .foregroundStyle(enabled ? Ink.buttonText : Ink.dim)
            .padding(.horizontal, 12).frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: corner)
                    .fill(enabled ? tint : Ink.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Ink.ivory.opacity(enabled ? 0.42 : 0.12),
                                        Color.clear,
                                        Color.black.opacity(enabled ? 0.12 : 0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: .black.opacity(enabled ? (pressed ? 0.16 : 0.32) : 0),
                            radius: pressed ? 1.5 : 4,
                            y: pressed ? 0.5 : 2)
            )
            .scaleEffect(pressed ? 0.98 : 1)
            .offset(y: pressed ? 1.5 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.78), value: pressed)
    }
}

/// Quiet secondary action button with a subtle tinted fill & border (used for Discard beside primary Settle).
struct QuietActionButtonStyle: ButtonStyle {
    var tint: Color = Ink.coral
    var height: CGFloat = 30
    func makeBody(configuration: Configuration) -> some View {
        QuietActionButtonBody(configuration: configuration, tint: tint, height: height)
    }
    private struct QuietActionButtonBody: View {
        let configuration: Configuration
        let tint: Color
        let height: CGFloat
        @State private var hovering = false
        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(Ink.rounded(12, .medium))
                .foregroundStyle(hovering || pressed ? Color(red: 0.98, green: 0.66, blue: 0.56) : Ink.ivory.opacity(0.76))
                .padding(.horizontal, 11).frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(tint.opacity(pressed ? 0.22 : (hovering ? 0.14 : 0.06)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(tint.opacity(pressed ? 0.48 : (hovering ? 0.36 : 0.18)), lineWidth: 1)
                        )
                )
                .scaleEffect(pressed ? 0.98 : 1)
                .offset(y: pressed ? 1 : 0)
                .animation(.spring(response: 0.18, dampingFraction: 0.8), value: pressed)
                .animation(.easeOut(duration: 0.14), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - The capture panel that rises out of the submarine's hatch

struct CapturePanel: View {
    /// Concentric corners: each corner's outer radius = its corner control's radius + panel padding
    /// (8 + 8 = 16 for the rounded controls; 16 + 8 = 24 around the 32pt circular bathometer gauge).
    private static let panelPadding: CGFloat = 14
    /// Fits the popup (400pt) with 12pt to spare each side; `HatchAnchored` positions it by this width.
    static let width: CGFloat = 376
    private static let controlRadius: CGFloat = 8
    private static let outerRadius: CGFloat = controlRadius + panelPadding
    private static let gaugeDiameter: CGFloat = 28
    private static let trayPadding: CGFloat = 4
    fileprivate static let chipRadius: CGFloat = controlRadius - trayPadding
    private static var panelShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: outerRadius,
            bottomLeadingRadius: outerRadius,
            bottomTrailingRadius: outerRadius,
            topTrailingRadius: outerRadius,
            style: .circular
        )
    }

    @ObservedObject var model: SeaModel
    let mode: SeaScene.Mode
    @State private var text = ""
    @State private var kind: Kind = .task
    @State private var buoyancy = 0.6
    @State private var keepUp = true          // a plain task lands on the surface; ideas and dated tasks sink
    @State private var touched = false        // once the person moves the fader, defaults stop changing under them
    @State private var due: Date?
    @State private var hasTime = false
    @State private var earlyDays: Int?
    @State private var leadMinutes: Int?
    @State private var calendarMonth = Date()
    @State private var dateText = ""
    @State private var dateBad = false
    @State private var showQuickPicks = false
    @State private var showTimePicks = false
    private enum Field { case title, description, date }
    @FocusState private var focusedField: Field?
    private var dateFocused: Bool { focusedField == .date }
    /// The one-line description, typed on the line under the title.
    @State private var detail = ""
    /// Parsed once per edit, not on every property read (parsing builds dates).
    @State private var parsed = Capture.parse("")
    @State private var inlineDue: Capture.InlineDue?
    /// One identity for the draft while it's being typed, so it only counts as changed when something real changes.
    @State private var draftID = UUID()
    @State private var draftStamp = Date()
    private var showCalendar: Bool {
        get { model.captureCalendarOpen }
        nonmutating set { model.captureCalendarOpen = newValue }
    }
    private var effectiveKind: Kind { parsed.kind ?? kind }
    private var invalidDate: Bool { dateBad || (inlineDue != nil && parsed.due == nil) }
    private var effectiveDue: Date? { invalidDate ? nil : (parsed.due ?? due) }
    private var effectiveHasTime: Bool {
        guard !invalidDate else { return false }
        if parsed.due != nil { return parsed.hasTime }
        return due != nil && hasTime
    }
    private var effectivePinned: Bool { keepUp || parsed.pinned }
    private var effectiveMeta: DeadlineMeta? {
        guard let due = effectiveDue, effectiveHasTime else { return nil }
        return DeadlineMeta(due: due, hasTime: true, leadMinutes: leadMinutes)
    }
    private var thing: Thing {
        var t = Thing(title: parsed.title.isEmpty ? "…" : parsed.title)
        t.id = draftID; t.sunkAt = draftStamp; t.created = draftStamp; t.updated = draftStamp
        t.kind = effectiveKind; t.buoyancy = buoyancy; t.pinned = effectivePinned
        t.due = effectiveDue; t.earlyDays = earlyDays
        return t
    }
    private var up: Bool { Sea.isUp(thing, meta: effectiveMeta) }
    private var canDrop: Bool { !invalidDate && !parsed.title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // What it is on the left, its deadline on the right: type a date or time straight in ("fri 3pm", "dec 4", "in 2h").
            // The rest unfolds only when it matters: quick picks while empty, time presets on request, the month on request,
            // and once there's a deadline, when it should surface.
            HStack(spacing: 8) {
                RailKindSwitch(kind: Binding(get: { effectiveKind }, set: { setKind($0) }))
                    .padding(3)
                    .background(Ink.ivory.opacity(0.045), in: RoundedRectangle(cornerRadius: Self.controlRadius))
                Spacer(minLength: 0)
                dateField
            }
            dateExtras
            Color.clear.frame(height: 12)

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    // Native prompts, not a Text laid under an empty field: the field's own placeholder starts exactly where
                    // typing does, so the caret sits just before it instead of cutting through its first letter.
                    TextField("Drop a task or creature", text: $text,
                              prompt: Text("Drop a task or creature…").foregroundStyle(Ink.dim.opacity(0.75)))
                        .labelsHidden()
                        .textFieldStyle(.plain).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.ivory)
                        .tint(Ink.brass)
                        .focused($focusedField, equals: .title)
                        .frame(height: 24)
                        .onSubmit(drop)
                        .onKeyPress(.escape, action: handleEscapeKey)
                        .onKeyPress(.upArrow) { step(up: true); return .handled }
                        .onKeyPress(.downArrow) { step(up: false); return .handled }
                    TextField("Description", text: $detail,
                              prompt: Text(Capture.isLongTitle(parsed.title) ? "Long title? Keep it short and put the rest here" : "Add a description")
                                .foregroundStyle(Ink.dim.opacity(0.7)))
                        .labelsHidden()
                        .textFieldStyle(.plain).font(.system(size: 12.5)).foregroundStyle(Ink.ivory.opacity(0.78))
                        .tint(Ink.brass)
                        .focused($focusedField, equals: .description)
                        .frame(height: 20)
                        .onSubmit(drop)
                        .onKeyPress(.escape, action: handleEscapeKey)
                }
            }
            HStack(spacing: 8) {
                gauge
                BuoyancyFader(buoyancy: Binding(get: { buoyancy }, set: { buoyancy = $0; touched = true }),
                              surfaced: Binding(get: { up }, set: { setSurfaced($0) }),
                              width: nil,
                              allowSink: Sea.canSink(thing, meta: effectiveMeta),
                              hasDeadline: effectiveDue != nil,
                              deadline: effectiveDue,
                              hasTime: effectiveHasTime,
                              created: draftStamp,
                              manualLead: earlyDays != nil || leadMinutes != nil,
                              showFloater: effectiveKind == .idea)
                Button(up ? "Float" : "Sink", action: drop)
                    .buttonStyle(BevelButtonStyle(tint: up ? Ink.brass : Ink.teal, enabled: canDrop, height: 28))
                    .disabled(!canDrop)
                    .padding(.leading, 6)
            }
            .padding(.top, 16)   // room for the fader's short label riding above the track
            if let problem = model.problem {
                Text(problem).font(Ink.rounded(10, .regular)).foregroundStyle(Ink.coral).padding(.top, 6)
            }
        }
        .padding(Self.panelPadding)
        .frame(width: Self.width)
        .background(
            Self.panelShape
                .fill(Ink.glass)
                .overlay(
                    Self.panelShape
                        .strokeBorder(
                            LinearGradient(
                                colors: [Ink.brass.opacity(0.50), Ink.brass.opacity(0.24), Ink.hairline],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
                .overlay(
                    Self.panelShape
                        .inset(by: 1.2)
                        .strokeBorder(Ink.ivory.opacity(0.08), lineWidth: 0.6)
                )
        )
        .overlay(alignment: .bottom) {
            // Subtle brass hatch-lip collar visually tethering the capture box to the submarine's open hatch
            Capsule()
                .fill(LinearGradient(colors: [Ink.brass.opacity(0.72), Ink.brass.opacity(0.32)], startPoint: .top, endPoint: .bottom))
                .frame(width: 28, height: 3)
                .offset(y: 2)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.50), radius: 16, y: 8)
        .background(CaptureKeyCatcher(handle: captureTabOrder).frame(width: 1, height: 1).allowsHitTesting(false))
        .onAppear {
            if let state = model.captureState {
                text = state.text; detail = state.detail; kind = state.kind; buoyancy = state.buoyancy
                keepUp = state.keepUp; touched = state.touched; due = state.due; hasTime = state.hasTime
                earlyDays = state.earlyDays; leadMinutes = state.leadMinutes
                dateText = state.dateText; dateBad = state.dateBad; inlineDue = state.inlineDue
                draftID = state.draftID; draftStamp = state.draftStamp
                parseTitle()
                focusedField = .title
                publish()
                return
            }
            if let held = model.heldCaptureText { text = held; parseTitle() }
            let d = UserDefaults.standard
            let dueDays = d.integer(forKey: "HoldCaptureDueDays")
            if dueDays > 0 {
                due = Calendar.current.date(byAdding: .day, value: dueDays, to: .now).map { Sea.deadline(on: $0) }
                hasTime = false
                if let due { calendarMonth = due }
                keepUp = false
            }
            if d.bool(forKey: "HoldCaptureCalendar") { showCalendar = true }
            if d.bool(forKey: "HoldCaptureCreature") { kind = .idea; applyDefaults() }
            if !d.bool(forKey: "HoldCaptureNoFocus") { focusedField = .title }
            // The click on the submarine is still being handled when the hatch appears, and the sea keeps focus
            // through it. Ask again once it's done, so typing goes straight into the hatch.
            if focusedField == .title {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: focusTitleOnOpen)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: focusTitleOnOpen)
            }
            draftStamp = .now
            publish()
        }
        .onChange(of: focusedField) { oldField, field in
            if field == .date {
                showQuickPicks = true
                if dateText.isEmpty, let current = effectiveDue {
                    dateText = Say.editableDeadline(current, hasTime: effectiveHasTime)
                }
            } else {
                if oldField == .date {
                    let trimmed = dateText.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty {
                        if let resolved = Capture.deadline(from: trimmed) {
                            setDue(resolved.date, hasTime: resolved.hasTime)
                            calendarMonth = max(.now, resolved.date)
                            dateText = ""
                            dateBad = false
                        } else {
                            dateBad = true
                        }
                    }
                }
                if field != nil {
                    showQuickPicks = false
                    showTimePicks = false
                }
            }
        }
        .onChange(of: text) { parseTitle(); publish() }
        .onChange(of: detail) { if detail.count > Store.descriptionLimit { detail = String(detail.prefix(Store.descriptionLimit)) }; publish() }
        .onChange(of: dateText) { publish() }
        .onChange(of: dateBad) { publish() }
        .onChange(of: hasTime) { publish() }
        .onChange(of: effectiveHasTime) { _, timed in if !timed { leadMinutes = nil } }
        .onChange(of: leadMinutes) { publish() }
        .onChange(of: touched) { publish() }
        .onChange(of: thing) { publish() }
        .onChange(of: thing.kind) { applyDefaults() }
        .onChange(of: thing.due != nil) { applyDefaults() }
        .onKeyPress(.escape, action: handleEscapeKey)
        .onExitCommand { model.escapeCapture(in: mode) }
    }

    private func setKind(_ newKind: Kind) {
        if let inlineKind = parsed.kind, inlineKind != newKind {
            text = Capture.strippingKindToken(text)
        }
        kind = newKind
    }

    private func setDue(_ newDue: Date?, hasTime newHasTime: Bool = false) {
        due = newDue
        hasTime = newDue != nil ? newHasTime : false
        if newDue == nil {
            earlyDays = nil
            leadMinutes = nil
            showTimePicks = false
        } else if !newHasTime {
            leadMinutes = nil
        }
        if parsed.due != nil {
            text = Capture.strippingDueToken(text)
            inlineDue = nil
        } else if let pending = inlineDue, newDue != nil {
            text = Capture.strippingInlineDue(text, inlineDue: pending)
            inlineDue = nil
        }
    }

    private func applyPresetTime(hour: Int?, minute: Int = 0) {
        let cal = Calendar.current
        let now = Date()
        let base = effectiveDue ?? now
        if let hour {
            var timed = Sea.deadline(on: base, hour: hour, minute: minute, calendar: cal)
            if cal.isDate(base, inSameDayAs: now) && timed <= now,
               let tomorrow = cal.date(byAdding: .day, value: 1, to: base) {
                timed = Sea.deadline(on: tomorrow, hour: hour, minute: minute, calendar: cal)
            }
            setDue(timed, hasTime: true)
            calendarMonth = max(now, timed)
        } else {
            let eod = Sea.deadline(on: base, calendar: cal)
            setDue(eod, hasTime: false)
            calendarMonth = max(now, eod)
        }
        dateText = ""; dateBad = false; showQuickPicks = false
    }

    private func setSurfaced(_ newValue: Bool) {
        if !newValue && parsed.pinned {
            text = Capture.strippingPinnedToken(text)
        }
        keepUp = newValue
        touched = true
    }

    private var gauge: some View {
        let days = Sea.daysUntilUp(thing, meta: effectiveMeta)
        return Button { setSurfaced(!effectivePinned) } label: {
            ZStack {
                Circle().fill(Ink.inset)
                // Delicate engraved maritime dial ticks around the bathometer rim
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let rOuter = size.width / 2 - 0.5
                    let rInner = rOuter - 2.2
                    for i in 0..<8 {
                        let a = Double(i) * .pi / 4.0
                        var p = Path()
                        p.move(to: CGPoint(x: c.x + cos(a) * rInner, y: c.y + sin(a) * rInner))
                        p.addLine(to: CGPoint(x: c.x + cos(a) * rOuter, y: c.y + sin(a) * rOuter))
                        ctx.stroke(p, with: .color(Ink.ivory.opacity(i % 2 == 0 ? 0.28 : 0.14)), lineWidth: 0.8)
                    }
                }
                Circle().inset(by: 2.2).stroke(Ink.hairline, lineWidth: 2.6)
                Circle().inset(by: 2.2).trim(from: 0, to: 1 - Sea.depth(days: days))
                    .stroke(up ? Ink.brass : Ink.teal, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(Sea.isFloater(thing) && !up ? "Float" : Say.gauge(days)).font(Ink.mono(8.5, .medium)).lineLimit(1).minimumScaleFactor(0.6).frame(width: Self.gaugeDiameter - 5).foregroundStyle(Sea.isFloater(thing) && !up ? Ink.bloom : Ink.ivory)
            }
            .frame(width: Self.gaugeDiameter, height: Self.gaugeDiameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(up ? "Lands on the surface. Click to sink it." : Sea.isFloater(thing) ? "A curious floater. It wanders up for a look around. Click to keep it on the surface." : days > 3650 ? "Rests in the Still Deep until you bring it up. Click to keep it on the surface." : "Comes back up \(Say.span(days)). Click to keep it on the surface.")
    }

    private var dateConfirmed: Bool { Capture.deadline(from: dateText) != nil || (dateText.isEmpty && effectiveDue != nil) }

    private var dateTextWidth: CGFloat {
        if dateFocused || !dateText.isEmpty { return 112 }
        if effectiveHasTime { return 108 }
        if effectiveDue != nil { return 76 }
        return 76
    }

    private var dateField: some View {
        HStack(spacing: 4) {
            Button {
                calendarMonth = max(.now, effectiveDue ?? .now)
                showTimePicks = false
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) { showCalendar.toggle() }
            } label: {
                Image(systemName: effectiveDue == nil ? "calendar" : "calendar.badge.clock")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(showCalendar || effectiveDue != nil ? Ink.brass : Ink.ivory.opacity(0.7))
                    .frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Pick a day from the month")
            TextField("Deadline", text: Binding(get: { dateText }, set: editDateText),
                          prompt: Text(dateFocused ? "fri 3pm, 2h…" : effectiveDue.map { Say.shortDeadline($0, hasTime: effectiveHasTime) } ?? "Deadline")
                            .foregroundStyle(effectiveDue != nil && !dateFocused ? Ink.ivory : Ink.dim.opacity(0.8)))
                    .labelsHidden()
                    .textFieldStyle(.plain).font(Ink.rounded(11.5, .semibold)).foregroundStyle(Ink.ivory)
                    .tint(Ink.brass)
                    .focused($focusedField, equals: .date)
                    .frame(height: 24)
                    .onSubmit {
                        let trimmed = dateText.trimmingCharacters(in: .whitespaces)
                        if let resolved = Capture.deadline(from: trimmed) {
                            setDue(resolved.date, hasTime: resolved.hasTime)
                            calendarMonth = max(.now, resolved.date)
                            dateText = ""
                            dateBad = false
                            showQuickPicks = false
                            showTimePicks = false
                            focusedField = .title
                        } else if !trimmed.isEmpty {
                            dateBad = true
                        } else {
                            showQuickPicks = false
                            showTimePicks = false
                            focusedField = .title
                        }
                    }
                    .onKeyPress(.escape, action: handleEscapeKey)
                    .frame(width: dateTextWidth)
            if invalidDate {
                Image(systemName: "exclamationmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Ink.coral)
                    .accessibilityLabel("Deadline not recognized")
            } else if effectiveDue != nil {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        showCalendar = false
                        showTimePicks.toggle()
                    }
                } label: {
                    Image(systemName: "clock")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(showTimePicks || effectiveHasTime ? Ink.brass : Ink.dim)
                        .frame(width: 16, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(effectiveHasTime ? "Change or clear time" : "Add a time")
                Button {
                    setDue(nil); dateText = ""; dateBad = false; showQuickPicks = false; showTimePicks = false
                    withAnimation(.spring(response: 0.24)) { showCalendar = false }
                } label: { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).frame(width: 14, height: 24).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Ink.dim).help("No deadline")
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
        }
        .padding(.leading, 3).padding(.trailing, 6)
        .frame(height: 30)
        .background(Ink.ivory.opacity(0.045), in: RoundedRectangle(cornerRadius: Self.controlRadius))
        .overlay(alignment: .bottom) {
            // Only the state speaks: brass once a deadline is caught, coral when it isn't.
            if invalidDate || (dateFocused && dateConfirmed) {
                Rectangle().fill(invalidDate ? Ink.coral.opacity(0.8) : Ink.brass.opacity(0.7)).frame(height: 1).padding(.horizontal, 8)
            }
        }
        .animation(.easeOut(duration: 0.15), value: effectiveDue)
        .animation(.easeOut(duration: 0.15), value: effectiveHasTime)
        .animation(.easeOut(duration: 0.15), value: dateFocused)
    }

    private var timePresetStops: [(Int, String)] {
        let hours = [9, 12, 15, 17, 20]
        return hours.map { h in
            if Say.uses24HourClock { return (h, String(format: "%02d:00", h)) }
            let h12 = h % 12 == 0 ? 12 : h % 12
            return (h, "\(h12) \(h < 12 ? "AM" : "PM")")
        }
    }

    private var autoLeadLabel: String {
        var copy = thing
        copy.earlyDays = nil
        let autoMeta = effectiveHasTime ? effectiveDue.map { DeadlineMeta(due: $0, hasTime: true, leadMinutes: nil) } : nil
        let mins = Sea.autoLeadMinutes(copy, meta: autoMeta)
        if mins == 0 { return effectiveHasTime ? "Auto · at time" : "Auto · on day" }
        return "Auto · \(Say.lead(mins, hasTime: effectiveHasTime))"
    }

    /// What the deadline unfolds under the top row: quick picks while empty, time presets on request, the month on
    /// request, and once there's a deadline, when it should surface.
    @ViewBuilder private var dateExtras: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if showCalendar {
                CaptureCalendar(
                    month: $calendarMonth,
                    selected: effectiveDue,
                    hasTime: effectiveHasTime,
                    pickDate: { picked in
                        let next: Date
                        if effectiveHasTime, let current = effectiveDue {
                            let c = Calendar.current.dateComponents([.hour, .minute], from: current)
                            next = Sea.deadline(on: picked, hour: c.hour ?? 17, minute: c.minute ?? 0)
                        } else {
                            next = Sea.deadline(on: picked)
                        }
                        setDue(next, hasTime: effectiveHasTime)
                        dateText = ""; dateBad = false; showQuickPicks = false
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) { showCalendar = false }
                        focusedField = .title
                    },
                    pickTime: { hour in
                        applyPresetTime(hour: hour)
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if showQuickPicks && effectiveDue == nil && !showCalendar {
                HStack(spacing: 3.5) {
                    Text("Deadline").font(Ink.rounded(10.5, .semibold)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
                    ForEach([("Today", "today"), ("Tomorrow", "tomorrow"), ("3 days", "3d"), ("1 week", "1w"), ("1 month", "1m")], id: \.0) { label, phrase in
                        chip(label, on: false, horizontalPadding: 5.5) {
                            if let resolved = Capture.deadline(from: phrase) {
                                setDue(resolved.date, hasTime: resolved.hasTime)
                                calendarMonth = max(.now, resolved.date)
                            }
                            dateText = ""; dateBad = false; showQuickPicks = false
                            focusedField = .title
                        }
                    }
                }
                .transition(.opacity)
            }
            if showTimePicks && effectiveDue != nil && !showCalendar {
                let currentHour = effectiveHasTime ? effectiveDue.map { Calendar.current.component(.hour, from: $0) } : nil
                let currentMin = effectiveHasTime ? effectiveDue.map { Calendar.current.component(.minute, from: $0) } : nil
                HStack(spacing: 3.5) {
                    Text("Time").font(Ink.rounded(10.5, .semibold)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
                    if effectiveHasTime {
                        chip("All day", on: false, accent: Ink.brass, horizontalPadding: 5.5) {
                            applyPresetTime(hour: nil)
                            showTimePicks = false
                            focusedField = .title
                        }
                    }
                    ForEach(timePresetStops, id: \.0) { hour, label in
                        chip(label, on: effectiveHasTime && currentHour == hour && currentMin == 0, accent: Ink.brass, horizontalPadding: 5.5) {
                            applyPresetTime(hour: hour)
                            showTimePicks = false
                            focusedField = .title
                        }
                    }
                }
                .transition(.opacity)
            }
            if effectiveDue != nil && !showTimePicks && !showCalendar {
                HStack(spacing: 3) {
                    Text("Surface before").font(Ink.rounded(10, .semibold)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
                    chip(autoLeadLabel, on: earlyDays == nil && leadMinutes == nil, accent: Ink.teal, horizontalPadding: 5) {
                        earlyDays = nil
                        leadMinutes = nil
                    }
                    if effectiveHasTime {
                        ForEach([(0, "At time"), (30, "30m"), (60, "1h"), (180, "3h")], id: \.0) { mins, label in
                            chip(label, on: leadMinutes == mins, accent: Ink.teal, horizontalPadding: 5) {
                                leadMinutes = mins
                                earlyDays = nil
                            }
                        }
                        chip("1d", on: leadMinutes == nil && earlyDays == 1, accent: Ink.teal, horizontalPadding: 5) {
                            leadMinutes = nil
                            earlyDays = 1
                        }
                    } else {
                        ForEach([(0, "On day"), (1, "1d"), (3, "3d"), (7, "1w")], id: \.0) { days, label in
                            chip(label, on: earlyDays == days && leadMinutes == nil, accent: Ink.teal, horizontalPadding: 5.5) {
                                earlyDays = days
                                leadMinutes = nil
                            }
                        }
                    }
                }
                .help("How early it rises to the surface before the deadline.")
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, showCalendar || effectiveDue != nil || showQuickPicks ? 8 : 0)
        .animation(.spring(response: 0.24, dampingFraction: 0.88), value: showQuickPicks)
        .animation(.spring(response: 0.24, dampingFraction: 0.88), value: showTimePicks)
        .animation(.spring(response: 0.24, dampingFraction: 0.88), value: effectiveDue != nil)
    }

    private func parseTitle() {
        let result = Capture.parse(text)
        if let recognized = result.inlineDue {
            inlineDue = recognized
        } else if inlineDue?.isPresent(in: text) != true {
            inlineDue = nil
        }
        parsed = result
    }

    private func editDateText(_ value: String) {
        guard value != dateText else { return }
        dateText = value
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            dateBad = false
            setDue(nil)
            return
        }
        if let resolved = Capture.deadline(from: trimmed) {
            dateBad = false
            setDue(resolved.date, hasTime: resolved.hasTime)
            calendarMonth = max(.now, resolved.date)
        } else if dateFocused && Capture.isPartialTimeEdit(trimmed) {
            // Grace period while appending a time (e.g. "Dec 18 3" on the way to "Dec 18 3pm").
            dateBad = false
        } else {
            dateBad = true
            setDue(nil)
        }
    }

    private func chip(_ label: String, on: Bool, accent: Color = Ink.brass, horizontalPadding: CGFloat = 6.5, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(Ink.rounded(10.5, .semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, horizontalPadding).frame(height: 22)
                .foregroundStyle(on ? Ink.buttonText : Ink.ivory.opacity(0.8))
                .background(on ? accent : Ink.ivory.opacity(0.05), in: RoundedRectangle(cornerRadius: Self.chipRadius))
                .contentShape(RoundedRectangle(cornerRadius: Self.chipRadius))
        }.buttonStyle(.plain)
    }

    private func publish() {
        guard model.isCapturing(in: mode) else { return }
        model.captureState = .init(text: text, detail: detail, kind: kind, buoyancy: buoyancy,
                                   keepUp: keepUp, touched: touched, due: due, hasTime: hasTime,
                                   earlyDays: earlyDays, leadMinutes: leadMinutes,
                                   dateText: dateText, dateBad: dateBad, inlineDue: inlineDue,
                                   draftID: draftID, draftStamp: draftStamp)
        model.draft = canDrop ? thing : nil
        model.draftMeta = canDrop ? effectiveMeta : nil
    }

    /// Until the person touches the fader: a plain task floats now, a creature drifts down to the Still Deep
    /// (unless it has a date), and a dated task sinks until its lead time before the deadline.
    private func applyDefaults() {
        guard !touched else { return }
        let k = parsed.kind ?? kind
        let dated = effectiveDue != nil
        keepUp = k == .task && !dated
        buoyancy = Sea.defaultBuoyancy(kind: k, dated: dated)
    }

    /// ↑ / ↓ step through natural stops: 1Y · 6M · 3M · 1M · 2W · 1W · 3D · 1D · NOW.
    private func step(up: Bool) {
        let current = effectivePinned ? 0 : Sea.riseDays(buoyancy: buoyancy)
        let stops = Sea.stops
        if up {
            guard let next = stops.first(where: { $0 < current - 0.5 }) else { return }
            if next == 0 { setSurfaced(true) } else { setSurfaced(false); buoyancy = Sea.buoyancy(riseDays: next) }
        } else {
            guard let next = stops.last(where: { $0 > current + 0.5 }) else { return }
            setSurfaced(false); buoyancy = Sea.buoyancy(riseDays: next)
        }
    }

    private func drop() {
        guard canDrop else { return }
        var t = thing
        t.id = UUID(); t.sunkAt = .now; t.created = .now; t.updated = .now
        // Keep the draft when the save fails: the problem shows in the hatch and Return tries again.
        guard model.add(t, description: [parsed.description, detail].filter { !$0.isEmpty }.joined(separator: " · "),
                        deadlineMeta: effectiveMeta, fromHatch: mode) else { return }
        SoundEffects.shared.play(.drop)
        draftID = UUID()
        model.draft = nil
        model.draftMeta = nil
        text = ""; detail = ""; parsed = Capture.parse(""); inlineDue = nil
        due = nil; hasTime = false; dateText = ""; dateBad = false; earlyDays = nil; leadMinutes = nil
        showCalendar = false; showQuickPicks = false; showTimePicks = false; touched = false; applyDefaults()
        withAnimation(.spring(response: 0.3)) { model.captureOpen = false }
    }

    private func focusTitleOnOpen() {
        if focusedField == nil || focusedField == .title { focusedField = .title }
    }

    private func captureTabOrder(_ event: NSEvent) -> Bool {
        guard event.keyCode == 48, model.isCapturing(in: mode) else { return false }
        let modifiers = event.modifierFlags.intersection([.shift, .command, .control, .option])
        let next: Field
        switch (focusedField, modifiers) {
        case (.title, []), (.date, .shift): next = .description
        case (.description, []): next = .date
        case (.description, .shift): next = .title
        default: return false
        }
        focusedField = next
        return true
    }

    private func handleEscapeKey() -> KeyPress.Result {
        model.escapeCapture(in: mode) ? .handled : .ignored
    }
}

private struct CaptureKeyCatcher: NSViewRepresentable {
    var handle: (NSEvent) -> Bool

    final class HookView: NSView {
        var handle: (NSEvent) -> Bool = { _ in false }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                (window as? CaptureKeyWindow)?.captureKeyHandler = nil
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? CaptureKeyWindow)?.captureKeyHandler = { [weak self] event in
                self?.handle(event) == true
            }
        }
    }

    func makeNSView(context: Context) -> HookView { HookView() }
    func updateNSView(_ view: HookView, context: Context) { view.handle = handle }
}

/// Compact inline month calendar for the hatch's deadline tray. Lives inside the panel so picking a date never
/// steals focus from the non-activating menu bar popup.
private struct CaptureCalendar: View {
    @Binding var month: Date
    var selected: Date?
    var hasTime: Bool = false
    var pickDate: (Date) -> Void
    var pickTime: (Int?) -> Void
    @State private var hoveredDay: Int?
    private let cal = Calendar.current

    private var monthStart: Date {
        let comps = cal.dateComponents([.year, .month], from: month)
        return cal.date(from: comps) ?? month
    }

    private var todayStart: Date { cal.startOfDay(for: Date()) }

    private var canStepBack: Bool {
        let currentStart = cal.date(from: cal.dateComponents([.year, .month], from: todayStart)) ?? todayStart
        return monthStart > currentStart
    }

    private var monthTitle: String {
        monthStart.formatted(.verbatim("\(month: .wide) \(year: .defaultDigits)", locale: .current,
                                       timeZone: cal.timeZone, calendar: cal))
    }

    private var weekdaySymbols: [String] {
        let syms = cal.veryShortWeekdaySymbols
        let shift = max(0, cal.firstWeekday - 1)
        return Array(syms[shift...] + syms[..<shift])
    }

    private var cells: [Int?] {
        let range = cal.range(of: .day, in: .month, for: monthStart) ?? 1..<31
        let firstWeekday = cal.component(.weekday, from: monthStart)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + range.map { Optional($0) }
    }

    private var timePresets: [(Int, String)] {
        let hours = [9, 12, 15, 17]
        return hours.map { h in
            if Say.uses24HourClock { return (h, String(format: "%02d:00", h)) }
            let h12 = h % 12 == 0 ? 12 : h % 12
            return (h, "\(h12) \(h < 12 ? "AM" : "PM")")
        }
    }

    private func stepMonth(_ delta: Int) {
        if let next = cal.date(byAdding: .month, value: delta, to: monthStart) {
            month = next
        }
    }

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        let selectedHour = hasTime ? selected.map { cal.component(.hour, from: $0) } : nil
        let selectedMinute = hasTime ? selected.map { cal.component(.minute, from: $0) } : nil
        VStack(spacing: 4) {
            HStack {
                Button { stepMonth(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 9.5, weight: .bold))
                        .frame(width: 22, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(canStepBack ? Ink.ivory : Ink.dim.opacity(0.35))
                .disabled(!canStepBack)
                .accessibilityLabel("Previous month")
                Spacer()
                Text(monthTitle).font(Ink.rounded(11.5, .semibold)).foregroundStyle(Ink.ivory)
                Spacer()
                Button { stepMonth(1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold))
                        .frame(width: 22, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Ink.ivory)
                .accessibilityLabel("Next month")
            }

            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, sym in
                    Text(sym)
                        .font(Ink.mono(9, .semibold))
                        .foregroundStyle(Ink.dim.opacity(0.75))
                        .frame(height: 14)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day, let date = cal.date(byAdding: .day, value: day - 1, to: monthStart) {
                        let isPast = date < todayStart
                        let isToday = cal.isDate(date, inSameDayAs: todayStart)
                        let isSelected = selected.map { cal.isDate(date, inSameDayAs: $0) } ?? false
                        let isHovered = hoveredDay == day && !isPast && !isSelected
                        Button { pickDate(date) } label: {
                            Text("\(day)")
                                .font(Ink.rounded(11, isSelected || isToday ? .semibold : .medium))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity).frame(height: 21)
                                .foregroundStyle(isSelected ? Ink.buttonText : isPast ? Ink.dim.opacity(0.32) : Ink.ivory)
                                .background(
                                    Circle()
                                        .fill(isSelected ? Ink.brass : isHovered ? Ink.ivory.opacity(0.12) : .clear)
                                        .frame(width: 21, height: 21)
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(isToday && !isSelected ? Ink.brass.opacity(0.75) : .clear, lineWidth: 1)
                                        .frame(width: 21, height: 21)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isPast)
                        .onHover { inside in hoveredDay = inside ? day : (hoveredDay == day ? nil : hoveredDay) }
                    } else {
                        Color.clear.frame(height: 21)
                    }
                }
            }

            Rectangle().fill(Ink.hairline).frame(height: 1).padding(.top, 2)
            HStack(spacing: 4) {
                Text("Time")
                    .font(Ink.rounded(10.5, .semibold))
                    .foregroundStyle(Ink.dim)
                Spacer(minLength: 4)
                timeChip("All day", on: selected != nil && !hasTime) { pickTime(nil) }
                ForEach(timePresets, id: \.0) { hour, label in
                    timeChip(label, on: hasTime && selectedHour == hour && selectedMinute == 0) {
                        pickTime(hour)
                    }
                }
            }
            .padding(.top, 3)
            .transaction { $0.animation = nil }
        }
        .padding(.vertical, 2)
    }

    private func timeChip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(Ink.rounded(10.5, .semibold))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 6.5).frame(height: 22)
                .foregroundStyle(on ? Ink.buttonText : Ink.ivory.opacity(0.8))
                .background(on ? Ink.brass : Ink.ivory.opacity(0.05), in: RoundedRectangle(cornerRadius: CapturePanel.chipRadius))
                .contentShape(RoundedRectangle(cornerRadius: CapturePanel.chipRadius))
        }
        .buttonStyle(.plain)
    }
}

private struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The panel anchored so its bottom edge sits just above the hatch; opening the deadline tray grows it upward.
struct HatchAnchored: View {
    @ObservedObject var model: SeaModel
    let mode: SeaScene.Mode
    @State private var panelHeight: CGFloat = 86

    var body: some View {
        GeometryReader { geo in
            let panelW = CapturePanel.width
            let margin: CGFloat = 12
            let topMargin: CGFloat = mode == .chart ? 34 : 12
            let hatch = model.hatch[mode.hatchIndex]
            let halfW = panelW / 2
            let x = min(max(hatch.x, halfW + margin), max(halfW + margin, geo.size.width - halfW - margin))
            let maxBottom = max(topMargin + panelHeight, geo.size.height - margin)
            let bottomY = min(max(hatch.y - 6, topMargin + panelHeight), maxBottom)
            if model.isCapturing(in: mode) {
                Color.clear
                    .frame(width: panelW, height: bottomY)
                    .allowsHitTesting(false)
                    .overlay(alignment: .bottom) {
                        CapturePanel(model: model, mode: mode)
                            .background(GeometryReader { p in
                                Color.clear.preference(key: PanelHeightKey.self, value: p.size.height)
                            })
                    }
                    .offset(x: x - halfW, y: 0)
                    .transition(.asymmetric(insertion: .scale(scale: 0.05, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 40)),
                                            removal: .scale(scale: 0.05, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: 40))))
            }
        }
        .onPreferenceChange(PanelHeightKey.self) { if $0 > 0 { panelHeight = $0 } }
        .animation(.spring(response: 0.38, dampingFraction: 0.72), value: model.isCapturing(in: mode))
    }
}

/// Handles ⌘Z for UndoToast only when no text field or text editor is first responder in the toast's window.
private struct UndoShortcutCatcher: NSViewRepresentable {
    var active: Bool
    var onUndo: () -> Void

    final class CatcherView: NSView {
        var active = false { didSet { syncMonitor() } }
        var onUndo: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            syncMonitor()
        }

        deinit { removeMonitor() }

        private func syncMonitor() {
            if active && window != nil {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self, self.active, let win = self.window,
                          event.window === win, win.isVisible else { return event }
                    let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                        .subtracting([.capsLock, .numericPad, .function])
                    guard mods == .command, event.charactersIgnoringModifiers?.lowercased() == "z" else { return event }
                    if let responder = win.firstResponder, responder is NSText || responder is NSTextField {
                        return event
                    }
                    self.onUndo()
                    return nil
                }
            } else {
                removeMonitor()
            }
        }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onUndo = onUndo
        view.active = active
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onUndo = onUndo
        view.active = active
    }
}

struct UndoToast: View {
    @ObservedObject var model: SeaModel
    var shortcutEnabled: Bool = true
    var body: some View {
        if let gone = model.lastGone {
            HStack(spacing: 8) {
                Image(systemName: gone.how == .settled ? "bird" : "water.waves").font(.system(size: 11))
                Text(gone.rider.map { "Settled “\($0.title)” and “\(gone.thing.title)”" }
                     ?? "\(gone.how == .settled ? "Settled" : "Discarded") “\(gone.thing.title)”")
                    .lineLimit(1).truncationMode(.middle)
                Button("Undo") { model.undo() }
                    .buttonStyle(BevelButtonStyle(tint: Ink.ivory.opacity(0.9), capsule: true))
            }
            .font(Ink.rounded(11.5, .medium)).foregroundStyle(Ink.ivory)
            .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
            .background(Ink.glass, in: Capsule()).overlay(Capsule().stroke(Ink.hairline))
            .background(UndoShortcutCatcher(active: shortcutEnabled) { model.undo() }.frame(width: 0, height: 0))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// A downloaded, verified update waiting for a restart: one quiet brass-rimmed capsule, never an alert.
struct UpdateReady: View {
    @ObservedObject var updates: SubmarineUpdates
    var body: some View {
        if let version = updates.readyVersion {
            Button { updates.restartToUpdate() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9.5, weight: .bold))
                    Text("Restart to update")
                }
                .font(Ink.rounded(11, .semibold)).foregroundStyle(Ink.ivory)
                .padding(.horizontal, 10).frame(height: PopupRoot.buttonSize)
                .background(Color(red: 0.04, green: 0.09, blue: 0.14).opacity(0.46), in: Capsule())
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [Ink.ivory.opacity(0.40), Ink.brass.opacity(0.24)], startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
                .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
            }
            .buttonStyle(.plain)
            .help("Submarine \(version) is downloaded. Restart to install it; your sea stays as it is.")
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }
}

// MARK: - The menu bar popup

struct PopupRoot: View {
    /// Concentric corner: the expand button's circle shares its centre with the popup's corner arc
    /// (corner radius = button radius + inset), so the gap between the two curves is even all the way round.
    static let buttonSize: CGFloat = 26
    static let buttonInset: CGFloat = 10
    static let cornerRadius: CGFloat = buttonSize / 2 + buttonInset
    @ObservedObject var model: SeaModel
    @ObservedObject var updates: SubmarineUpdates
    @ObservedObject private var tips = Tips.shared
    var body: some View {
        ZStack {
            SeaSpriteView(mode: .popup, model: model, paused: !model.popupVisible)
            HatchAnchored(model: model, mode: .popup)
            VStack {
                HStack {
                    UpdateReady(updates: updates)
                    if !model.isCapturing(in: .popup),
                       model.showWeatherClouds,
                       let sel = model.selected,
                       sel.kind == .task,
                       sel.due != nil,
                       Sea.isUp(sel, meta: model.deadlineMeta(for: sel)) {
                        let stack = model.buoyStacks.first(where: { $0.members.contains(sel.id) })
                        let targetIDs = stack?.members ?? [sel.id]
                        let hidden = targetIDs.allSatisfy { model.hiddenClouds.contains($0) }
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) {
                                model.setCloudsHidden(!hidden, for: targetIDs)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: hidden ? "cloud" : "cloud.slash")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(hidden ? "Show cloud" : "Clear cloud")
                                    .font(Ink.rounded(10.5, .semibold))
                            }
                            .foregroundStyle(Ink.ivory.opacity(0.92))
                            .padding(.horizontal, 9).frame(height: PopupRoot.buttonSize)
                            .background(Color(red: 0.04, green: 0.09, blue: 0.14).opacity(0.46), in: Capsule())
                            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Ink.ivory.opacity(0.36), Ink.brass.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
                            .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                        }
                        .buttonStyle(.plain)
                        .help(hidden ? "Bring back the weather cloud for this task" : "Clear the weather cloud for this task (or drag/scroll the cloud away)")
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }
                    Spacer()
                    Button { model.openWindow() } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 10.5, weight: .bold))
                            .frame(width: PopupRoot.buttonSize, height: PopupRoot.buttonSize).foregroundStyle(Ink.ivory)
                            .background(Color(red: 0.04, green: 0.09, blue: 0.14).opacity(0.46), in: Circle())
                            .overlay(Circle().strokeBorder(LinearGradient(colors: [Ink.ivory.opacity(0.40), Ink.brass.opacity(0.24)], startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
                            .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                    }
                    .buttonStyle(.plain).help("Open the full sea (⌘O)").keyboardShortcut("o", modifiers: .command)
                }
                .padding(.top, PopupRoot.buttonInset).padding(.horizontal, PopupRoot.buttonInset)
                Spacer()
                UndoToast(model: model, shortcutEnabled: model.popupVisible).padding(.horizontal, 14).padding(.bottom, 16)
            }
            // A tip's card, unrolled above its bottle (the bottle itself floats in the sea scene).
            if !model.isCapturing(in: .popup) {
                TipCard(tips: tips).animation(.spring(response: 0.32, dampingFraction: 0.8), value: tips.open)
            }
        }
        .frame(width: SeaScene.popupSize.width, height: SeaScene.popupSize.height)
        .modifier(HintLayer())
        .onChange(of: model.isCapturing(in: .popup)) { _, open in
            if open { tips.done(.dropIn); tips.movedOn() } else { tips.evaluate(model) }
        }
        .onChange(of: model.things.count) { tips.evaluate(model) }
        .clipShape(RoundedRectangle(cornerRadius: PopupRoot.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: PopupRoot.cornerRadius)
                .strokeBorder(
                    LinearGradient(
                        colors: [Ink.ivory.opacity(0.24), Ink.brass.opacity(0.16), Ink.hairline],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        )
        .animation(.spring(response: 0.3), value: model.lastGone?.thing.id)
    }
}

// MARK: - The full window

struct WindowRoot: View {
    enum Tab: String, CaseIterable { case sea = "Sea", tides = "Tide Table", settled = "Recently settled", connections = "Connections", settings = "Settings" }
    @ObservedObject var model: SeaModel
    @ObservedObject var services: Services
    @ObservedObject var updates: SubmarineUpdates
    @State private var hoveredTab: Tab?
    private var tab: Tab { model.windowTab }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Tab.allCases, id: \.self) { t in
                    let active = tab == t
                    let hovered = hoveredTab == t && !active
                    Button { model.windowTab = t } label: {
                        // A fixed icon column, so every label starts at the same x whatever the symbol's width.
                        HStack(spacing: 8) {
                            Image(systemName: [Tab.sea: "water.waves", .tides: "calendar.day.timeline.left", .settled: "bird", .connections: "antenna.radiowaves.left.and.right", .settings: "gearshape"][t]!)
                                .frame(width: 18, alignment: .center)
                            Text(t.rawValue)
                        }
                            .font(Ink.rounded(12.5, active ? .semibold : .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(active ? Ink.ivory : Ink.dim)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Color(red: 1, green: 0.957, blue: 0.878).opacity(active ? 0.085 : hovered ? 0.045 : 0))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .strokeBorder(active ? Ink.brass.opacity(0.26) : .clear, lineWidth: 0.8)
                                    )
                            )
                            .overlay(alignment: .leading) {
                                if active {
                                    Capsule()
                                        .fill(Ink.brass)
                                        .frame(width: 2.5, height: 14)
                                        .padding(.leading, 2)
                                }
                            }
                            // The whole row is the button, not just the drawn word and icon.
                            .contentShape(RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                    .onHover { inside in hoveredTab = inside ? t : (hoveredTab == t ? nil : hoveredTab) }
                }
                Spacer()
                UpdateReady(updates: updates).padding(.bottom, 16)
            }
            .padding(.top, 18).padding(.horizontal, 14)   // under the title bar, level with the Ship's Log opposite
            .frame(width: 184)
            .background(Ink.sidebarFill)
            Rectangle().fill(Ink.hairline).frame(width: 1).ignoresSafeArea(.container, edges: .top)
            ZStack {
                HStack(spacing: 0) {
                    ZStack {
                        SeaSpriteView(mode: .chart, model: model, paused: tab != .sea || !model.windowVisible, hidden: tab != .sea)
                            .ignoresSafeArea(.container, edges: .top)
                        HatchAnchored(model: model, mode: .chart)
                            .ignoresSafeArea(.container, edges: .top)
                        VStack { Spacer(); UndoToast(model: model, shortcutEnabled: tab == .sea).padding(.horizontal, 16).padding(.bottom, 18) }
                    }
                    .animation(.spring(response: 0.3), value: model.lastGone?.thing.id)
                    Rectangle().fill(Ink.hairline).frame(width: 1).ignoresSafeArea(.container, edges: .top)
                    DiveSpec(model: model).frame(width: 280)
                }
                .opacity(tab == .sea ? 1 : 0)
                .allowsHitTesting(tab == .sea)
                .accessibilityHidden(tab != .sea)

                switch tab {
                case .sea: EmptyView()
                case .tides: TideTable(model: model) { model.windowTab = .sea }
                case .settled: RecentlySettled(model: model)
                case .connections: ConnectionsPane(services: services)
                case .settings: SettingsPane(model: model, updates: updates)
                }
            }
        }
        .background(Ink.hullFill)
        .modifier(HintLayer())
        .preferredColorScheme(.dark)
        .frame(minWidth: 860, idealWidth: 1060, minHeight: 560, idealHeight: 680)
        .onChange(of: model.windowTab) { if model.windowTab != .sea { model.closeCapture(in: .chart) } }
    }
}

/// The right pane: everything you told Submarine about the selected thing, plus room to think.
struct DiveSpec: View {
    @ObservedObject var model: SeaModel
    @State private var titleDraft = ""
    /// The description as typed (spaces and all); the model keeps the cleaned line.
    @State private var descriptionDraft = ""
    @State private var descriptionID: UUID?
    @FocusState private var descriptionFocused: Bool
    @State private var titleID: UUID?
    @FocusState private var titleFocused: Bool
    @State private var inspectedBand: (text: String, color: Color)? = nil

    var body: some View {
        if let t = model.selected {
            VStack(spacing: 0) {
                let q = model.sonarQuery.trimmingCharacters(in: .whitespaces)
                if !q.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Ink.teal)
                        Text("Sonar: “\(q)”")
                            .font(Ink.rounded(11, .medium))
                            .foregroundStyle(Ink.ivory)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button { model.sonarQuery = "" } label: {
                            HStack(spacing: 3) {
                                Text("Clear").font(Ink.rounded(10.5, .semibold))
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                            }
                            .foregroundStyle(Ink.brass)
                        }
                        .buttonStyle(.plain)
                        .help("Clear active Sonar filter")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Ink.inset)
                    Rectangle().fill(Ink.hairline).frame(height: 1)
                }
                spec(t)
            }
        } else {
            bridgeOverview
        }
    }

    private var bridgeOverview: some View {
        let now = Date()
        let upItems = model.things.filter { Sea.isUp($0, meta: model.deadlineMeta(for: $0), now: now) }
        let stillCount = model.things.filter { let m = model.deadlineMeta(for: $0); return !Sea.isUp($0, meta: m, now: now) && Sea.isStill($0, meta: m, now: now) }.count
        let risingCount = model.things.count - upItems.count - stillCount
        let stormCount = upItems.filter { (Sea.storm($0, meta: model.deadlineMeta(for: $0), now: now) ?? 0) > 0.35 }.count
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("SHIP’S LOG")
                    .font(Ink.mono(9.5, .semibold))
                    .tracking(1.1)
                    .foregroundStyle(Ink.brass.opacity(0.85))
                Text(model.things.isEmpty ? "Calm water" : "\(model.things.count) in the sea")
                    .font(Ink.rounded(15, .semibold))
                    .foregroundStyle(Ink.ivory)
            }

            VStack(spacing: 6) {
                logRow(dot: Ink.brass, label: "Surface", count: upItems.count, detail: stormCount > 0 ? "\(stormCount) stormy" : nil)
                    .hint("What to think about now.")
                logRow(dot: Ink.teal, label: "Rising water", count: risingCount, detail: nil)
                    .hint("Coming back up within three months.")
                logRow(dot: Color(red: 0.44, green: 0.56, blue: 0.92), label: "Still Deep", count: stillCount, detail: nil)
                    .hint("The deep abyss, stays still till you fetch it.")
            }
            .padding(12)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Ink.hairline))

            Button { model.openCapture(.chart) } label: {
                Label("Drop something in", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(BevelButtonStyle(tint: Ink.brass))

            Rectangle().fill(Ink.hairline).frame(height: 1)

            // Sonar Find + manual acoustic ping
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("SONAR")
                        .font(Ink.mono(9.5, .semibold))
                        .tracking(1.0)
                        .foregroundStyle(Ink.dim)
                    Spacer()
                    if !model.sonarQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                        let q = model.sonarQuery.trimmingCharacters(in: .whitespaces)
                        let hits = model.things.filter {
                            $0.title.localizedCaseInsensitiveContains(q) || $0.notes.localizedCaseInsensitiveContains(q)
                                || model.description($0.id).localizedCaseInsensitiveContains(q)
                        }.count
                        Text("\(hits) locked")
                            .font(Ink.mono(9.5, .medium))
                            .foregroundStyle(Ink.teal)
                    }
                }
                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Ink.dim)
                        TextField("Locate in sea…", text: $model.sonarQuery)
                            .onSubmit { model.triggerSonarPing() }   // Return pings, same as the button
                            .textFieldStyle(.plain)
                            .tint(Ink.brass)
                            .font(Ink.rounded(12, .medium))
                            .foregroundStyle(Ink.ivory)
                        if !model.sonarQuery.isEmpty {
                            Button { model.sonarQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Ink.dim)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(Ink.inset, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Ink.hairline))

                    Button { model.triggerSonarPing() } label: {
                        Image(systemName: "dot.radiowaves.right")
                            .font(.system(size: 11.5, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .foregroundStyle(Ink.brass)
                            .background(Ink.card, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Ink.brass.opacity(0.32)))
                    }
                    .buttonStyle(.plain)
                    .help("Send a manual sonar ping (Space in the sea)")
                }
            }

            // Optical Tide Scrub: hold-to-peek read-only chronometer (springs back to Now on release)
            TideScrubDial(model: model)

            Spacer()

            Text("Click any buoy or creature to inspect.\nDrag a deep item onto the submarine to haul it up.\nLift a task over another and let go to stack them.\nDrag a task to the sky and hold to settle.")
                .font(Ink.rounded(11, .regular))
                .foregroundStyle(Ink.dim.opacity(0.75))
                .lineSpacing(3)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func logRow(dot: Color, label: String, count: Int, detail: String?) -> some View {
        HStack(spacing: 8) {
            Circle().fill(dot).frame(width: 6.5, height: 6.5).shadow(color: dot.opacity(0.55), radius: 2.5)
                .frame(width: 8)
            Text(label).font(Ink.rounded(12, .medium)).foregroundStyle(Ink.ivory.opacity(0.92))
            if let detail {
                Text(detail)
                    .font(Ink.rounded(10, .semibold))
                    .foregroundStyle(Ink.coral)
                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                    .background(Ink.coral.opacity(0.14), in: Capsule())
            }
            Spacer()
            Text("\(count)").font(Ink.mono(11.5, .medium)).foregroundStyle(Ink.dim)
        }
        .contentShape(Rectangle())   // the whole row answers the hover, not just the words
    }

    private func binding<V>(_ t: Thing, _ key: WritableKeyPath<Thing, V>) -> Binding<V> {
        Binding(get: { model.things.first { $0.id == t.id }?[keyPath: key] ?? t[keyPath: key] },
                set: { value in model.update(t.id) { $0[keyPath: key] = value } })
    }

    private func debouncedBinding<V>(_ t: Thing, _ key: WritableKeyPath<Thing, V>) -> Binding<V> {
        Binding(get: { model.things.first { $0.id == t.id }?[keyPath: key] ?? t[keyPath: key] },
                set: { value in model.updateDebounced(t.id) { $0[keyPath: key] = value } })
    }

    private func descriptionBinding(_ t: Thing) -> Binding<String> {
        Binding(
            get: { descriptionID == t.id ? descriptionDraft : model.description(t.id) },
            set: { newValue in
                descriptionID = t.id
                descriptionDraft = newValue.replacingOccurrences(of: "\n", with: " ")
                model.setDescriptionDebounced(t.id, descriptionDraft)
            }
        )
    }

    private func titleBinding(_ t: Thing) -> Binding<String> {
        Binding(
            get: { titleID == t.id ? titleDraft : t.title },
            set: { newValue in
                let cleaned = newValue.replacingOccurrences(of: "\n", with: " ")
                titleID = t.id
                titleDraft = cleaned
                if !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    model.updateDebounced(t.id) { $0.title = cleaned }
                }
            }
        )
    }

    private func commitTitle(for t: Thing) {
        guard titleID == t.id else { return }
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            titleDraft = t.title
        } else {
            if titleDraft != trimmed { titleDraft = trimmed }
            if t.title != trimmed { model.updateDebounced(t.id) { $0.title = trimmed } }
            model.flushPendingWrites()
        }
    }

    private func sinkDisabledReason(_ t: Thing, meta: DeadlineMeta?) -> String {
        guard let due = t.due else { return "" }
        if Sea.hasTime(t, meta: meta) {
            return due <= .now ? "Overdue, stays on the surface" : "Due now, stays on the surface"
        }
        let calDays = Sea.calendarDays(from: .now, to: due)
        return calDays < 0 ? "Overdue, stays on the surface" : "Due today, stays on the surface"
    }

    /// What the state in the status strip means, and what clicking it does.
    private func stateExplanation(_ t: Thing, meta: DeadlineMeta?, up: Bool, canSink: Bool) -> String {
        if up {
            if !canSink { return "It's due, so it stays up." }
            return t.due != nil ? "On the surface. Sink it until it's nearly due." : "On the surface. Sink it to come back later."
        }
        if Sea.isFloater(t) { return "A curious creature. It wanders up, but it's shy. Float brings it up." }
        if Sea.isTimeless(t) { return "No clock down here. Float brings it up." }
        return "Surfaces \(Say.span(Sea.daysUntilUp(t, meta: meta))). Float brings it up now."
    }

    private func statusLine(_ t: Thing, meta: DeadlineMeta?, up: Bool) -> String {
        if up {
            if let due = t.due { return "Surface · \(Say.due(due, hasTime: Sea.hasTime(t, meta: meta)))" }
            return "On the surface"
        }
        if Sea.isFloater(t) { return "Floater · no clock" }
        if Sea.isTimeless(t) { return "Still Deep · no clock" }
        let days = Sea.daysUntilUp(t, meta: meta)
        return "Back \(Say.span(days)) · \(Sea.zone(days: days).rawValue)"
    }

    private func buoyancyReadout(_ t: Thing, meta: DeadlineMeta?, up: Bool) -> String {
        if up { return "Surface" }
        if t.due != nil {
            let level = Say.buoyancyLevel(t.buoyancy)
            guard t.earlyDays == nil && meta?.leadMinutes == nil else { return level }
            let hasTime = Sea.hasTime(t, meta: meta)
            let mins = Sea.leadMinutes(t, meta: meta)
            if mins == 0 { return hasTime ? "\(level) · at deadline" : "\(level) · on the day" }
            return "\(level) · \(Say.lead(mins, hasTime: hasTime)) lead"
        }
        return Say.buoyancyZone(t.buoyancy, kind: t.kind)
    }

    private func spec(_ t: Thing) -> some View {
        let meta = model.deadlineMeta(for: t)
        let up = Sea.isUp(t, meta: meta)
        let canSink = Sea.canSink(t, meta: meta)
        let canMove = !up || canSink
        return GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        Emblem(thing: t, meta: meta).frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 5) {
                            TextField("Title", text: titleBinding(t), axis: .vertical)
                                .lineLimit(1...3)
                                .textFieldStyle(.plain)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Ink.ivory)
                                .tint(Ink.brass)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .focused($titleFocused)
                                .onSubmit { commitTitle(for: t) }
                            TextField("Add a description", text: descriptionBinding(t), axis: .vertical)
                                .lineLimit(1...3)
                                .textFieldStyle(.plain)
                                .font(Ink.rounded(12.5, .regular))
                                .foregroundStyle(Ink.ivory.opacity(0.82))
                                .tint(Ink.brass)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .focused($descriptionFocused)
                                .onSubmit { descriptionFocused = false; model.flushPendingWrites() }
                                .hint("One line under the title, shown when you click it in the sea.")
                            RailKindSwitch(kind: binding(t, \.kind))
                        }
                    }
                    if let source = t.source, !source.isEmpty {
                        HStack(spacing: 6) {
                            Circle().fill(Ink.sourceColor(source)).frame(width: 6, height: 6)
                            Text("Dropped in by \(source)")
                                .font(Ink.rounded(11, .medium))
                                .foregroundStyle(Ink.dim)
                        }
                        .hint("\(source) added this for you.")
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        let strip = HStack(spacing: 8) {
                            Circle()
                                .fill(up ? Ink.brass : Ink.teal)
                                .frame(width: 7, height: 7)
                                .shadow(color: (up ? Ink.brass : Ink.teal).opacity(0.6), radius: 3)
                            Text(statusLine(t, meta: meta, up: up))
                                .font(Ink.rounded(12, .medium))
                                .foregroundStyle(Ink.ivory)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 4)
                            if canMove {
                                Text(up ? "Sink" : "Float")
                                    .font(Ink.rounded(10.5, .semibold))
                                    .foregroundStyle(up ? Ink.teal : Ink.brass)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Ink.card, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.hairline))
                        if canMove {
                            Button { model.setSurfaced(!up, for: t.id) } label: { strip }
                                .buttonStyle(.plain)
                                .hint(stateExplanation(t, meta: meta, up: up, canSink: canSink))
                        } else {
                            strip.hint(stateExplanation(t, meta: meta, up: up, canSink: canSink))
                        }
                        if up && !canSink {
                            Text(sinkDisabledReason(t, meta: meta))
                                .font(Ink.rounded(11, .regular))
                                .foregroundStyle(Ink.dim)
                                .padding(.leading, 2)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("Buoyancy").font(Ink.rounded(11, .semibold)).foregroundStyle(Ink.dim)
                            Spacer(minLength: 4)
                            let bandLabel = inspectedBand?.text ?? buoyancyReadout(t, meta: meta, up: up)
                            let bandColor = inspectedBand?.color ?? (up ? Ink.brass : Sea.isFloater(t) ? Ink.bloom
                                : Sea.isStill(t, meta: meta) ? BuoyancyFader.stillTextTint : Ink.teal)
                            Text(bandLabel)
                                .font(Ink.rounded(11, .semibold))
                                .foregroundStyle(bandColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .contentShape(Rectangle())
                        .hint("How much it matters. More buoyant things come back sooner.")
                        BuoyancyFader(buoyancy: Binding(get: { model.things.first { $0.id == t.id }?.buoyancy ?? t.buoyancy },
                                                        set: { v in model.updateFader(t.id) { $0.buoyancy = v; if $0.due == nil && !$0.pinned { $0.sunkAt = .now } } }),
                                      surfaced: Binding(get: {
                                                            let latest = model.things.first { $0.id == t.id } ?? t
                                                            return Sea.isUp(latest, meta: model.deadlineMeta(for: latest))
                                                        },
                                                        set: { v in model.setSurfaced(v, for: t.id) }),
                                      width: nil,
                                      allowSink: canSink,
                                      hasDeadline: t.due != nil,
                                      deadline: t.due,
                                      hasTime: Sea.hasTime(t, meta: meta),
                                      created: t.created,
                                      manualLead: t.earlyDays != nil || meta?.leadMinutes != nil,
                                      showFloater: t.kind == .idea,
                                      onInspect: { text, color in
                                          inspectedBand = text.map { ($0, color ?? Ink.teal) }
                                      },
                                      onPlacementEnded: { model.finishBuoyancyEdit(t.id, wasUp: $0) })
                        .padding(.top, 12)   // room for the short label riding above the track
                    }
                    if t.kind == .task {
                        if let stack = model.buoyStacks.first(where: { $0.members.contains(t.id) }),
                           let drag = model.stackDrag(stack) {
                            Button("Unstack") { _ = model.peelBuoy(drag) }
                        } else if up && !model.buoyStacks.contains(where: { $0.members.contains(t.id) }) {
                            let partners = model.things.filter { other in
                                Sea.isUp(other, meta: model.deadlineMeta(for: other)) && BuoyStack.compatible(t, other, calendar: .current) &&
                                !model.buoyStacks.contains(where: { $0.members.contains(other.id) })
                            }
                            if !partners.isEmpty {
                                Menu("Stack on") {
                                    ForEach(partners) { partner in
                                        Button(partner.title) { _ = model.linkBuoys(top: t, bottom: partner) }
                                    }
                                }
                            }
                        }
                    }
                    deadlineRow(t, meta: meta)
                    Rectangle().fill(Ink.hairline).frame(height: 1)
                    Text("Details").font(Ink.rounded(11, .semibold)).foregroundStyle(Ink.dim)
                    TextEditor(text: debouncedBinding(t, \.notes))
                        .font(.system(size: 12.5)).foregroundStyle(Ink.ivory).scrollContentBackground(.hidden)
                        .tint(Ink.brass)
                        .padding(.horizontal, 6).padding(.vertical, 8)
                        .background(Ink.inset, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.hairline))
                        .frame(minHeight: 150, maxHeight: .infinity)
                        .overlay(alignment: .topLeading) {
                            if t.notes.isEmpty {
                                // Typed text starts at 11 (6 padding + 5 line-fragment padding); the caret sits on that line, so the
                                // prompt starts just past it instead of under it.
                                Text("Jot thoughts, links, sketches…")
                                    .foregroundStyle(Ink.dim)
                                    .font(.system(size: 12.5))
                                    .padding(.leading, 13)
                                    .padding(.top, 8)
                                    .allowsHitTesting(false)
                            }
                        }
                    HStack(spacing: 8) {
                        if t.kind == .task {
                            Button { model.requestSettle(t.id) } label: { Label("Settle", systemImage: "bird") }.buttonStyle(BevelButtonStyle(tint: Ink.brass))
                                .hint("Done! A bird carries it away.")
                        } else {
                            Button {
                                if model.update(t.id, { $0.kind = .task; Sea.surface(&$0) }) {
                                    SoundEffects.shared.play(.lift)
                                }
                            } label: { Label("Make task", systemImage: "arrow.up") }.buttonStyle(BevelButtonStyle(tint: Ink.teal))
                                .hint("Turn this idea into a task.")
                        }
                        Button { model.requestDrift(t.id) } label: {
                            Label("Discard", systemImage: "trash")
                        }
                        .buttonStyle(QuietActionButtonStyle(tint: Ink.coral))
                        .hint("Discard unfinished. A shark takes it away.")
                        Spacer()
                    }
                }
                .padding(18)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
        .onAppear { titleID = t.id; titleDraft = t.title }
        .onChange(of: t.id) { titleID = t.id; titleDraft = t.title; inspectedBand = nil }
        .onChange(of: t.id) { descriptionID = nil }
        // Once you leave the field, show what was saved (and anything an agent changed since).
        .onChange(of: descriptionFocused) { if !descriptionFocused { descriptionID = nil } }
        .onChange(of: t.title) { if !titleFocused && titleID == t.id && titleDraft != t.title { titleDraft = t.title } }
        .onChange(of: titleFocused) { if !titleFocused { commitTitle(for: t) } }
    }

    private static let timedLeadStops: [Int] = [0, 15, 30, 60, 120, 180, 360, 720, 1440, 2880, 4320, 10080, 20160, 43200]

    @ViewBuilder private func deadlineRow(_ t: Thing, meta: DeadlineMeta?) -> some View {
        if let due = t.due {
            let hasTime = Sea.hasTime(t, meta: meta)
            let isManual = t.earlyDays != nil || meta?.leadMinutes != nil
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "calendar").foregroundStyle(Ink.dim)
                    DatePicker("", selection: Binding(get: { due }, set: { d in
                        model.updateWithDeadline(t.id) { thing, m in
                            let timed = Sea.hasTime(thing, meta: m)
                            let nextDue: Date
                            if timed, let current = thing.due {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: current)
                                nextDue = Sea.deadline(on: d, hour: c.hour ?? 17, minute: c.minute ?? 0)
                            } else {
                                nextDue = Sea.deadline(on: d)
                            }
                            thing.due = nextDue
                            if timed {
                                m = DeadlineMeta(due: nextDue, hasTime: true, leadMinutes: m?.leadMinutes)
                            } else if let lead = m?.leadMinutes {
                                m = DeadlineMeta(due: nextDue, hasTime: false, leadMinutes: lead)
                            } else {
                                m = nil
                            }
                        }
                    }), displayedComponents: .date).labelsHidden()
                    Spacer()
                    Button {
                        model.updateWithDeadline(t.id) { thing, m in
                            thing.due = nil; thing.earlyDays = nil; thing.sunkAt = .now; m = nil
                        }
                    } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Ink.dim)
                }
                HStack(spacing: 6) {
                    Image(systemName: "clock").foregroundStyle(hasTime ? Ink.brass : Ink.dim)
                    if hasTime {
                        DatePicker("", selection: Binding(get: { due }, set: { picked in
                            model.updateWithDeadline(t.id) { thing, m in
                                let c = Calendar.current.dateComponents([.hour, .minute], from: picked)
                                let base = thing.due ?? due
                                let nextDue = Sea.deadline(on: base, hour: c.hour ?? 17, minute: c.minute ?? 0)
                                thing.due = nextDue
                                m = DeadlineMeta(due: nextDue, hasTime: true, leadMinutes: m?.leadMinutes)
                            }
                        }), displayedComponents: .hourAndMinute).labelsHidden()
                        Spacer()
                        Button {
                            model.updateWithDeadline(t.id) { thing, m in
                                let eod = Sea.deadline(on: thing.due ?? due)
                                thing.due = eod
                                m = nil
                            }
                        } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Ink.dim)
                            .help("Switch back to all-day")
                    } else {
                        Text("All day").font(Ink.rounded(11.5, .medium)).foregroundStyle(Ink.dim)
                        Spacer()
                        Button("+ Add time") {
                            model.updateWithDeadline(t.id) { thing, m in
                                let cal = Calendar.current
                                let base = thing.due ?? due
                                let now = Date()
                                let timed: Date
                                if cal.isDate(base, inSameDayAs: now) {
                                    let nextH = cal.component(.hour, from: now) + 1
                                    if nextH < 24 {
                                        timed = Sea.deadline(on: base, hour: max(9, nextH), minute: 0, calendar: cal)
                                    } else if cal.component(.minute, from: now) < 55 {
                                        timed = Sea.deadline(on: base, hour: 23, minute: 55, calendar: cal)
                                    } else {
                                        let tomorrow = cal.date(byAdding: .day, value: 1, to: base) ?? base.addingTimeInterval(86_400)
                                        timed = Sea.deadline(on: tomorrow, hour: 9, minute: 0, calendar: cal)
                                    }
                                } else {
                                    timed = Sea.deadline(on: base, hour: 17, minute: 0, calendar: cal)
                                }
                                thing.due = timed
                                m = DeadlineMeta(due: timed, hasTime: true, leadMinutes: nil)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(Ink.rounded(11, .semibold))
                        .foregroundStyle(Ink.brass)
                    }
                }
                HStack {
                    if hasTime || meta?.leadMinutes != nil {
                        let currentMins = Sea.leadMinutes(t, meta: meta)
                        let currentIdx = Self.timedLeadStops.enumerated().min(by: { abs($0.element - currentMins) < abs($1.element - currentMins) })?.offset ?? 0
                        Stepper(value: Binding(get: { currentIdx }, set: { idx in
                            let mins = Self.timedLeadStops[min(Self.timedLeadStops.count - 1, max(0, idx))]
                            model.updateWithDeadline(t.id) { thing, m in
                                guard let d = thing.due else { return }
                                let keepTime = Sea.hasTime(thing, meta: m)
                                if mins >= 1440 && mins % 1440 == 0 {
                                    thing.earlyDays = mins / 1440
                                    m = keepTime ? DeadlineMeta(due: d, hasTime: true, leadMinutes: nil) : nil
                                } else {
                                    thing.earlyDays = nil
                                    m = DeadlineMeta(due: d, hasTime: keepTime, leadMinutes: mins)
                                }
                            }
                        }), in: 0...(Self.timedLeadStops.count - 1)) {
                            Text(currentMins == 0
                                 ? (hasTime ? "Surface at deadline" : "Surface at EOD")
                                 : "Surface \(Say.lead(currentMins, hasTime: true)) early")
                                .font(Ink.rounded(11.5, .medium))
                                .foregroundStyle(Ink.ivory)
                        }
                    } else {
                        Stepper(value: Binding(get: { Sea.leadDays(t) }, set: { v in
                            model.updateWithDeadline(t.id) { thing, m in
                                thing.earlyDays = v
                                if m?.leadMinutes != nil { m = nil }
                            }
                        }), in: 0...60) {
                            Text(Sea.leadDays(t) == 0 ? "Surface on the day" : "Surface \(Sea.leadDays(t))d early")
                                .font(Ink.rounded(11.5, .medium))
                                .foregroundStyle(Ink.ivory)
                        }
                    }
                    if isManual {
                        Button("Auto") {
                            model.updateWithDeadline(t.id) { thing, m in
                                thing.earlyDays = nil
                                if let d = thing.due, Sea.hasTime(thing, meta: m) {
                                    m = DeadlineMeta(due: d, hasTime: true, leadMinutes: nil)
                                } else {
                                    m = nil
                                }
                            }
                        }.buttonStyle(.plain).font(Ink.rounded(10.5, .semibold)).foregroundStyle(Ink.teal)
                            .hint("Let buoyancy decide again.")
                    } else {
                        Text("Auto").font(Ink.rounded(10.5, .medium)).foregroundStyle(Ink.dim)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Ink.card, in: RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Ink.hairline))
                            .hint("Set by buoyancy. Use the arrows to choose.")
                    }
                }
                if t.kind == .task && model.showWeatherClouds {
                    let stack = model.buoyStacks.first(where: { $0.members.contains(t.id) })
                    let targetIDs = stack?.members ?? [t.id]
                    let cloudHidden = targetIDs.allSatisfy { model.hiddenClouds.contains($0) }
                    HStack(spacing: 6) {
                        Image(systemName: cloudHidden ? "cloud.slash" : "cloud.rain")
                            .font(.system(size: 11))
                            .foregroundStyle(cloudHidden ? Ink.dim : Ink.teal)
                        Text("Weather cloud")
                            .font(Ink.rounded(11.5, .medium))
                            .foregroundStyle(Ink.dim)
                        Spacer()
                        Button(cloudHidden ? "Show" : "Hide") {
                            model.setCloudsHidden(!cloudHidden, for: targetIDs)
                        }
                        .buttonStyle(.plain)
                        .font(Ink.rounded(11, .semibold))
                        .foregroundStyle(cloudHidden ? Ink.teal : Ink.ivory.opacity(0.85))
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(Ink.card, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Ink.hairline))
                    }
                    .hint("You can also drag or scroll a cloud away in the sea.")
                }
            }
        } else {
            Button {
                let target = Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now
                model.updateWithDeadline(t.id) { thing, m in
                    thing.due = Sea.deadline(on: target); thing.pinned = false; m = nil
                }
            } label: {
                Label("Add deadline", systemImage: "calendar.badge.plus")
            }.buttonStyle(.plain).foregroundStyle(Ink.dim).font(Ink.rounded(12, .medium))
            .hint("It surfaces before the deadline.")
        }
    }
}

/// Hold-to-peek brass chronometer: drag right to preview how the sea rises over the next 90 days; springs back to Now on release.
/// Strictly read-only — never modifies any stored item.
struct TideScrubDial: View {
    @ObservedObject var model: SeaModel
    @State private var displayDays: Double = 0
    @State private var lastMilestone: Int = 0
    @GestureState private var isDragging = false

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    private var readout: String {
        let d = Int(displayDays.rounded())
        if d <= 0 { return "Now" }
        let future = Calendar.current.date(byAdding: .day, value: d, to: .now) ?? .now
        return "+\(d)d · \(Self.dateFmt.string(from: future))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("TIDE SCRUB")
                    .font(Ink.mono(9.5, .semibold))
                    .tracking(1.0)
                    .foregroundStyle(displayDays > 0.5 ? Ink.brass : Ink.dim)
                Spacer()
                Text(readout)
                    .font(Ink.mono(10, .medium))
                    .monospacedDigit()
                    .foregroundStyle(displayDays > 0.5 ? Ink.brass : Ink.dim)
            }

            GeometryReader { geo in
                let w = max(40, geo.size.width)
                let frac = CGFloat(min(1, max(0, displayDays / Sea.thermoclineDays)))
                let thumbX = 7 + frac * (w - 14)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Ink.inset)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(displayDays > 0.5 ? Ink.brass.opacity(0.45) : Ink.hairline))
                    // Brass vernier dial ticks (Now, 1w, 1m, 2m, 3m)
                    Canvas { ctx, size in
                        let stops: [(CGFloat, Bool)] = [
                            (0.0, true), (7.0 / 90.0, false), (14.0 / 90.0, false),
                            (30.0 / 90.0, true), (60.0 / 90.0, false), (1.0, true)
                        ]
                        for (s, major) in stops {
                            let x = 7 + s * (size.width - 14)
                            let h: CGFloat = major ? 10 : 6
                            let y0 = (size.height - h) / 2
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: y0))
                            p.addLine(to: CGPoint(x: x, y: y0 + h))
                            ctx.stroke(p, with: .color(Ink.ivory.opacity(major ? 0.34 : 0.16)), lineWidth: major ? 1.1 : 0.8)
                        }
                    }
                    // Warm illuminated sweep trail from Now to handle
                    Capsule()
                        .fill(LinearGradient(colors: [Ink.teal.opacity(0.45), Ink.brass.opacity(0.85)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, thumbX - 7), height: 3)
                        .offset(x: 7)
                    // Brass vernier thumb knob
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(colors: [Ink.ivory, Ink.brass], startPoint: .top, endPoint: .bottom))
                        .frame(width: 8, height: 16)
                        .shadow(color: Ink.brass.opacity(displayDays > 0.5 ? 0.65 : 0.25), radius: 3)
                        .offset(x: thumbX - 4)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isDragging) { _, state, _ in state = true }
                        .onChanged { v in
                            let raw = Double(min(1, max(0, (v.location.x - 7) / max(1, w - 14))))
                            let days = raw * Sea.thermoclineDays
                            model.previewScrubbing = true
                            model.previewDaysOffset = days
                            displayDays = days
                            let milestone = days >= 88 ? 3 : (days >= 30 ? 2 : (days >= 7 ? 1 : 0))
                            if milestone != lastMilestone {
                                lastMilestone = milestone
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            }
                        }
                        .onEnded { _ in
                            endScrub()
                        }
                )
            }
            .frame(height: 26)
            .onChange(of: isDragging) { if !isDragging { endScrub() } }
            .onDisappear { model.previewScrubbing = false; model.previewDaysOffset = 0; displayDays = 0; lastMilestone = 0 }

            HStack {
                Text("Now")
                Spacer()
                Text("1m")
                Spacer()
                Text("3m")
            }
            .font(Ink.mono(8.5, .regular))
            .foregroundStyle(Ink.dim.opacity(0.62))
            .padding(.horizontal, 2)
        }
        .onAppear { if model.previewDaysOffset > 0 { displayDays = model.previewDaysOffset } }
        .help("Hold and drag to peek up to 90 days ahead. Release to return to Now.")
    }

    private func endScrub() {
        model.previewScrubbing = false
        lastMilestone = 0
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            displayDays = 0
        }
    }
}

/// A tiny handcrafted tapered maritime buoy or bioluminescent creature matching the sea artwork for lists and the inspector.
struct Emblem: View {
    let thing: Thing
    var meta: DeadlineMeta? = nil
    var body: some View {
        let up = Sea.isUp(thing, meta: meta)
        let species = ThingNode.creatureSpecies(for: thing.id)
        let creatureCol = Color(nsColor: ThingNode.creatureColor(for: thing.id))
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w / 2, cy = h / 2
            let scale = 0.72 + CGFloat(thing.buoyancy) * 0.28
            let u = min(w, h) * 0.44 * scale
            if thing.kind == .task {
                // Tapered steel lattice mast
                var mast = Path()
                mast.move(to: CGPoint(x: cx - u * 0.36, y: cy - u * 0.04))
                mast.addLine(to: CGPoint(x: cx - u * 0.16, y: cy - u * 0.78))
                mast.addLine(to: CGPoint(x: cx + u * 0.16, y: cy - u * 0.78))
                mast.addLine(to: CGPoint(x: cx + u * 0.36, y: cy - u * 0.04))
                ctx.stroke(mast, with: .color(up ? Color(red: 0.70, green: 0.75, blue: 0.79) : Color(red: 0.42, green: 0.62, blue: 0.74)), lineWidth: max(0.9, u * 0.11))

                // Top brass beacon collar + warm lantern bulb
                let cap = CGRect(x: cx - u * 0.24, y: cy - u * 0.86, width: u * 0.48, height: u * 0.14)
                ctx.fill(Path(roundedRect: cap, cornerRadius: 0.9), with: .color(Ink.brass))
                let bulb = CGRect(x: cx - u * 0.17, y: cy - u * 1.06, width: u * 0.34, height: u * 0.24)
                ctx.fill(Path(ellipseIn: bulb), with: .color(up ? Color(red: 1.0, green: 0.96, blue: 0.82) : Ink.teal))

                // Tapered chamfered maritime hull
                var hull = Path()
                hull.move(to: CGPoint(x: cx - u * 0.56, y: cy - u * 0.08))
                hull.addLine(to: CGPoint(x: cx + u * 0.56, y: cy - u * 0.08))
                hull.addLine(to: CGPoint(x: cx + u * 0.82, y: cy + u * 0.44))
                hull.addLine(to: CGPoint(x: cx + u * 0.46, y: cy + u * 0.84))
                hull.addLine(to: CGPoint(x: cx - u * 0.46, y: cy + u * 0.84))
                hull.addLine(to: CGPoint(x: cx - u * 0.82, y: cy + u * 0.44))
                hull.closeSubpath()

                let bodyGrad: [Color] = up
                    ? [Ink.ivory, Color(red: 0.86, green: 0.88, blue: 0.87), Color(red: 0.50, green: 0.60, blue: 0.66)]
                    : [Color(red: 0.80, green: 0.92, blue: 0.98), Color(red: 0.34, green: 0.58, blue: 0.74), Color(red: 0.14, green: 0.30, blue: 0.46)]
                ctx.fill(hull, with: .linearGradient(Gradient(colors: bodyGrad), startPoint: CGPoint(x: cx + u * 0.5, y: cy - u * 0.2), endPoint: CGPoint(x: cx - u * 0.6, y: cy + u * 0.85)))

                // Clipped maritime vermilion / pelagic teal signal band
                ctx.drawLayer { layer in
                    layer.clip(to: hull)
                    let bandRect = CGRect(x: cx - u, y: cy + u * 0.24, width: u * 2, height: u * 0.34)
                    layer.fill(Path(bandRect), with: .color(up ? Ink.coral : Ink.teal))
                    var brassTrim = Path()
                    brassTrim.move(to: CGPoint(x: cx - u, y: cy + u * 0.24))
                    brassTrim.addLine(to: CGPoint(x: cx + u, y: cy + u * 0.24))
                    layer.stroke(brassTrim, with: .color(Ink.brass.opacity(0.85)), lineWidth: 0.9)
                }
            } else {
                // Soft bioluminescent aura
                let glowRect = CGRect(x: cx - u * 1.15, y: cy - u * 1.15, width: u * 2.3, height: u * 2.3)
                ctx.fill(Path(ellipseIn: glowRect), with: .radialGradient(Gradient(colors: [creatureCol.opacity(0.32), .clear]), center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: u * 1.15))

                switch species {
                case 0: // Sea Angel
                    for dir in [-1.0, 1.0] as [CGFloat] {
                        var wing = Path()
                        wing.move(to: CGPoint(x: cx + dir * u * 0.18, y: cy - u * 0.14))
                        wing.addQuadCurve(to: CGPoint(x: cx + dir * u * 0.96, y: cy + u * 0.10), control: CGPoint(x: cx + dir * u * 0.78, y: cy - u * 0.44))
                        wing.addQuadCurve(to: CGPoint(x: cx + dir * u * 0.16, y: cy + u * 0.28), control: CGPoint(x: cx + dir * u * 0.66, y: cy + u * 0.42))
                        wing.closeSubpath()
                        ctx.fill(wing, with: .color(creatureCol.opacity(0.60)))
                    }
                    var body = Path()
                    body.move(to: CGPoint(x: cx, y: cy - u * 0.84))
                    body.addQuadCurve(to: CGPoint(x: cx + u * 0.42, y: cy - u * 0.08), control: CGPoint(x: cx + u * 0.44, y: cy - u * 0.60))
                    body.addQuadCurve(to: CGPoint(x: cx, y: cy + u * 0.90), control: CGPoint(x: cx + u * 0.34, y: cy + u * 0.56))
                    body.addQuadCurve(to: CGPoint(x: cx - u * 0.42, y: cy - u * 0.08), control: CGPoint(x: cx - u * 0.34, y: cy + u * 0.56))
                    body.addQuadCurve(to: CGPoint(x: cx, y: cy - u * 0.84), control: CGPoint(x: cx - u * 0.44, y: cy - u * 0.60))
                    body.closeSubpath()
                    ctx.fill(body, with: .radialGradient(Gradient(colors: [.white.opacity(0.95), creatureCol.opacity(0.88), creatureCol.opacity(0.55)]), center: CGPoint(x: cx, y: cy - u * 0.18), startRadius: 0, endRadius: u))

                case 1: // Comb Jelly
                    let oval = CGRect(x: cx - u * 0.64, y: cy - u * 0.82, width: u * 1.28, height: u * 1.62)
                    ctx.fill(Path(ellipseIn: oval), with: .radialGradient(Gradient(colors: [.white.opacity(0.90), creatureCol.opacity(0.80), creatureCol.opacity(0.42)]), center: CGPoint(x: cx, y: cy - u * 0.22), startRadius: 0, endRadius: u * 0.95))
                    for dx in [-0.30, 0.0, 0.30] as [CGFloat] {
                        var rib = Path()
                        rib.move(to: CGPoint(x: cx + dx * u * 0.5, y: cy - u * 0.72))
                        rib.addQuadCurve(to: CGPoint(x: cx + dx * u * 0.5, y: cy + u * 0.72), control: CGPoint(x: cx + dx * u * 1.35, y: cy))
                        ctx.stroke(rib, with: .color(.white.opacity(0.68)), lineWidth: 0.85)
                    }

                case 3: // Glass Nautilus
                    let shell = CGRect(x: cx - u * 0.74, y: cy - u * 0.74, width: u * 1.48, height: u * 1.48)
                    ctx.fill(Path(ellipseIn: shell), with: .radialGradient(Gradient(colors: [.white.opacity(0.92), creatureCol.opacity(0.82), creatureCol.opacity(0.45)]), center: CGPoint(x: cx - u * 0.12, y: cy - u * 0.18), startRadius: 0, endRadius: u * 0.85))
                    var spiral = Path()
                    spiral.addArc(center: CGPoint(x: cx + u * 0.06, y: cy + u * 0.04), radius: u * 0.44, startAngle: .degrees(10), endAngle: .degrees(300), clockwise: false)
                    ctx.stroke(spiral, with: .color(.white.opacity(0.75)), lineWidth: 1.0)
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - u * 0.18, y: cy - u * 0.18, width: u * 0.36, height: u * 0.36)), with: .color(.white.opacity(0.82)))

                default: // 2: Ribbon Medusa
                    for i in -1...1 {
                        var p = Path()
                        let tx = cx + CGFloat(i) * u * 0.36
                        p.move(to: CGPoint(x: tx, y: cy + u * 0.08))
                        p.addQuadCurve(to: CGPoint(x: tx + CGFloat(i) * u * 0.14, y: cy + u * 0.92), control: CGPoint(x: tx - CGFloat(i) * u * 0.18, y: cy + u * 0.52))
                        ctx.stroke(p, with: .color(creatureCol.opacity(0.75)), lineWidth: 1.05)
                    }
                    var bell = Path()
                    bell.move(to: CGPoint(x: cx - u * 0.78, y: cy + u * 0.10))
                    bell.addQuadCurve(to: CGPoint(x: cx, y: cy - u * 0.84), control: CGPoint(x: cx - u * 0.78, y: cy - u * 0.84))
                    bell.addQuadCurve(to: CGPoint(x: cx + u * 0.78, y: cy + u * 0.10), control: CGPoint(x: cx + u * 0.78, y: cy - u * 0.84))
                    bell.addQuadCurve(to: CGPoint(x: cx, y: cy + u * 0.16), control: CGPoint(x: cx + u * 0.38, y: cy + u * 0.28))
                    bell.addQuadCurve(to: CGPoint(x: cx - u * 0.78, y: cy + u * 0.10), control: CGPoint(x: cx - u * 0.38, y: cy + u * 0.28))
                    bell.closeSubpath()
                    ctx.fill(bell, with: .radialGradient(Gradient(colors: [.white.opacity(0.95), creatureCol.opacity(0.86), creatureCol.opacity(0.56)]), center: CGPoint(x: cx + u * 0.12, y: cy - u * 0.34), startRadius: 0, endRadius: u * 0.92))
                }
            }
        }
    }
}

/// When things come back up, in order. The window's calm list view.
struct TideTable: View {
    @ObservedObject var model: SeaModel
    let showInSea: () -> Void
    var body: some View {
        let now = Date()
        let groups = Dictionary(grouping: model.things) { Sea.zone(days: Sea.daysUntilUp($0, meta: model.deadlineMeta(for: $0), now: now)) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Zone.allCases, id: \.self) { zone in
                    if let items = groups[zone], !items.isEmpty {
                        let sorted: [Thing] = zone == .surface
                            ? items.sorted {
                                let u0 = Sea.urgency($0, meta: model.deadlineMeta(for: $0), now: now)
                                let u1 = Sea.urgency($1, meta: model.deadlineMeta(for: $1), now: now)
                                if u0 != u1 { return u0 > u1 }
                                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                            }
                            : items.sorted { Sea.fathom($0, meta: model.deadlineMeta(for: $0), now: now) < Sea.fathom($1, meta: model.deadlineMeta(for: $1), now: now) }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(zone.rawValue).font(Ink.rounded(12, .semibold)).foregroundStyle(Ink.dim)
                            ForEach(sorted) { t in
                                let meta = model.deadlineMeta(for: t)
                                Button { model.openInWindow(t.id) } label: {
                                    HStack(spacing: 10) {
                                        Emblem(thing: t, meta: meta).frame(width: 22, height: 22)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(t.title).font(.system(size: 13)).foregroundStyle(Ink.ivory)
                                            if !model.description(t.id).isEmpty {
                                                Text(model.description(t.id)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        Text(Say.whereIs(t, meta: meta, now: now)).font(Ink.mono(10.5, .regular)).foregroundStyle(Ink.dim)
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.hairline))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                if model.things.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("The sea is empty.").foregroundStyle(Ink.dim)
                        Button { showInSea(); model.openCapture(.chart) } label: { Label("Add something", systemImage: "plus") }
                            .buttonStyle(BevelButtonStyle(tint: Ink.brass))
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 28).padding(.vertical, 24)
            .frame(maxWidth: .infinity)   // one centred column, the same on every tab
        }
    }
}

struct SettingsPane: View {
    @ObservedObject var model: SeaModel
    @ObservedObject var updates: SubmarineUpdates
    @ObservedObject private var tips = Tips.shared
    @ObservedObject private var soundEffects = SoundEffects.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @AppStorage(SeaScene.popupReachKey) private var popupReach: Double = 3
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                card {
                    Toggle("Open Submarine when you sign in", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { try? LaunchAtLogin.setEnabled(launchAtLogin) }
                        .disabled(!LaunchAtLogin.isSupported)
                    Toggle("Sound effects", isOn: $soundEffects.enabled)
                    Toggle("Show weather clouds", isOn: $model.showWeatherClouds)
                    Rectangle().fill(Ink.hairline).frame(height: 1)
                    HStack {
                        // The same setting as the ruler's knob, as a menu, for the keyboard and VoiceOver. A depth dragged
                        // between ticks is listed too, so the menu always shows what's set.
                        let reach = SeaScene.popupReachRange.contains(popupReach) ? popupReach : SeaScene.popupReachDefault
                        let options = (DepthRuler.ticks.map(\.days) + [reach]).reduce(into: [Double]()) { if !$0.contains($1) { $0.append($1) } }.sorted()
                        VStack(alignment: .leading, spacing: 2) {
                            Picker("Menu bar sea shows the next", selection: Binding(get: { reach }, set: { popupReach = $0 })) {
                                ForEach(options, id: \.self) { Text(DepthRuler.name($0)).tag($0) }
                            }
                            .fixedSize()
                            .tint(Ink.brass)
                            Text("Or drag the brass knob on the ruler at the water's right edge.")
                                .font(.system(size: 11)).foregroundStyle(Ink.dim)
                        }
                        Spacer()
                        Button("Reset") { popupReach = SeaScene.popupReachDefault }
                            .disabled(popupReach == SeaScene.popupReachDefault || !SeaScene.popupReachRange.contains(popupReach))
                    }
                    Rectangle().fill(Ink.hairline).frame(height: 1)
                    HStack {
                        Text("Sea file")
                        Spacer()
                        Text((model.store.url.path as NSString).abbreviatingWithTildeInPath).font(Ink.mono(11)).foregroundStyle(Ink.dim)
                            .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([model.store.url]) }
                    }
                    if let problem = model.problem { Text(problem).foregroundStyle(Ink.coral) }
                }
                card {
                    HStack {
                        Text("Submarine \(updates.version)")
                        Spacer()
                        if updates.isConfigured {
                            Button("Check for Updates…") { updates.check() }
                                .disabled(!updates.canCheck)
                        } else {
                            Link("View releases", destination: SubmarineUpdates.releasePage)
                        }
                    }
                    if let ready = updates.readyVersion {
                        HStack {
                            Text("Submarine \(ready) is downloaded and ready.").foregroundStyle(Ink.dim)
                            Spacer()
                            Button("Restart to Update") { updates.restartToUpdate() }
                        }
                    }
                    if updates.isConfigured {
                        Toggle("Check for updates automatically", isOn: Binding(
                            get: { updates.checksAutomatically }, set: { updates.setChecksAutomatically($0) }
                        ))
                    }
                }
                card {
                    Text("Getting started").font(Ink.rounded(12, .semibold)).foregroundStyle(Ink.dim)
                    Toggle("Show short tips as I go", isOn: $tips.enabled)
                    HStack {
                        Button("Show tips again") { tips.reset() }
                        Button("Show the welcome again") { model.showWelcome() }
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 28).padding(.vertical, 24)
            .frame(maxWidth: .infinity)   // one centred column, the same on every tab
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .toggleStyle(RowSwitch()).font(.system(size: 12.5)).foregroundStyle(Ink.ivory)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.hairline))
    }
}

/// A settings row: the label on the left and a brass switch lined up on the right, like every other row.
struct RowSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Toggle(isOn: configuration.$isOn) { configuration.label }   // keeps its name for VoiceOver
                .labelsHidden().toggleStyle(.switch).tint(Ink.brass)
        }
    }
}

enum LaunchAtLogin {
    static var isSupported: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    static var isEnabled: Bool { isSupported && [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) }
    static func setEnabled(_ enabled: Bool) throws {
        guard isSupported else { return }
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}


// MARK: - Recently settled: everything settled or discarded in the last 30 days

struct RecentlySettled: View {
    @ObservedObject var model: SeaModel
    @State private var confirmEmpty = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Settled and discarded things wait here for 30 days, then they're gone for good.").foregroundStyle(Ink.dim).font(.system(size: 12))
                    Spacer()
                    if !model.gone.isEmpty {
                        Button("Empty") { confirmEmpty = true }.buttonStyle(.plain).foregroundStyle(Ink.coral).font(Ink.rounded(12, .semibold))
                    }
                }
                if model.gone.isEmpty { Text("Nothing here yet.").foregroundStyle(Ink.dim).padding(.top, 20) }
                ForEach(model.gone) { g in
                    HStack(spacing: 10) {
                        Image(systemName: g.how == .settled ? "bird" : "water.waves").foregroundStyle(g.how == .settled ? Ink.brass : Ink.teal).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.thing.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.ivory)
                            if !model.description(g.id).isEmpty {
                                Text(model.description(g.id)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
                            }
                            Text("\(g.how == .settled ? "Settled" : "Discarded") \(Say.ago(g.at)) · \(deletesIn(g.at))")
                                .font(Ink.rounded(11, .regular)).monospacedDigit().foregroundStyle(Ink.dim)
                        }
                        Spacer()
                        Button("Restore") { model.restore(g.id) }.buttonStyle(BevelButtonStyle(tint: Ink.teal))
                        Button { model.deleteForever(g.id) } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Ink.dim).help("Delete forever")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.hairline))
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 28).padding(.vertical, 24)
            .frame(maxWidth: .infinity)   // one centred column, the same on every tab
        }
        .confirmationDialog("Delete everything in Recently settled for good?", isPresented: $confirmEmpty) {
            Button("Delete forever", role: .destructive) { model.emptyRecentlySettled() }
        }
    }
    private func deletesIn(_ date: Date) -> String {
        let remaining = max(0, Int(ceil(SeaFile.keepGoneDays - max(0, Date().timeIntervalSince(date)) / 86_400)))
        if remaining == 0 { return "deletes today" }
        return remaining == 1 ? "deletes in 1 day" : "deletes in \(remaining) days"
    }
}

// MARK: - Connections: the submarine's radio room

@MainActor final class Radio: ObservableObject {
    struct Station: Identifiable { let host: Host; let installed: Bool; let connected: Bool; let lastUse: Date?; var id: String { host.id } }
    @Published private(set) var stations: [Station] = []
    @Published private(set) var answering = false
    @Published private(set) var note: [Host: String] = [:]
    @Published private(set) var busy: Host?

    func refresh(runSelfTest: Bool = false) {
        stations = Host.allCases.map { Station(host: $0, installed: Connections.isInstalled($0), connected: Connections.isConnected($0), lastUse: Connections.lastUse($0)) }
        guard runSelfTest else { return }
        DispatchQueue.global(qos: .utility).async {
            let ok = Connections.selfTest()
            DispatchQueue.main.async { self.answering = ok }
        }
    }

    func toggle(_ station: Station) {
        busy = station.host
        let host = station.host, connected = station.connected
        DispatchQueue.global(qos: .userInitiated).async {
            let message: String
            do { message = (connected ? try Connections.disconnect(host) : try Connections.connect(host)).message }
            catch { message = "That didn't work: \(error.localizedDescription)" }
            DispatchQueue.main.async { self.note[host] = message; self.busy = nil; self.refresh(runSelfTest: true) }
        }
    }
}

struct ConnectionsPane: View {
    @ObservedObject var services: Services
    @StateObject private var radio = Radio()
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Let your AI apps drop things into your sea and read it. Nothing happens unless you ask them to.")
                    .font(.system(size: 12)).foregroundStyle(Ink.dim)
                ForEach(radio.stations.filter(\.installed)) { station(row: $0) }
                let missing = radio.stations.filter { !$0.installed }
                if !missing.isEmpty {
                    DisclosureGroup("Not on this Mac") {
                        ForEach(missing) { Text($0.host.label).foregroundStyle(Ink.dim).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading) }
                    }.font(Ink.rounded(12, .medium)).foregroundStyle(Ink.dim)
                }
                Rectangle().fill(Ink.hairline).frame(height: 1).padding(.vertical, 4)
                notifications
                calendar
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 28).padding(.vertical, 24)
            .frame(maxWidth: .infinity)   // one centred column, the same on every tab
        }
        .onAppear { radio.refresh(runSelfTest: true); services.loadCalendars() }
        .onReceive(tick) { _ in radio.refresh(runSelfTest: false) }
    }

    private func light(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 9, height: 9).shadow(color: color.opacity(0.65), radius: 3.5)
    }

    @ViewBuilder private func station(row: Radio.Station) -> some View {
        let color: Color = !row.connected ? .gray.opacity(0.4) : row.lastUse != nil ? Ink.seafoam : Ink.brass
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                light(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.host.label).font(Ink.rounded(13, .semibold)).foregroundStyle(Ink.ivory)
                    Text(status(row)).font(.system(size: 11.5)).foregroundStyle(Ink.dim)
                }
                Spacer()
                if radio.busy == row.host { ProgressView().controlSize(.small) }
                Button(row.connected ? "Disconnect" : "Connect") { radio.toggle(row) }
                    .buttonStyle(BevelButtonStyle(tint: row.connected ? Ink.ivory.opacity(0.88) : Ink.brass))
                    .disabled(radio.busy != nil)
            }
            if let note = radio.note[row.host] { Text(note).font(.system(size: 11.5)).foregroundStyle(Ink.teal) }
            if row.connected {
                HStack(spacing: 6) {
                    Text("Try: “Put ‘renew passport, due Jan 30’ in Submarine.”").font(.system(size: 11.5)).foregroundStyle(Ink.ivory.opacity(0.82))
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("Put 'renew passport, due Jan 30' in Submarine.", forType: .string) } label: {
                        Image(systemName: "doc.on.doc")
                    }.buttonStyle(.plain).foregroundStyle(Ink.dim).help("Copy")
                }
            }
            DisclosureGroup("Show details") {
                Text(details(row.host)).font(Ink.mono(10)).foregroundStyle(Ink.dim).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.font(Ink.rounded(11, .medium)).foregroundStyle(Ink.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.hairline))
    }

    private func status(_ row: Radio.Station) -> String {
        guard row.connected else { return row.host.blurb }
        if let used = row.lastUse {
            return "Connected · \(row.host.name) used it \(Say.ago(used))"
        }
        return radio.answering ? "Ready. Open a new \(row.host == .codex ? "Codex session" : row.host == .claude ? "Claude chat" : "session") to start." : "Connected, but Submarine isn't answering yet."
    }

    private func details(_ host: Host) -> String {
        switch host {
        case .claude: return "Builds \(Connections.folder.appendingPathComponent("Submarine.mcpb").path) (a Claude Desktop Extension) and opens it in Claude, which asks you to install it. Submarine doesn't edit Claude's files. Remove it in Claude → Settings → Extensions."
        case .codex: return "Adds this to \(Connections.codexConfig.path) (a backup is made first):\n\n\(Connections.codexBlock)"
        case .claudeCode: return "Runs: claude mcp add --scope user submarine -- \(Connections.launcher.path)"
        }
    }

    private var notifications: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Notifications").font(Ink.rounded(12, .semibold)).foregroundStyle(Ink.dim)
            Toggle("Tell me when a task surfaces", isOn: Binding(get: { services.notifyTasks }, set: { services.setNotifications(tasks: $0, ideas: services.notifyIdeas) }))
            Toggle("Tell me when a creature comes back up", isOn: Binding(get: { services.notifyIdeas }, set: { services.setNotifications(tasks: services.notifyTasks, ideas: $0) }))
            if services.notificationsDenied {
                HStack {
                    Text("Notifications are turned off for Submarine in System Settings.").font(.system(size: 11.5)).foregroundStyle(Ink.coral)
                    Button("Open Notification Settings") { services.openNotificationSettings() }.buttonStyle(.link)
                }
            }
        }
        .toggleStyle(RowSwitch()).font(.system(size: 12.5)).foregroundStyle(Ink.ivory)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.hairline))
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Calendar").font(Ink.rounded(12, .semibold)).foregroundStyle(Ink.dim)
            Toggle("Put tasks with deadlines in my calendar", isOn: Binding(get: { services.calendarOn }, set: { $0 ? services.turnOnCalendar() : services.turnOffCalendar() }))
            if services.calendarOn && services.calendarAccess == .fullAccess {
                Picker("Calendar", selection: Binding(get: { services.calendarID ?? "" }, set: { services.calendarID = $0.isEmpty ? nil : $0 })) {
                    ForEach(services.calendars, id: \.calendarIdentifier) { cal in
                        Text("\(cal.title) — \(cal.source.title)").tag(cal.calendarIdentifier)
                    }
                }
                if !services.calendars.contains(where: { $0.title == "Submarine" }) {
                    Button("Use a new “Submarine” calendar") { services.useNewSubmarineCalendar() }.buttonStyle(.link)
                }
                Text("One event on each deadline, with an alert when it surfaces. \(services.mirrored) in sync.").font(.system(size: 11.5)).foregroundStyle(Ink.dim)
                if !services.hasGoogle {
                    HStack {
                        Text("Use Google Calendar? Add your Google account to your Mac, and its calendars appear here.").font(.system(size: 11.5)).foregroundStyle(Ink.dim)
                        Button("Open Internet Accounts") { services.openInternetAccounts() }.buttonStyle(.link)
                    }
                }
            } else if services.calendarAccess == .denied || services.calendarAccess == .restricted || services.calendarAccess == .writeOnly {
                HStack {
                    Text(calendarGuidanceText).font(.system(size: 11.5)).foregroundStyle(Ink.coral)
                    Button("Open Privacy Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }.buttonStyle(.link)
                }
            }
        }
        .toggleStyle(RowSwitch()).font(.system(size: 12.5)).foregroundStyle(Ink.ivory)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.hairline))
    }

    private var calendarGuidanceText: String {
        switch services.calendarAccess {
        case .restricted: return "Calendar access is restricted on this Mac."
        case .writeOnly: return "Submarine needs full Calendar access to keep events in sync."
        default: return "Calendar access is turned off for Submarine."
        }
    }
}
