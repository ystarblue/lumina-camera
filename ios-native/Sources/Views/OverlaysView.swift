import SwiftUI

struct RuleOfThirdsGridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                path.move(to: CGPoint(x: w / 3, y: 0))
                path.addLine(to: CGPoint(x: w / 3, y: h))
                path.move(to: CGPoint(x: w * 2 / 3, y: 0))
                path.addLine(to: CGPoint(x: w * 2 / 3, y: h))
                path.move(to: CGPoint(x: 0, y: h / 3))
                path.addLine(to: CGPoint(x: w, y: h / 3))
                path.move(to: CGPoint(x: 0, y: h * 2 / 3))
                path.addLine(to: CGPoint(x: w, y: h * 2 / 3))
            }
            .stroke(Color.white.opacity(0.28), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }
}

struct SubjectBracketOverlayView: View {
    let box: NormalizedRect
    let label: String
    let detected: Bool
    let subtle: Bool

    var body: some View {
        GeometryReader { geo in
            if detected {
                let rect = box.toCGRect(in: geo.size)
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.yellow.opacity(subtle ? 0.35 : 0.8), lineWidth: 1.5)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.yellow.opacity(0.03)))

                    if !subtle {
                        Text(label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Color.yellow.opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
                            .offset(y: -26)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .animation(.easeOut(duration: 0.16), value: box)
            }
        }
        .allowsHitTesting(false)
    }
}

struct AnalyzingScanOverlay: View {
    @State private var offset: CGFloat = -1

    var body: some View {
        GeometryReader { geo in
            LinearGradient(
                colors: [.clear, Color.yellow.opacity(0.24), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: geo.size.height * 0.45)
            .offset(y: offset * geo.size.height)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: false)) {
                    offset = 1.2
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct TopGuidancePillView: View {
    let photographer: PhotographerId
    let planTitle: String?
    let text: String
    let isAnalyzing: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(photographer.avatarAssetName)
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay(
                    Circle().stroke(isAnalyzing ? Color.yellow : Color.white.opacity(0.25), lineWidth: isAnalyzing ? 2 : 1)
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(photographer.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                    if let planTitle {
                        Text(planTitle)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.yellow)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                Text(text)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }
}

struct DistanceGuidanceCardView: View {
    let photographer: PhotographerId
    let tracking: SubjectTrackingState
    let steadyProgress: Double
    let onForceAnalyze: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Image(photographer.avatarAssetName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())

                    if tracking.distanceStatus == .ideal {
                        Circle()
                            .trim(from: 0, to: steadyProgress)
                            .stroke(Color.green, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 46, height: 46)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(photographer.name) · \(photographer.role)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                        Spacer()
                        if tracking.distanceStatus == .ideal {
                            Label("距离合适", systemImage: "checkmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.green.opacity(0.18), in: Capsule())
                        }
                    }

                    Text(headline)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)

                    Text(subtext)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }

            Divider().overlay(Color.white.opacity(0.12))

            Button(action: onForceAnalyze) {
                Text(tracking.distanceStatus == .ideal ? "立即开始 AI 构图分析" : "无法后退，就这样构图")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tracking.distanceStatus == .ideal ? .black : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        tracking.distanceStatus == .ideal ? Color.white : Color.white.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 12)
                    )
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private var headline: String {
        switch tracking.distanceStatus {
        case .searching: return "正在寻找拍摄主体…"
        case .tooClose: return "再退一点"
        case .tooFar: return "稍微靠近一点"
        case .ideal: return "距离合适，保持一下"
        }
    }

    private var subtext: String {
        let d = String(format: "%.1f", tracking.estimatedDistanceM)
        let depthTag = tracking.usedHardwareDepth ? " (LiDAR)" : ""
        switch tracking.distanceStatus {
        case .searching: return "请将主体置于画面中央，自动测距中"
        case .tooClose: return "约 \(d) 米\(depthTag)，给主体周围多留些空间，我能提供更多拍法"
        case .tooFar: return "约 \(d) 米\(depthTag)，走近半步细节更有表现力"
        case .ideal: return "约 \(d) 米\(depthTag) · 稳住机身即将启动 DeepSeek 构图分析"
        }
    }
}

/// 60fps CoreMotion Dual-Ring Alignment Overlay
struct DualRingOverlayView: View {
    let motion: MotionGuidanceEngine
    let pitchHint: String?

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let live = CGPoint(
                x: min(max(geo.size.width * (0.5 + motion.remainingX * 0.85), 36), geo.size.width - 36),
                y: min(max(geo.size.height * (0.5 + motion.remainingY * 0.85), 48), geo.size.height - 48)
            )
            let ringSize: CGFloat = 52
            let dist = hypot(live.x - center.x, live.y - center.y)

            ZStack {
                RuleOfThirdsGridOverlay().opacity(0.6)

                if dist > ringSize * 1.05 {
                    Path { p in
                        p.move(to: center)
                        p.addLine(to: live)
                    }
                    .stroke(Color.white.opacity(0.82), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 6]))
                }

                // Target fixed ring at center
                ZStack {
                    Circle()
                        .trim(from: 0, to: motion.progress)
                        .stroke(
                            motion.isAligned ? Color.yellow : Color.white.opacity(0.35),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: ringSize + 10, height: ringSize + 10)

                    Circle()
                        .fill(motion.isAligned ? Color.white.opacity(0.24) : Color.black.opacity(0.22))
                        .frame(width: ringSize, height: ringSize)
                        .overlay(Circle().stroke(Color.white, lineWidth: motion.isAligned ? 2.5 : 1.8))

                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                }
                .position(center)

                // Moving gyroscope-tracked ring
                Circle()
                    .fill(Color.white.opacity(motion.isAligned ? 0.25 : 0.12))
                    .frame(width: ringSize, height: ringSize)
                    .overlay(Circle().stroke(Color.white, lineWidth: motion.isAligned ? 2.8 : 2.0))
                    .shadow(color: Color.white.opacity(0.5), radius: motion.isAligned ? 10 : 4)
                    .position(live)

                VStack(spacing: 8) {
                    Spacer()
                    if let pitchHint {
                        Text(pitchHint)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    Button {
                        motion.quickAlignForSimulator()
                    } label: {
                        Label("直接进入实时 AI 盯屏指导", systemImage: "sparkles")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.yellow)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .padding(.bottom, 54)
            }
        }
    }
}

