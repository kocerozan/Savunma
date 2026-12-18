import SwiftUI
import ARKit
import SceneKit
import UIKit

enum Phase { case menu, scan, door, throne, build, wave, over }

enum BuildItem: String, CaseIterable, Identifiable {
    case ranged, wall, melee
    var id: String { rawValue }
    var cost: Int {
        switch self {
        case .ranged: return 60
        case .wall: return 40
        case .melee: return 50
        }
    }
    var limit: Int {
        switch self {
        case .ranged: return 6
        case .wall: return 5
        case .melee: return 6
        }
    }
    func title(_ era: Era) -> String {
        switch self {
        case .ranged: return era == .old ? "Okçu" : "Taret"
        case .wall: return era == .old ? "Sur" : "Bariyer"
        case .melee: return era == .old ? "Kılıççı" : "Nöbetçi"
        }
    }
    func icon(_ era: Era) -> String {
        switch self {
        case .ranged: return era == .old ? "🏹" : "🔫"
        case .wall: return era == .old ? "🪵" : "🧱"
        case .melee: return era == .old ? "⚔️" : "🛡️"
        }
    }
}

final class Enemy {
    let id: Int
    let kind: EnemyKind
    let node: SCNNode
    var hp: Float
    let maxHp: Float
    var pos: simd_float3
    var climb: Float = 0
    var climbWall: Int = -1
    var passed = Set<Int>()
    var atWall: Wall?
    var dead = false
    init(id: Int, kind: EnemyKind, node: SCNNode, hp: Float, pos: simd_float3) {
        self.id = id; self.kind = kind; self.node = node
        self.hp = hp; self.maxHp = hp; self.pos = pos
    }
}

final class Wall {
    let id: Int
    let node: SCNNode
    var hp: Float
    let maxHp: Float
    let center: simd_float3
    let dir: simd_float3      // surun uzunluğu boyunca
    let normal: simd_float3   // kapıdan tahta doğru
    let half: Float
    init(id: Int, node: SCNNode, hp: Float, center: simd_float3, dir: simd_float3, normal: simd_float3, half: Float) {
        self.id = id; self.node = node; self.hp = hp; self.maxHp = hp
        self.center = center; self.dir = dir; self.normal = normal; self.half = half
    }
}

final class Defender {
    let item: BuildItem
    let node: SCNNode
    let home: simd_float3
    var pos: simd_float3
    var hp: Float
    let maxHp: Float
    var cd: Float = 0.5
    var dead = false
    init(item: BuildItem, node: SCNNode, home: simd_float3, hp: Float) {
        self.item = item; self.node = node; self.home = home; self.pos = home
        self.hp = hp; self.maxHp = hp
    }
}

final class GameModel: NSObject, ObservableObject, ARSCNViewDelegate {

    // MARK: Arayüzün izlediği durum
    @Published var phase: Phase = .menu
    @Published var mode: GameMode = .mix
    @Published var era: Era = .old
    @Published var hp: Int = 100
    @Published var coins: Int = 0
    @Published var wave: Int = 0
    @Published var score: Int = 0
    @Published var kills: Int = 0
    @Published var hint: String = ""
    @Published var banner: String = ""
    @Published var selected: BuildItem? = nil
    @Published var armed = false
    @Published var specialTenths: Int = 0     // 0 = hazır, 10 = yeni kullanıldı
    @Published var planeCount = 0
    @Published var level = 1
    @Published var best: Int = UserDefaults.standard.integer(forKey: "taht_best")
    @Published var counts: [BuildItem: Int] = [:]

    let places = PlaceStore()
    let maxHp = 100
    weak var view: ARSCNView?

    // MARK: İç durum
    private let world = SCNNode()
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var floorY: Float = 0
    private var door = simd_float3(0, 0, 0)
    private var throne = simd_float3(0, 0, 1)
    private var pathDir = simd_float3(0, 0, 1)
    private var pathLen: Float = 1
    private var gateNode: SCNNode?
    private var throneNode: SCNNode?

    private var enemies: [Enemy] = []
    private var walls: [Wall] = []
    private var defenders: [Defender] = []
    private var queue: [EnemyKind] = []
    private var spawnTimer: Float = 0
    private var reload: Float = 0
    private var specialCd: Float = 0
    private var nextID = 0
    private var bannerToken = 0

