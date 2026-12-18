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

struct HUD: View {
    @ObservedObject var model: GameModel
    @ObservedObject var places: PlaceStore

    var body: some View {
        ZStack {
            VStack(spacing: 8) {
                if model.phase != .menu && model.phase != .over { topBar }
                if !model.hint.isEmpty {
                    Text(model.hint)
                        .font(.subheadline.weight(.semibold))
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
                            .frame(width: g.size.width * CGFloat(model.hp) / CGFloat(model.maxHp))
                    }
                }
                .frame(width: 70, height: 12)
            }
            .chip()
            Text("💰 \(model.coins)").chip()
            Text("🌊 \(model.wave)").chip()
            Text("⭐️ \(model.score)").chip()
            Spacer(minLength: 0)
            Text(model.era == .old ? "🏰" : "🚀").chip()
        }
        .font(.footnote.weight(.heavy))
        .padding(.horizontal, 8)
    }

    // MARK: Alt bölüm

    @ViewBuilder private var bottom: some View {
        switch model.phase {
        case .scan:
            VStack(spacing: 8) {
                Text("Algılanan yüzey: \(model.planeCount)")
                    .font(.footnote.weight(.bold))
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
        case .build:
            buildBar
        case .wave:
            HStack {
                Spacer()
                Button { model.toggleSpecial() } label: {
                    ZStack {
                        Circle().fill(panel)
                        Circle().stroke(model.armed ? gold : Color.white.opacity(0.3), lineWidth: 3)
                        VStack(spacing: 0) {
                            Text(model.era == .old ? "🔥" : "💣").font(.system(size: 30))
                            Text(model.specialTenths == 0 ? (model.era == .old ? "Yağmur" : "Bomba") : "\(model.specialTenths)")
                                .font(.caption2.weight(.heavy))
                        }
                    }
                    .frame(width: 78, height: 78)
                    .opacity(model.specialTenths == 0 ? 1 : 0.5)
                }
                .padding(.trailing, 16).padding(.bottom, 16)
            }
        default:
            EmptyView()
        }
    }

    private var buildBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(BuildItem.allCases) { item in
                    let n = model.counts[item] ?? 0
                    let ok = model.coins >= item.cost && n < item.limit
                    Button { model.select(item) } label: {
                        VStack(spacing: 2) {
                            Text(item.icon(model.era)).font(.system(size: 26))
                            Text(item.title(model.era)).font(.caption.weight(.bold))
                            Text("\(item.cost) 💰").font(.caption2.weight(.heavy)).foregroundColor(gold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 74)
                        .background(model.selected == item ? Color(red: 0.23, green: 0.16, blue: 0.02).opacity(0.9) : panel,
                                    in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(model.selected == item ? gold : Color.white.opacity(0.15), lineWidth: 2))
                    }
                    .disabled(!ok)
                    .opacity(ok ? 1 : 0.45)
                }
            }
            HStack(spacing: 8) {
                Button { model.repair() } label: {
                    Label("Onar 30", systemImage: "bandage.fill").frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(Small())
                .disabled(model.coins < 30)
                Button { model.upgrade() } label: {
                    Label(model.level < 6 ? "Güç \(model.level + 1) · \(model.upgradeCost)" : "Güç MAX",
                          systemImage: "bolt.fill").frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(Small())
                .disabled(model.level >= 6 || model.coins < model.upgradeCost)
                Button { model.startWave() } label: {
                    Text("Saldırı \(model.wave + 1) ▶").frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(Go())
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
    }

    // MARK: Menü ve oyun sonu

    private var menu: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    Text("🚽👑").font(.system(size: 60))
                    Text("Taht Savunması")
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .foregroundColor(gold)
                    Text("Odayı tara, savunmanı gerçek yüzeylere kur. Minik savaşçılar zeminden tahtına yürüyecek.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .opacity(0.9)
                    modeButton("🏰", "Eski Teknoloji", "Ok, sur, okçu ve kılıççı. Düşman merdiven dayar.", .old)
                    modeButton("🚀", "Yeni Teknoloji", "Füze, bomba, bariyer ve taret. Drone ve tank gelir.", .new)
                    modeButton("⚔️", "Karışık", "Her dalgada çağ değişir.", .mix)
                    VStack(spacing: 4) {
                        Text("📍 \(places.currentLabel)" + (places.status.isEmpty ? "" : " · \(places.status)"))
                        Text("Çarpan ×\(String(format: "%.2f", places.multiplier)) · \(places.places.count) taht · Toplam \(places.totalScore) puan")
                        if model.best > 0 { Text("En iyi: Dalga \(model.best)") }
                    }
                    .font(.footnote.weight(.semibold))
                    .opacity(0.8)
                    .padding(.top, 6)
                }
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
                Text("🚽💥").font(.system(size: 64))
                Text("Taht düştü!")
                    .font(.system(size: 38, weight: .black, design: .rounded))
                    .foregroundColor(gold)
                Text("\(model.wave). dalgaya kadar dayandın, \(model.kills) savaşçı devirdin.")
                    .multilineTextAlignment(.center)
                Text("Puan: \(model.score) · Çarpan ×\(String(format: "%.2f", places.multiplier))")
                    .font(.headline)
                Text("📍 \(places.currentLabel) · En iyi: Dalga \(model.best)")
                    .font(.footnote).opacity(0.8)
                Button("Aynı odada tekrar") { model.playAgainSameRoom() }.buttonStyle(Big())
                Button("Ana menü") { model.backToMenu() }.buttonStyle(Small())
            }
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
