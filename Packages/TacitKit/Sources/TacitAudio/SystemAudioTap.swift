@preconcurrency import AVFAudio
import CoreAudio
import Foundation
import OSLog

public enum SystemAudioSource: Hashable, Sendable, Codable {
    /// Everything the Mac plays except this app. Works with any meeting app or browser tab.
    case allSystemAudio
    /// One app (and its helper processes) only.
    case app(bundleID: String, name: String)

    public var label: String {
        switch self {
        case .allSystemAudio: "All system audio"
        case .app(_, let name): name
        }
    }
}

/// Captures the other side of the call with a Core Audio process tap (macOS 14.2+).
/// The tap only reads audio; it never mutes the app or records the screen.
public final class SystemAudioTap: @unchecked Sendable {
    private let source: SystemAudioSource
    private let queue = DispatchQueue(label: "xyz.toyontewo.Tacit.systemtap", qos: .userInteractive)
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "systemtap")

    private var tapID = AudioObjectID.unknown
    private var aggregateID = AudioObjectID.unknown
    private var procID: AudioDeviceIOProcID?
    private var chunker: PCMChunker?

    public init(source: SystemAudioSource) {
        self.source = source
    }

    deinit { stop() }

    public func start(onChunk: @escaping PCMChunker.ChunkHandler) throws {
        let description = try makeTapDescription()
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.name = "Tacit"

        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw AudioCaptureError.coreAudio("Creating the audio tap", status) }

        do {
            try createAggregateDevice(tapUUID: description.uuid)
            try startIO(onChunk: onChunk)
        } catch {
            stop()
            throw error
        }
        log.info("System audio tap started: \(self.source.label, privacy: .public)")
    }

    public func stop() {
        if aggregateID.isValid {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID.isValid {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = .unknown
        tapID = .unknown
        queue.sync { chunker?.flush() }
        chunker = nil
    }

    private func makeTapDescription() throws -> CATapDescription {
        switch source {
        case .allSystemAudio:
            let ownProcess = AudioObjectID.processObject(for: getpid()).map { [$0] } ?? []
            return CATapDescription(monoGlobalTapButExcludeProcesses: ownProcess)
        case .app(let bundleID, let name):
            let objects = AudioProcessList.processObjects(forApp: bundleID)
            guard !objects.isEmpty else { throw AudioCaptureError.appNotPlayingAudio(name) }
            return CATapDescription(monoMixdownOfProcesses: objects)
        }
    }

    private func createAggregateDevice(tapUUID: UUID) throws {
        let outputUID = try AudioObjectID.defaultOutputDevice().readString(kAudioDevicePropertyDeviceUID)
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tacit Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUUID.uuidString]
            ],
        ]
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID)
        guard status == noErr else { throw AudioCaptureError.coreAudio("Creating the capture device", status) }
    }

    private func startIO(onChunk: @escaping PCMChunker.ChunkHandler) throws {
        var streamDescription = try tapID.read(kAudioTapPropertyFormat, default: AudioStreamBasicDescription())
        guard let format = AVAudioFormat(streamDescription: &streamDescription) else {
            throw AudioCaptureError.coreAudio("Reading the tap format", -1)
        }

        let chunker = PCMChunker(onChunk: onChunk)
        self.chunker = chunker

        // The block runs on `queue`, not the real-time thread, so conversion here is safe.
        var status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, input, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil) else {
                return
            }
            chunker.append(buffer)
        }
        guard status == noErr else { throw AudioCaptureError.coreAudio("Creating the audio callback", status) }

        // macOS shows the "System Audio Recording" prompt here the first time.
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { throw AudioCaptureError.coreAudio("Starting system audio capture", status) }
    }
}
