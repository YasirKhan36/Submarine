import AVFAudio
import Combine
import Foundation

@MainActor final class SoundEffects: ObservableObject {
    enum Cue: String, CaseIterable {
        case drop, settle, drift, restore, lift, sink, dive, emerge, sonar

        var priority: Int {
            switch self {
            case .sonar: return 0
            case .dive, .emerge: return 1
            case .drop, .lift, .sink: return 2
            case .settle, .drift, .restore: return 3
            }
        }

        var takeCount: Int {
            switch self {
            case .drop: return 3
            case .sonar: return 1
            default: return 2
            }
        }

        func volume(forTake take: Int) -> Float {
            let offsetDB: Double
            switch (self, take) {
            case (.drop, 1), (.dive, 1): offsetDB = -1
            case (.drop, 2): offsetDB = 1
            default: offsetDB = 0
            }
            return Float(pow(10, (-8 + offsetDB) / 20))
        }

        var repeatDelay: TimeInterval {
            switch self {
            case .drop: return 0.55
            case .settle, .drift, .restore: return 0.65
            case .lift, .sink: return 1.0
            case .dive, .emerge: return 1.25
            case .sonar: return 1.6
            }
        }

        func canReplace(_ playing: Cue) -> Bool {
            self != playing && priority >= playing.priority
        }

        func reverses(_ previous: Cue) -> Bool {
            switch (previous, self) {
            case (.dive, .emerge), (.emerge, .dive),
                 (.lift, .sink), (.sink, .lift),
                 (.settle, .restore), (.drift, .restore),
                 (.restore, .settle), (.restore, .drift):
                return true
            default:
                return false
            }
        }
    }

    static let shared = SoundEffects()
    private let defaults = UserDefaults.standard
    private let preferenceKey = "soundEffectsEnabled"
    private var current: (cue: Cue, player: AVAudioPlayer)?
    private var fadingPlayer: AVAudioPlayer?
    private var players: [Cue: [AVAudioPlayer]] = [:]
    private var lastPlayed: [Cue: (time: TimeInterval, take: Int)] = [:]

    @Published var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults.set(enabled, forKey: preferenceKey)
            if enabled {
                preparePlayers()
                play(.drop)
            } else {
                current?.player.stop()
                fadingPlayer?.stop()
                current = nil
                fadingPlayer = nil
                lastPlayed.removeAll()
            }
        }
    }

    private init() {
        enabled = defaults.object(forKey: preferenceKey) as? Bool ?? true
        if enabled { preparePlayers() }
    }

    private func preparePlayers() {
        guard players.isEmpty else { return }
        for cue in Cue.allCases {
            var takes: [AVAudioPlayer] = []
            for take in 0..<cue.takeCount {
                let name = take == 0 ? cue.rawValue : "\(cue.rawValue)-\(take + 1)"
                guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds"),
                      let player = try? AVAudioPlayer(contentsOf: url) else { break }
                player.prepareToPlay()
                takes.append(player)
            }
            players[cue] = takes
        }
    }

    func play(_ cue: Cue) {
        guard enabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let previous = lastPlayed[cue]
        guard previous.map({ now - $0.time >= cue.repeatDelay }) ?? true else { return }
        // Give unrelated actions some space. Direction changes and higher-priority actions respond immediately.
        if let latest = lastPlayed.max(by: { $0.value.time < $1.value.time }),
           now - latest.value.time < 0.24,
           cue.priority <= latest.key.priority,
           !cue.reverses(latest.key) { return }
        let take = previous.map { ($0.take + 1) % cue.takeCount } ?? 0
        let playing = current.flatMap { $0.player.isPlaying ? $0 : nil }
        guard playing.map({ cue.canReplace($0.cue) }) ?? true,
              let takes = players[cue], take < takes.count else { return }
        let next = takes[take]
        if fadingPlayer === next { fadingPlayer?.stop(); fadingPlayer = nil }
        next.currentTime = 0
        next.volume = cue.volume(forTake: take)
        guard next.play() else { return }

        // Give a more important action or a reversal immediate feedback with a short fade.
        if let playing {
            fadingPlayer?.stop()
            playing.player.setVolume(0, fadeDuration: 0.025)
            fadingPlayer = playing.player
        }
        current = (cue, next)
        lastPlayed[cue] = (now, take)
    }
}
