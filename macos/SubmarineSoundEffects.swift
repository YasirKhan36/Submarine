import AVFAudio
import Combine

@MainActor final class SoundEffects: ObservableObject {
    enum Cue: String { case drop, dive, sonar }

    static let shared = SoundEffects()
    private let defaults = UserDefaults.standard
    private let preferenceKey = "soundEffectsEnabled"
    private var player: AVAudioPlayer?

    @Published var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults.set(enabled, forKey: preferenceKey)
            if enabled {
                play(.sonar)
            } else {
                player?.stop()
                player = nil
            }
        }
    }

    private init() { enabled = defaults.bool(forKey: preferenceKey) }

    func play(_ cue: Cue) {
        // Skip cues while one is playing so rapid actions never stack or queue sounds.
        guard enabled, player?.isPlaying != true,
              let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds"),
              let next = try? AVAudioPlayer(contentsOf: url) else { return }
        player = next
        next.play()
    }
}
