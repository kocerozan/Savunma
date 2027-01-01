import SwiftUI
import ARKit
import SceneKit
import UIKit

enum Phase { case menu, scan, door, throne, build, battle, over }

enum BuildItem: String, CaseIterable, Identifiable {
    case light, heavy, wall, squad
    var id: String { rawValue }
    func title(_ era: Era) -> String {
        switch self {
        case .light: return era == .old ? "Okçu" : "Tüfekli"
        case .heavy: return era == .old ? "Büyük okçu" : "Topçu"
        case .wall: return era == .old ? "Sur" : "Bariyer"
        case .squad: return era == .old ? "Kılıççılar" : "Nöbetçiler"
        }
    }
    func icon(_ era: Era) -> String {
        switch self {
        case .light: return era == .old ? "🏹" : "🔫"
        case .heavy: return era == .old ? "🎯" : "💥"
        case .wall: return era == .old ? "🪵" : "🧱"
        case .squad: return era == .old ? "⚔️" : "🛡️"
        }
    }
}

final class Wall {
    let node: SCNNode
    var hp: Float
    let center: simd_float3
    let dir: simd_float3      // surun uzunluğu boyunca
    let normal: simd_float3   // kapıdan tahta doğru
    let half: Float
    init(node: SCNNode, hp: Float, center: simd_float3, dir: simd_float3, normal: simd_float3, half: Float) {
        self.node = node; self.hp = hp; self.center = center; self.dir = dir; self.normal = normal; self.half = half
    }
    /// Noktaya en yakın sur noktası.
    func closest(to p: simd_float3) -> simd_float3 {
        let t = max(-half, min(half, simd_dot(p - center, dir)))
        return center + dir * t
    }
}

final class Defender {
    let item: BuildItem
    let era: Era
    let node: SCNNode     // konumlanan düğüm
    let body: SCNNode     // hedefe dönen gövde
    let home: simd_float3
    var pos: simd_float3
    var hp: Float
    var cd: Float
    let onFloor: Bool
    var dead = false
    init(item: BuildItem, era: Era, node: SCNNode, body: SCNNode, pos: simd_float3, hp: Float, onFloor: Bool) {
        self.item = item; self.era = era; self.node = node; self.body = body
        self.home = pos; self.pos = pos; self.hp = hp; self.onFloor = onFloor
        self.cd = Float.random(in: 0.2...1.2)
    }
}

final class Enemy {
    let kind: EnemyKind
    let node: SCNNode
    var hp: Float
    var pos: simd_float3
    let lane: Float
    let seed: Float
    var cd: Float
    var retarget: Float = 0
    var tDef: Defender?
    var tWall: Wall?
    var tThrone = false
    var atWall: Wall?
    var dead = false
    init(kind: EnemyKind, node: SCNNode, hp: Float, pos: simd_float3, lane: Float) {
        self.kind = kind; self.node = node; self.hp = hp; self.pos = pos; self.lane = lane
        self.seed = Float.random(in: 0...6.28)
        self.cd = Float.random(in: 0.3...kind.cooldown)
    }
}

final class Shot {
    let node: SCNNode
    let from: simd_float3
    var to: simd_float3
    var t: Float = 0
    let dur: Float
    let arc: Float
    let dmg: Float
    let splash: Float
    let friendly: Bool        // savunanların mermisi mi
    var enemy: Enemy?
    var defender: Defender?
    var wall: Wall?
    var throne = false
    init(node: SCNNode, from: simd_float3, to: simd_float3, dur: Float, arc: Float, dmg: Float, splash: Float, friendly: Bool) {
        self.node = node; self.from = from; self.to = to; self.dur = dur
        self.arc = arc; self.dmg = dmg; self.splash = splash; self.friendly = friendly
    }
}

final class GameModel: NSObject, ObservableObject, ARSCNViewDelegate {

    // MARK: Arayüzün izlediği durum
    @Published var phase: Phase = .menu
    @Published var mode: GameMode = .mix
    @Published var attackEra: Era = .old
    @Published var buildEra: Era = .old
    @Published var hpPct: Int = 100
    @Published var kills: Int = 0
    @Published var score: Int = 0
    @Published var seconds: Int = 0
    @Published var alive: Int = 0
    @Published var placed: Int = 0
    @Published var hint: String = ""
    @Published var banner: String = ""
    @Published var selected: BuildItem? = nil
    @Published var planeCount = 0
    @Published var best: Int = UserDefaults.standard.integer(forKey: "taht_best_sec")

    let places = PlaceStore()
    let hasLidar = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
    weak var view: ARSCNView?

    // MARK: İç durum
    private let world = SCNNode()
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var floorY: Float = 0
    private var lift: Float = 0.002
    private var door = simd_float3(0, 0, 0)
    private var throne = simd_float3(0, 0, 1)
    private var pathDir = simd_float3(0, 0, 1)
    private var side = simd_float3(1, 0, 0)
    private var gateNode: SCNNode?
    private var throneNode: SCNNode?

