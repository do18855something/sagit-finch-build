import SwiftUI
import Foundation

enum Palette {
    static let bg = Color(red: 0.02, green: 0.035, blue: 0.07)
    static let text = Color(red: 0.957, green: 0.973, blue: 1.0)
    static let muted = Color(red: 0.56, green: 0.64, blue: 0.78)
    static let dim = Color(red: 0.42, green: 0.49, blue: 0.62)
    static let done = Color(red: 0.204, green: 0.878, blue: 0.702)
    static let active = Color(red: 1.0, green: 0.706, blue: 0.329)
    static let todo = Color(red: 0.337, green: 0.416, blue: 0.557)
    static let headline = Color(red: 0.863, green: 0.906, blue: 1.0)
}

struct PortStep: Codable, Equatable, Identifiable {
    var name: String
    var desc: String
    var progress: Int
    var state: String
    var id: String { name }
}

struct PortStatus: Codable, Equatable {
    var updated: String
    var overall: Int
    var headline: String
    var steps: [PortStep]

    static let fallback = PortStatus(
        updated: "2026-12-27T18:34:00+08:00",
        overall: 61,
        headline: "当前进度 61%：继续分模块构建 Android 14 vendor 与 HAL",
        steps: [
            PortStep(name: "电视固件获取与校验", desc: "finch OS3.0.115 全量包，2.11 GiB，MD5 校验通过", progress: 100, state: "done"),
            PortStep(name: "电视固件解包", desc: "EROFS/LZ4；system + product + system_ext 合计 1.69 GiB", progress: 100, state: "done"),
            PortStep(name: "5.15 内核基线", desc: "Linux 5.15.0-sagit-hyperos，245 个模块，含 JDI R63452 面板驱动", progress: 100, state: "done"),
            PortStep(name: "调试启动镜像", desc: "boot v0 + 静态 init + pstore 回读；另已组装 5.15 内核 + LineageOS 21 测试 boot", progress: 100, state: "done"),
            PortStep(name: "云构建环境", desc: "GitHub Codespaces 免费档 4 核 / 16 GB / 32 GB 已连通；LineageOS 21 ROM 与 ramdisk 已下载", progress: 100, state: "done"),
            PortStep(name: "Android 14 vendor / HAL", desc: "基于预编译 LineageOS 21 基座，继续补显示/HWC 与 vendor HAL", progress: 15, state: "active"),
            PortStep(name: "finch 电视系统接入", desc: "待 vendor 起量后合并 product / system_ext 并改写 fstab", progress: 5, state: "todo")
        ]
    )
}

@MainActor
final class StatusStore: ObservableObject {
    @Published var status: PortStatus = .fallback
    @Published var source: String = "内置离线快照"
    @Published var syncing = false
    private var autoTask: Task<Void, Never>?

