import SwiftUI
import TesseraeKit

/// A local preference for this display. Server calibration is independent.
struct Chroma16ProfilePicker: View {
    let records: BluetoothDisplayStore
    let deviceID: String

    var body: some View {
        Picker("Color calibration", selection: Binding(
            get: { records.chromaProfile(for: deviceID) },
            set: { records.setChromaProfile($0, for: deviceID) }
        )) {
            ForEach(PicPakChroma16Encoder.Profile.allCases, id: \.self) { profile in
                Text("Profile \(profile.rawValue)").tag(profile)
            }
        }
        .pickerStyle(.menu)
        .accessibilityLabel("Chroma 16 color calibration")
        .accessibilityValue(Text("Profile \(records.chromaProfile(for: deviceID).rawValue)"))
        .accessibilityIdentifier("ble-chroma-profile")
    }
}