    private var enemies: [Enemy] = []
    private var walls: [Wall] = []
    private var defenders: [Defender] = []
    private var shots: [Shot] = []

    private var time: Float = 0
    private var spawnAcc: Float = 0
    private var bossTimer: Float = 45
    private var throneHp: Float = 400
    private let throneMax: Float = 400
    private var killCount = 0
    private var scoreF: Double = 0
    private var statTimer: Float = 0
    private var strikeCd: Float = 0
    private var lastDrag = CGPoint(x: -1000, y: -1000)
    private var bannerToken = 0
    private var showTint = false
    private var showOcc = false

    private let doorWidth: Float = 0.7
    private let wallLength: Float = 0.4
    private let wallHeight: Float = 0.055
    private let maxDefenders = 300
    private let maxWalls = 14

    // MARK: Kurulum

    func attach(_ v: ARSCNView) {
        view = v
        v.delegate = self
        v.scene = SCNScene()
        v.autoenablesDefaultLighting = true
        v.automaticallyUpdatesLighting = true
        v.scene.rootNode.addChildNode(world)
        lift = hasLidar ? 0.005 : 0.002
        _ = Sound.shared
        guard ARWorldTrackingConfiguration.isSupported else { return }
        let c = ARWorldTrackingConfiguration()
        c.planeDetection = [.horizontal, .vertical]
        c.environmentTexturing = .automatic
        if hasLidar { c.sceneReconstruction = .mesh }
        v.session.run(c, options: [.resetTracking, .removeExistingAnchors])
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        places.locate()
    }

