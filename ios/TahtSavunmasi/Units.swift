import SceneKit
import UIKit

/// Bir piyadenin gerçek dünyadaki boyu (metre). Ordu hissi için küçük: 6 cm.
let UNIT: Float = 0.06

enum Era: String { case old, new }
enum GameMode: String { case old, new, mix }

enum EnemyKind {
    case piyade, okcu, mancinik, kocbasi, sovalye, asker, tank, drone, mech

    var era: Era {
        switch self {
        case .piyade, .okcu, .mancinik, .kocbasi, .sovalye: return .old
        default: return .new
        }
    }
    var hp: Float {
        switch self {
        case .piyade: return 2
        case .okcu: return 1.5
        case .mancinik: return 10
        case .kocbasi: return 9
        case .sovalye: return 45
        case .asker: return 2
        case .tank: return 18
        case .drone: return 1
        case .mech: return 60
        }
    }
    /// Metre/saniye.
    var speed: Float {
        switch self {
        case .piyade: return 0.10
        case .okcu: return 0.09
        case .mancinik: return 0.04
        case .kocbasi: return 0.06
        case .sovalye: return 0.05
        case .asker: return 0.10
        case .tank: return 0.05
        case .drone: return 0.22
        case .mech: return 0.05
        }
    }
    /// Menzil (metre). 0 = yakın dövüş.
    var range: Float {
        switch self {
        case .okcu: return 0.7
        case .mancinik: return 1.6
        case .asker: return 0.6
        case .tank: return 1.4
        case .mech: return 1.0
        default: return 0
        }
    }
    var cooldown: Float {
        switch self {
        case .okcu: return 1.6
        case .mancinik: return 4.5
        case .asker: return 1.0
        case .tank: return 3.2
        case .mech: return 1.5
        default: return 1
        }
    }
    var damage: Float {
        switch self {
        case .okcu: return 1
        case .mancinik: return 6
        case .asker: return 1
        case .tank: return 6
        case .mech: return 4
        case .drone: return 4
        default: return 1
        }
    }
    var splash: Float {
        switch self {
        case .mancinik: return 0.10
        case .tank: return 0.09
        case .mech: return 0.06
        default: return 0
        }
    }
    var wallDps: Float {
        switch self {
        case .kocbasi: return 9
        case .sovalye: return 6
        case .mech: return 8
        case .tank: return 5
        case .drone: return 0
        default: return 1
        }
    }
    var meleeDps: Float {
        switch self {
        case .sovalye, .mech: return 4
        case .kocbasi, .tank: return 2.5
        case .drone: return 0
        default: return 1
        }
    }
    var throneDps: Float {
        switch self {
        case .sovalye, .mech: return 6
        case .kocbasi, .tank: return 3
        default: return 1
        }
    }
    var flies: Bool { self == .drone }
    var boss: Bool { self == .sovalye || self == .mech }
    var vehicle: Bool { self == .tank || self == .mech || self == .mancinik || self == .drone }
    var points: Int {
        switch self {
        case .sovalye, .mech: return 150
        case .tank, .mancinik: return 25
        case .kocbasi: return 15
        default: return 5
        }
    }
    var scale: Float {
        switch self {
        case .sovalye, .mech: return 2.2
        case .tank: return 1.5
        case .mancinik: return 1.4
        default: return 1
        }
    }
    var key: String { String(describing: self) }
}

enum ShotKind: String { case arrow, bolt, stone, bullet, shell, bomb }

func rgb(_ hex: Int, _ a: CGFloat = 1) -> UIColor {
    UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: a)
}

/// Bütün modeller SceneKit'in hazır şekillerinden kurulur, sonra tek parçaya düzleştirilip
/// önbelleğe alınır; yüzlerce birim aynı geometriyi paylaşır. Figürler -Z yönüne bakar.
enum Models {

    private static var cache: [String: SCNNode] = [:]

    static func make(_ key: String, _ k: Float, _ build: () -> SCNNode) -> SCNNode {
        let proto: SCNNode
        if let c = cache[key] {
            proto = c
        } else {
            proto = build().flattenedClone()
            cache[key] = proto
        }
        let n = proto.clone()
        n.scale = SCNVector3(k, k, k)
        return n
    }

    static func mat(_ c: UIColor, glow: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = c
        m.lightingModel = glow ? .constant : .lambert
        if glow { m.emission.contents = c }
        return m
    }

