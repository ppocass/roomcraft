#if os(macOS)
import SwiftUI

/// Réglages window (placeholder, replaced by the 3D/preferences arm).
struct PreferencesView: View {
    @ObservedObject var prefs = AppPreferences.shared
    var body: some View {
        Form { Toggle("Magnétisme", isOn: $prefs.magnetism) }.padding().frame(width: 480)
    }
}
#endif
