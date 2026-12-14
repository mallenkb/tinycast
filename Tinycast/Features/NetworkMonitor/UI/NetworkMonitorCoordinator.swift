import Foundation
import Observation

@MainActor @Observable
final class NetworkMonitorCoordinator {
    private(set) var rate = NetworkTraffic()
    private(set) var history: [NetworkTraffic] = []
    private(set) var days: NetworkUsageStore.Days = [:]
    private(set) var now = Date()
    private(set) var connection: NetworkSnapshot?
    private(set) var processes: NetworkProcesses?
    private(set) var processUnavailable = false
    private(set) var storageError = false
    private(set) var publicAddress: PublicAddress?
    private(set) var lookingUp = false
    private(set) var lookupFailed = false

    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var dirty: Set<NetworkDay> = []
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var lastSampleDate = Date()
    @ObservationIgnored private var lastSave: TimeInterval = 0
    @ObservationIgnored private let store: NetworkUsageStore

    init(
        store: NetworkUsageStore = NetworkUsageStore(
            url: AppPaths.applicationSupport().appending(path: "NetworkUsage.sqlite")
        )
    ) {
        self.store = store
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != (sampling != nil) else { return }
        if enabled {
            sampling = Task { [weak self] in
                while !Task.isCancelled {
                    if let snapshot = await NetworkSampler.snapshot(), !Task.isCancelled {
                        self?.record(snapshot)
                    }
                    if let self, self.needsLoad {
                        await self.load()
                    }
                    try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
                }
            }
            if visible { startReading() }
        } else {
            sampling?.cancel()
            sampling = nil
            setVisible(false)
            save()
            connection = nil
            history = []
            rate = NetworkTraffic()
        }
    }

    func shutdown() async {
        setEnabled(false)
        await saving?.value
    }

    private var needsLoad: Bool {
        !loaded && (lastSave == 0 || ProcessInfo.processInfo.systemUptime - lastSave > 60)
    }

    private func load() async {
        do {
            let saved = try await store.read()
            guard !Task.isCancelled else { return }
            days.merge(saved, uniquingKeysWith: +)
            loaded = true
            lastSave = ProcessInfo.processInfo.systemUptime
            storageError = false
        } catch {
            if !Task.isCancelled {
                lastSave = ProcessInfo.processInfo.systemUptime
                storageError = true
            }
        }
    }

    private func record(_ snapshot: NetworkSnapshot) {
        now = Date()
        let day = NetworkDay(now, calendar: calendar)
        if days[day] == nil {
            if loaded { save() }
            days[day] = NetworkTraffic()
            dirty.insert(day)
        }
        if connection?.name != snapshot.name || connection?.address != snapshot.address { clearLookup() }
        defer {
            connection = snapshot
            lastSampleDate = now
        }
        guard let previous = connection else { return }
        let elapsed = snapshot.time - previous.time
        guard elapsed > 0 else { return }
        let change = snapshot.change(since: previous)
        days[day] = (days[day] ?? NetworkTraffic()) + change
        if change.total > 0 { dirty.insert(day) }
        if elapsed > 5 || now.timeIntervalSince(lastSampleDate) > 5 {
            history.removeAll(keepingCapacity: true)
            rate = NetworkTraffic()
        } else {
            rate = change.rate(seconds: elapsed)
        }
        history.append(rate)
        if history.count > 60 { history.removeFirst() }
        if loaded && snapshot.time - lastSave >= 60 { save() }
    }

    private func save() {
        guard loaded, !dirty.isEmpty else { return }
        lastSave = ProcessInfo.processInfo.systemUptime
        var changes = NetworkUsageStore.Days()
        for day in dirty { changes[day] = days[day] }
        dirty.removeAll()
        let previous = saving
        saving = Task {
            await previous?.value
            do {
                try await store.write(changes)
                storageError = false
            } catch {
                dirty.formUnion(changes.keys)
                storageError = true
            }
        }
    }

    func setVisible(_ shown: Bool) {
        visible = shown
        if shown && sampling != nil {
            startReading()
        } else {
            reading?.cancel()
            reading = nil
            processes = nil
            clearLookup()
        }
    }

    private func startReading() {
        guard reading == nil else { return }
        processUnavailable = false
        reading = Task { [weak self] in
            try? await NetworkProcessReader.monitor { [weak self] sample in
                if !Task.isCancelled { self?.processes = sample }
            }
            if !Task.isCancelled { self?.processUnavailable = true }
        }
    }

    private func clearLookup() {
        lookup?.cancel()
        lookup = nil
        publicAddress = nil
        lookingUp = false
        lookupFailed = false
    }

    func lookupAddress() {
        clearLookup()
        lookingUp = true
        lookup = Task { [weak self] in
            let address = try? await PublicAddress.lookup()
            guard !Task.isCancelled else { return }
            self?.publicAddress = address
            self?.lookupFailed = address == nil
            self?.lookingUp = false
        }
    }
}