    func start() {
        guard autoTask == nil else { return }
        autoTask = Task { [weak self] in
            guard let self else { return }
            await self.fetch(manual: false)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if Task.isCancelled { break }
                await self.fetch(manual: false)
            }
        }
    }

    func refresh() {
        guard !syncing else { return }
        Task { await fetch(manual: true) }
    }

    private func fetch(manual: Bool) async {
        if syncing { return }
        syncing = true
        defer { syncing = false }
        do {
            let newStatus = try await loadStatus()
            if manual || newStatus != status {
                withAnimation(.easeInOut(duration: 0.4)) {
                    status = newStatus
                }
            }
            source = "在线 · 自动同步"
        } catch {
            source = "离线快照 · 自动同步"
        }
    }

    private func loadStatus() async throws -> PortStatus {
        let rawURL = URL(string: "https://gist.githubusercontent.com/do18855something/b321f1136dc082b9cd46001b5b297999/raw/status.json?t=\(Int(Date().timeIntervalSince1970))")!
        do {
            let (data, response) = try await URLSession.shared.data(from: rawURL)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(PortStatus.self, from: data)
        } catch let primaryError {
            let apiURL = URL(string: "https://api.github.com/gists/b321f1136dc082b9cd46001b5b297999")!
            var request = URLRequest(url: apiURL)
            request.setValue("SagitPortWatch/1.2", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw primaryError
                }
                struct GistFile: Decodable { let content: String }
                struct GistPayload: Decodable { let files: [String: GistFile] }
                let payload = try JSONDecoder().decode(GistPayload.self, from: data)
                guard let content = payload.files["status.json"]?.content else { throw primaryError }
                return try JSONDecoder().decode(PortStatus.self, from: Data(content.utf8))
            } catch {
                throw primaryError
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var store = StatusStore()
    @State private var ringProgress: Double = 0
    @State private var livePulse = false

    var body: some View {
        ZStack {
            AuroraBackground().ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    metaRow.padding(.top, 22)
                    Text(store.status.headline)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Palette.headline)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                    HStack {
                        Spacer()
                        ProgressRing(progress: ringProgress)
                            .frame(width: 240, height: 240)
                        Spacer()
                    }
                    .padding(.top, 4)
                    sectionHeader.padding(.top, 8)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(store.status.steps.enumerated()), id: \.element.name) { index, step in
                            StepCard(step: step, index: index)
                        }
                    }
                    .padding(.top, 10)
                    footer.padding(.top, 24)
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 34)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Palette.bg)
        .preferredColorScheme(.dark)
        .frame(minWidth: 480, idealWidth: 640, minHeight: 640, idealHeight: 960)
        .onAppear {
            store.start()
            animateRing(to: store.status.overall, reset: true)
        }
        .onChange(of: store.status.updated) { _, _ in
            animateRing(to: store.status.overall, reset: false)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("小米 6 × HyperOS TV")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("电视系统移植 · Android 14 · Linux 5.15")
                    .font(.system(size: 11, weight: .regular))
                    .tracking(0.5)
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            Button {
                store.refresh()
            } label: {
                Text(store.syncing ? "同步中…" : "↻ 刷新")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.81, green: 0.89, blue: 1.0))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(Color.white.opacity(0.075))
                    )
                    .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(store.syncing)
            .opacity(store.syncing ? 0.55 : 1)
        }
    }

    private var metaRow: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(Palette.done)
                .frame(width: 7, height: 7)
                .shadow(color: Palette.done.opacity(0.6), radius: 5)
                .opacity(livePulse ? 1 : 0.35)
                .scaleEffect(livePulse ? 1 : 0.88)
                .animation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true), value: livePulse)
                .onAppear { livePulse = true }
            Text("LIVE")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(Palette.done)
            Spacer()
            Text(store.source)
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
    }

    private var sectionHeader: some View {
        HStack {
            Text("移 植 步 骤")
                .font(.system(size: 12, weight: .bold))
                .tracking(2)
                .foregroundStyle(Color(red: 0.65, green: 0.73, blue: 0.85))
            Spacer()
            Text("\(store.status.steps.count) 个里程碑")
                .font(.system(size: 11))
                .foregroundStyle(Palette.dim)
        }
    }

    private var footer: some View {
        VStack(spacing: 5) {
            Text("最后更新：" + formatTime(store.status.updated))
                .font(.system(size: 11))
                .foregroundStyle(Palette.dim)
            Text("数据源 GitHub Gist · 每 60 秒自动同步")
                .font(.system(size: 10))
                .foregroundStyle(Color(red: 0.32, green: 0.38, blue: 0.49))
        }
        .frame(maxWidth: .infinity)
    }

    private func animateRing(to value: Int, reset: Bool) {
        let target = Double(max(0, min(100, value)))
        if reset {
            ringProgress = 0
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 1.35)) { ringProgress = target }
            }
        } else {
            withAnimation(.easeOut(duration: 1.2)) { ringProgress = target }
        }
    }

    private func formatTime(_ iso: String) -> String {
        let value = iso.replacingOccurrences(of: "T", with: " ")
        return value.count >= 16 ? String(value.prefix(16)) : value
    }
}

struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            ForEach(0..<72, id: \.self) { i in
                Capsule()
                    .fill(Color.white.opacity(i % 6 == 0 ? 0.28 : 0.14))
                    .frame(width: i % 6 == 0 ? 2 : 1, height: i % 6 == 0 ? 6 : 3)
                    .offset(y: -112)
                    .rotationEffect(.degrees(Double(i) * 5))
            }
            Circle()
                .stroke(Color.white.opacity(0.11), lineWidth: 11)
            Circle()
                .trim(from: 0, to: max(0, min(1, progress / 100)))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.204, green: 0.878, blue: 0.702),
                            Color(red: 0.286, green: 0.788, blue: 1.0),
                            Color(red: 0.353, green: 0.655, blue: 1.0),
                            Color(red: 0.204, green: 0.878, blue: 0.702)
                        ]),
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 1.3), value: progress)
            VStack(spacing: 9) {
                Text("\(Int(progress.rounded()))%")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .tracking(-1.5)
                    .foregroundStyle(Palette.text)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 1.3), value: progress)
                Text("整 体 进 度")
                    .font(.system(size: 10, weight: .medium))
                    .tracking(2)
                    .foregroundStyle(Palette.muted)
            }
        }
        .frame(width: 240, height: 240)
    }
}

struct StepCard: View {
    let step: PortStep
    let index: Int
    @State private var shown = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StepIndicator(state: step.state)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(step.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(step.state == "todo" ? Color(red: 0.77, green: 0.82, blue: 0.91) : Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text("\(step.progress)%")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(stateColor)
                        .monospacedDigit()
                }
                Text(step.desc)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 0.585, green: 0.655, blue: 0.776))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                ProgressBar(progress: step.progress, state: step.state)
                    .frame(height: 6)
                    .padding(.top, 10)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(step.state == "active" ? Palette.active.opacity(0.075) : Color.white.opacity(step.state == "todo" ? 0.045 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 14)
        .onAppear {
            withAnimation(.easeOut(duration: 0.48).delay(Double(index) * 0.07)) {
                shown = true
            }
        }
    }

    private var stateColor: Color {
        switch step.state {
        case "done": return Palette.done
        case "active": return Palette.active
        default: return Color(red: 0.486, green: 0.553, blue: 0.659)
        }
    }

    private var borderColor: Color {
        switch step.state {
        case "done": return Palette.done.opacity(0.22)
        case "active": return Palette.active.opacity(0.36)
        default: return Color.white.opacity(0.10)
        }
    }
}

struct StepIndicator: View {
    let state: String
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(fill)
                .frame(width: 38, height: 38)
            Circle()
                .stroke(stroke, lineWidth: 1.5)
                .frame(width: 38, height: 38)
            if state == "done" {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(red: 0.95, green: 1.0, blue: 0.98))
            } else if state == "active" {
                Circle()
                    .fill(Palette.active)
                    .frame(width: 8, height: 8)
                Circle()
                    .stroke(Palette.active.opacity(0.55), lineWidth: 1)
                    .frame(width: 38, height: 38)
                    .scaleEffect(pulse ? 1.58 : 1.0)
                    .opacity(pulse ? 0 : 0.8)
            } else {
                Circle()
                    .fill(Color(red: 0.486, green: 0.553, blue: 0.659).opacity(0.85))
                    .frame(width: 6, height: 6)
            }
        }
        .frame(width: 38, height: 38)
        .onAppear {
            if state == "active" {
                withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) {
                    pulse = true
                }
            }
        }
    }

    private var fill: Color {
        switch state {
        case "done": return Palette.done.opacity(0.15)
        case "active": return Palette.active.opacity(0.16)
        default: return Color.white.opacity(0.045)
        }
    }

    private var stroke: Color {
        switch state {
        case "done": return Palette.done
        case "active": return Palette.active
        default: return Color.white.opacity(0.22)
        }
    }
}

