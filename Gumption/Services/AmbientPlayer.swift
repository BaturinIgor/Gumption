import AVFoundation
import SwiftUI
import UIKit

/// Quiet sound under a focus session. Off by default; the choice is remembered.
/// Rain and café are recordings (CC0, see docs/sound-credits.md); brown and white noise are
/// generated, so they loop with no seam and add nothing to the app size.
enum Ambience: String, CaseIterable, Identifiable, Sendable {
    case off, rain, cafe, brown, white

    static let key = "settings.ambience"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "No sound")
        case .rain: String(localized: "Rain")
        case .cafe: String(localized: "Café")
        case .brown: String(localized: "Brown noise")
        case .white: String(localized: "White noise")
        }
    }

    var symbol: String {
        switch self {
        case .off: "speaker.slash"
        case .rain: "cloud.rain"
        case .cafe: "cup.and.saucer"
        case .brown: "waveform.path"
        case .white: "waveform"
        }
    }

    /// Recording bundled in the app, or nil for generated noise.
    var fileName: String? {
        switch self {
        case .rain: "ambience-rain"
        case .cafe: "ambience-cafe"
        default: nil
        }
    }

    /// Optional picture behind the focus screen (asset names in docs/ambience-backgrounds.md).
    /// Without the image in the asset catalog the screen keeps its plain background.
    var backgroundImage: UIImage? {
        self == .off ? nil : UIImage(named: "ambience-\(rawValue)")
    }

    static func stored(_ defaults: UserDefaults = .standard) -> Ambience {
        defaults.string(forKey: key).flatMap(Ambience.init(rawValue:)) ?? .off
    }
}

@MainActor
final class AmbientPlayer {
    static let shared = AmbientPlayer()

    private(set) var current: Ambience = .off
    private var player: AVAudioPlayer?
    private var engine: AVAudioEngine?

    /// Starts the sound, or switches to it. `.off` stops.
    func play(_ ambience: Ambience) {
        guard ambience != current || (player == nil && engine == nil) else { return }
        stop()
        guard ambience != .off else { return }
        // Mixes with the person's own music or podcast instead of cutting it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if let name = ambience.fileName {
            guard let url = Bundle.main.url(forResource: name, withExtension: "m4a"),
                  let new = try? AVAudioPlayer(contentsOf: url) else { return }
            new.numberOfLoops = -1
            new.volume = 0.6
            new.play()
            player = new
        } else {
            startNoise(brown: ambience == .brown)
        }
        current = ambience
        Analytics.shared.log("ambience_started", ["sound": ambience.rawValue])
    }

    func stop() {
        player?.stop()
        player = nil
        engine?.stop()
        engine = nil
        current = .off
    }

    private func startNoise(brown: Bool) {
        let engine = AVAudioEngine()
        let noise = NoiseSource(brown: brown)
        let node = AVAudioSourceNode { _, _, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            for frame in 0..<Int(frames) {
                let value = noise.next()
                for buffer in list { buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = value }
            }
            return noErr
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = brown ? 0.5 : 0.25
        guard (try? engine.start()) != nil else { return }
        self.engine = engine
    }
}

/// Sample generator for the audio thread. Owned by one render block, so no locking.
private final class NoiseSource: @unchecked Sendable {
    private let brown: Bool
    private var last: Float = 0

    init(brown: Bool) { self.brown = brown }

    func next() -> Float {
        let white = Float.random(in: -1...1)
        guard brown else { return white }
        // Leaky integrator: deep, soft rumble. The gain brings it back to a similar level.
        last = (last + 0.02 * white) / 1.02
        return last * 3.5
    }
}
