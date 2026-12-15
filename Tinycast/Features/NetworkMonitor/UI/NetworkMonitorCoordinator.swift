import Foundation
import Observation

@MainActor @Observable
final class NetworkMonitorCoordinator {
    private(set) var rate = NetworkTraffic()
    private(set) var history: [NetworkTraffic] = []
    private(set) var days: NetworkUsageStore.Days = [:]
    private(set) var now = Date()
    private(set) var connection: NetworkSnapshot?
    private(set) var publicAddress: PublicAddress?
    private(set) var processes: NetworkProcesses?
    private(set) var processUnavailable = false
    private(set) var storageError = false

    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var dirty: Set<NetworkDay> = []
    @ObservationIgnored private var loaded = false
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
                await NetworkSampler.run { [weak self] snapshot in
                    guard let self, !Task.isCancelled else { return }
                    if let snapshot { record(snapshot) }
                    if needsLoad { await load() }
                }
            }
            startReading()
        } else {
            sampling?.cancel()
            sampling = nil
            reading?.cancel()
            reading = nil
            processes = nil
            processUnavailable = false
            save()
            clearAddress()
            connection = nil
            history = []
            rate = NetworkTraffic()
        }
    }

    func shutdown() async {
        let reader = reading
        setEnabled(false)
        await reader?.value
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

    private func clearAddress() {
        lookup?.cancel()
        lookup = nil
        publicAddress = nil
    }

    private func updateAddress(for snapshot: NetworkSnapshot) {
        if connection?.name != snapshot.name || connection?.address != snapshot.address
            || connection?.wirelessName != snapshot.wirelessName
        {
            clearAddress()
        }
        guard snapshot.address != nil else { return }
        if snapshot.configurationChanged || now.timeIntervalSince(lastSampleDate) > 60 {
            lookup?.cancel()
            lookup = nil
        }
        guard lookup == nil else { return }
        lookup = Task { [weak self] in
            var retry = 30
            while !Task.isCancelled {
                let address = try? await PublicAddress.lookup()
                guard !Task.isCancelled else { return }
                if let address {
                    self?.publicAddress = address
                    retry = 30
                    try? await Task.sleep(for: .seconds(900))
                } else {
                    try? await Task.sleep(for: .seconds(retry))
                    retry = min(300, retry * 2)
                }
            }
        }
    }

    private func record(_ snapshot: NetworkSnapshot) {
        now = Date()
        updateAddress(for: snapshot)
        let day = NetworkDay(now, calendar: calendar)
        if days[day] == nil {
            if loaded { save() }
            days[day] = NetworkTraffic()
            dirty.insert(day)
        }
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

    private func startReading() {
        reading = Task { [weak self] in
            while !Task.isCancelled {
                try? await NetworkProcessReader.monitor { [weak self] sample in
                    guard !Task.isCancelled else { return }
                    self?.processUnavailable = false
                    self?.processes = sample
                }
                guard !Task.isCancelled else { return }
                self?.processes = nil
                self?.processUnavailable = true
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}
