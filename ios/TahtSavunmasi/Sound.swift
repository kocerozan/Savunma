import AVFoundation
import QuartzCore

/// Ses efektlerini çalar. Sesler açılışta bir kez üretilir, birkaç çalıcı arasında sırayla paylaşılır.
final class Sound: NSObject {
    static let shared = Sound()

    private let engine = AVAudioEngine()
    private var voices: [(player: AVAudioPlayerNode, speed: AVAudioUnitVarispeed, mix: AVAudioMixerNode)] = []
    private var nextVoice = 0
    private var buffers: [Sfx: AVAudioPCMBuffer] = [:]
    private var lastPlayed: [Sfx: CFTimeInterval] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1)!

    var muted: Bool {
        didSet { UserDefaults.standard.set(muted, forKey: "taht_muted") }
    }

    private override init() {
        muted = UserDefaults.standard.bool(forKey: "taht_muted")
        super.init()
        for s in Sfx.allCases { buffers[s] = makeBuffer(SoundSynth.samples(s)) }
        for _ in 0..<10 {
            let p = AVAudioPlayerNode()
            let v = AVAudioUnitVarispeed()
            let m = AVAudioMixerNode()   // ses düzeyi ve sağ/sol için
            engine.attach(p)
            engine.attach(v)
            engine.attach(m)
            engine.connect(p, to: v, format: format)
            engine.connect(v, to: m, format: format)
            engine.connect(m, to: engine.mainMixerNode, format: format)
            voices.append((p, v, m))
        }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(configChanged), name: .AVAudioEngineConfigurationChange, object: engine)
        nc.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        start()
    }

    private func makeBuffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let ch = b.floatChannelData?[0] else { return nil }
        b.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            ch.update(from: src.baseAddress!, count: samples.count)
        }
        return b
    }

    /// Diğer uygulamaların sesini kesmez; telefon sessizdeyse oyun da sessiz kalır.
    private func start() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        guard !engine.isRunning else { return }
        engine.prepare()
        do { try engine.start() } catch { return }
        for v in voices { v.player.play() }
    }

    @objc private func configChanged() {
        DispatchQueue.main.async { self.start() }
    }

    @objc private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        DispatchQueue.main.async { self.start() }
    }

    /// - Parameters:
    ///   - volume: 0…1, uzaklığa göre kısmak için.
    ///   - pan: -1 sol, 1 sağ.
    func play(_ s: Sfx, volume: Float = 1, pan: Float = 0, pitchJitter: Float = 0.06) {
        guard !muted, let buf = buffers[s] else { return }
        let now = CACurrentMediaTime()
        if let last = lastPlayed[s], now - last < s.minGap { return }
        lastPlayed[s] = now
        if !engine.isRunning { start() }
        guard engine.isRunning else { return }

        let v = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        v.speed.rate = 1 + Float.random(in: -pitchJitter...pitchJitter)
        v.mix.volume = max(0, min(1, volume))
        v.mix.pan = max(-1, min(1, pan))
        v.player.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
        if !v.player.isPlaying { v.player.play() }
    }
}
