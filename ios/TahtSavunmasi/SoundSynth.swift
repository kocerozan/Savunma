import Foundation

/// Oyunun ses efektleri. Dosya kullanmaz; her ses açılışta koddan üretilir.
enum Sfx: String, CaseIterable {
    case bow, missile, gun, hit, die, blast, crumble, throneHit, place, coin, clang, horn, victory, gameOver

    /// Aynı ses üst üste binip gürültüye dönmesin diye iki çalma arasındaki en kısa süre.
    var minGap: Double {
        switch self {
        case .hit, .die, .gun, .bow, .clang: return 0.045
        case .blast, .crumble: return 0.08
        default: return 0
        }
    }

    /// Seslerin birbirine göre yüksekliği.
    var gain: Float {
        switch self {
        case .bow: return 0.55
        case .missile: return 0.6
        case .gun: return 0.45
        case .hit: return 0.6
        case .die: return 0.55
        case .blast: return 1.0
        case .crumble: return 0.85
        case .throneHit: return 1.0
        case .place: return 0.7
        case .coin: return 0.5
        case .clang: return 0.45
        case .horn: return 0.7
        case .victory: return 0.55
        case .gameOver: return 0.7
        }
    }
}

enum SoundSynth {
    static let sampleRate: Double = 44_100

    /// Tek kanallı, -1…1 arası örnekler.
    static func samples(_ s: Sfx) -> [Float] {
        var rng = Noise(seed: UInt32(Sfx.allCases.firstIndex(of: s)! + 1) &* 2_654_435_761)
        let out: [Float]
        switch s {
        case .bow: out = bow(&rng)
        case .missile: out = missile(&rng)
        case .gun: out = gun(&rng)
        case .hit: out = hit(&rng)
        case .die: out = die(&rng)
        case .blast: out = blast(&rng)
        case .crumble: out = crumble(&rng)
        case .throneHit: out = throneHit(&rng)
        case .place: out = place(&rng)
        case .coin: out = coin()
        case .clang: out = clang(&rng)
        case .horn: out = horn()
        case .victory: out = victory()
        case .gameOver: out = gameOver()
        }
        return normalize(out, to: 0.9 * s.gain)
    }

    // MARK: Yardımcılar

    struct Noise {
        var state: UInt32
        init(seed: UInt32) { state = seed == 0 ? 1 : seed }
        mutating func next() -> Float {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Float(state) / Float(UInt32.max) * 2 - 1
        }
    }