struct ProgressBar: View {
    let progress: Int
    let state: String
    @State private var displayed: CGFloat = 0
    @State private var shimmer = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.11))
                Capsule()
                    .fill(fillGradient)
                    .frame(width: geo.size.width * max(0, min(1, displayed)))
                    .clipped()
                if state == "active" {
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.36), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.28)
                    .offset(x: shimmer ? geo.size.width : -geo.size.width * 0.3)
                    .animation(.linear(duration: 1.8).repeatForever(autoreverses: false), value: shimmer)
                }
            }
            .clipShape(Capsule())
        }
        .onAppear {
            displayed = 0
            withAnimation(.easeOut(duration: 1.05)) {
                displayed = CGFloat(max(0, min(100, progress))) / 100
            }
            if state == "active" { shimmer = true }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(.easeOut(duration: 0.8)) {
                displayed = CGFloat(max(0, min(100, newValue))) / 100
            }
        }
    }

    private var fillGradient: LinearGradient {
        let colors: [Color]
        switch state {
        case "done":
            colors = [Palette.done.opacity(0.75), Palette.done]
        case "active":
            colors = [Palette.active.opacity(0.78), Color(red: 1.0, green: 0.85, blue: 0.55)]
        default:
            colors = [Palette.todo, Palette.todo]
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }
}

struct AuroraBackground: View {
    struct Particle {
        let x: Double
        let y: Double
        let speed: Double
        let radius: Double
        let alpha: Double
        let phase: Double
    }

    private static let particles: [Particle] = (0..<36).map { i in
        let a = Double(i) * 12.9898
        let b = Double(i) * 78.233
        func frac(_ v: Double) -> Double { v - floor(v) }
        return Particle(
            x: frac(sin(a) * 43758.5453),
            y: frac(sin(b) * 43758.5453),
            speed: 0.006 + frac(sin(Double(i) * 4.1) * 1000.0) * 0.018,
            radius: 1.2 + frac(sin(Double(i) * 9.7) * 1000.0) * 2.2,
            alpha: 0.09 + frac(sin(Double(i) * 2.3) * 1000.0) * 0.27,
            phase: Double(i) * 1.31
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.02, green: 0.035, blue: 0.07),
                            Color(red: 0.043, green: 0.078, blue: 0.149),
                            Color(red: 0.031, green: 0.051, blue: 0.098)
                        ]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                let maxSide = max(size.width, size.height)
                let tealX = size.width * (0.16 + 0.09 * sin(t * 0.19))
                let tealY = size.height * (0.10 + 0.05 * cos(t * 0.23))
                let tealRadius = maxSide * 0.62
                context.fill(
                    Path(ellipseIn: CGRect(x: tealX - tealRadius, y: tealY - tealRadius, width: tealRadius * 2, height: tealRadius * 2)),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 0.204, green: 0.878, blue: 0.702).opacity(0.22),
                            Color(red: 0.204, green: 0.878, blue: 0.702).opacity(0.07),
                            .clear
                        ]),
                        center: CGPoint(x: tealX, y: tealY),
                        startRadius: 0,
                        endRadius: tealRadius
                    )
                )
                let blueX = size.width * (0.92 + 0.07 * sin(t * 0.16 + 1.7))
                let blueY = size.height * (0.46 + 0.07 * cos(t * 0.21 + 0.6))
                let blueRadius = maxSide * 0.58
                context.fill(
                    Path(ellipseIn: CGRect(x: blueX - blueRadius, y: blueY - blueRadius, width: blueRadius * 2, height: blueRadius * 2)),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 0.235, green: 0.463, blue: 1.0).opacity(0.18),
                            Color(red: 0.235, green: 0.463, blue: 1.0).opacity(0.055),
                            .clear
                        ]),
                        center: CGPoint(x: blueX, y: blueY),
                        startRadius: 0,
                        endRadius: blueRadius
                    )
                )
                for p in Self.particles {
                    var y = (p.y - t * p.speed).truncatingRemainder(dividingBy: 1)
                    if y < 0 { y += 1 }
                    let x = p.x + 0.018 * sin(t * 0.27 + p.phase)
                    let alpha = max(0, p.alpha * (0.55 + 0.45 * sin(t * 0.5 + p.phase)))
                    let rect = CGRect(x: x * size.width - p.radius / 2, y: y * size.height - p.radius / 2, width: p.radius, height: p.radius)
                    context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha)))
                }
            }
        }
        .ignoresSafeArea()
    }
}

@main
struct SagitPortWatchApp: App {
    var body: some Scene {
        WindowGroup("Sagit 移植进度") {
            ContentView()
        }
        .defaultSize(width: 640, height: 920)
    }
}
