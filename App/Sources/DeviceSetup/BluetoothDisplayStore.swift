import Foundation
import Observation
import CryptoKit
import TesseraeKit

struct BluetoothDisplayRecord: Codable, Equatable, Identifiable {
    let id: String
    var name: String
    var observedServerIDs: Set<String> = []
    var hardwareMAC: String?
    var hardwareKind: String?
    var peripheralID: UUID?
    var chromaProfile: String?
    var mode: BLEScreenMode?
    var modeConfirmedAt: Date?
    var modeChangedAt: Date?
    var batteryMillivolts: Int?
    var batteryRecordedAt: Date?
    var batteryPercent: Int?
    var batteryPercentRecordedAt: Date?
    var firmwareVersion: String?
    var firmwareRecordedAt: Date?
    var previewPNG: Data?
    var photoReceivedAt: Date?

    var photoSupersededByWiFi: Bool {
        guard mode == .wifi else { return false }
        guard let photoReceivedAt, let confirmedAt = modeConfirmedAt ?? modeChangedAt else { return true }
        return confirmedAt >= photoReceivedAt
    }
}

struct DisplayServerRecord: Codable, Equatable {
    // Only a lookup of a locally known BLE identity may populate this field.
    // The different coding key deliberately ignores legacy server-enumerated MACs.
    var associationMAC: String?
    var batteryPercent: Int?
    var batteryRecordedAt: Date?
    var lastSeenAt: Date?
    var previewToken: String?
    var previewChangedAt: Date?
}

struct BluetoothModeReport: Codable, Hashable {
    let displayID: String
    let bluetoothID: String
    let observation: DeviceModeObservation
}

/// Local evidence only. BLE advertisements, keys and server silence never establish a mode.
/// Images retain the original colours and sent crop, saved only after photo_received.
@MainActor @Observable
final class BluetoothDisplayStore {
    private struct Snapshot: Codable {
        var records: [String: BluetoothDisplayRecord] = [:]
        var links: [String: [String: String]] = [:]
        var servers: [String: [String: DisplayServerRecord]] = [:]
        var reportedModes: [String: [String: BluetoothModeReport]]?
    }

