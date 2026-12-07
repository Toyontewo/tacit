import TacitAudio
import Foundation
import Observation

/// Dictating into a text field with the on-device model. Text arrives as you speak; the
/// grey tail is what's still being recognised.
@MainActor
@Observable
final class DictationController {
    enum State: Equatable { case idle, starting, listening, finishing }

    private(set) var state: State = .idle
    private(set) var error: String?
    @ObservationIgnored private var session: OnDeviceDictation?

    var isActive: Bool { state != .idle }

    /// `onText` gets everything recognised so far in this dictation.
    func start(onText: @escaping @MainActor (String) -> Void) {
        guard state == .idle else { return }
        error = nil
        state = .starting
        let session = OnDeviceDictation()
        self.session = session
        Task {
            do {
                try await session.start { final, volatile in
                    let text = [final, volatile].filter { !$0.isEmpty }.joined(separator: " ")
                    Task { @MainActor in onText(text) }
                }
                state = .listening
            } catch {
                self.error = error.localizedDescription
                await session.stop()
                self.session = nil
                state = .idle
            }
        }
    }

    func stop() {
        guard state == .listening, let session else { return }
        state = .finishing
        Task {
            await session.stop()
            self.session = nil
            state = .idle
        }
    }
}
