import SceneKit
import UIKit

/// Bir savaşçının gerçek dünyadaki boyu (metre). Minik savaşçılar: ~11 cm.
let UNIT: Float = 0.11

enum Era: String { case old, new }
enum GameMode: String { case old, new, mix }

enum EnemyKind {
    case piyade, merdivenci, kocbasi, sovalye, asker, komando, drone, tank, mech

    var era: Era {
        switch self {
        case .piyade, .merdivenci, .kocbasi, .sovalye: return .old
        default: return .new
        }
    }
    var hp: Float {
        switch self {
        case .piyade: return 2
        case .merdivenci: return 2
        case .kocbasi: return 9
        case .sovalye: return 30
        case .asker: return 2
        case .komando: return 3
        case .drone: return 1
        case .tank: return 14
        case .mech: return 42
        }
    }
    /// Yol hızına çarpan.
    var speed: Float {
        switch self {
        case .piyade: return 1.0
        case .merdivenci: return 0.95
        case .kocbasi: return 0.55
        case .sovalye: return 0.6
        case .asker: return 1.1
        case .komando: return 1.05
        case .drone: return 1.6
        case .tank: return 0.5
        case .mech: return 0.55
        }
    }
    /// Tahta ulaşınca verdiği hasar.
    var damage: Int {
        switch self {
        case .piyade, .merdivenci, .asker: return 6
        case .komando: return 7
        case .drone: return 5
        case .kocbasi: return 15
        case .tank: return 20
        case .sovalye: return 30
        case .mech: return 35
        }
    }
    var gold: Int {
        switch self {
        case .piyade, .asker: return 4
        case .merdivenci, .drone: return 5
        case .komando: return 6
        case .kocbasi: return 12
        case .tank: return 15
        case .sovalye: return 45
        case .mech: return 55
        }
    }
    /// Sura saniyede verdiği hasar.
    var wallDps: Float {
        switch self {
        case .kocbasi: return 7
        case .tank: return 9
        case .sovalye: return 5
        case .mech: return 7
        case .merdivenci, .komando: return 0.6
        case .drone: return 0
        default: return 1.2
        }
    }
    /// Kılıççıya saniyede verdiği hasar.
    var meleeDps: Float {
        switch self {
        case .sovalye, .mech: return 3
        case .kocbasi, .tank: return 2
        case .drone: return 0
        default: return 1
        }
    }
    var climbs: Bool { self == .merdivenci || self == .komando }
    var flies: Bool { self == .drone }
    var boss: Bool { self == .sovalye || self == .mech }
}

func rgb(_ hex: Int, _ a: CGFloat = 1) -> UIColor {
    UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: a)
}

/// Bütün modeller SceneKit'in hazır şekillerinden kurulur; dış dosya yoktur.
/// Figürler -Z yönüne bakar (SCNNode.look(at:) -Z'yi hedefe çevirir).
enum Models {

    static func mat(_ c: UIColor, glow: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = c
        m.lightingModel = glow ? .constant : .lambert
        if glow { m.emission.contents = c }
        return m
    }