    private static func render(_ dur: Double, _ f: (_ t: Double, _ p: Double) -> Float) -> [Float] {
        let n = Int(dur * sampleRate)
        var a = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            a[i] = f(t, t / dur)
        }
        return a
    }

    private static func normalize(_ a: [Float], to peak: Float) -> [Float] {
        var m: Float = 0
        for v in a where v.isFinite { m = max(m, abs(v)) }
        guard m > 0 else { return a }
        let k = peak / m
        // Sonda tıkırtı olmasın diye son 4 ms yumuşakça kısılır.
        let fade = Int(0.004 * sampleRate)
        return a.enumerated().map { i, v in
            let tail = a.count - i
            let g: Float = tail < fade ? Float(tail) / Float(fade) : 1
            return (v.isFinite ? v : 0) * k * g
        }
    }

    private static func decay(_ t: Double, _ tau: Double) -> Float { Float(exp(-t / tau)) }
    private static func attack(_ t: Double, _ a: Double) -> Float { Float(min(1, t / a)) }
    private static let twoPi = 2 * Double.pi

    // MARK: Sesler

    /// Yay: tel tınlaması ve ok vınlaması.
    private static func bow(_ r: inout Noise) -> [Float] {
        var lp: Float = 0
        return render(0.24) { t, p in
            let twang = Float(sin(twoPi * 190 * t) + 0.4 * sin(twoPi * 380 * t)) * decay(t, 0.05)
            let a = Float(0.04 + 0.3 * (1 - p))
            lp += a * (r.next() - lp)
            let env = Float(pow(sin(Double.pi * min(1, p * 1.3)), 2))
            return twang * 0.6 + lp * 2.2 * env
        }
    }

    /// Füze: yükselen ıslık ve roket gürlemesi.
    private static func missile(_ r: inout Noise) -> [Float] {
        var lp: Float = 0, ph = 0.0
        return render(0.5) { t, p in
            lp += 0.12 * (r.next() - lp)
            ph += twoPi * (320 + 700 * p) / sampleRate
            let env = attack(t, 0.03) * Float(1 - p)
            return (lp * 2.5 + Float(sin(ph)) * 0.25) * env
        }
    }

    /// Taret atışı: kısa patlama.
    private static func gun(_ r: inout Noise) -> [Float] {
        var lp: Float = 0
        return render(0.1) { t, _ in
            lp += 0.5 * (r.next() - lp)
            return lp * decay(t, 0.014) + Float(sin(twoPi * 140 * t)) * decay(t, 0.03) * 0.7
        }
    }

    /// İsabet: tok bir vuruş.
    private static func hit(_ r: inout Noise) -> [Float] {
        var lp: Float = 0, ph = 0.0
        return render(0.11) { t, p in
            ph += twoPi * (170 - 90 * p) / sampleRate
            lp += 0.3 * (r.next() - lp)
            return Float(sin(ph)) * decay(t, 0.035) + lp * decay(t, 0.01) * 0.8
        }
    }

    /// Düşman düştü: küçük bir patlama ve inen bir cıyaklama.
    private static func die(_ r: inout Noise) -> [Float] {
        var ph = 0.0
        return render(0.22) { t, p in
            ph += twoPi * (760 - 520 * p) / sampleRate
            let squeak = Float(sin(ph) + 0.25 * sin(ph * 2)) * decay(t, 0.07) * attack(t, 0.01)
            return squeak * 0.6 + r.next() * decay(t, 0.008) * 0.5
        }
    }

    /// Bomba ve füze patlaması.
    private static func blast(_ r: inout Noise) -> [Float] {
        var lp: Float = 0, lp2: Float = 0, ph = 0.0
        return render(0.95) { t, p in
            let n = r.next()
            lp += 0.09 * (n - lp)
            lp2 += 0.02 * (n - lp2)
            ph += twoPi * (58 - 26 * p) / sampleRate
            let body = (lp * 2.4 + lp2 * 5) * attack(t, 0.004) * decay(t, 0.22)
            let crack = n * decay(t, 0.012) * 0.6
            let sub = Float(sin(ph)) * decay(t, 0.3) * 0.8
            return tanhf((body + crack + sub) * 1.4)
        }
    }

    /// Sur yıkıldı: art arda düşen taşlar.
    private static func crumble(_ r: inout Noise) -> [Float] {
        var lp: Float = 0
        var hits: [(Double, Float)] = [(0, 1)]
        var tt = 0.0
        for _ in 0..<7 {
            tt += 0.04 + Double(abs(r.next())) * 0.09
            hits.append((tt, 0.35 + abs(r.next()) * 0.5))
        }
        return render(0.75) { t, _ in
            var env: Float = 0
            for (at, amp) in hits where t >= at { env += amp * decay(t - at, 0.035) }
            lp += 0.14 * (r.next() - lp)
            let thud = Float(sin(twoPi * 70 * t)) * decay(t, 0.12) * 0.7
            return lp * 2.8 * env + thud
        }
    }

    /// Düşman tahta ulaştı: derin bir gümleme ve çan.
    private static func throneHit(_ r: inout Noise) -> [Float] {
        var ph = 0.0
        return render(0.7) { t, p in
            ph += twoPi * (85 - 35 * p) / sampleRate
            let boom = Float(sin(ph)) * decay(t, 0.2)
            let bell = Float(sin(twoPi * 523 * t) + 0.6 * sin(twoPi * 784 * t) + 0.3 * sin(twoPi * 1290 * t)) * decay(t, 0.22) * 0.3
            return boom + bell + r.next() * decay(t, 0.015) * 0.5
        }
    }

    /// Bir şey kuruldu: tahta tıklaması.
    private static func place(_ r: inout Noise) -> [Float] {
        render(0.14) { t, _ in
            let knock = Float(sin(twoPi * 680 * t)) * decay(t, 0.022) + Float(sin(twoPi * 1130 * t)) * decay(t, 0.012) * 0.6
            return knock + r.next() * decay(t, 0.003) * 0.4
        }
    }

    /// Altın harcandı: iki notalı çınlama.
    private static func coin() -> [Float] {
        render(0.4) { t, _ in
            if t < 0.07 {
                return Float(sin(twoPi * 1320 * t)) * decay(t, 0.05)
            }
            let u = t - 0.07
            return Float(sin(twoPi * 1760 * u) + 0.2 * sin(twoPi * 3520 * u)) * decay(u, 0.12) * attack(u, 0.003)
        }
    }

    /// Kılıç şakırtısı.
    private static func clang(_ r: inout Noise) -> [Float] {
        render(0.26) { t, _ in
            let ring = Float(sin(twoPi * 1480 * t) + 0.7 * sin(twoPi * 2350 * t) + 0.4 * sin(twoPi * 3170 * t))
            return ring * decay(t, 0.07) * 0.5 + r.next() * decay(t, 0.004) * 0.6
        }
    }

    /// Bakır sesli nota (borazan, hüzünlü melodi için).
    private static func brass(_ t: Double, _ f: Double, _ vib: Double) -> Float {
        let fv = f * (1 + vib * sin(twoPi * 5.5 * t))
        var v = 0.0
        for k in 1...6 { v += sin(twoPi * fv * Double(k) * t) / Double(k) }
        return Float(v)
    }

    /// Dalga başladı: borazan çağrısı.
    private static func horn() -> [Float] {
        render(1.15) { t, _ in
            let notes: [(Double, Double, Double)] = [(0, 0.22, 220), (0.25, 0.22, 220), (0.5, 0.65, 330)]
            var v: Float = 0
            for (start, len, f) in notes where t >= start && t < start + len {
                let u = t - start
                let env = attack(u, 0.03) * Float(min(1, (start + len - t) / 0.06))
                v += brass(u, f, u > 0.2 ? 0.006 : 0) * env
            }
            return v
        }
    }

    /// Dalga temizlendi: yükselen arpej.
    private static func victory() -> [Float] {
        render(0.75) { t, _ in
            let notes: [(Double, Double)] = [(0, 523.25), (0.1, 659.25), (0.2, 783.99), (0.3, 1046.5)]
            var v: Float = 0
            for (i, (start, f)) in notes.enumerated() where t >= start {
                let u = t - start
                let tau = i == notes.count - 1 ? 0.22 : 0.08
                v += Float(sin(twoPi * f * u) + 0.3 * sin(twoPi * f * 3 * u)) * decay(u, tau) * attack(u, 0.004)
            }
            return v
        }
    }

    /// Taht düştü: inen hüzünlü notalar.
    private static func gameOver() -> [Float] {
        render(1.6) { t, _ in
            let notes: [(Double, Double, Double)] = [(0, 0.3, 311.13), (0.32, 0.3, 293.66), (0.64, 0.3, 277.18), (0.96, 0.62, 261.63)]
            var v: Float = 0
            for (start, len, f) in notes where t >= start && t < start + len {
                let u = t - start
                let env = attack(u, 0.03) * Float(min(1, (start + len - t) / 0.08))
                v += brass(u, f, len > 0.5 ? 0.012 : 0) * env
            }
            return v
        }
    }
}
