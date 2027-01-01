import SwiftUI
import ARKit
import SceneKit

struct ARViewContainer: UIViewRepresentable {
    let model: GameModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> ARSCNView {
        let v = ARSCNView(frame: .zero)
        model.attach(v)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        v.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.panned(_:)))
        pan.maximumNumberOfTouches = 1
        v.addGestureRecognizer(pan)

        let coach = ARCoachingOverlayView()
        coach.session = v.session
        coach.goal = .horizontalPlane
        coach.activatesAutomatically = true
        coach.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        coach.frame = v.bounds
        v.addSubview(coach)
        return v
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}

    final class Coordinator: NSObject {
        let model: GameModel
        init(model: GameModel) { self.model = model }
        @objc func tapped(_ g: UITapGestureRecognizer) {
            model.tap(g.location(in: g.view))
        }
        @objc func panned(_ g: UIPanGestureRecognizer) {
            if g.state == .began || g.state == .changed {
                model.drag(g.location(in: g.view))
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var model = GameModel()

    var body: some View {
        ZStack {
            if ARWorldTrackingConfiguration.isSupported {
                ARViewContainer(model: model).ignoresSafeArea()
                HUD(model: model, places: model.places)
            } else {
                Text("Bu cihaz AR desteklemiyor.")
                    .font(.title3.bold())
                    .padding()
            }
        }
    }
}

private let gold = Color(red: 1.0, green: 0.78, blue: 0.24)
private let panel = Color(red: 0.07, green: 0.055, blue: 0.12).opacity(0.85)

private func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

struct HUD: View {
    @ObservedObject var model: GameModel
    @ObservedObject var places: PlaceStore

    var body: some View {
        ZStack {
            VStack(spacing: 8) {
                if model.phase == .battle { topBar }
                if !model.hint.isEmpty {
                    Text(model.hint)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(panel, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 12)
                        .allowsHitTesting(false)
                }
                Spacer()
                if !model.banner.isEmpty {
                    Text(model.banner)
                        .font(.title2.weight(.heavy))
                        .foregroundColor(gold)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 4)
                        .padding(.horizontal, 20)
                        .allowsHitTesting(false)
                    Spacer()
                }
                bottom
            }
            .padding(.top, 6)

            if model.phase == .menu { menu }
            if model.phase == .over { over }
        }
    }

    // MARK: Üst gösterge

    private var topBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Text("🚽")
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.5))
                    GeometryReader { g in
                        Capsule()
                            .fill(LinearGradient(colors: [.red, .orange], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * CGFloat(model.hpPct) / 100)
                    }
                }
                .frame(width: 64, height: 12)
            }
            .chip()
            Text("⏱ \(clock(model.seconds))").chip()
            Text("☠️ \(model.kills)").chip()
            Text("⭐️ \(model.score)").chip()
            Spacer(minLength: 0)
            Text(model.attackEra == .old ? "🏰 \(model.alive)" : "🚀 \(model.alive)").chip()
        }
        .font(.footnote.weight(.heavy))
        .padding(.horizontal, 8)
    }

    // MARK: Alt bölüm

    @ViewBuilder private var bottom: some View {
        switch model.phase {
        case .scan:
            VStack(spacing: 8) {
                Text("Algılanan yüzey: \(model.planeCount)" + (model.hasLidar ? " · LiDAR açık" : ""))
                    .font(.footnote.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(panel, in: Capsule())
                Button("Tarama tamam") { model.finishScan() }
                    .buttonStyle(Big())
                    .disabled(model.planeCount == 0)
                    .opacity(model.planeCount == 0 ? 0.5 : 1)
            }
            .padding(.bottom, 16)
        case .throne:
            Button("Oturduğum yer") { model.useMyPositionAsThrone() }
                .buttonStyle(Big())
                .padding(.bottom, 16)
        case .build, .battle:
            buildBar
        default:
            EmptyView()
        }
    }

    private var buildBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(BuildItem.allCases) { item in
                    Button { model.select(item) } label: {
                        VStack(spacing: 2) {
                            Text(item.icon(model.buildEra)).font(.system(size: 24))
                            Text(item.title(model.buildEra))
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(model.selected == item ? Color(red: 0.23, green: 0.16, blue: 0.02).opacity(0.9) : panel,
                                    in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(model.selected == item ? gold : Color.white.opacity(0.15), lineWidth: 2))
                    }
                }
            }
            HStack(spacing: 8) {
                Button { model.toggleBuildEra() } label: {
                    Text(model.buildEra == .old ? "🏰 Eski" : "🚀 Yeni").frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(Small())
                if model.phase == .build {
                    Button { model.clearDefense() } label: {
                        Text("Temizle (\(model.placed))").frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(Small())
                    Button { model.startBattle() } label: {
                        Text("Başlat ▶").frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(Go())
                } else {
                    Button { model.endBattle() } label: {
                        Text("Bitir").frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(Small())
                }
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
    }

    // MARK: Menü ve son ekran

    private var menu: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    Text("🚽👑").font(.system(size: 60))
                    Text("Taht Savunması")
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .foregroundColor(gold)
                    Text("Odayı tara, savunmanı gerçek yüzeylere diz, başlat ve izle. Kapıdan yüzlerce minik savaşçı tahtına akın edecek.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .opacity(0.9)
                    modeButton("🏰", "Eski Teknoloji", "Piyade, okçu, koçbaşı ve mancınık ordusu.", .old)
                    modeButton("🚀", "Yeni Teknoloji", "Tüfekli asker, tank ve drone akını.", .new)
                    modeButton("⚔️", "Karışık", "40 saniyede bir çağ değişir.", .mix)
                    VStack(spacing: 4) {
                        Text("📍 \(places.currentLabel)" + (places.status.isEmpty ? "" : " · \(places.status)"))
                        Text("Çarpan ×\(String(format: "%.2f", places.multiplier)) · \(places.places.count) taht · Toplam \(places.totalScore) puan")
                        if model.best > 0 { Text("En uzun direniş: \(clock(model.best))") }
                    }
                    .font(.footnote.weight(.semibold))
                    .opacity(0.8)
                    .padding(.top, 6)
                }
                .foregroundColor(.white)
                .padding(22)
            }
        }
    }

    private func modeButton(_ icon: String, _ title: String, _ sub: String, _ mode: GameMode) -> some View {
        Button { model.start(mode: mode) } label: {
            HStack(spacing: 12) {
                Text(icon).font(.system(size: 34))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.heavy))
                    Text(sub).font(.footnote).opacity(0.85).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.18), lineWidth: 2))
        }
        .foregroundColor(.white)
    }

    private var over: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(model.hpPct <= 0 ? "🚽💥" : "🚽👑").font(.system(size: 64))
                Text(model.hpPct <= 0 ? "Taht düştü!" : "Savaş bitti")
                    .font(.system(size: 38, weight: .black, design: .rounded))
                    .foregroundColor(gold)
                Text("\(clock(model.seconds)) direndin, \(model.kills) savaşçı devrildi.")
                    .multilineTextAlignment(.center)
                Text("Puan: \(model.score) · Çarpan ×\(String(format: "%.2f", places.multiplier))")
                    .font(.headline)
                Text("📍 \(places.currentLabel) · En uzun direniş: \(clock(model.best))")
                    .font(.footnote).opacity(0.8)
                Button("Aynı odada tekrar") { model.playAgainSameRoom() }.buttonStyle(Big())
                Button { model.backToMenu() } label: {
                    Text("Ana menü").frame(minWidth: 140, minHeight: 44)
                }
                .buttonStyle(Small())
            }
            .foregroundColor(.white)
            .padding(24)
        }
    }
}

// MARK: Stiller

private extension View {
    func chip() -> some View {
        self.padding(.horizontal, 9).padding(.vertical, 6)
            .background(panel, in: Capsule())
            .foregroundColor(.white)
    }
}

private struct Big: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.heavy))
            .foregroundColor(Color(red: 0.23, green: 0.11, blue: 0))
            .padding(.horizontal, 26).padding(.vertical, 14)
            .background(gold, in: RoundedRectangle(cornerRadius: 14))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

private struct Small: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.heavy))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .background(panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.15), lineWidth: 2))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

private struct Go: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundColor(.white)
            .background(LinearGradient(colors: [Color(red: 1, green: 0.35, blue: 0.24), Color(red: 0.84, green: 0.16, blue: 0.16)],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 12))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