    static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ c: UIColor,
                    _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: l, chamferRadius: min(w, min(h, l)) * 0.15)
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    static func cyl(_ r: CGFloat, _ h: CGFloat, _ c: UIColor,
                    _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let g = SCNCylinder(radius: r, height: h)
        g.radialSegmentCount = 12
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    static func ball(_ r: CGFloat, _ c: UIColor, _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let g = SCNSphere(radius: r)
        g.segmentCount = 12
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    static func cone(_ r: CGFloat, _ h: CGFloat, _ c: UIColor,
                     _ x: Float, _ y: Float, _ z: Float) -> SCNNode {
        let g = SCNCone(topRadius: 0, bottomRadius: r, height: h)
        g.radialSegmentCount = 10
        g.materials = [mat(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    // MARK: Temel figür (1 birim boyunda)

    static func man(tunic: UIColor, helm: UIColor, skin: UIColor = rgb(0xE8B88F)) -> SCNNode {
        let n = SCNNode()
        n.addChildNode(box(0.12, 0.30, 0.12, rgb(0x222222), -0.09, 0.15, 0))
        n.addChildNode(box(0.12, 0.30, 0.12, rgb(0x222222), 0.09, 0.15, 0))
        n.addChildNode(box(0.36, 0.38, 0.22, tunic, 0, 0.49, 0))
        n.addChildNode(box(0.09, 0.30, 0.09, tunic, -0.23, 0.51, 0))
        n.addChildNode(box(0.09, 0.30, 0.09, tunic, 0.23, 0.51, 0))
        n.addChildNode(ball(0.15, skin, 0, 0.83, 0))
        n.addChildNode(cyl(0.16, 0.10, helm, 0, 0.93, 0))
        return n
    }

    static func ladder(_ c: UIColor) -> SCNNode {
        let n = SCNNode()
        n.name = "ladder"
        n.addChildNode(box(0.04, 1.0, 0.04, c, -0.12, 0, 0))
        n.addChildNode(box(0.04, 1.0, 0.04, c, 0.12, 0, 0))
        var y: Float = -0.4
        while y <= 0.41 {
            n.addChildNode(box(0.24, 0.035, 0.035, c, 0, y, 0))
            y += 0.2
        }
        return n
    }

    static func hpBar() -> SCNNode {
        let holder = SCNNode()
        holder.name = "hp"
        let bg = SCNPlane(width: 0.64, height: 0.10)
        bg.materials = [mat(rgb(0x000000, 0.6), glow: true)]
        holder.addChildNode(SCNNode(geometry: bg))
        let fg = SCNPlane(width: 0.60, height: 0.06)
        fg.materials = [mat(rgb(0x7CFF6B), glow: true)]
        let f = SCNNode(geometry: fg)
        f.name = "hpfill"
        f.position = SCNVector3(0, 0, 0.002)
        holder.addChildNode(f)
        holder.constraints = [SCNBillboardConstraint()]
        holder.isHidden = true
        return holder
    }

    /// Figürü gölge, can çubuğu ve yürüme sallantısıyla sarar; gerçek boyuta ölçekler.
    static func wrap(_ fig: SCNNode, scale k: Float, barY: Float, bob: Bool, shadow: Bool = true) -> SCNNode {
        let root = SCNNode()
        fig.name = "fig"
        root.addChildNode(fig)
        if shadow {
            let s = cyl(0.3, 0.004, rgb(0x000000, 0.35), 0, 0.004, 0)
            root.addChildNode(s)
        }
        let bar = hpBar()
        bar.position = SCNVector3(0, barY, 0)
        root.addChildNode(bar)
        if bob {
            let up = SCNAction.moveBy(x: 0, y: 0.06, z: 0, duration: 0.14)
            let down = SCNAction.moveBy(x: 0, y: -0.06, z: 0, duration: 0.14)
            fig.runAction(.repeatForever(.sequence([up, down])))
        }
        let s = UNIT * k
        root.scale = SCNVector3(s, s, s)
        return root
    }

    // MARK: Düşmanlar

    static func enemy(_ kind: EnemyKind) -> SCNNode {
        switch kind {
        case .piyade:
            let m = man(tunic: rgb(0xB3261E), helm: rgb(0x8A8F98))
            let shield = cyl(0.17, 0.04, rgb(0xD4A72C), -0.12, 0.5, -0.15)
            shield.eulerAngles.x = Float.pi / 2
            m.addChildNode(shield)
            m.addChildNode(cyl(0.02, 1.1, rgb(0x6B4423), 0.27, 0.6, -0.05))
            m.addChildNode(cone(0.045, 0.12, rgb(0xCCCCCC), 0.27, 1.2, -0.05))
            return wrap(m, scale: 1, barY: 1.25, bob: true)
        case .merdivenci:
            let m = man(tunic: rgb(0x2C5AA0), helm: rgb(0x8A8F98))
            let l = ladder(rgb(0x8B5A2B))
            l.position = SCNVector3(0, 0.6, 0.2)
            l.eulerAngles.x = -0.35
            m.addChildNode(l)
            return wrap(m, scale: 1, barY: 1.3, bob: true)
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
            return wrap(n, scale: 1, barY: 1.2, bob: true)
        case .sovalye:
            let m = man(tunic: rgb(0xC0C6CF), helm: rgb(0x9AA3AD), skin: rgb(0xB8BEC7))
            m.addChildNode(cone(0.06, 0.2, rgb(0xE63946), 0, 1.07, 0))
            m.addChildNode(box(0.05, 0.6, 0.05, rgb(0xEEEEEE), 0.28, 0.75, -0.08))
            let shield = box(0.26, 0.34, 0.04, rgb(0xE63946), -0.2, 0.5, -0.15)
            m.addChildNode(shield)
            return wrap(m, scale: 1.8, barY: 1.4, bob: true)
        case .asker:
            let m = man(tunic: rgb(0x4B5D34), helm: rgb(0x33422A))
            m.addChildNode(box(0.05, 0.05, 0.5, rgb(0x111111), 0.2, 0.55, -0.2))
            return wrap(m, scale: 1, barY: 1.2, bob: true)
        case .komando:
            let m = man(tunic: rgb(0x222222), helm: rgb(0x111111), skin: rgb(0xC98B5E))
            let l = ladder(rgb(0xB8C0C8))
            l.position = SCNVector3(0, 0.6, 0.2)
            l.eulerAngles.x = -0.35
            m.addChildNode(l)
            return wrap(m, scale: 1, barY: 1.3, bob: true)
        case .drone:
            let n = SCNNode()
            n.addChildNode(box(0.3, 0.1, 0.3, rgb(0x2B2D42), 0, 0, 0))
            for (x, z) in [(-0.26, -0.26), (0.26, -0.26), (-0.26, 0.26), (0.26, 0.26)] {
                n.addChildNode(box(0.04, 0.03, 0.04, rgb(0x2B2D42), Float(x) * 0.6, 0.02, Float(z) * 0.6))
                let rotor = cyl(0.15, 0.012, rgb(0xFFFFFF, 0.45), Float(x), 0.06, Float(z))
                n.addChildNode(rotor)
            }
            let led = SCNSphere(radius: 0.04)
            led.materials = [mat(rgb(0xFF2D2D), glow: true)]
            let ledNode = SCNNode(geometry: led)
            ledNode.position = SCNVector3(0, -0.06, -0.12)
            n.addChildNode(ledNode)
            return wrap(n, scale: 1, barY: 0.4, bob: true, shadow: false)
        case .tank:
            let n = SCNNode()
            n.addChildNode(box(0.16, 0.2, 0.95, rgb(0x2A2A2A), -0.32, 0.1, 0))
            n.addChildNode(box(0.16, 0.2, 0.95, rgb(0x2A2A2A), 0.32, 0.1, 0))
            n.addChildNode(box(0.6, 0.2, 0.85, rgb(0x556B2F), 0, 0.25, 0))
            n.addChildNode(box(0.36, 0.16, 0.4, rgb(0x6B8E23), 0, 0.43, 0.05))
            let barrel = cyl(0.04, 0.55, rgb(0x333333), 0, 0.43, -0.4)
            barrel.eulerAngles.x = Float.pi / 2
            n.addChildNode(barrel)
            return wrap(n, scale: 1.1, barY: 0.8, bob: false)
        case .mech:
            let n = SCNNode()
            n.addChildNode(box(0.14, 0.4, 0.16, rgb(0x4A4E69), -0.14, 0.2, 0))
            n.addChildNode(box(0.14, 0.4, 0.16, rgb(0x4A4E69), 0.14, 0.2, 0))
            n.addChildNode(box(0.56, 0.44, 0.34, rgb(0x9A8C98), 0, 0.62, 0))
            let visor = SCNBox(width: 0.34, height: 0.08, length: 0.02, chamferRadius: 0.01)
            visor.materials = [mat(rgb(0xFF3C38), glow: true)]
            let v = SCNNode(geometry: visor)
            v.position = SCNVector3(0, 0.72, -0.18)
            n.addChildNode(v)
            n.addChildNode(box(0.14, 0.34, 0.16, rgb(0x4A4E69), -0.37, 0.6, 0))
            n.addChildNode(box(0.14, 0.34, 0.16, rgb(0x4A4E69), 0.37, 0.6, 0))
            return wrap(n, scale: 1.8, barY: 1.1, bob: true)
        }
    }

    // MARK: Savunmalar

    /// Uzaktan vuran: okçu (eski) ya da taret (yeni).
    static func ranged(_ era: Era) -> SCNNode {
        if era == .old {
            let m = man(tunic: rgb(0x2D6A4F), helm: rgb(0x1B4332))
            let bow = SCNTorus(ringRadius: 0.24, pipeRadius: 0.018)
            bow.materials = [mat(rgb(0x8B5A2B))]
            let b = SCNNode(geometry: bow)
            b.position = SCNVector3(0, 0.55, -0.22)
            b.eulerAngles.z = Float.pi / 2
            m.addChildNode(b)
            return wrap(m, scale: 1, barY: 1.2, bob: false)
        }
        let n = SCNNode()
        n.addChildNode(cyl(0.26, 0.2, rgb(0x5C677D), 0, 0.1, 0))
        n.addChildNode(ball(0.2, rgb(0x7D8597), 0, 0.32, 0))
        let barrel = cyl(0.045, 0.5, rgb(0x33415C), 0, 0.34, -0.3)
        barrel.eulerAngles.x = Float.pi / 2
        n.addChildNode(barrel)
        return wrap(n, scale: 1, barY: 0.8, bob: false)
    }

    /// Yakın dövüşçü: kılıççı (eski) ya da kalkanlı nöbetçi (yeni).
    static func melee(_ era: Era) -> SCNNode {
        if era == .old {
            let m = man(tunic: rgb(0x1D3557), helm: rgb(0xA8B2BD))
            m.addChildNode(box(0.045, 0.55, 0.045, rgb(0xF1F1F1), 0.27, 0.72, -0.06))
            m.addChildNode(box(0.16, 0.04, 0.05, rgb(0xD4A72C), 0.27, 0.46, -0.06))
            let shield = cyl(0.17, 0.04, rgb(0x457B9D), -0.12, 0.5, -0.15)
            shield.eulerAngles.x = Float.pi / 2
            m.addChildNode(shield)
            return wrap(m, scale: 1, barY: 1.2, bob: false)
        }
        let m = man(tunic: rgb(0x14213D), helm: rgb(0x0B132B))
        m.addChildNode(box(0.34, 0.5, 0.04, rgb(0x9BB7D4, 0.75), -0.06, 0.48, -0.17))
        m.addChildNode(box(0.04, 0.4, 0.04, rgb(0x111111), 0.27, 0.6, -0.06))
        return wrap(m, scale: 1, barY: 1.2, bob: false)
    }

    /// Sur (eski) ya da beton bariyer (yeni). Uzunluk yerel X ekseni boyuncadır, metre cinsinden.
    static func wall(_ era: Era, length: Float, height: Float) -> SCNNode {
        let n = SCNNode()
        let h = CGFloat(height)
        if era == .old {
            let count = max(5, Int(length / 0.045))
            let step = length / Float(count)
            for i in 0..<count {
                let x = -length / 2 + step * (Float(i) + 0.5)
                let c = i % 2 == 0 ? rgb(0x9C6B3C) : rgb(0x8A5A2E)
                n.addChildNode(cyl(CGFloat(step) * 0.5, h, c, x, height / 2, 0))
                n.addChildNode(cone(CGFloat(step) * 0.5, h * 0.3, c, x, height * 1.15, 0))
            }
            n.addChildNode(box(CGFloat(length), h * 0.14, CGFloat(step) * 1.2, rgb(0x5C3A1C), 0, height * 0.6, 0))
        } else {
            let count = 3
            let seg = length / Float(count)
            for i in 0..<count {
                let x = -length / 2 + seg * (Float(i) + 0.5)
                n.addChildNode(box(CGFloat(seg) * 0.94, h, 0.05, rgb(0xB7B7B7), x, height / 2, 0))
                n.addChildNode(box(CGFloat(seg) * 0.6, h * 0.16, 0.052, rgb(0xF4C430), x, height * 0.6, 0))
            }
        }
        let bar = hpBar()
        bar.scale = SCNVector3(UNIT * 1.6, UNIT * 1.6, UNIT * 1.6)
        bar.position = SCNVector3(0, height * 1.7, 0)
        n.addChildNode(bar)
        return n
    }

    // MARK: İşaretler

    /// Düşmanın girdiği kapı.
    static func gate(_ era: Era) -> SCNNode {
        let n = SCNNode()
        let c = era == .old ? rgb(0xFFB703) : rgb(0x00F5FF)
        n.addChildNode(box(0.02, 0.2, 0.02, rgb(0x5C3A1C), -0.11, 0.1, 0))
        n.addChildNode(box(0.02, 0.2, 0.02, rgb(0x5C3A1C), 0.11, 0.1, 0))
        n.addChildNode(box(0.26, 0.025, 0.025, rgb(0x5C3A1C), 0, 0.21, 0))
        let disc = SCNCylinder(radius: 0.13, height: 0.002)
        disc.materials = [mat(c.withAlphaComponent(0.55), glow: true)]
        let d = SCNNode(geometry: disc)
        d.name = "disc"
        d.position = SCNVector3(0, 0.002, 0)
        let grow = SCNAction.scale(to: 1.15, duration: 0.7)
        let shrink = SCNAction.scale(to: 0.9, duration: 0.7)
        d.runAction(.repeatForever(.sequence([grow, shrink])))
        n.addChildNode(d)
        return n
    }

    /// Savunulan taht: altın halka ve dönen taç.
    static func throne() -> SCNNode {
        let n = SCNNode()
        let ring = SCNTorus(ringRadius: 0.13, pipeRadius: 0.012)
        ring.materials = [mat(rgb(0xFFC83D), glow: true)]
        let r = SCNNode(geometry: ring)
        r.position = SCNVector3(0, 0.012, 0)
        n.addChildNode(r)
        let crown = SCNNode()
        crown.addChildNode(cyl(0.05, 0.03, rgb(0xFFC83D), 0, 0, 0))
        for i in 0..<5 {
            let a = Float(i) / 5 * Float.pi * 2
            crown.addChildNode(cone(0.014, 0.04, rgb(0xFFC83D), cos(a) * 0.04, 0.033, sin(a) * 0.04))
        }
        crown.position = SCNVector3(0, 0.14, 0)
        crown.runAction(.repeatForever(.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 4)))
        n.addChildNode(crown)
        return n
    }

    // MARK: Mermiler ve efektler

    static func arrow(fire: Bool = false) -> SCNNode {
        let n = SCNNode()
        let shaft = cyl(0.003, 0.09, rgb(0x5C3A1C), 0, 0, 0)
        shaft.eulerAngles.x = Float.pi / 2
        n.addChildNode(shaft)
        let tip = cone(0.007, 0.02, fire ? rgb(0xFF7B00) : rgb(0xDDDDDD), 0, 0, -0.055)
        tip.eulerAngles.x = -Float.pi / 2
        n.addChildNode(tip)
        n.addChildNode(box(0.012, 0.012, 0.015, rgb(0xE63946), 0, 0, 0.04))
        return n
    }

    static func missile() -> SCNNode {
        let n = SCNNode()
        let body = SCNCapsule(capRadius: 0.012, height: 0.08)
        body.materials = [mat(rgb(0xEEEEEE))]
        let b = SCNNode(geometry: body)
        b.eulerAngles.x = Float.pi / 2
        n.addChildNode(b)
        let flame = SCNSphere(radius: 0.012)
        flame.materials = [mat(rgb(0xFFB703), glow: true)]
        let f = SCNNode(geometry: flame)
        f.position = SCNVector3(0, 0, 0.05)
        n.addChildNode(f)
        return n
    }

    static func bullet() -> SCNNode {
        let g = SCNSphere(radius: 0.008)
        g.materials = [mat(rgb(0xFFD166), glow: true)]
        return SCNNode(geometry: g)
    }

    static func bomb() -> SCNNode {
        let n = SCNNode()
        n.addChildNode(ball(0.04, rgb(0x222222), 0, 0, 0))
        let spark = SCNSphere(radius: 0.012)
        spark.materials = [mat(rgb(0xFFB703), glow: true)]
        let s = SCNNode(geometry: spark)
        s.position = SCNVector3(0.02, 0.045, 0)
        n.addChildNode(s)
        return n
    }

    static func blast(radius: Float) -> SCNNode {
        let g = SCNSphere(radius: CGFloat(radius))
        g.materials = [mat(rgb(0xFFB703, 0.75), glow: true)]
        let n = SCNNode(geometry: g)
        n.scale = SCNVector3(0.2, 0.2, 0.2)
        let grow = SCNAction.scale(to: 1, duration: 0.25)
        let fade = SCNAction.fadeOut(duration: 0.25)
        n.runAction(.sequence([.group([grow, fade]), .removeFromParentNode()]))
        return n
    }
}