    private var snapshot = Snapshot()
    private let fileURL: URL?
    private let receiptDirectoryURL: URL?
    private let isReadOnly: Bool
    private var hasPersistedSnapshot = false
    var activeServerID: String?
    private(set) var storageError: String?

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "BluetoothDisplays/records.plist")
    }

    static var sharedReceiptDirectoryURL: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TesseraeAppGroupIdentifier") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "BluetoothShareReceipts", directoryHint: .isDirectory)
    }

    static var sharedInventoryURL: URL? {
        sharedReceiptDirectoryURL?.deletingLastPathComponent().appending(path: "BluetoothDisplays.plist")
    }

    init(fileURL: URL? = BluetoothDisplayStore.defaultFileURL, receiptDirectoryURL: URL? = nil,
         isReadOnly: Bool = false) {
        self.fileURL = fileURL
        self.receiptDirectoryURL = receiptDirectoryURL
        self.isReadOnly = isReadOnly
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            snapshot = try PropertyListDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
            hasPersistedSnapshot = true
            let linksChanged = discardConflictingLinks()
            // Migrate records saved by versions that waited for a changed server image.
            let previewsChanged = discardSupersededPreviews()
            if linksChanged || previewsChanged { persist() }
            publishSharedInventory()
        } catch {
            storageError = String(localized: "Bluetooth records could not be read.")
        }
    }

    var records: [BluetoothDisplayRecord] { snapshot.records.values.sorted { $0.id < $1.id } }

    func migrateServer(from legacyID: String, to connectionID: String) {
        guard !isReadOnly, legacyID != connectionID else { return }
        if snapshot.links[connectionID] == nil { snapshot.links[connectionID] = snapshot.links[legacyID] }
        if snapshot.servers[connectionID] == nil { snapshot.servers[connectionID] = snapshot.servers[legacyID] }
        if snapshot.reportedModes?[connectionID] == nil, let legacyReports = snapshot.reportedModes?[legacyID] {
            snapshot.reportedModes?[connectionID] = legacyReports
        }
        snapshot.links.removeValue(forKey: legacyID)
        snapshot.servers.removeValue(forKey: legacyID)
        snapshot.reportedModes?.removeValue(forKey: legacyID)
        for id in snapshot.records.keys where snapshot.records[id]?.observedServerIDs.contains(legacyID) == true {
            snapshot.records[id]?.observedServerIDs.remove(legacyID)
            snapshot.records[id]?.observedServerIDs.insert(connectionID)
        }
        if activeServerID == legacyID { activeServerID = connectionID }
        persist()
    }

    /// The durable local records are the outbox. Only resolved identities can be reported.
    func pendingModeReports(displayIDs: [String], serverID: String?, includeStatus: Bool = false) -> [BluetoothModeReport] {
        guard !isReadOnly, hasPersistedSnapshot, let serverID else { return [] }
        return displayIDs.sorted().compactMap { displayID in
            guard let record = record(for: displayID, serverID: serverID),
                  let mode = record.mode, let date = record.modeConfirmedAt,
                  let reportedMode = DeviceModeObservation.Mode(rawValue: mode.rawValue) else { return nil }
            let battery = includeStatus ? record.batteryPercent.flatMap { percent in
                record.batteryPercentRecordedAt.map { DeviceModeObservation.Battery(percent: percent, observedAt: $0) }
            } : nil
            let firmware = includeStatus ? record.firmwareVersion.flatMap { version in
                record.firmwareRecordedAt.map { DeviceModeObservation.Firmware(version: version, observedAt: $0) }
            } : nil
            let report = BluetoothModeReport(displayID: displayID, bluetoothID: record.id,
                observation: DeviceModeObservation(mode: reportedMode, observedAt: date, battery: battery, firmware: firmware))
            return snapshot.reportedModes?[serverID]?[displayID] == report ? nil : report
        }
    }

    func markModeReported(_ report: BluetoothModeReport, serverID: String) {
        var reports = snapshot.reportedModes ?? [:]
        reports[serverID, default: [:]][report.displayID] = report
        snapshot.reportedModes = reports
        persist()
    }

    func record(for peripheralID: UUID) -> BluetoothDisplayRecord? {
        let matches = records.filter { $0.peripheralID == peripheralID }
        return matches.count == 1 ? matches.first : nil
    }

    // Calibration belongs to the authenticated display, across connections and server changes.
    func chromaProfile(for deviceID: String) -> PicPakChroma16Encoder.Profile {
        snapshot.records[deviceID]?.chromaProfile.flatMap(PicPakChroma16Encoder.Profile.init(rawValue:)) ?? .a
    }

    func setChromaProfile(_ profile: PicPakChroma16Encoder.Profile, for deviceID: String) {
        guard !isReadOnly, snapshot.records[deviceID] != nil, chromaProfile(for: deviceID) != profile else { return }
        snapshot.records[deviceID]?.chromaProfile = profile.rawValue
        persist()
    }

    /// The app publishes metadata only. The extension reads it without overwriting inventory or previews.
    func publishSharedInventory(to url: URL? = BluetoothDisplayStore.sharedInventoryURL) {
        guard !isReadOnly, fileURL == Self.defaultFileURL, let url else { return }
        do {
            var metadata = snapshot
            for id in metadata.records.keys { metadata.records[id]?.previewPNG = nil }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListEncoder().encode(metadata).write(to: url,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            storageError = String(localized: "Bluetooth devices could not be shared with the Share Sheet.")
        }
    }

    /// A cosmetic hint only; a partial broadcast suffix never establishes identity or mode.
    func hardwareHint(code: UInt8, suffix: String) -> BLESetupHardware? {
        guard suffix.utf8.count == 6 else { return nil }
        let matches = records.filter {
            hardwareMAC(for: $0)?.replacingOccurrences(of: ":", with: "").hasSuffix(suffix.lowercased()) == true
        }
        guard matches.count == 1, let match = matches.first,
              let kind = match.hardwareKind ?? (DeviceHardwareIdentity.picPakMAC(bluetoothID: match.id) == nil ? nil : "picpak_4_2")
        else { return nil }
        let hardware = BLESetupHardware.resolve(code: code, model: kind)
        if case .unknown = hardware { return nil }
        return hardware
    }

    private func hardwareMAC(for record: BluetoothDisplayRecord) -> String? {
        record.hardwareMAC ?? DeviceHardwareIdentity.picPakMAC(bluetoothID: record.id)
    }

    func record(for displayID: String, serverID: String?) -> BluetoothDisplayRecord? {
        guard let serverID else { return nil }
        if let linkedID = snapshot.links[serverID]?[displayID] {
            return snapshot.records[linkedID] // Empty ID explicitly disables automatic association.
        }
        let serverMAC = snapshot.servers[serverID]?[displayID]?.associationMAC
        if let exact = snapshot.records[displayID], exact.observedServerIDs.contains(serverID),
           snapshot.links[serverID]?.contains(where: { $0.key != displayID && $0.value == exact.id }) != true {
            let bluetoothMAC = exact.hardwareMAC ?? DeviceHardwareIdentity.picPakMAC(bluetoothID: exact.id)
            // Native firmware already uses its canonical server ID over BLE.
            // Preserve that path unless complete hardware identities conflict.
            if serverMAC == nil || bluetoothMAC == nil || serverMAC == bluetoothMAC { return exact }
        }
        if let mac = serverMAC {
            // Refuse ambiguous inventories or competing BLE identities, even if names agree.
            guard snapshot.servers[serverID]?.values.filter({ $0.associationMAC == mac }).count == 1 else { return nil }
            let matches = snapshot.records.values.filter {
                ($0.hardwareMAC ?? DeviceHardwareIdentity.picPakMAC(bluetoothID: $0.id)) == mac
            }
            guard matches.count == 1, let match = matches.first,
                  snapshot.links[serverID]?.contains(where: { $0.key != displayID && $0.value == match.id }) != true
            else { return nil }
            return match
        }
        return nil
    }

    func link(_ bluetoothID: String?, to displayID: String, serverID: String) {
        if let bluetoothID, snapshot.records[bluetoothID] == nil { return }
        if let bluetoothID, let record = snapshot.records[bluetoothID],
           let mac = snapshot.servers[serverID]?[displayID]?.associationMAC,
           let recordedMAC = hardwareMAC(for: record), mac != recordedMAC { return }
        var links = snapshot.links[serverID] ?? [:]
        if let bluetoothID {
            for key in Array(links.keys) where links[key] == bluetoothID { links[key] = "" }
            // Also suppress an automatic exact-ID association to a different display.
            if bluetoothID != displayID { links[bluetoothID] = "" }
        }
        links[displayID] = bluetoothID ?? ""
        snapshot.links[serverID] = links
        persist()
    }

    func observe(deviceID: String, name: String, mode: BLEScreenMode?, batteryMillivolts: Int?,
                 batteryPercent: Int? = nil, hardwareMAC: String? = nil, hardwareKind: String? = nil,
                 peripheralID: UUID? = nil, firmwareVersion: String? = nil, firmwareRecordedAt: Date? = nil,
                 at date: Date = Date()) {
        var record = snapshot.records[deviceID] ?? BluetoothDisplayRecord(id: deviceID, name: name)
        record.name = name
        if let hardwareKind { record.hardwareKind = hardwareKind }
        if let peripheralID { record.peripheralID = peripheralID }
        if let mac = DeviceHardwareIdentity.normalizedMAC(hardwareMAC)
            ?? DeviceHardwareIdentity.picPakMAC(bluetoothID: deviceID) {
            record.hardwareMAC = mac
        }
        if let activeServerID { record.observedServerIDs.insert(activeServerID) }
        if let mode {
            if record.mode != mode || record.modeChangedAt == nil {
                record.modeChangedAt = date
            }
            record.modeConfirmedAt = date
            record.mode = mode
            if mode == .wifi {
                // Confirmed Wi-Fi selects server previews even when its image is unchanged.
                record.previewPNG = nil
                record.photoReceivedAt = nil
            }
        }
        if let batteryMillivolts, (2500...5000).contains(batteryMillivolts),
           record.batteryRecordedAt.map({ date >= $0 }) ?? true {
            record.batteryMillivolts = batteryMillivolts
            record.batteryRecordedAt = date
        }
        if let batteryPercent, (0...100).contains(batteryPercent),
           record.batteryPercentRecordedAt.map({ date >= $0 }) ?? true {
            record.batteryPercent = batteryPercent
            record.batteryPercentRecordedAt = date
        }
        if let version = firmwareVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
           !version.isEmpty, version != "—", version != "-", version.count <= 128,
           !version.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            let firmwareDate = firmwareRecordedAt ?? date
            if record.firmwareRecordedAt.map({ firmwareDate >= $0 }) ?? true {
                record.firmwareVersion = version
                record.firmwareRecordedAt = firmwareDate
            }
        }
        snapshot.records[deviceID] = record
        discardConflictingLinks()
        persist()
    }

    private func discardSupersededPreviews() -> Bool {
        var changed = false
        for id in Array(snapshot.records.keys) {
            guard let record = snapshot.records[id], record.previewPNG != nil,
                  record.photoSupersededByWiFi else { continue }
            snapshot.records[id]?.previewPNG = nil
            snapshot.records[id]?.photoReceivedAt = nil
            changed = true
        }
        return changed
    }

    func receivedPhoto(deviceID: String, previewPNG: Data, at date: Date = Date()) {
        guard !previewPNG.isEmpty, var record = snapshot.records[deviceID] else { return }
        record.previewPNG = previewPNG
        record.photoReceivedAt = date
        snapshot.records[deviceID] = record
        persist()
        // Append an immutable receipt; an extension must never overwrite the app's inventory.
        if let receiptDirectoryURL {
            do {
                try FileManager.default.createDirectory(at: receiptDirectoryURL, withIntermediateDirectories: true)
                let data = try PropertyListEncoder().encode(record)
                try data.write(to: receiptDirectoryURL.appending(path: UUID().uuidString + ".plist"),
                               options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                storageError = String(localized: "Photo sent, but its preview could not be saved for the app.")
            }
        }
    }

    /// Called by the containing app on foreground. Observation times protect newer local evidence.
    func importSharedPhotoReceipts(from directory: URL? = BluetoothDisplayStore.sharedReceiptDirectoryURL) {
        guard fileURL != nil, let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        let receipts = files.compactMap { file -> (URL, BluetoothDisplayRecord)? in
            guard file.pathExtension == "plist", let data = try? Data(contentsOf: file),
                  let record = try? PropertyListDecoder().decode(BluetoothDisplayRecord.self, from: data),
                  record.photoReceivedAt != nil, record.previewPNG?.isEmpty == false else { return nil }
            return (file, record)
        }.sorted { ($0.1.photoReceivedAt ?? .distantPast) < ($1.1.photoReceivedAt ?? .distantPast) }
        for (file, incoming) in receipts {
            let current = snapshot.records[incoming.id]
            let incomingDate = incoming.photoReceivedAt ?? .distantPast
            if (current?.modeConfirmedAt ?? .distantPast) <= incomingDate,
               (current?.photoReceivedAt ?? .distantPast) <= incomingDate {
                var merged = incoming
                // A Share extension receipt can predate a newer choice in Maintenance.
                merged.chromaProfile = current?.chromaProfile
                merged.observedServerIDs.formUnion(current?.observedServerIDs ?? [])
                if (current?.batteryRecordedAt ?? .distantPast) > (incoming.batteryRecordedAt ?? .distantPast) {
                    merged.batteryMillivolts = current?.batteryMillivolts
                    merged.batteryRecordedAt = current?.batteryRecordedAt
                }
                if (current?.batteryPercentRecordedAt ?? .distantPast) > (incoming.batteryPercentRecordedAt ?? .distantPast) {
                    merged.batteryPercent = current?.batteryPercent
                    merged.batteryPercentRecordedAt = current?.batteryPercentRecordedAt
                }
                if (current?.firmwareRecordedAt ?? .distantPast) > (incoming.firmwareRecordedAt ?? .distantPast) {
                    merged.firmwareVersion = current?.firmwareVersion
                    merged.firmwareRecordedAt = current?.firmwareRecordedAt
                }
                snapshot.records[incoming.id] = merged
                persist()
                guard storageError == nil else { continue }
            }
            try? FileManager.default.removeItem(at: file)
        }
    }

    func remove(deviceID: String) {
        snapshot.records.removeValue(forKey: deviceID)
        for serverID in Array(snapshot.links.keys) {
            snapshot.links[serverID] = snapshot.links[serverID]?.filter { $0.value != deviceID }
        }
        persist()
    }

    func serverRecord(displayID: String, serverID: String?) -> DisplayServerRecord? {
        serverID.flatMap { snapshot.servers[$0]?[displayID] }
    }

    var knownHardwareMACs: [String] {
        Array(Set(records.compactMap { hardwareMAC(for: $0) })).sorted()
    }

    static func resolveMACMatches(
        _ macs: [String],
        lookup: (String) async throws -> String?
    ) async throws -> [String: String] {
        var matches: [String: String] = [:]
        for mac in macs {
            try Task.checkCancellation()
            matches[mac] = try await lookup(mac)
        }
        try Task.checkCancellation()
        return matches
    }

    /// Matching IDs contain no new hardware identity: each MAC came from our BLE records.
    func observeMACMatches(
        _ matches: [String: String],
        serverID: String,
        currentDisplayIDs: Set<String>? = nil,
        queriedMACs: Set<String>? = nil
    ) {
        var entries = snapshot.servers[serverID] ?? [:]
        if let currentDisplayIDs {
            entries = entries.filter { currentDisplayIDs.contains($0.key) }
        }
        for id in entries.keys {
            guard let previousMAC = entries[id]?.associationMAC,
                  queriedMACs?.contains(previousMAC) != false else { continue }
            entries[id]?.associationMAC = nil
        }
        let known = Set(knownHardwareMACs)
        let verified = matches.filter { known.contains($0.key) && queriedMACs?.contains($0.key) != false }
        let grouped = Dictionary(grouping: verified, by: { $0.value })
        for (id, candidates) in grouped where candidates.count == 1 {
            guard currentDisplayIDs?.contains(id) ?? (entries[id] != nil) else { continue }
            entries[id, default: DisplayServerRecord()].associationMAC = candidates.first?.key
        }
        let changed = entries != (snapshot.servers[serverID] ?? [:])
        if changed { snapshot.servers[serverID] = entries }
        let linksChanged = discardConflictingLinks()
        if changed || linksChanged || storageError != nil { persist() }
    }

    func observeServer(displays: [DisplaySummary], previews: [String: PreviewImageState], serverID: String?, at date: Date = Date()) {
        guard let serverID else { return }
        var entries = snapshot.servers[serverID] ?? [:]
        let currentIDs = Set(displays.map(\.id))
        for id in Array(entries.keys) where !currentIDs.contains(id) {
            entries[id]?.associationMAC = nil
        }
        for display in displays {
            var entry = entries[display.id] ?? DisplayServerRecord()
            // Unknown sample times stay unknown. Poll time is not measurement time.
            let acceptsBattery = display.lastSeenAt.map { incoming in
                entry.batteryRecordedAt.map { incoming >= $0 } ?? true
            } ?? (entry.batteryRecordedAt == nil)
            if let percent = display.batteryPercent, (0...100).contains(percent), acceptsBattery {
                entry.batteryPercent = percent
                entry.batteryRecordedAt = display.lastSeenAt
            }
            // Restored or incomplete server snapshots must not erase newer evidence.
            if let seenAt = display.lastSeenAt, entry.lastSeenAt.map({ seenAt > $0 }) ?? true {
                entry.lastSeenAt = seenAt
            }
            // Live values in a native scene can change without a new frame being delivered.
            if display.nativePreview == nil, let preview = previews[display.id],
               preview.phase == .ready, let data = preview.data {
                let token = preview.eTag ?? SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                if entry.previewToken != token {
                    // The first known server image is a baseline, not proof of a new frame.
                    entry.previewChangedAt = entry.previewToken == nil ? nil : date
                    entry.previewToken = token
                }
            }
            entries[display.id] = entry
        }
        let serverChanged = snapshot.servers[serverID] != entries
        snapshot.servers[serverID] = entries
        let linksChanged = discardConflictingLinks()
        var previewsChanged = false
        for display in displays {
            guard var record = record(for: display.id, serverID: serverID), record.previewPNG != nil,
                  !showsBluetoothPreview(record, displayID: display.id, serverID: serverID) else { continue }
            record.previewPNG = nil
            record.photoReceivedAt = nil
            snapshot.records[record.id] = record
            previewsChanged = true
        }
        if serverChanged || linksChanged || previewsChanged { persist() }
    }

    @discardableResult
    private func discardConflictingLinks() -> Bool {
        var changed = false
        for serverID in Array(snapshot.links.keys) {
            for (displayID, bluetoothID) in snapshot.links[serverID] ?? [:] where !bluetoothID.isEmpty {
                let record = snapshot.records[bluetoothID]
                let mac = snapshot.servers[serverID]?[displayID]?.associationMAC
                let recordedMAC = record.flatMap { hardwareMAC(for: $0) }
                if record == nil || (mac != nil && recordedMAC != nil && mac != recordedMAC) {
                    snapshot.links[serverID]?.removeValue(forKey: displayID)
                    changed = true
                }
            }
        }
        return changed
    }

    func showsBluetoothPreview(_ record: BluetoothDisplayRecord?, displayID: String, serverID: String?) -> Bool {
        guard let record, record.previewPNG != nil else { return false }
        return !record.photoSupersededByWiFi
    }

    func presentation(for display: DisplaySummary, serverID: String?) -> DisplayBluetoothPresentation {
        presentation(displayID: display.id, serverID: serverID, batteryPercent: display.batteryPercent,
                     firmwareVersion: display.firmwareVersion, lastSeenAt: display.lastSeenAt)
    }

    func presentation(for device: CloudDevice, connectionID: ConnectionID) -> DisplayBluetoothPresentation {
        let percent = device.batteryPercent.flatMap { (0...100).contains($0) ? Int($0.rounded()) : nil }
        return presentation(displayID: device.id, serverID: connectionID.rawValue, batteryPercent: percent,
                            firmwareVersion: device.firmwareVersion, lastSeenAt: device.lastSeenAt)
    }

    private func presentation(
        displayID: String, serverID: String?, batteryPercent: Int?, firmwareVersion: String?, lastSeenAt: Date?
    ) -> DisplayBluetoothPresentation {
        let record = record(for: displayID, serverID: serverID)
        let server = serverRecord(displayID: displayID, serverID: serverID)
        return DisplayBluetoothPresentation(record: record, server: server,
            fallbackPercent: batteryPercent, fallbackFirmwareVersion: firmwareVersion,
            fallbackLastSeenAt: lastSeenAt,
            usesLocalPreview: showsBluetoothPreview(record, displayID: displayID, serverID: serverID))
    }

    private func persist() {
        guard !isReadOnly, let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(snapshot).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            hasPersistedSnapshot = true
            storageError = nil
            publishSharedInventory()
        } catch {
            hasPersistedSnapshot = false
            storageError = String(localized: "Bluetooth records could not be saved. They may be lost when the app closes.")
        }
    }
}

