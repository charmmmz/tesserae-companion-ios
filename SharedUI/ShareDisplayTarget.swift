import Foundation
import TesseraeKit

extension CloudDevice.Panel {
    var displayProfile: PanelProfile {
        let orientation = height > width ? "portrait" : width > height ? "landscape" : ""
        return .init(width: width, height: height, gamut: gamut ?? "", orientation: orientation)
    }
}

/// UI routing uses established record links and peripheral UUIDs, never names or partial MAC suffixes.
struct ShareDisplayTarget: Identifiable, Equatable {
    let id: String
    let name: String
    let display: DisplaySummary?
    let record: BluetoothDisplayRecord?
    let nearby: NearbyTesseraeDevice?
    let cloudDeviceID: String?
    let cloudPanel: PanelProfile?
    let cloudGeometryIsSupported: Bool
    var resourceID: String { cloudDeviceID ?? id }
    init(id: String, name: String, display: DisplaySummary?, record: BluetoothDisplayRecord?, nearby: NearbyTesseraeDevice?,
         cloudDeviceID: String? = nil, cloudPanel: PanelProfile? = nil, cloudGeometryIsSupported: Bool = true) {
        self.id = id; self.name = name; self.display = display; self.record = record; self.nearby = nearby
        self.cloudDeviceID = cloudDeviceID; self.cloudPanel = cloudPanel
        self.cloudGeometryIsSupported = cloudGeometryIsSupported
    }
    var isBluetooth: Bool { record?.mode == .bluetooth || nearby != nil }
    var isAvailable: Bool { isBluetooth ? nearby != nil : cloudGeometryIsSupported }

    func canSelectForSend(serverOffline: Bool, bluetoothAvailable: Bool) -> Bool {
        isAvailable && (isBluetooth ? bluetoothAvailable : !serverOffline)
    }
    var unavailableReason: String? {
        !isBluetooth && cloudDeviceID != nil && !cloudGeometryIsSupported
            ? String(localized: "This display's panel configuration is not supported.") : nil
    }
    var panel: PanelProfile? { display?.panel ?? cloudPanel }

    @MainActor
    static func catalog(displays: [DisplaySummary], serverID: String?, records: BluetoothDisplayStore,
                        nearby: [NearbyTesseraeDevice]) -> [Self] {
        let targets = displays.map {
            Self(id: $0.id, name: $0.name, display: $0, record: nil, nearby: nil)
        }
        return matchingBluetooth(targets, serverID: serverID, records: records, nearby: nearby)
    }

    @MainActor
    static func cloudCatalog(displays: [CloudDevice], connectionID: ConnectionID,
                             records: BluetoothDisplayStore?, nearby: [NearbyTesseraeDevice]) -> [Self] {
        let targets = displays.map { device in
            Self(id: "cloud:\(device.id)", name: device.name, display: nil, record: nil, nearby: nil,
                 cloudDeviceID: device.id, cloudPanel: device.panel.displayProfile,
                 cloudGeometryIsSupported: device.panel.compositionGeometry != nil)
        }
        // Reviewing a pending Cloud input must keep its original transport.
        guard let records else { return targets }
        return matchingBluetooth(targets, serverID: connectionID.rawValue, records: records, nearby: nearby)
    }

    @MainActor
    private static func matchingBluetooth(_ displays: [Self], serverID: String?, records: BluetoothDisplayStore,
                                          nearby: [NearbyTesseraeDevice]) -> [Self] {
        var associatedRecords: Set<String> = []
        var matchedPeripherals: Set<UUID> = []
        func device(for record: BluetoothDisplayRecord) -> NearbyTesseraeDevice? {
            guard let id = record.peripheralID,
                  records.record(for: id)?.id == record.id else { return nil }
            return nearby.first { $0.id == id && $0.mode == .photo }
        }
        var targets = displays.map { display in
            let record = records.record(for: display.resourceID, serverID: serverID)
            if let record { associatedRecords.insert(record.id) }
            let nearby = record.flatMap(device)
            if let nearby { matchedPeripherals.insert(nearby.id) }
            return Self(id: display.id, name: display.name, display: display.display, record: record, nearby: nearby,
                        cloudDeviceID: display.cloudDeviceID, cloudPanel: display.cloudPanel,
                        cloudGeometryIsSupported: display.cloudGeometryIsSupported)
        }
        for record in records.records where record.mode == .bluetooth && !associatedRecords.contains(record.id) {
            let nearby = device(for: record)
            if let nearby { matchedPeripherals.insert(nearby.id) }
            targets.append(Self(id: "bluetooth:\(record.id)", name: record.name,
                                display: nil, record: record, nearby: nearby))
        }
        for device in nearby where device.mode == .photo && !matchedPeripherals.contains(device.id) {
            targets.append(Self(id: "nearby:\(device.id.uuidString)", name: device.name,
                                display: nil, record: nil, nearby: device))
        }
        return targets
    }
}
