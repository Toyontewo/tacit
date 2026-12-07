import TacitAudio
import TacitEngine
import Foundation
import Testing

/// On-device dictation model and mic-user listing. No network cost (the speech model may download once).
///
///     TACIT_LIVE_TESTS=1 swift test --filter DictationLiveTests
@Suite("Dictation live", .enabled(if: ProcessInfo.processInfo.environment["TACIT_LIVE_TESTS"] == "1"))
struct DictationLiveTests {
    @Test(.timeLimit(.minutes(3)))
    func transcribesSpokenBrief() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "brief-\(UUID().uuidString).aiff")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", file.path, "This is a second call with Sarah from Smile Dental. She wants weekend cover and her budget is tight."]
        try say.run()
        say.waitUntilExit()

        let start = ContinuousClock.now
        let text = try await OnDeviceDictation.transcribe(file: file, locale: Locale(identifier: "en_GB"))
        print("Dictation (\(ContinuousClock.now - start)): \(text)")
        let lower = text.lowercased()
        #expect(lower.contains("second call"))
        #expect(lower.contains("smile dental"))
        #expect(lower.contains("budget"))
    }

    @Test(.timeLimit(.minutes(1)))
    func listsMicUsers() async throws {
        // Hold the mic ourselves so there's at least one user to see.
        let dictation = OnDeviceDictation()
        try await dictation.start(locale: Locale(identifier: "en_GB")) { _, _ in }
        try await Task.sleep(for: .seconds(1))
        let users = AudioProcessList.processes().filter(\.isRunningInput)
        print("Processes using the mic now: \(users.map { "\($0.pid) \($0.bundleID ?? "?")" })")
        let apps = MeetingCatalog.apps(using: users.map { MicUser(pid: $0.pid, bundleID: $0.bundleID) }, ownPID: getpid())
        print("Meeting apps: \(apps.map(\.name))")
        await dictation.stop()
        #expect(users.contains { $0.pid == getpid() }, "Core Audio should report this process using the mic")
    }
}
