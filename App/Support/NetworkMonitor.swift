import Network
import Observation

/// Whether the Mac has a usable network path. Starting a call, reconnecting transcription
/// and the post-call work all check this so they can say "offline" instead of failing slowly.
@MainActor
@Observable
final class NetworkMonitor {
    private(set) var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "xyz.toyontewo.Tacit.network"))
    }

    deinit { monitor.cancel() }
}
