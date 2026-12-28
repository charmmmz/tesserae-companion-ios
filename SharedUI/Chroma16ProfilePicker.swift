import SwiftUI
import TesseraeKit

/// The profile belongs to this photo session. It never changes server calibration.
struct Chroma16ProfilePicker: View {
    @Bindable var nearby: NearbyDeviceManager

    var body: some View {
        if nearby.usesChroma16 {
            LabeledContent("Chroma 16 (~30 s)") {
                Picker("Color calibration", selection: $nearby.chromaProfile) {
                    ForEach(PicPakChroma16Encoder.Profile.allCases, id: \.self) { profile in
                        Text("Profile \(profile.rawValue)").tag(profile)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityLabel("Chroma 16 color calibration")
                .accessibilityIdentifier("ble-chroma-profile")
            }
            .frame(minHeight: 44)
        }
    }
}