    private let wallLength: Float = 0.5
    private let wallHeight: Float = 0.10

    // MARK: Kurulum

    func attach(_ v: ARSCNView) {
        view = v
        v.delegate = self
        v.scene = SCNScene()
        v.autoenablesDefaultLighting = true
        v.automaticallyUpdatesLighting = true
        v.scene.rootNode.addChildNode(world)
        runSession(reset: true)
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        places.locate()
    }

    private func runSession(reset: Bool) {
        guard ARWorldTrackingConfiguration.isSupported, let v = view else { return }
        let c = ARWorldTrackingConfiguration()
        c.planeDetection = [.horizontal, .vertical]
        c.environmentTexturing = .automatic
        v.session.run(c, options: reset ? [.resetTracking, .removeExistingAnchors] : [])
    }

    private func eraFor(_ w: Int) -> Era {
        switch mode {
        case .old: return .old
        case .new: return .new
        case .mix: return w % 2 == 1 ? .old : .new
        }
    }

    private func say(_ text: String, seconds: Double = 2.4) {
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

    // MARK: Akış

    func start(mode m: GameMode) {
        mode = m
        era = eraFor(1)
        clearUnits()
        gateNode?.removeFromParentNode(); gateNode = nil
        throneNode?.removeFromParentNode(); throneNode = nil
        resetStats()
        applyPlaceBonus()
        setPlanes(visible: true)
        phase = .scan
        hint = "Telefonu yavaşça gezdir: zemini, lavaboyu, tezgâhı tara. Renkli alanlar algılanan yüzeyler."
    }

    private func resetStats() {
        hp = maxHp; coins = 160; wave = 0; score = 0; kills = 0; level = 1
        selected = nil; armed = false; specialCd = 0; specialTenths = 0; reload = 0
        counts = [:]
    }

    func finishScan() {
        phase = .door
        hint = "Düşmanın gireceği yere dokun: kapının önündeki zemin."
    }

    func useMyPositionAsThrone() {
        guard let cam = view?.pointOfView else { return }
        let p = cam.simdWorldPosition
        setThrone(simd_float3(p.x, floorY, p.z))
    }

    private func setThrone(_ p: simd_float3) {
        let d = simd_float3(p.x - door.x, 0, p.z - door.z)
        let len = simd_length(d)
        if len < 0.6 {
            say("Kapıya çok yakın. En az 60 cm uzağa koy.")
            return
        }
        throne = p
        pathLen = len
        pathDir = d / len
        let t = Models.throne()
        t.simdPosition = p
        world.addChildNode(t)
        throneNode?.removeFromParentNode()
        throneNode = t
        gateNode?.look(at: SCNVector3(p.x, door.y, p.z))
        enterBuild(first: true)
    }

    private func enterBuild(first: Bool) {
        phase = .build
        era = eraFor(wave + 1)
        setPlanes(visible: true)
        selected = nil
        armed = false
        hint = first
            ? "Savunmanı kur: okçuyu lavabo ya da tezgâha, suru ve kılıççıyı zemine koy."
            : "Savunmanı güçlendir, sonra saldırıyı başlat."
    }

    func select(_ item: BuildItem) {
        if selected == item { selected = nil } else { selected = item }
        guard let s = selected else {
            hint = "Savunmanı güçlendir, sonra saldırıyı başlat."
            return
        }
        switch s {
        case .ranged: hint = "\(s.title(era)) için bir yüzeye dokun: lavabo, tezgâh ya da zemin."
        case .wall: hint = "\(s.title(era)) için zemine dokun. Düşmanın yoluna dik kurulur."
        case .melee: hint = "\(s.title(era)) için zemine dokun. Yakınına gelen düşmana saldırır."
        }
    }

    func repair() {
        guard coins >= 30 else { return }
        coins -= 30
        hp = min(maxHp, hp + 25)
        for w in walls { w.hp = w.maxHp; updateBar(w.node, 1) }
        for d in defenders { d.hp = d.maxHp; updateBar(d.node, 1) }
        buzz()
    }

    var upgradeCost: Int { 70 * level }

    func upgrade() {
        guard level < 6, coins >= upgradeCost else { return }
        coins -= upgradeCost
        level += 1
        buzz()
    }

    func startWave() {
        wave += 1
        era = eraFor(wave)
        queue = makeWave(wave, era)
        spawnTimer = 1.0
        selected = nil
        armed = false
        phase = .wave
        hint = ""
        setPlanes(visible: false)
        if let g = gateNode {
            let fresh = Models.gate(era)
            fresh.simdTransform = g.simdTransform
            world.addChildNode(fresh)
            g.removeFromParentNode()
            gateNode = fresh
        }
        say("Dalga \(wave) · " + (era == .old ? "Ortaçağ ordusu geliyor!" : "Modern ordu geliyor!"))
    }

    private func endWave() {
        let bonus = 15 + wave * 5
        coins += bonus
        addScore(50 * wave)
        if wave > best {
            best = wave
            UserDefaults.standard.set(best, forKey: "taht_best")
        }
        say("Dalga temizlendi! +\(bonus) altın")
        enterBuild(first: false)
    }

    private func gameOver() {
        phase = .over
        hint = ""
        places.commit(score: score, wave: wave)
        if wave > best {
            best = wave
            UserDefaults.standard.set(best, forKey: "taht_best")
        }
        buzz(.heavy)
    }

    /// Aynı odada, aynı kapı ve tahtla yeniden başla.
    func playAgainSameRoom() {
        clearUnits()
        resetStats()
        enterBuild(first: true)
    }

    func backToMenu() {
        clearUnits()
        phase = .menu
        hint = ""
    }

    private func clearUnits() {
        for e in enemies { e.node.removeFromParentNode() }
        for w in walls { w.node.removeFromParentNode() }
        for d in defenders { d.node.removeFromParentNode() }
        enemies = []; walls = []; defenders = []; queue = []
    }

    private func addScore(_ base: Int) {
        score += Int((Double(base) * places.multiplier).rounded())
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

    /// Dokunulan noktadaki yatay yüzey (zemin, lavabo, tezgâh…).
    private func surfacePoint(_ pt: CGPoint) -> simd_float3? {
        guard let v = view else { return nil }
        let targets: [ARRaycastQuery.Target] = [.existingPlaneGeometry, .estimatedPlane]
        for t in targets {
            if let q = v.raycastQuery(from: pt, allowing: t, alignment: .horizontal),
               let r = v.session.raycast(q).first {
                let c = r.worldTransform.columns.3
                return simd_float3(c.x, c.y, c.z)
            }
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

    private func setPlanes(visible: Bool) {
        view?.scene.rootNode.enumerateHierarchy { n, _ in
            if n.name == "plane" { n.isHidden = !visible }
        }
    }

    // MARK: Dokunma

    func tap(_ pt: CGPoint) {
        switch phase {
        case .door:
            guard let p = surfacePoint(pt) else {
                say("Burada yüzey bulunamadı. Zemini biraz daha tara.")
                return
            }
            floorY = p.y
            door = p
            let g = Models.gate(era)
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
            if let s = selected { place(s, at: pt) }
        case .wave:
            fire(pt)
        default:
            break
        }
    }

    private func place(_ item: BuildItem, at pt: CGPoint) {
        guard coins >= item.cost else { say("Altın yetmiyor."); return }
        guard (counts[item] ?? 0) < item.limit else { say("Bundan daha fazla kuramazsın."); return }
        let surface = surfacePoint(pt)
        let p: simd_float3

        if item == .ranged {
            guard let s = surface ?? floorPoint(pt) else {
                say("Burada yüzey bulunamadı. Orayı biraz daha tara.")
                return
            }
            p = s
        } else {
            if let s = surface, s.y > floorY + 0.15 {
                say("\(item.title(era)) zemine kurulur.")
                return
            }
            guard let f = floorPoint(pt) else { say("Zemine doğru dokun."); return }
            p = f
        }

        switch item {
        case .wall:
            let normal = pathDir
            let dir = simd_normalize(simd_cross(simd_float3(0, 1, 0), normal))
            if walls.contains(where: { abs(simd_dot(p - $0.center, normal)) < 0.08 && abs(simd_dot(p - $0.center, dir)) < wallLength }) {
                say("Başka bir sura çok yakın.")
                return
            }
            let n = Models.wall(era, length: wallLength, height: wallHeight)
            n.simdPosition = p
            n.eulerAngles.y = atan2(-dir.z, dir.x)
            world.addChildNode(n)
            nextID += 1
            let hpv = Float(22 + wave * 2)
            walls.append(Wall(id: nextID, node: n, hp: hpv, center: p, dir: dir, normal: normal, half: wallLength / 2))
        case .ranged:
            let n = Models.ranged(era)
            n.simdPosition = p
            world.addChildNode(n)
            n.look(at: SCNVector3(door.x, p.y, door.z))
            defenders.append(Defender(item: .ranged, node: n, home: p, hp: 8))
        case .melee:
            let n = Models.melee(era)
            n.simdPosition = p
            world.addChildNode(n)
            n.look(at: SCNVector3(door.x, p.y, door.z))
            defenders.append(Defender(item: .melee, node: n, home: p, hp: Float(14 + wave * 2)))
        }
        coins -= item.cost
        counts[item] = (counts[item] ?? 0) + 1
        buzz()
    }

    // MARK: Oyuncunun atışı

    private var damageMul: Float { 1 + 0.5 * Float(level - 1) }

    func toggleSpecial() {
        guard phase == .wave, specialCd <= 0 else { return }
        armed.toggle()
        hint = armed ? ((era == .old ? "Ok yağmuru" : "Bomba") + " hazır: zemindeki hedefe dokun.") : ""
    }

    private func fire(_ pt: CGPoint) {
        guard let v = view, let cam = v.pointOfView else { return }
        let camPos = cam.simdWorldPosition

        if armed {
            guard let target = floorPoint(pt) else { say("Zemine doğru dokun."); return }
            armed = false
            hint = ""
            specialCd = era == .old ? 8 : 10
            let radius: Float = era == .old ? 0.32 : 0.4
            let dmg: Float = (era == .old ? 3 : 7) * damageMul
            if era == .old {
                for i in 0..<12 {
                    let a = Float(i) / 12 * Float.pi * 2
                    let r = radius * Float.random(in: 0.2...1)
                    let b = target + simd_float3(cos(a) * r, 0, sin(a) * r)
                    let from = b + simd_float3(Float.random(in: -0.1...0.1), 1.0, Float.random(in: -0.1...0.1))
                    launch(Models.arrow(fire: true), from: from, to: b, speed: 2.5) { }
                }
            } else {
                launch(Models.bomb(), from: target + simd_float3(0, 1.2, 0), to: target, speed: 2.5) { }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self = self else { return }
                self.world.addChildNode(self.placed(Models.blast(radius: radius), target + simd_float3(0, 0.03, 0)))
                for e in self.enemies where !e.dead && self.dxz(e.pos, target) < radius {
                    self.hurt(e, dmg)
                }
                self.buzz(.heavy)
            }
            return
        }

        guard reload <= 0 else { return }
        reload = era == .old ? 0.28 : 0.6

        // Nişan yardımı: dokunulan noktaya ekranda en yakın düşman.
        var bestEnemy: Enemy?
        var bestDist: CGFloat = 70
        for e in enemies where !e.dead {
            let c = e.node.simdWorldPosition + simd_float3(0, UNIT * 0.5, 0)
            let s = v.projectPoint(SCNVector3(c.x, c.y, c.z))
            if s.z >= 1 { continue }
            let d = hypot(CGFloat(s.x) - pt.x, CGFloat(s.y) - pt.y)
            if d < bestDist { bestDist = d; bestEnemy = e }
        }

        let from = camPos + simd_float3(0, -0.08, 0)
        let to: simd_float3
        if let e = bestEnemy {
            to = e.node.simdWorldPosition + simd_float3(0, UNIT * 0.5, 0)
        } else if let f = surfacePoint(pt) ?? floorPoint(pt) {
            to = f
        } else if let (o, d) = screenRay(pt) {
            to = o + d * 2.5
        } else {
            return
        }

        let isOld = era == .old
        let dmg = (isOld ? 1 : 2) * damageMul
        launch(isOld ? Models.arrow() : Models.missile(), from: from, to: to, speed: isOld ? 6 : 4) { [weak self] in
            guard let self = self else { return }
            if isOld {
                if let e = bestEnemy, !e.dead { self.hurt(e, dmg) }
            } else {
                let r: Float = 0.16
                self.world.addChildNode(self.placed(Models.blast(radius: r), to))
                var hitTarget = false
                for e in self.enemies where !e.dead && simd_distance(e.node.simdWorldPosition, to) < r + 0.05 {
                    if e === bestEnemy { hitTarget = true }
                    self.hurt(e, dmg)
                }
                if !hitTarget, let e = bestEnemy, !e.dead { self.hurt(e, dmg) }
            }
        }
        buzz()
    }

    private func placed(_ n: SCNNode, _ p: simd_float3) -> SCNNode {
        n.simdPosition = p
        return n
    }

    private func launch(_ n: SCNNode, from a: simd_float3, to b: simd_float3, speed: Float, done: @escaping () -> Void) {
        n.simdPosition = a
        world.addChildNode(n)
        n.look(at: SCNVector3(b.x, b.y, b.z))
        let d = simd_distance(a, b)
        let move = SCNAction.move(to: SCNVector3(b.x, b.y, b.z), duration: TimeInterval(max(0.06, d / speed)))
        n.runAction(move) {
            DispatchQueue.main.async {
                n.removeFromParentNode()
                done()
            }
        }
    }

    // MARK: Dalga üretimi

    private func makeWave(_ n: Int, _ era: Era) -> [EnemyKind] {
        let count = 5 + n * 2
        let pool: [(EnemyKind, Float)] = era == .old
            ? [(.piyade, 5), (.merdivenci, n >= 2 ? 3 : 0), (.kocbasi, n >= 3 ? 1.4 : 0)]
            : [(.asker, 5), (.komando, n >= 2 ? 3 : 0), (.drone, n >= 2 ? 2.5 : 0), (.tank, n >= 3 ? 1.2 : 0)]
        let total = pool.reduce(Float(0)) { $0 + $1.1 }
        var q: [EnemyKind] = []
        for _ in 0..<count {
            var r = Float.random(in: 0..<total)
            for (k, w) in pool {
                r -= w
                if r < 0 { q.append(k); break }
            }
        }
        if n % 5 == 0 { q.append(era == .old ? .sovalye : .mech) }
        return q
    }

    private func spawn(_ kind: EnemyKind) {
        let w = Float(wave - 1)
        let hpv = kind.hp * (1 + 0.12 * w + 0.01 * w * w)
        let side = simd_cross(simd_float3(0, 1, 0), pathDir)
        let off = kind.boss ? Float(0) : Float.random(in: -0.14...0.14)
        var p = door + side * off
        p.y = floorY + (kind.flies ? 0.28 : 0)
        let n = Models.enemy(kind)
        n.simdPosition = p
        world.addChildNode(n)
        nextID += 1
        enemies.append(Enemy(id: nextID, kind: kind, node: n, hp: hpv, pos: p))
    }

    // MARK: Oyun döngüsü

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = Float(min(0.05, max(0, now - lastTime)))
        lastTime = now
        guard phase == .wave else { return }
        update(dt)
    }

    private func dxz(_ a: simd_float3, _ b: simd_float3) -> Float {
        let x = a.x - b.x, z = a.z - b.z
        return (x * x + z * z).squareRoot()
    }

    private func update(_ dt: Float) {
        reload = max(0, reload - dt)
        if specialCd > 0 {
            specialCd = max(0, specialCd - dt)
            let total: Float = era == .old ? 8 : 10
            let t = Int((specialCd / total * 10).rounded(.up))
            if t != specialTenths { specialTenths = t }
        } else if specialTenths != 0 {
            specialTenths = 0
        }

        if !queue.isEmpty {
            spawnTimer -= dt
            if spawnTimer <= 0 {
                spawn(queue.removeFirst())
                spawnTimer = max(0.5, 1.8 - Float(wave) * 0.08) * Float.random(in: 0.5...1.5)
            }
        }

        let baseSpeed = pathLen / 16 * (1 + 0.03 * Float(wave))

        for e in enemies where !e.dead {
            let k = e.kind

            // Tırmanış: merdiveni sura dayayıp üstünden aşar.
            if e.climb > 0 {
                e.climb -= dt
                let prog = 1 - max(0, e.climb) / 2.2
                e.pos += pathDir * (0.10 / 2.2) * dt
                e.node.simdPosition = simd_float3(e.pos.x, floorY + sin(prog * Float.pi) * wallHeight * 1.2, e.pos.z)
                if e.climb <= 0 { e.passed.insert(e.climbWall) }
                continue
            }

            if let w = e.atWall {
                if w.hp <= 0 {
                    e.atWall = nil
                } else {
                    w.hp -= k.wallDps * dt
                    updateBar(w.node, w.hp / w.maxHp)
                    continue
                }
            }

            if !k.flies, let d = defenders.first(where: { !$0.dead && $0.item == .melee && dxz($0.pos, e.pos) < 0.09 }) {
                d.hp -= k.meleeDps * dt
                updateBar(d.node, d.hp / d.maxHp)
                if d.hp <= 0 { kill(d) }
                continue
            }

            var to = simd_float3(throne.x - e.pos.x, 0, throne.z - e.pos.z)
            let dist = simd_length(to)
            if dist < 0.09 {
                reachThrone(e)
                continue
            }
            to /= dist
            var np = e.pos + to * baseSpeed * k.speed * dt

            if !k.flies {
                for w in walls where w.hp > 0 && !e.passed.contains(w.id) {
                    let before = simd_dot(e.pos - w.center, w.normal)
                    let after = simd_dot(np - w.center, w.normal)
                    let lateral = simd_dot(np - w.center, w.dir)
                    if abs(lateral) < w.half + 0.03 && before < 0 && after >= -0.045 {
                        np = np - w.normal * (after + 0.045)
                        if k.climbs {
                            e.climb = 2.2
                            e.climbWall = w.id
                        } else {
                            e.atWall = w
                        }
                        break
                    }
                }
            }

            e.pos = np
            e.node.simdPosition = np
            e.node.look(at: SCNVector3(throne.x, np.y, throne.z))
        }

        // Yıkılan surlar
        for w in walls where w.hp <= 0 {
            world.addChildNode(placed(Models.blast(radius: 0.12), w.center + simd_float3(0, 0.05, 0)))
            w.node.removeFromParentNode()
            counts[.wall] = max(0, (counts[.wall] ?? 1) - 1)
            buzz(.medium)
        }
        walls.removeAll { $0.hp <= 0 }

        // Savunmacılar
        for d in defenders where !d.dead {
            d.cd -= dt
            if d.item == .ranged {
                guard d.cd <= 0 else { continue }
                var target: Enemy?
                var bestD: Float = 1.6
                for e in enemies where !e.dead {
                    let dd = simd_distance(e.node.simdWorldPosition, d.pos)
                    if dd < bestD { bestD = dd; target = e }
                }
                guard let t = target else { continue }
                let isOld = era == .old
                d.cd = isOld ? 1.1 : 0.7
                let tp = t.node.simdWorldPosition + simd_float3(0, UNIT * 0.5, 0)
                d.node.look(at: SCNVector3(tp.x, d.pos.y, tp.z))
                let from = d.pos + simd_float3(0, UNIT * 0.7, 0)
                let dmg: Float = 1 + 0.25 * Float(level - 1)
                launch(isOld ? Models.arrow() : Models.bullet(), from: from, to: tp, speed: isOld ? 3.5 : 6) { [weak self] in
                    if !t.dead { self?.hurt(t, dmg) }
                }
            } else {
                var target: Enemy?
                var bestD: Float = 0.5
                for e in enemies where !e.dead && !e.kind.flies {
                    let dd = dxz(e.pos, d.home)
                    if dd < bestD { bestD = dd; target = e }
                }
                let goal = target?.pos ?? d.home
                let gap = dxz(goal, d.pos)
                let reach: Float = target == nil ? 0.01 : 0.075
                if gap > reach {
                    let step = min(gap - reach * 0.9, 0.28 * dt)
                    let dir = simd_float3(goal.x - d.pos.x, 0, goal.z - d.pos.z) / gap
                    d.pos += dir * step
                    d.node.simdPosition = d.pos
                    d.node.look(at: SCNVector3(goal.x, d.pos.y, goal.z))
                }
                if let t = target, dxz(t.pos, d.pos) < 0.1, d.cd <= 0 {
                    d.cd = 0.55
                    hurt(t, 1 + 0.25 * Float(level - 1))
                    let lunge = SCNAction.sequence([.scale(by: 1.15, duration: 0.06), .scale(by: 1 / 1.15, duration: 0.06)])
                    d.node.runAction(lunge)
                }
            }
        }

        enemies.removeAll { $0.dead }
        defenders.removeAll { $0.dead }

        if phase == .wave && queue.isEmpty && enemies.isEmpty {
            endWave()
        }
    }

    private func reachThrone(_ e: Enemy) {
        e.dead = true
        e.node.removeFromParentNode()
        hp = max(0, hp - e.kind.damage)
        buzz(.heavy)
        world.addChildNode(placed(Models.blast(radius: 0.1), throne + simd_float3(0, 0.05, 0)))
        if hp <= 0 { gameOver() }
    }

    private func kill(_ d: Defender) {
        d.dead = true
        d.node.removeFromParentNode()
        counts[d.item] = max(0, (counts[d.item] ?? 1) - 1)
    }

    private func hurt(_ e: Enemy, _ dmg: Float) {
        guard !e.dead else { return }
        e.hp -= dmg
        updateBar(e.node, e.hp / e.maxHp)
        if e.hp <= 0 {
            e.dead = true
            coins += e.kind.gold
            kills += 1
            addScore(e.kind.boss ? 200 : e.kind.gold * 2)
            let n = e.node
            n.removeAllActions()
            let shrink = SCNAction.scale(to: 0.001, duration: 0.18)
            n.runAction(.sequence([shrink, .removeFromParentNode()]))
        }
    }

    private func updateBar(_ node: SCNNode, _ frac: Float) {
        guard let bar = node.childNode(withName: "hp", recursively: true),
              let fill = bar.childNode(withName: "hpfill", recursively: false) else { return }
        let f = max(0.001, min(1, frac))
        bar.isHidden = f >= 0.999
        fill.scale = SCNVector3(f, 1, 1)
        fill.position = SCNVector3(-0.3 * (1 - f), 0, 0.002)
    }

    /// Yeni yerde ilk oyunun fetih bonusu; menüden oyun başlarken bir kez eklenir.
    func applyPlaceBonus() {
        let b = places.takeBonus()
        if b > 0 {
            score += b
            say("Yeni taht fethedildi! +\(b) puan")
        }
    }

    // MARK: ARSCNViewDelegate — algılanan yüzeyleri göster

    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        guard let p = anchor as? ARPlaneAnchor else { return }
        let horizontal = p.alignment == .horizontal
        let g = SCNPlane(width: CGFloat(p.planeExtent.width), height: CGFloat(p.planeExtent.height))
        let m = SCNMaterial()
        m.diffuse.contents = horizontal ? rgb(0x2EC4B6, 0.30) : rgb(0xFFFFFF, 0.06)
        m.lightingModel = .constant
        m.isDoubleSided = true
        g.materials = [m]
        let plane = SCNNode(geometry: g)
        plane.name = "plane"
        plane.eulerAngles.x = -Float.pi / 2
        let holder = SCNNode()
        holder.name = "planeHolder"
        holder.simdPosition = p.center
        holder.eulerAngles.y = p.planeExtent.rotationOnYAxis
        holder.addChildNode(plane)
        node.addChildNode(holder)
        DispatchQueue.main.async {
            if horizontal { self.planeCount += 1 }
            plane.isHidden = !(self.phase == .scan || self.phase == .door || self.phase == .throne || self.phase == .build)
        }
    }

    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let p = anchor as? ARPlaneAnchor,
              let holder = node.childNode(withName: "planeHolder", recursively: false),
              let plane = holder.childNode(withName: "plane", recursively: false),
              let g = plane.geometry as? SCNPlane else { return }
        g.width = CGFloat(p.planeExtent.width)
        g.height = CGFloat(p.planeExtent.height)
        holder.simdPosition = p.center
        holder.eulerAngles.y = p.planeExtent.rotationOnYAxis
    }
}