    static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ c: UIColor,
                    _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: l, chamferRadius: 0)
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    static func cyl(_ r: CGFloat, _ h: CGFloat, _ c: UIColor,
                    _ x: Float, _ y: Float, _ z: Float, segments: Int = 8) -> SCNNode {
        let g = SCNCylinder(radius: r, height: h)
        g.radialSegmentCount = segments
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    static func ball(_ r: CGFloat, _ c: UIColor, _ x: Float, _ y: Float, _ z: Float, glow: Bool = false) -> SCNNode {
        let g = SCNSphere(radius: r)
        g.segmentCount = 8
        g.materials = [mat(c, glow: glow)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    static func cone(_ r: CGFloat, _ h: CGFloat, _ c: UIColor,
                     _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let g = SCNCone(topRadius: 0, bottomRadius: r, height: h)
        g.radialSegmentCount = 8
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    private static func shadow(_ r: CGFloat) -> SCNNode {
        cyl(r, 0.004, rgb(0x000000, 0.35), 0, 0.004, 0, segments: 10)
    }

    // MARK: Temel figür (1 birim boyunda)

    static func man(tunic: UIColor, helm: UIColor, skin: UIColor = rgb(0xE8B88F)) -> SCNNode {
        let n = SCNNode()
        n.addChildNode(box(0.12, 0.30, 0.12, rgb(0x222222), -0.09, 0.15, 0))
        n.addChildNode(box(0.12, 0.30, 0.12, rgb(0x222222), 0.09, 0.15, 0))
        n.addChildNode(box(0.40, 0.38, 0.22, tunic, 0, 0.49, 0))
        n.addChildNode(ball(0.15, skin, 0, 0.83, 0))
        n.addChildNode(cyl(0.16, 0.10, helm, 0, 0.93, 0))
        n.addChildNode(shadow(0.28))
        return n
    }

    // MARK: Saldıranlar

    static func enemy(_ kind: EnemyKind) -> SCNNode {
        make("e_" + kind.key, UNIT * kind.scale) {
            switch kind {
            case .piyade:
                let m = man(tunic: rgb(0xB3261E), helm: rgb(0x8A8F98))
                let shield = cyl(0.17, 0.04, rgb(0xD4A72C), -0.14, 0.5, -0.15)
                shield.eulerAngles.x = Float.pi / 2
                m.addChildNode(shield)
                m.addChildNode(box(0.04, 0.5, 0.04, rgb(0xEEEEEE), 0.26, 0.72, -0.06))
                return m
            case .okcu:
                let m = man(tunic: rgb(0x7A1E14), helm: rgb(0x5C3A1C))
                m.addChildNode(box(0.03, 0.6, 0.03, rgb(0x8B5A2B), 0, 0.55, -0.2))
                m.addChildNode(box(0.02, 0.02, 0.3, rgb(0xDDDDDD), 0, 0.55, -0.25))
                return m
            case .mancinik:
                let n = SCNNode()
                n.addChildNode(box(0.5, 0.1, 0.8, rgb(0x6B4423), 0, 0.14, 0))
                for (x, z) in [(-0.3, -0.3), (0.3, -0.3), (-0.3, 0.3), (0.3, 0.3)] {
                    let w = cyl(0.12, 0.06, rgb(0x3B2A1A), Float(x), 0.12, Float(z))
                    w.eulerAngles.z = Float.pi / 2
                    n.addChildNode(w)
                }
                n.addChildNode(box(0.06, 0.45, 0.06, rgb(0x5C3A1C), -0.18, 0.4, -0.1))
                n.addChildNode(box(0.06, 0.45, 0.06, rgb(0x5C3A1C), 0.18, 0.4, -0.1))
                let arm = box(0.06, 0.06, 0.9, rgb(0x8B5A2B), 0, 0.55, 0.1)
                arm.eulerAngles.x = 0.5
                n.addChildNode(arm)
                n.addChildNode(ball(0.09, rgb(0x888888), 0, 0.78, 0.5))
                n.addChildNode(shadow(0.5))
                return n
            case .kocbasi:
                let n = SCNNode()
                let a = man(tunic: rgb(0x7B3F00), helm: rgb(0x666666))
                a.position = SCNVector3(-0.28, 0, 0)
                let b = man(tunic: rgb(0x7B3F00), helm: rgb(0x666666))
                b.position = SCNVector3(0.28, 0, 0)
                n.addChildNode(a)
                n.addChildNode(b)
                let log = cyl(0.10, 1.1, rgb(0x6B4423), 0, 0.42, -0.1)
                log.eulerAngles.x = Float.pi / 2
                n.addChildNode(log)
                let cap = cyl(0.115, 0.14, rgb(0x555555), 0, 0.42, -0.68)
                cap.eulerAngles.x = Float.pi / 2
                n.addChildNode(cap)
                return n
            case .sovalye:
                let m = man(tunic: rgb(0xC0C6CF), helm: rgb(0x9AA3AD), skin: rgb(0xB8BEC7))
                m.addChildNode(cone(0.06, 0.2, rgb(0xE63946), 0, 1.07, 0))
                m.addChildNode(box(0.05, 0.6, 0.05, rgb(0xEEEEEE), 0.28, 0.75, -0.08))
                m.addChildNode(box(0.26, 0.34, 0.04, rgb(0xE63946), -0.2, 0.5, -0.15))
                return m
            case .asker:
                let m = man(tunic: rgb(0x4B5D34), helm: rgb(0x33422A))
                m.addChildNode(box(0.05, 0.05, 0.5, rgb(0x111111), 0.2, 0.55, -0.2))
                return m
            case .tank:
                let n = SCNNode()
                n.addChildNode(box(0.16, 0.2, 0.95, rgb(0x2A2A2A), -0.32, 0.1, 0))
                n.addChildNode(box(0.16, 0.2, 0.95, rgb(0x2A2A2A), 0.32, 0.1, 0))
                n.addChildNode(box(0.6, 0.2, 0.85, rgb(0x556B2F), 0, 0.25, 0))
                n.addChildNode(box(0.36, 0.16, 0.4, rgb(0x6B8E23), 0, 0.43, 0.05))
                let barrel = cyl(0.04, 0.55, rgb(0x333333), 0, 0.43, -0.4)
                barrel.eulerAngles.x = Float.pi / 2
                n.addChildNode(barrel)
                n.addChildNode(shadow(0.55))
                return n
            case .drone:
                let n = SCNNode()
                n.addChildNode(box(0.3, 0.1, 0.3, rgb(0x2B2D42), 0, 0, 0))
                for (x, z) in [(-0.26, -0.26), (0.26, -0.26), (-0.26, 0.26), (0.26, 0.26)] {
                    n.addChildNode(cyl(0.15, 0.012, rgb(0xFFFFFF, 0.45), Float(x), 0.06, Float(z)))
                }
                n.addChildNode(ball(0.04, rgb(0xFF2D2D), 0, -0.06, -0.12, glow: true))
                return n
            case .mech:
                let n = SCNNode()
                n.addChildNode(box(0.14, 0.4, 0.16, rgb(0x4A4E69), -0.14, 0.2, 0))
                n.addChildNode(box(0.14, 0.4, 0.16, rgb(0x4A4E69), 0.14, 0.2, 0))
                n.addChildNode(box(0.56, 0.44, 0.34, rgb(0x9A8C98), 0, 0.62, 0))
                let visor = SCNBox(width: 0.34, height: 0.08, length: 0.02, chamferRadius: 0)
                visor.materials = [mat(rgb(0xFF3C38), glow: true)]
                let v = SCNNode(geometry: visor)
                v.position = SCNVector3(0, 0.72, -0.18)
                n.addChildNode(v)
                n.addChildNode(box(0.14, 0.34, 0.16, rgb(0x4A4E69), -0.37, 0.6, 0))
                n.addChildNode(box(0.14, 0.34, 0.16, rgb(0x4A4E69), 0.37, 0.6, 0))
                n.addChildNode(shadow(0.4))
                return n
            }
        }
    }

    // MARK: Savunanlar

    /// Hafif menzilli: okçu (eski) ya da tüfekli asker (yeni).
    static func light(_ era: Era) -> SCNNode {
        make("d_light_" + era.rawValue, UNIT) {
            if era == .old {
                let m = man(tunic: rgb(0x2D6A4F), helm: rgb(0x1B4332))
                m.addChildNode(box(0.03, 0.6, 0.03, rgb(0x8B5A2B), 0, 0.55, -0.2))
                m.addChildNode(box(0.02, 0.02, 0.3, rgb(0xDDDDDD), 0, 0.55, -0.25))
                return m
            }
            let m = man(tunic: rgb(0x1D3557), helm: rgb(0x14213D))
            m.addChildNode(box(0.05, 0.05, 0.5, rgb(0x111111), 0.2, 0.55, -0.2))
            return m
        }
    }

    /// Ağır silah: büyük okçu / balista (eski) ya da topçu (yeni). Duvara da monte edilir.
    static func heavy(_ era: Era) -> SCNNode {
        make("d_heavy_" + era.rawValue, UNIT * 1.8) {
            let n = SCNNode()
            if era == .old {
                n.addChildNode(box(0.5, 0.12, 0.7, rgb(0x6B4423), 0, 0.06, 0))
                n.addChildNode(box(0.1, 0.3, 0.1, rgb(0x5C3A1C), 0, 0.27, 0))
                n.addChildNode(box(0.08, 0.08, 0.9, rgb(0x8B5A2B), 0, 0.46, -0.05))
                n.addChildNode(box(0.9, 0.06, 0.06, rgb(0x8B5A2B), 0, 0.46, -0.4))
                n.addChildNode(box(0.03, 0.03, 0.7, rgb(0xDDDDDD), 0, 0.52, -0.15))
                let m = man(tunic: rgb(0x2D6A4F), helm: rgb(0x1B4332))
                m.scale = SCNVector3(0.55, 0.55, 0.55)
                m.position = SCNVector3(0.3, 0.12, 0.25)
                n.addChildNode(m)
            } else {
                for x in [Float(-0.26), 0.26] {
                    let w = cyl(0.2, 0.08, rgb(0x2A2A2A), x, 0.2, 0.1, segments: 10)
                    w.eulerAngles.z = Float.pi / 2
                    n.addChildNode(w)
                }
                n.addChildNode(box(0.4, 0.14, 0.5, rgb(0x4B5D34), 0, 0.24, 0.1))
                let barrel = cyl(0.07, 0.9, rgb(0x33415C), 0, 0.42, -0.3)
                barrel.eulerAngles.x = Float.pi / 2 - 0.35
                n.addChildNode(barrel)
                n.addChildNode(box(0.1, 0.1, 0.6, rgb(0x2A2A2A), 0, 0.1, 0.5))
            }
            n.addChildNode(shadow(0.45))
            return n
        }
    }

    /// Yakın dövüşçü: kılıççı (eski) ya da kalkanlı nöbetçi (yeni).
    static func melee(_ era: Era) -> SCNNode {
        make("d_melee_" + era.rawValue, UNIT) {
            if era == .old {
                let m = man(tunic: rgb(0x1D3557), helm: rgb(0xA8B2BD))
                m.addChildNode(box(0.045, 0.55, 0.045, rgb(0xF1F1F1), 0.27, 0.72, -0.06))
                let shield = cyl(0.17, 0.04, rgb(0x457B9D), -0.14, 0.5, -0.15)
                shield.eulerAngles.x = Float.pi / 2
                m.addChildNode(shield)
                return m
            }
            let m = man(tunic: rgb(0x14213D), helm: rgb(0x0B132B))
            m.addChildNode(box(0.34, 0.5, 0.04, rgb(0x9BB7D4, 0.8), -0.06, 0.48, -0.17))
            m.addChildNode(box(0.04, 0.4, 0.04, rgb(0x111111), 0.27, 0.6, -0.06))
            return m
        }
    }

    /// Sur (eski) ya da beton bariyer (yeni). Uzunluk yerel X ekseni boyuncadır.
    static func wall(_ era: Era, length: Float, height: Float) -> SCNNode {
        make("d_wall_" + era.rawValue, 1) {
            let n = SCNNode()
            let h = CGFloat(height)
            if era == .old {
                let count = 12
                let step = length / Float(count)
                for i in 0..<count {
                    let x = -length / 2 + step * (Float(i) + 0.5)
                    let c = i % 2 == 0 ? rgb(0x9C6B3C) : rgb(0x8A5A2E)
                    n.addChildNode(cyl(CGFloat(step) * 0.5, h, c, x, height / 2, 0))
                    n.addChildNode(cone(CGFloat(step) * 0.5, h * 0.3, c, x, height * 1.15, 0))
                }
            } else {
                let count = 4
                let seg = length / Float(count)
                for i in 0..<count {
                    let x = -length / 2 + seg * (Float(i) + 0.5)
                    n.addChildNode(box(CGFloat(seg) * 0.94, h, 0.03, rgb(0xB7B7B7), x, height / 2, 0))
                    n.addChildNode(box(CGFloat(seg) * 0.6, h * 0.16, 0.032, rgb(0xF4C430), x, height * 0.6, 0))
                }
            }
            return n
        }
    }

    /// Duvara monte silahın altındaki raf.
    static func shelf() -> SCNNode {
        make("shelf", 1) {
            let n = SCNNode()
            n.addChildNode(box(0.12, 0.008, 0.10, rgb(0x5C3A1C), 0, -0.004, 0))
            return n
        }
    }

    // MARK: İşaretler

    static func gate(_ era: Era, width: Float) -> SCNNode {
        let n = SCNNode()
        let c = era == .old ? rgb(0xFFB703) : rgb(0x00F5FF)
        let w = CGFloat(width)
        let strip = SCNBox(width: w, height: 0.002, length: 0.06, chamferRadius: 0)
        strip.materials = [mat(c.withAlphaComponent(0.55), glow: true)]
        let s = SCNNode(geometry: strip)
        s.position = SCNVector3(0, 0.002, 0)
        s.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.4, duration: 0.7), .fadeOpacity(to: 1, duration: 0.7)])))
        n.addChildNode(s)
        return n
    }

    static func throne() -> SCNNode {
        let n = SCNNode()
        let ring = SCNTorus(ringRadius: 0.10, pipeRadius: 0.008)
        ring.materials = [mat(rgb(0xFFC83D), glow: true)]
        let r = SCNNode(geometry: ring)
        r.position = SCNVector3(0, 0.008, 0)
        n.addChildNode(r)
        let crown = SCNNode()
        crown.addChildNode(cyl(0.04, 0.025, rgb(0xFFC83D), 0, 0, 0))
        for i in 0..<5 {
            let a = Float(i) / 5 * Float.pi * 2
            crown.addChildNode(cone(0.011, 0.03, rgb(0xFFC83D), cos(a) * 0.032, 0.027, sin(a) * 0.032))
        }
        crown.position = SCNVector3(0, 0.12, 0)
        crown.runAction(.repeatForever(.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 4)))
        n.addChildNode(crown)
        return n
    }

    // MARK: Mermiler ve efektler

    static func shot(_ kind: ShotKind) -> SCNNode {
        make("s_" + kind.rawValue, 1) {
            let n = SCNNode()
            switch kind {
            case .arrow:
                n.addChildNode(box(0.002, 0.002, 0.045, rgb(0xE8D9B5), 0, 0, 0))
            case .bolt:
                n.addChildNode(box(0.004, 0.004, 0.09, rgb(0xE8D9B5), 0, 0, 0))
                n.addChildNode(box(0.01, 0.01, 0.012, rgb(0xCCCCCC), 0, 0, -0.05))
            case .stone:
                n.addChildNode(ball(0.012, rgb(0x8D8D8D), 0, 0, 0))
            case .bullet:
                n.addChildNode(ball(0.004, rgb(0xFFD166), 0, 0, 0, glow: true))
            case .shell:
                n.addChildNode(ball(0.008, rgb(0xFF9F1C), 0, 0, 0, glow: true))
            case .bomb:
                n.addChildNode(ball(0.03, rgb(0x222222), 0, 0, 0))
                n.addChildNode(ball(0.01, rgb(0xFFB703), 0.015, 0.03, 0, glow: true))
            }
            return n
        }
    }

    static func blast(radius: Float) -> SCNNode {
        let g = SCNSphere(radius: CGFloat(radius))
        g.segmentCount = 10
        g.materials = [mat(rgb(0xFFB703, 0.75), glow: true)]
        let n = SCNNode(geometry: g)
        n.scale = SCNVector3(0.2, 0.2, 0.2)
        let grow = SCNAction.scale(to: 1, duration: 0.22)
        let fade = SCNAction.fadeOut(duration: 0.22)
        n.runAction(.sequence([.group([grow, fade]), .removeFromParentNode()]))
        return n
    }
}
