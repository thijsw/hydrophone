#if os(iOS)
import AVKit
import SwiftUI

/// What the sound comes out of, as the system reports it.
@MainActor
@Observable
final class AudioOutput {
    private(set) var name = AudioOutput.current()
    @ObservationIgnored private var observer: NotificationObserver?

    init() {
        observer = NotificationObserver(AVAudioSession.routeChangeNotification) { [weak self] _ in
            Task { @MainActor in self?.name = Self.current() }
        }
    }

    private static func current() -> String {
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return "iPhone" }
        return port.portType == .builtInSpeaker ? "iPhone" : port.portName
    }
}

/// The system's own button, without its looks: only it can open the list.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .clear
        picker.activeTintColor = .clear
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}
#endif
