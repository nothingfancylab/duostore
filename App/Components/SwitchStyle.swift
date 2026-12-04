import SwiftUI

/// A switch drawn in SwiftUI: a 44 × 20 lime track when on (grey when off) with a white knob.
///
/// It replaces `.toggleStyle(.switch)`, which draws an AppKit switch whose accessibility element
/// names a parent that does not list it as a child (the system audit's "Parent/Child mismatch").
/// The switch is a plain button: click or Space toggles it, and it shows the lime focus ring.
/// Accessibility reads it as a toggle with the toggle's label and value.
struct DuostoreSwitchStyle: ToggleStyle {
    private static let track = CGSize(width: 44, height: 20)
    private static let knob = CGSize(width: 26, height: 16)

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? Theme.Color.accent : Theme.Color.borderSelected)
                .frame(width: Self.track.width, height: Self.track.height)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: Self.knob.width, height: Self.knob.height)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                        .padding(2)
                }
                .contentShape(Capsule())
                .focusRing(radius: Self.track.height / 2)
        }
        .buttonStyle(.plain)
        // The lime ring above replaces the system's blue one.
        .focusEffectDisabled()
        // Read as a toggle (role, 0/1 value, press action). The stand-in has its own explicit
        // style, so it does not pick up this one from the environment and nest it again; `.button`
        // keeps the shape the tests saw (AXCheckBox, subrole AXToggle) and draws no AppKit view.
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
            .toggleStyle(.button)
        }
    }
}

extension ToggleStyle where Self == DuostoreSwitchStyle {
    /// The app's switch; see `DuostoreSwitchStyle`.
    static var duostoreSwitch: DuostoreSwitchStyle {
        DuostoreSwitchStyle()
    }
}