struct DisplayBluetoothPresentation {
    let record: BluetoothDisplayRecord?
    let server: DisplayServerRecord?
    let fallbackPercent: Int?
    let fallbackFirmwareVersion: String?
    let fallbackLastSeenAt: Date?
    let usesLocalPreview: Bool

    var isBluetooth: Bool { record?.mode == .bluetooth }
    var firmwareVersion: String? {
        guard let version = record?.firmwareVersion else { return fallbackFirmwareVersion }
        // Keep the firmware's own read time; a later battery sample does not refresh it.
        guard fallbackFirmwareVersion != nil,
              (fallbackLastSeenAt ?? .distantPast) > (record?.firmwareRecordedAt ?? .distantPast)
        else { return version }
        return fallbackFirmwareVersion
    }
    func lastSeenAt(fallback: Date?) -> Date? {
        guard isBluetooth, let record else { return server?.lastSeenAt ?? fallback }
        return [record.modeConfirmedAt, record.batteryRecordedAt, record.batteryPercentRecordedAt, record.photoReceivedAt]
            .compactMap { $0 }.max()
    }
    var batteryText: String {
        latestBattery.map { "\($0.percent)%" } ?? "—"
    }
    var hasBatteryReading: Bool { latestBattery != nil }
    var batterySymbolName: String {
        guard let battery = latestBattery else { return "questionmark.circle" }
        let level = Int((Double(battery.percent) / 25).rounded()) * 25
        return "battery.\(level)percent"
    }
    private var latestBattery: (percent: Int, date: Date?)? {
        var latest: (percent: Int, date: Date?)?
        // Prefer the authenticated local sample on a timestamp tie.
        for (percent, date) in [(record?.batteryPercent, record?.batteryPercentRecordedAt),
                                (server?.batteryPercent, server?.batteryRecordedAt),
                                (fallbackPercent, fallbackLastSeenAt)] {
            guard let percent, (0...100).contains(percent) else { continue }
            if let current = latest, (date ?? .distantPast) <= (current.date ?? .distantPast) { continue }
            latest = (percent, date)
        }
        return latest
    }
    var voltageText: String? {
        record?.batteryMillivolts.map { (Double($0) / 1000).formatted(.number.precision(.fractionLength(2))) + " V" }
    }
    var batteryDate: Date? {
        if let reading = latestBattery { return reading.date }
        return record?.batteryRecordedAt
    }
    var preview: PreviewImageState? {
        guard usesLocalPreview, let data = record?.previewPNG else { return nil }
        return PreviewImageState(data: data, eTag: nil, phase: .ready)
    }
}
