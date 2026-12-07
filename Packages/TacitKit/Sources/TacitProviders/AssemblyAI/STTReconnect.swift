import Foundation

/// When and how often to reopen a dropped transcription stream.
public enum STTReconnect {
    /// 1, 2, 4, 8, then every 15 seconds.
    public static func delay(afterAttempt attempt: Int) -> Duration {
        .seconds(min(15, 1 << min(attempt, 4)))
    }

    /// Account problems won't fix themselves by retrying; network and server problems might.
    public static func isRetryable(_ error: Error) -> Bool {
        if let error = error as? AssemblyAIError {
            switch error {
            case .tokenRequestFailed(let status):
                return !(status == 401 || status == 402 || status == 403)
            case .closed(let code, _):
                // 1008 policy violation / 4001 not authorized / 4002 insufficient funds.
                return !(code == 1008 || code == 4001 || code == 4002 || code == 4003)
            }
        }
        return true
    }
}