    private func say(_ text: String, seconds: Double = 2.6) {
        banner = text
        bannerToken += 1
        let token = bannerToken
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self, self.bannerToken == token else { return }
            self.banner = ""
        }
    }

    private func buzz(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func yaw(_ d: simd_float3) -> Float { atan2(-d.x, -d.z) }

    private func dxz(_ a: simd_float3, _ b: simd_float3) -> Float {
        let x = a.x - b.x, z = a.z - b.z
        return (x * x + z * z).squareRoot()
    }

    // MARK: Akış

    func start(mode m: GameMode) {
        mode = m
        attackEra = m == .new ? .new : .old
        buildEra = attackEra
        clearAll()
        gateNode?.removeFromParentNode(); gateNode = nil
        throneNode?.removeFromParentNode(); throneNode = nil
        resetStats()
        scoreF = Double(places.takeBonus())
        score = Int(scoreF)
        setSurfaces(tint: true, occ: false)
        phase = .scan
        hint = "Telefonu yavaşça gezdir: zemini, tezgâhı, lavaboyu ve duvarları tara. Renkli alanlar algılanan yüzeyler."
    }

    private func resetStats() {
        time = 0; spawnAcc = 0; bossTimer = 45; throneHp = throneMax
        killCount = 0; kills = 0; seconds = 0; alive = 0; hpPct = 100
        selected = nil; strikeCd = 0
    }

    func finishScan() {
        phase = .door
        hint = "Ordunun gireceği yere dokun: kapının önündeki zemin."
    }

    func useMyPositionAsThrone() {
        guard let cam = view?.pointOfView else { return }
        let p = cam.simdWorldPosition
        setThrone(simd_float3(p.x, floorY, p.z))
    }

    private func setThrone(_ p: simd_float3) {
        let d = simd_float3(p.x - door.x, 0, p.z - door.z)
        let len = simd_length(d)
        if len < 0.8 {
            say("Kapıya çok yakın. En az 80 cm uzağa koy.")
            return
        }
        throne = p
        pathDir = d / len
        side = simd_normalize(simd_cross(simd_float3(0, 1, 0), pathDir))
        let t = Models.throne()
        t.simdPosition = p
        world.addChildNode(t)
        throneNode?.removeFromParentNode()
        throneNode = t
        gateNode?.eulerAngles.y = atan2(-side.z, side.x)
        setSurfaces(tint: false, occ: true)
        phase = .build
        selected = .light
        hint = "Savunmanı diz: dokun ya da parmağını sürükle. Ağır silahlar duvara da konur. Hazır olunca Başlat."
    }

    func toggleBuildEra() {
        buildEra = buildEra == .old ? .new : .old
    }

    func select(_ item: BuildItem) {
        selected = selected == item ? nil : item
        if phase == .battle {
            hint = selected == nil ? "" : "Takviye: dokun ya da sürükle."
        }
    }

    func startBattle() {
        guard phase == .build else { return }
        phase = .battle
        selected = nil
        hint = ""
        attackEra = mode == .new ? .new : .old
        refreshGate()
        for _ in 0..<40 { spawn(pick()) }
        say(attackEra == .old ? "Çıkarma başladı! Ortaçağ ordusu kapıda." : "Çıkarma başladı! Zırhlı birlikler kapıda.")
        buzz(.heavy)
        Sound.shared.play(.horn)
    }

    func endBattle() {
        guard phase == .battle else { return }
        gameOver(fell: false)
    }

    private func gameOver(fell: Bool) {
        phase = .over
        hint = ""
        selected = nil
        syncStats()
        places.commit(score: score, wave: seconds)
        if seconds > best {
            best = seconds
            UserDefaults.standard.set(best, forKey: "taht_best_sec")
        }
        Sound.shared.play(fell ? .gameOver : .victory)
        if fell {
            world.addChildNode(at(Models.blast(radius: 0.25), throne + simd_float3(0, 0.08, 0)))
            buzz(.heavy)
        }
    }

    /// Aynı odada, aynı kapı ve tahtla, savunma yerinde kalarak yeniden.
    func playAgainSameRoom() {
        for e in enemies { e.node.removeFromParentNode() }
        for s in shots { s.node.removeFromParentNode() }
        enemies = []; shots = []
        resetStats()
        scoreF = 0; score = 0
        phase = .build
        selected = .light
        hint = "Savunman yerinde. Eklemek istediklerini diz, sonra Başlat."
    }

    func clearDefense() {
        for w in walls { w.node.removeFromParentNode() }
        for d in defenders { d.node.removeFromParentNode() }
        walls = []; defenders = []
        placed = 0
    }

    func backToMenu() {
        clearAll()
        setSurfaces(tint: false, occ: false)
        phase = .menu
        hint = ""
    }

    private func clearAll() {
        for e in enemies { e.node.removeFromParentNode() }
        for s in shots { s.node.removeFromParentNode() }
        enemies = []; shots = []
        clearDefense()
    }

    private func refreshGate() {
        let g = Models.gate(attackEra, width: doorWidth)
        g.simdPosition = door
        g.eulerAngles.y = atan2(-side.z, side.x)
        world.addChildNode(g)
        gateNode?.removeFromParentNode()
        gateNode = g
    }

    // MARK: Yüzey bulma

    private func screenRay(_ pt: CGPoint) -> (simd_float3, simd_float3)? {
        guard let v = view else { return nil }
        let a = v.unprojectPoint(SCNVector3(Float(pt.x), Float(pt.y), 0))
        let b = v.unprojectPoint(SCNVector3(Float(pt.x), Float(pt.y), 1))
        let o = simd_float3(a.x, a.y, a.z)
        let d = simd_float3(b.x - a.x, b.y - a.y, b.z - a.z)
        let len = simd_length(d)
        if len < 0.0001 { return nil }
        return (o, d / len)
    }

    /// Dokunulan noktadaki gerçek yüzey ve normali. Sırayla: algılanmış düzlem, tahmini düzlem
    /// (LiDAR varsa derinlikten), son çare olarak ARKit'in özellik noktaları (LiDAR'sız cihazlar için).
    private func surface(_ pt: CGPoint) -> (simd_float3, simd_float3)? {
        guard let v = view else { return nil }
        let targets: [ARRaycastQuery.Target] = [.existingPlaneGeometry, .estimatedPlane]
        for t in targets {
            if let q = v.raycastQuery(from: pt, allowing: t, alignment: .any),
               let r = v.session.raycast(q).first {
                let m = r.worldTransform
                let p = simd_float3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
                var n = simd_float3(m.columns.1.x, m.columns.1.y, m.columns.1.z)
                let len = simd_length(n)
                n = len > 0.001 ? n / len : simd_float3(0, 1, 0)
                return (p, n)
            }
        }
        if let (o, d) = screenRay(pt), let cloud = v.session.currentFrame?.rawFeaturePoints {
            var bestP: simd_float3?
            var bestT = Float.greatestFiniteMagnitude
            for p in cloud.points {
                let rel = p - o
                let t = simd_dot(rel, d)
                if t < 0.15 || t > 5 { continue }
                let perp = simd_length(rel - d * t)
                if perp < 0.02 + t * 0.012 && t < bestT {
                    bestT = t
                    bestP = p
                }
            }
            if let b = bestP { return (b, simd_float3(0, 1, 0)) }
        }
        return nil
    }

    /// Dokunulan ışının zemin düzlemini kestiği nokta.
    private func floorPoint(_ pt: CGPoint) -> simd_float3? {
        guard let (o, d) = screenRay(pt), d.y < -0.02 else { return nil }
        let t = (floorY - o.y) / d.y
        if t < 0 || t > 8 { return nil }
        let p = o + d * t
        return simd_float3(p.x, floorY, p.z)
    }

    private func setSurfaces(tint: Bool, occ: Bool) {
        showTint = tint
        showOcc = occ
        let fy = floorY
        let lidar = hasLidar
        view?.scene.rootNode.enumerateHierarchy { n, _ in
            guard let name = n.name else { return }
            if name == "tint" {
                n.isHidden = !tint
            } else if name == "mesh" {
                n.isHidden = !occ
            } else if name == "occV" {
                n.isHidden = !occ || lidar
            } else if name == "occH" {
                // Zemin düzlemi ayakları kesmesin diye gizleyici yapılmaz.
                n.isHidden = !occ || lidar || abs(n.simdWorldPosition.y - fy) < 0.06
            }
        }
    }

    // MARK: Dokunma ve sürükleme

    func tap(_ pt: CGPoint) {
        switch phase {
        case .door:
            guard let (p, n) = surface(pt), abs(n.y) > 0.6 else {
                say("Burada zemin bulunamadı. Zemini biraz daha tara.")
                return
            }
            floorY = p.y
            door = p
            let g = Models.gate(attackEra, width: doorWidth)
            g.simdPosition = p
            world.addChildNode(g)
            gateNode?.removeFromParentNode()
            gateNode = g
            buzz()
            phase = .throne
            hint = "Tahtının yerini seç: zemine dokun ya da “Oturduğum yer”e bas."
        case .throne:
            guard let p = floorPoint(pt) else {
                say("Zemine doğru dokun.")
                return
            }
            setThrone(p)
        case .build:
            if let s = selected { place(s, at: pt, quiet: false) }
        case .battle:
            if let s = selected { place(s, at: pt, quiet: false) } else { strike(pt) }
        default:
            break
        }
    }

    func drag(_ pt: CGPoint) {
        guard phase == .build || phase == .battle, let s = selected else { return }
        let gap: CGFloat = s == .wall ? 70 : (s == .squad ? 44 : 20)
        if hypot(pt.x - lastDrag.x, pt.y - lastDrag.y) < gap { return }
        lastDrag = pt
        place(s, at: pt, quiet: true)
    }

    private func at(_ n: SCNNode, _ p: simd_float3) -> SCNNode {
        n.simdPosition = p
        return n
    }

    private func place(_ item: BuildItem, at pt: CGPoint, quiet: Bool) {
        let era = buildEra
        if item == .wall {
            guard walls.count < maxWalls else { if !quiet { say("En çok \(maxWalls) sur kurulabilir.") }; return }
            guard let p = floorPoint(pt) else { if !quiet { say("Zemine doğru dokun.") }; return }
            if walls.contains(where: { abs(simd_dot(p - $0.center, pathDir)) < 0.05 && abs(simd_dot(p - $0.center, side)) < wallLength * 0.9 }) {
                if !quiet { say("Başka bir sura çok yakın.") }
                return
            }
            let n = Models.wall(era, length: wallLength, height: wallHeight)
            n.simdPosition = p
            n.eulerAngles.y = atan2(-side.z, side.x)
            world.addChildNode(n)
            walls.append(Wall(node: n, hp: 60, center: p, dir: side, normal: pathDir, half: wallLength / 2))
            if !quiet { buzz() }
            Sound.shared.play(.place)
            return
        }

        guard defenders.count < maxDefenders else {
            if !quiet { say("Savunma dolu: en çok \(maxDefenders) birim.") }
            return
        }

        if item == .squad {
            guard let p = floorPoint(pt) else { if !quiet { say("Zemine doğru dokun.") }; return }
            for i in 0..<5 {
                let q = p + side * (Float(i) - 2) * 0.035
                if defenders.contains(where: { $0.onFloor && dxz($0.pos, q) < 0.02 }) { continue }
                let n = Models.melee(era)
                n.simdPosition = q + simd_float3(0, lift, 0)
                n.eulerAngles.y = yaw(-pathDir)
                world.addChildNode(n)
                defenders.append(Defender(item: .squad, era: era, node: n, body: n, pos: q, hp: 5, onFloor: true))
            }
            placed = defenders.count
            if !quiet { buzz() }
            Sound.shared.play(.place)
            return
        }

        // Menzilli birimler: gerçek yüzeye (tezgâh, lavabo, raf, zemin); ağır silah duvara da.
        var p: simd_float3
        var n = simd_float3(0, 1, 0)
        if let (sp, sn) = surface(pt) {
            p = sp
            n = sn
        } else if let f = floorPoint(pt) {
            p = f
        } else {
            if !quiet { say("Burada yüzey bulunamadı. Orayı biraz daha tara.") }
            return
        }
        let vertical = abs(n.y) < 0.5
        if vertical && item == .light {
            if !quiet { say("Duvara yalnızca ağır silah konur.") }
            return
        }
        let minGap: Float = item == .heavy ? 0.06 : 0.028
        if defenders.contains(where: { simd_distance($0.pos, p) < minGap }) { return }

        let body = item == .heavy ? Models.heavy(era) : Models.light(era)
        var node = body
        if vertical {
            if let cam = view?.pointOfView, simd_dot(n, cam.simdWorldPosition - p) < 0 { n = -n }
            p += simd_normalize(simd_float3(n.x, 0, n.z)) * 0.05
            let holder = SCNNode()
            holder.addChildNode(Models.shelf())
            holder.addChildNode(body)
            holder.eulerAngles.y = yaw(simd_float3(n.x, 0, n.z))
            node = holder
        } else {
            body.eulerAngles.y = yaw(-pathDir)
        }
        let onFloor = !vertical && abs(p.y - floorY) < 0.04
        node.simdPosition = p + simd_float3(0, onFloor ? lift : 0.001, 0)
        world.addChildNode(node)
        defenders.append(Defender(item: item, era: era, node: node, body: body, pos: p,
                                  hp: item == .heavy ? 14 : 3, onFloor: onFloor))
        placed = defenders.count
        if !quiet { buzz() }
        Sound.shared.play(.place)
    }

    /// Savaş sırasında boş yere dokunmak: o noktaya ok yağmuru ya da bomba.
    private func strike(_ pt: CGPoint) {
        guard strikeCd <= 0, let target = floorPoint(pt) else { return }
        strikeCd = 1.5
        if buildEra == .old {
            for _ in 0..<10 {
                let a = Float.random(in: 0...6.28), r = Float.random(in: 0...0.12)
                let b = target + simd_float3(cos(a) * r, 0, sin(a) * r)
                let s = Shot(node: Models.shot(.arrow), from: b + simd_float3(0.1, 0.9, 0), to: b,
                             dur: 0.4, arc: 0, dmg: 2, splash: 0.04, friendly: true)
                addShot(s)
            }
        } else {
            let s = Shot(node: Models.shot(.bomb), from: target + simd_float3(0, 1.0, 0), to: target,
                         dur: 0.45, arc: 0, dmg: 8, splash: 0.18, friendly: true)
            addShot(s)
        }
        buzz(.medium)
    }

    // MARK: Ordu üretimi

    private func pick() -> EnemyKind {
        let t = time
        let pool: [(EnemyKind, Float)] = attackEra == .old
            ? [(.piyade, 6), (.okcu, 3), (.kocbasi, t > 10 ? 0.6 : 0), (.mancinik, t > 15 ? 0.5 : 0)]
            : [(.asker, 6), (.drone, t > 8 ? 1.2 : 0), (.tank, t > 12 ? 0.7 : 0)]
        let total = pool.reduce(Float(0)) { $0 + $1.1 }
        var r = Float.random(in: 0..<total)
        for (k, w) in pool {
            r -= w
            if r < 0 { return k }
        }
        return pool[0].0
    }

    private func spawn(_ kind: EnemyKind) {
        let lane = kind.boss ? Float(0) : Float.random(in: -doorWidth / 2...doorWidth / 2)
        var p = door + side * lane - pathDir * Float.random(in: 0...0.12)
        p.y = floorY
        let n = Models.enemy(kind)
        n.simdPosition = p
        n.eulerAngles.y = yaw(pathDir)
        world.addChildNode(n)
        let hp = kind.hp * (1 + time / 120)
        enemies.append(Enemy(kind: kind, node: n, hp: hp, pos: p, lane: lane))
    }

    // MARK: Savaş döngüsü

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = Float(min(0.05, max(0, now - lastTime)))
        lastTime = now
        guard phase == .battle else { return }
        update(dt)
    }

    private func addShot(_ s: Shot) {
        if shots.count > 320 {
            land(s)
            return
        }
        s.node.simdPosition = s.from
        world.addChildNode(s.node)
        s.node.simdLook(at: s.to)
        shots.append(s)
    }

    private func pickTarget(_ e: Enemy) {
        e.tDef = nil; e.tWall = nil; e.tThrone = false
        let r = e.kind.range
        var bestD = r
        for d in defenders where !d.dead {
            let dd = simd_distance(d.pos, e.pos)
            if dd < bestD { bestD = dd; e.tDef = d }
        }
        if e.tDef != nil { return }
        for w in walls where w.hp > 0 {
            let c = w.closest(to: e.pos)
            if simd_dot(c - e.pos, pathDir) > 0 && dxz(c, e.pos) < r * 0.7 { e.tWall = w; return }
        }
        if dxz(throne, e.pos) < r { e.tThrone = true }
    }

    private func enemyFire(_ e: Enemy) {
        let k = e.kind
        let muzzle = e.pos + simd_float3(0, UNIT * k.scale * 0.7, 0)
        var to = throne + simd_float3(0, 0.03, 0)
        if let d = e.tDef { to = d.pos + simd_float3(0, UNIT * 0.4, 0) }
        else if let w = e.tWall { to = w.closest(to: e.pos) + simd_float3(0, wallHeight * 0.6, 0) }
        let dist = simd_distance(muzzle, to)
        let kind: ShotKind
        let speed: Float
        let arc: Float
        switch k {
        case .okcu: kind = .arrow; speed = 1.6; arc = dist * 0.18
        case .mancinik: kind = .stone; speed = 1.1; arc = dist * 0.35
        case .tank: kind = .shell; speed = 2.2; arc = dist * 0.06
        case .mech: kind = .shell; speed = 2.5; arc = 0
        default: kind = .bullet; speed = 4; arc = 0
        }
        let s = Shot(node: Models.shot(kind), from: muzzle, to: to, dur: max(0.08, dist / speed),
                     arc: arc, dmg: k.damage, splash: k.splash, friendly: false)
        s.defender = e.tDef
        s.wall = e.tWall
        s.throne = e.tThrone
        addShot(s)
        Sound.shared.play(kind == .bullet ? .gun : (kind == .shell ? .missile : .bow), volume: 0.45)
    }

    private func update(_ dt: Float) {
        time += dt
        strikeCd = max(0, strikeCd - dt)

        // Karışık modda çağ 40 saniyede bir değişir.
        if mode == .mix {
            let era: Era = Int(time / 40) % 2 == 0 ? .old : .new
            if era != attackEra {
                attackEra = era
                refreshGate()
                say(era == .old ? "Ortaçağ dalgası geliyor!" : "Zırhlı dalga geliyor!")
            }
        }

        // Kapıdan akın: hız ve kalabalık zamanla artar.
        let cap = Int(min(260, 90 + time * 3))
        spawnAcc += min(12, 2.5 + time * 0.08) * dt
        while spawnAcc >= 1 {
            spawnAcc -= 1
            if enemies.count < cap { spawn(pick()) }
        }
        bossTimer -= dt
        if bossTimer <= 0 {
            bossTimer = 45
            spawn(attackEra == .old ? .sovalye : .mech)
            Sound.shared.play(.horn)
            say(attackEra == .old ? "Şövalye komutan sahada!" : "Dev robot sahada!")
        }

        // Saldıranlar
        for e in enemies where !e.dead {
            let k = e.kind
            e.cd -= dt

            if k.range > 0 {
                e.retarget -= dt
                if let d = e.tDef, d.dead { e.tDef = nil; e.retarget = 0 }
                if let w = e.tWall, w.hp <= 0 { e.tWall = nil; e.retarget = 0 }
                if e.retarget <= 0 {
                    e.retarget = Float.random(in: 0.25...0.45)
                    pickTarget(e)
                }
                if e.tDef != nil || e.tWall != nil || e.tThrone {
                    if e.cd <= 0 {
                        e.cd = k.cooldown * Float.random(in: 0.8...1.2)
                        enemyFire(e)
                    }
                    continue
                }
            }

            if let w = e.atWall {
                if w.hp <= 0 {
                    e.atWall = nil
                } else {
                    w.hp -= k.wallDps * dt
                    continue
                }
            }

            if k.flies {
                if dxz(e.pos, throne) < 0.06 {
                    damageThrone(k.damage)
                    Sound.shared.play(.throneHit)
                    world.addChildNode(at(Models.blast(radius: 0.06), throne + simd_float3(0, 0.1, 0)))
                    e.dead = true
                    e.node.removeFromParentNode()
                    continue
                }
            } else {
                if dxz(e.pos, throne) < 0.07 {
                    damageThrone(k.throneDps * dt)
                    continue
                }
                var fighting = false
                for d in defenders where !d.dead && d.onFloor && dxz(d.pos, e.pos) < 0.04 {
                    d.hp -= k.meleeDps * dt
                    if d.hp <= 0 { kill(d) }
                    fighting = true
                    break
                }
                if fighting { continue }
            }

            let goal = throne + side * e.lane * 0.25
            var to = simd_float3(goal.x - e.pos.x, 0, goal.z - e.pos.z)
            let dist = simd_length(to)
            if dist < 0.001 { continue }
            to /= dist
            var np = e.pos + to * k.speed * dt

            if !k.flies {
                for w in walls where w.hp > 0 {
                    let before = simd_dot(e.pos - w.center, w.normal)
                    let after = simd_dot(np - w.center, w.normal)
                    if before < 0 && after >= -0.025 && abs(simd_dot(np - w.center, w.dir)) < w.half + 0.015 {
                        np -= w.normal * (after + 0.025)
                        e.atWall = w
                        break
                    }
                }
            }

            e.pos = np
            let bob = k.vehicle ? 0 : abs(sin(time * 11 + e.seed)) * UNIT * 0.08
            e.node.simdPosition = simd_float3(np.x, floorY + lift + bob + (k.flies ? 0.22 : 0), np.z)
            e.node.eulerAngles.y = yaw(to)
        }

        // Yıkılan surlar
        if walls.contains(where: { $0.hp <= 0 }) {
            for w in walls where w.hp <= 0 {
                world.addChildNode(at(Models.blast(radius: 0.1), w.center + simd_float3(0, 0.03, 0)))
                w.node.removeFromParentNode()
            }
            walls.removeAll { $0.hp <= 0 }
            buzz(.medium)
            Sound.shared.play(.crumble)
        }

        // Savunanlar
        for d in defenders where !d.dead {
            d.cd -= dt
            if d.item == .squad {
                var target: Enemy?
                var bestD: Float = 0.45
                for e in enemies where !e.dead && !e.kind.flies {
                    let dd = dxz(e.pos, d.home)
                    if dd < bestD { bestD = dd; target = e }
                }
                let goal = target?.pos ?? d.home
                let gap = dxz(goal, d.pos)
                let reach: Float = target == nil ? 0.005 : 0.035
                if gap > reach {
                    let step = min(gap - reach * 0.9, 0.16 * dt)
                    let dir = simd_float3(goal.x - d.pos.x, 0, goal.z - d.pos.z) / gap
                    d.pos += dir * step
                    d.node.simdPosition = simd_float3(d.pos.x, floorY + lift, d.pos.z)
                    d.node.eulerAngles.y = yaw(dir)
                }
                if let t = target, dxz(t.pos, d.pos) < 0.05, d.cd <= 0 {
                    d.cd = 0.5
                    hurt(t, 1.2)
                    Sound.shared.play(.clang, volume: 0.7)
                }
                continue
            }
            guard d.cd <= 0 else { continue }
            let heavy = d.item == .heavy
            var target: Enemy?
            var bestD: Float = heavy ? 3.0 : 0.9
            for e in enemies where !e.dead {
                let dd = simd_distance(e.pos, d.pos)
                if dd < bestD { bestD = dd; target = e }
            }
            guard let t = target else { d.cd = 0.25; continue }
            let aim = t.node.simdPosition + simd_float3(0, UNIT * t.kind.scale * 0.4, 0)
            let muzzle = d.pos + simd_float3(0, UNIT * (heavy ? 0.9 : 0.6), 0)
            let dist = simd_distance(muzzle, aim)
            d.body.eulerAngles.y = yaw(aim - muzzle) - (d.body === d.node ? 0 : d.node.eulerAngles.y)
            let s: Shot
            if heavy {
                if d.era == .old {
                    d.cd = 2.4
                    s = Shot(node: Models.shot(.bolt), from: muzzle, to: aim, dur: max(0.1, dist / 3),
                             arc: dist * 0.05, dmg: 6, splash: 0.05, friendly: true)
                } else {
                    d.cd = 2.8
                    s = Shot(node: Models.shot(.shell), from: muzzle, to: t.pos, dur: max(0.15, dist / 1.8),
                             arc: dist * 0.3, dmg: 5, splash: 0.12, friendly: true)
                }
            } else if d.era == .old {
                d.cd = 1.2 * Float.random(in: 0.85...1.15)
                s = Shot(node: Models.shot(.arrow), from: muzzle, to: aim, dur: max(0.1, dist / 1.8),
                         arc: dist * 0.15, dmg: 1, splash: 0, friendly: true)
                s.enemy = t
            } else {
                d.cd = 0.6 * Float.random(in: 0.85...1.15)
                s = Shot(node: Models.shot(.bullet), from: muzzle, to: aim, dur: max(0.06, dist / 5),
                         arc: 0, dmg: 0.8, splash: 0, friendly: true)
                s.enemy = t
            }
            addShot(s)
            Sound.shared.play(heavy ? (d.era == .old ? .bow : .missile) : (d.era == .old ? .bow : .gun), volume: heavy ? 1 : 0.7)
        }

        // Mermiler
        for s in shots {
            s.t += dt / s.dur
            if s.friendly, s.splash == 0, let e = s.enemy, !e.dead {
                s.to = e.node.simdPosition + simd_float3(0, UNIT * e.kind.scale * 0.4, 0)
            }
            let k = min(1, s.t)
            var p = s.from + (s.to - s.from) * k
            p.y += sin(k * Float.pi) * s.arc
            if s.arc > 0 { s.node.simdLook(at: p + (p - s.node.simdPosition)) }
            s.node.simdPosition = p
            if s.t >= 1 {
                s.node.removeFromParentNode()
                land(s)
            }
        }
        shots.removeAll { $0.t >= 1 }
        enemies.removeAll { $0.dead }
        defenders.removeAll { $0.dead }

        statTimer -= dt
        if statTimer <= 0 {
            statTimer = 0.25
            syncStats()
        }
        if throneHp <= 0 { gameOver(fell: true) }
    }

    private func land(_ s: Shot) {
        if s.friendly {
            if s.splash > 0 {
                if s.splash > 0.045 {
                    world.addChildNode(at(Models.blast(radius: s.splash), s.to))
                    Sound.shared.play(.blast, volume: min(1, 0.4 + s.splash * 4))
                }
                for e in enemies where !e.dead && simd_distance(e.node.simdPosition, s.to) < s.splash + 0.02 {
                    hurt(e, s.dmg)
                }
            } else if let e = s.enemy, !e.dead {
                hurt(e, s.dmg)
            }
            return
        }
        if s.splash > 0 {
            world.addChildNode(at(Models.blast(radius: s.splash), s.to))
            Sound.shared.play(.blast, volume: 0.6)
            for d in defenders where !d.dead && simd_distance(d.pos, s.to) < s.splash + 0.02 {
                d.hp -= s.dmg
                if d.hp <= 0 { kill(d) }
            }
            for w in walls where w.hp > 0 && simd_distance(w.closest(to: s.to), s.to) < s.splash + 0.03 {
                w.hp -= s.dmg * 1.5
            }
            if simd_distance(throne, s.to) < s.splash + 0.1 { damageThrone(s.dmg) }
        } else if let d = s.defender {
            if !d.dead {
                d.hp -= s.dmg
                if d.hp <= 0 { kill(d) }
            }
        } else if let w = s.wall {
            w.hp -= s.dmg
        } else if s.throne {
            damageThrone(s.dmg)
            Sound.shared.play(.throneHit, volume: 0.6)
        }
    }

    private func damageThrone(_ x: Float) {
        throneHp = max(0, throneHp - x)
    }

    private func kill(_ d: Defender) {
        d.dead = true
        d.node.removeFromParentNode()
    }

    private func hurt(_ e: Enemy, _ dmg: Float) {
        guard !e.dead else { return }
        e.hp -= dmg
        guard e.hp <= 0 else { return }
        e.dead = true
        killCount += 1
        Sound.shared.play(.die, volume: e.kind.boss ? 1 : 0.6)
        scoreF += Double(e.kind.points) * places.multiplier
        if e.kind.vehicle {
            world.addChildNode(at(Models.blast(radius: 0.05 * e.kind.scale), e.node.simdPosition))
        }
        let n = e.node
        n.runAction(.sequence([.scale(to: 0.001, duration: 0.15), .removeFromParentNode()]))
    }

    private func syncStats() {
        let pct = Int((throneHp / throneMax * 100).rounded(.up))
        if pct != hpPct { hpPct = pct }
        if killCount != kills { kills = killCount }
        let sc = Int(scoreF)
        if sc != score { score = sc }
        let sec = Int(time)
        if sec != seconds { seconds = sec }
        if enemies.count != alive { alive = enemies.count }
        if defenders.count != placed { placed = defenders.count }
    }

    // MARK: ARSCNViewDelegate — algılanan yüzeyler: tarama görüntüsü ve gizleyiciler

    private func occluderMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.colorBufferWriteMask = []
        m.isDoubleSided = true
        return m
    }

    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        if let mesh = anchor as? ARMeshAnchor {
            let n = SCNNode(geometry: meshGeometry(mesh.geometry))
            n.name = "mesh"
            n.renderingOrder = -10
            n.isHidden = !showOcc
            node.addChildNode(n)
            return
        }
        guard let p = anchor as? ARPlaneAnchor, let dev = renderer.device,
              let tintG = ARSCNPlaneGeometry(device: dev), let occG = ARSCNPlaneGeometry(device: dev) else { return }
        let horizontal = p.alignment == .horizontal
        tintG.update(from: p.geometry)
        occG.update(from: p.geometry)
        let tm = SCNMaterial()
        tm.diffuse.contents = horizontal ? rgb(0x2EC4B6, 0.32) : rgb(0xFFB703, 0.18)
        tm.lightingModel = .constant
        tm.isDoubleSided = true
        tintG.materials = [tm]
        occG.materials = [occluderMaterial()]
        let tint = SCNNode(geometry: tintG)
        tint.name = "tint"
        tint.isHidden = !showTint
        let occ = SCNNode(geometry: occG)
        occ.name = horizontal ? "occH" : "occV"
        occ.renderingOrder = -10
        occ.isHidden = !showOcc || hasLidar || (horizontal && abs(node.simdWorldPosition.y - floorY) < 0.06)
        node.addChildNode(tint)
        node.addChildNode(occ)
        DispatchQueue.main.async { self.planeCount += 1 }
    }

    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        if let mesh = anchor as? ARMeshAnchor {
            node.childNode(withName: "mesh", recursively: false)?.geometry = meshGeometry(mesh.geometry)
            return
        }
        guard let p = anchor as? ARPlaneAnchor else { return }
        for child in node.childNodes {
            (child.geometry as? ARSCNPlaneGeometry)?.update(from: p.geometry)
        }
    }

    /// LiDAR'lı cihazlarda odanın ağı: savaşçılar gerçek eşyaların arkasında kalınca gizlenir.
    private func meshGeometry(_ g: ARMeshGeometry) -> SCNGeometry {
        let v = g.vertices
        let source = SCNGeometrySource(buffer: v.buffer, vertexFormat: v.format, semantic: .vertex,
                                       vertexCount: v.count, dataOffset: v.offset, dataStride: v.stride)
        let f = g.faces
        let data = Data(bytes: f.buffer.contents(), count: f.buffer.length)
        let element = SCNGeometryElement(data: data, primitiveType: .triangles,
                                         primitiveCount: f.count, bytesPerIndex: f.bytesPerIndex)
        let geo = SCNGeometry(sources: [source], elements: [element])
        geo.materials = [occluderMaterial()]
        return geo
    }
}
