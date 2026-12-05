import AVFAudio
import Combine
import Foundation

@MainActor final class SoundEffects: ObservableObject {
    enum Cue: String {
        case drop, settle, drift, restore, lift, sink, dive, emerge, sonar

        var priority: Int {
            switch self {
            case .sonar: return 0
            case .dive, .emerge: return 1
            case .drop: return 2
            case .settle, .drift, .restore, .lift, .sink: return 3
            }
        }

        func canReplace(_ playing: Cue) -> Bool {
            self != playing && priority >= playing.priority
        }
    }

    static let shared = SoundEffects()
    private let defaults = UserDefaults.standard
    private let preferenceKey = "soundEffectsEnabled"
    private var current: (cue: Cue, player: AVAudioPlayer)?
    private var fadingPlayer: AVAudioPlayer?
    private var lastSonarTime: TimeInterval = -.infinity

    @Published var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults.set(enabled, forKey: preferenceKey)
            if enabled {
                play(.drop)
            } else {
                current?.player.stop()
                fadingPlayer?.stop()
                current = nil
                fadingPlayer = nil
                lastSonarTime = -.infinity
            }
        }
    }

    private init() { enabled = defaults.bool(forKey: preferenceKey) }

    func play(_ cue: Cue) {
        guard enabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard cue != .sonar || now - lastSonarTime >= 0.75 else { return }
        let playing = current.flatMap { $0.player.isPlaying ? $0 : nil }
        guard playing.map({ cue.canReplace($0.cue) }) ?? true,
              let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds"),
              let next = try? AVAudioPlayer(contentsOf: url), next.play() else { return }

        // Give a more important action or a reversal immediate feedback with a short fade.
        if let playing {
            fadingPlayer?.stop()
            playing.player.setVolume(0, fadeDuration: 0.025)
            fadingPlayer = playing.player
        }
        current = (cue, next)
        if cue == .sonar { lastSonarTime = now }
    }
}