/// Rainbow iridescent framing lock box (matching video Frame 00:07)
struct RainbowLockFrameView: View {
    let rect: NormalizedRect
    @State private var angle: Double = 0
    @State private var settled = false

    var body: some View {
        GeometryReader { geo in
            let safeTop = max(rect.y, 0.21)
            let safeBottom = min(rect.y + rect.h, 0.855)
            let safeRect = NormalizedRect(
                x: rect.x,
                y: safeTop,
                w: rect.w,
                h: max(0.26, safeBottom - safeTop)
            )
            let frame = safeRect.toCGRect(in: geo.size)
            let gradient = AngularGradient(
                colors: [.cyan, .indigo, .purple, .pink, .orange, .yellow, .mint, .cyan],
                center: .center,
                angle: .degrees(angle)
            )

            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(gradient, lineWidth: 2.8)
                .shadow(color: Color.pink.opacity(settled ? 0.15 : 0.55), radius: 10)
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .opacity(settled ? 0.36 : 1.0)
                .onAppear {
                    withAnimation(.linear(duration: 3.0).repeatForever(autoreverses: false)) {
                        angle = 360
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) {
                        withAnimation(.easeOut(duration: 0.7)) {
                            settled = true
                        }
                    }
                }
        }
        .allowsHitTesting(false)
    }
}

struct LiveVerificationOverlayView: View {
    let verification: LiveVerificationResult?
    let checking: Bool
    let continuousEnabled: Bool
    let showOkStamp: Bool
    let onToggleContinuous: () -> Void
    let onRefreshNow: () -> Void

    var body: some View {
        ZStack {
            if showOkStamp {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.green)
                    Text(verification?.headline ?? "构图到位 · OK！")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                    Text(verification.map { "\($0.score) 分 · 可以按下快门了" } ?? "可以按下快门了")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green.opacity(0.9))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .background(Color.green.opacity(0.22), in: RoundedRectangle(cornerRadius: 24))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.green.opacity(0.5), lineWidth: 1))
                .transition(.scale.combined(with: .opacity))
            }

            VStack {
                Spacer()
                HStack(spacing: 8) {
                    if checking {
                        ProgressView().scaleEffect(0.75)
                        Text("AI 实时复核当前画面…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.cyan)
                    } else if let v = verification {
                        Image(systemName: v.status == .ok ? "checkmark.circle.fill" : "sparkles")
                            .foregroundStyle(v.status == .ok ? .green : .yellow)
                            .font(.system(size: 12))
                        Text(v.status == .ok ? "构图 OK · \(v.score)分 · 可拍" : "\(v.score)分 · \(v.headline)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(v.status == .ok ? .green : .yellow)
                            .lineLimit(1)
                    } else {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.green)
                            .font(.system(size: 11, weight: .bold))
                        Text("已对齐 · 即将复核")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.green)
                    }

                    Button(continuousEnabled ? "实时监测" : "已暂停", action: onToggleContinuous)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(continuousEnabled ? .white : .white.opacity(0.45))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12), in: Capsule())

                    Button(action: onRefreshNow) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 24, height: 24)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .disabled(checking)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                .padding(.bottom, 54)
            }
        }
    }
}
