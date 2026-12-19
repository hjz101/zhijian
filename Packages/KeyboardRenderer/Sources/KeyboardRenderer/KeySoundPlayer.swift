#if canImport(AudioToolbox)
import AudioToolbox
import Foundation
import KeyboardCore
#if canImport(UIKit)
import UIKit
#endif

/// Low-latency key click sound player backed by `AudioServicesPlaySystemSound`.
/// Registers synthesized short WAVs lazily and disposes system sound IDs on memory warning.
@MainActor
public final class KeySoundPlayer {
    private static var _shared: KeySoundPlayer?

    public static var shared: KeySoundPlayer {
        if let existing = _shared {
            return existing
        }
        let instance = KeySoundPlayer()
        _shared = instance
        return instance
    }

    private var registeredIDs: [FeedbackConfig.SoundProfile: SystemSoundID] = [:]

    private init() {}

    public func play(_ profile: FeedbackConfig.SoundProfile) {
        if profile == .system {
            #if canImport(UIKit)
            UIDevice.current.playInputClick()
            #endif
            return
        }

        if let soundID = soundID(for: profile) {
            AudioServicesPlaySystemSound(soundID)
        } else {
            #if canImport(UIKit)
            UIDevice.current.playInputClick()
            #endif
        }
    }

    public func disposeIfInitialized() {
        for soundID in registeredIDs.values {
            AudioServicesDisposeSystemSoundID(soundID)
        }
        registeredIDs.removeAll(keepingCapacity: false)
    }

    public static func disposeIfInitialized() {
        _shared?.disposeIfInitialized()
    }

    public static func resourceURL(for profile: FeedbackConfig.SoundProfile) -> URL? {
        let name: String
        switch profile {
        case .system:
            return nil
        case .mechanicalClick:
            name = "mechanical_click"
        case .mechanicalThock:
            name = "mechanical_thock"
        case .typewriter:
            name = "typewriter"
        case .softPop:
            name = "soft_pop"
        }
        if let direct = Bundle.module.url(forResource: name, withExtension: "wav") {
            return direct
        }
        return Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Sounds")
    }

    private func soundID(for profile: FeedbackConfig.SoundProfile) -> SystemSoundID? {
        if let cached = registeredIDs[profile] {
            return cached
        }
        guard let url = Self.resourceURL(for: profile) else { return nil }
        var createdID: SystemSoundID = 0
        let status = AudioServicesCreateSystemSoundID(url as CFURL, &createdID)
        guard status == kAudioServicesNoError, createdID != 0 else { return nil }
        registeredIDs[profile] = createdID
        return createdID
    }
}
#endif
