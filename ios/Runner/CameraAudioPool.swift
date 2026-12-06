import AVFoundation
import Flutter
import Foundation

final class CameraAudioPool {
    private var playersByCategory: [String: [AVAudioPlayer]] = [:]
    private var lastTickIdx = 0
    private var lastShutterIdx = 0
    private var currentRespectMute: Bool = true

    init(registrar: FlutterPluginRegistrar) {
        preloadSounds(registrar: registrar)
        configureAudioSession(respectMute: true)
    }

    private func configureAudioSession(respectMute: Bool) {
        currentRespectMute = respectMute
        let session = AVAudioSession.sharedInstance()
        do {
            let category: AVAudioSession.Category = respectMute ? .ambient : .playback
            try session.setCategory(category, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Audio session configuration best-effort
        }
    }

    private func loadAsset(_ assetPath: String, registrar: FlutterPluginRegistrar) -> AVAudioPlayer? {
        let key = registrar.lookupKey(forAsset: assetPath)
        guard let fullPath = Bundle.main.path(forResource: key, ofType: nil) else {
            return nil
        }
        let url = URL(fileURLWithPath: fullPath)
        guard let player = try? AVAudioPlayer(contentsOf: url) else {
            return nil
        }
        player.enableRate = true
        player.prepareToPlay()
        return player
    }

    private func preloadSounds(registrar: FlutterPluginRegistrar) {
        let map: [String: [String]] = [
            "shutter": (1...4).map { "assets/sounds/shutter_\($0).wav" },
            "dial_tick": (1...6).map { "assets/sounds/dial_tick_\($0).wav" },
            "switch_on": ["assets/sounds/switch_on.wav"],
            "switch_off": ["assets/sounds/switch_off.wav"],
            "lens_clunk": (1...2).map { "assets/sounds/lens_clunk_\($0).wav" },
            "focus_tick": (1...2).map { "assets/sounds/focus_tick_\($0).wav" },
            "timer_beep": ["assets/sounds/timer_beep.wav"],
            "video_start": ["assets/sounds/video_start.wav"],
            "video_stop": ["assets/sounds/video_stop.wav"],
        ]
        for (cat, paths) in map {
            let loaded = paths.compactMap { loadAsset($0, registrar: registrar) }
            if !loaded.isEmpty {
                playersByCategory[cat] = loaded
            }
        }
    }

    func play(category: String, respectMute: Bool, volume: Float = 0.85) {
        if respectMute != currentRespectMute {
            configureAudioSession(respectMute: respectMute)
        }
        guard let list = playersByCategory[category], !list.isEmpty else { return }

        let idx: Int
        switch category {
        case "dial_tick":
            lastTickIdx = (lastTickIdx + 1 + Int.random(in: 0...1)) % list.count
            idx = lastTickIdx
        case "shutter":
            lastShutterIdx = (lastShutterIdx + 1) % list.count
            idx = lastShutterIdx
        default:
            idx = Int.random(in: 0..<list.count)
        }

        let player = list[idx]
        player.currentTime = 0
        player.volume = min(1.0, max(0.0, volume))
        if category == "dial_tick" || category == "focus_tick" || category == "shutter" {
            player.rate = Float.random(in: 0.97...1.03)
        } else {
            player.rate = 1.0
        }
        player.play()
    }
}
