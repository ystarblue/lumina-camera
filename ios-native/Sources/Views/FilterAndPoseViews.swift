import SwiftUI

struct FilmFilterLiveOverlayView: View {
    let filter: FilmFilterId
    let intensity: Double

    var body: some View {
        let params = FilmFilterEngine.previewParams(for: filter, intensity: intensity)
        ZStack {
            if params.tintOpacity > 0.005 {
                params.tintColor
                    .opacity(params.tintOpacity)
                    .blendMode(.softLight)
            }
            if params.vignetteOpacity > 0.005 {
                RadialGradient(
                    colors: [Color.clear, Color.black.opacity(params.vignetteOpacity)],
                    center: .center,
                    startRadius: 120,
                    endRadius: 340
                )
            }
        }
        .allowsHitTesting(false)
    }
}

struct FilterStripDrawerView: View {
    let coordinator: CameraCoordinator
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(coordinator.activeFilter.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(coordinator.activeFilter.englishName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.48))
                        if coordinator.aiRecommendedFilter == coordinator.activeFilter && coordinator.activeFilter != .original {
                            Label("AI 匹配", systemImage: "sparkles")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.yellow)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.yellow.opacity(0.18), in: Capsule())
                        }
                    }
                    Text(coordinator.activeFilter.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(FilmFilterId.allCases) { f in
                        let selected = coordinator.activeFilter == f
                        let isAiPick = coordinator.aiRecommendedFilter == f && f != .original
                        Button {
                            coordinator.activeFilter = f
                        } label: {
                            VStack(spacing: 5) {
                                ZStack(alignment: .topTrailing) {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: FilmFilterEngine.swatchColors(for: f),
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 44, height: 44)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .stroke(selected ? Color.yellow : Color.white.opacity(0.18), lineWidth: selected ? 2.2 : 1)
                                        )
                                    if isAiPick {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(.black)
                                            .frame(width: 15, height: 15)
                                            .background(Color.yellow, in: Circle())
                                            .offset(x: 4, y: -4)
                                    }
                                }
                                Text(f.name)
                                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .yellow : .white.opacity(0.75))
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if coordinator.activeFilter != .original {
                HStack(spacing: 10) {
                    Text("滤镜强度")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.62))
                    Slider(
                        value: Binding(
                            get: { coordinator.filterIntensity },
                            set: { coordinator.filterIntensity = $0 }
                        ),
                        in: 0.15...1.0
                    )
                    .tint(.yellow)
                    Text("\(Int(round(coordinator.filterIntensity * 100)))%")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.yellow)
                        .frame(width: 34, alignment: .trailing)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }
}

struct PoseCoachDrawerView: View {
    let coordinator: CameraCoordinator
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 8) {
                    Image(coordinator.photographer.avatarAssetName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 26, height: 26)
                        .clipShape(Circle())
                    Text(coordinator.photographer == .romy ? "AI 姿势指导" : "AI 摆拍与互动灵感")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Spacer()

                HStack(spacing: 6) {
                    ForEach(Array(coordinator.poses.enumerated()), id: \.element.id) { idx, _ in
                        let selected = idx == coordinator.activePoseIndex
                        Button {
                            coordinator.activePoseIndex = idx
                        } label: {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(selected ? .black : .white.opacity(0.75))
                                .frame(width: 24, height: 24)
                                .background(selected ? Color.yellow : Color.white.opacity(0.12), in: Circle())
                        }
                    }

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: 24, height: 24)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                }
            }

            if coordinator.posesLoading {
                HStack(spacing: 8) {
                    ProgressView().tint(.yellow)
                    Text("\(coordinator.photographer.name) 正在结合当前环境设计 3 组新姿势…")
                        .font(.system(size: 12))
                        .foregroundStyle(.yellow)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
            } else if let pose = coordinator.activePose {
                HStack(spacing: 8) {
                    Text(pose.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(pose.moodTag)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.yellow.opacity(0.18), in: Capsule())
                }

                VStack(alignment: .leading, spacing: 6) {
                    cueRow(label: "手部", color: .yellow, text: pose.handCue)
                    cueRow(label: "眼神", color: .cyan, text: pose.gazeCue)
                    cueRow(label: "姿态", color: .green, text: pose.bodyCue)
                }
                .padding(10)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 8) {
                    Button {
                        coordinator.speakPoseCallout(pose)
                    } label: {
                        Label("语音喊口令", systemImage: "speaker.wave.2.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 11))
                    }

                    Button {
                        coordinator.showPoseSilhouette.toggle()
                    } label: {
                        Label("参考轮廓", systemImage: coordinator.showPoseSilhouette ? "eye.fill" : "eye.slash")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(coordinator.showPoseSilhouette ? .yellow : .white.opacity(0.9))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(
                                coordinator.showPoseSilhouette ? Color.yellow.opacity(0.2) : Color.white.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 11)
                            )
                    }

                    Button {
                        coordinator.refreshPoses()
                    } label: {
                        Label("换一批", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                    }
                }
            }
        }
        .padding(13)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private func cueRow(label: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct PoseSilhouetteOverlayView: View {
    let type: PoseSilhouetteType
    let title: String

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .top) {
                Path { path in
                    switch type {
                    case .seatedChin:
                        path.addEllipse(in: CGRect(x: w * 0.45, y: h * 0.24, width: w * 0.17, height: h * 0.14))
                        path.move(to: CGPoint(x: w * 0.48, y: h * 0.38))
                        path.addQuadCurve(to: CGPoint(x: w * 0.33, y: h * 0.72), control: CGPoint(x: w * 0.34, y: h * 0.45))
                        path.move(to: CGPoint(x: w * 0.58, y: h * 0.38))
                        path.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.72), control: CGPoint(x: w * 0.72, y: h * 0.46))
                        path.move(to: CGPoint(x: w * 0.65, y: h * 0.50))
                        path.addLine(to: CGPoint(x: w * 0.57, y: h * 0.38))
                        path.move(to: CGPoint(x: w * 0.20, y: h * 0.72))
                        path.addQuadCurve(to: CGPoint(x: w * 0.80, y: h * 0.72), control: CGPoint(x: w * 0.50, y: h * 0.68))

                    case .lookBack:
                        path.addEllipse(in: CGRect(x: w * 0.42, y: h * 0.24, width: w * 0.17, height: h * 0.14))
                        path.move(to: CGPoint(x: w * 0.44, y: h * 0.38))
                        path.addQuadCurve(to: CGPoint(x: w * 0.36, y: h * 0.78), control: CGPoint(x: w * 0.32, y: h * 0.48))
                        path.move(to: CGPoint(x: w * 0.56, y: h * 0.38))
                        path.addQuadCurve(to: CGPoint(x: w * 0.66, y: h * 0.78), control: CGPoint(x: w * 0.70, y: h * 0.48))

                    case .leanWall:
                        path.move(to: CGPoint(x: w * 0.76, y: h * 0.14))
                        path.addLine(to: CGPoint(x: w * 0.76, y: h * 0.84))
                        path.addEllipse(in: CGRect(x: w * 0.48, y: h * 0.22, width: w * 0.16, height: h * 0.13))
                        path.move(to: CGPoint(x: w * 0.50, y: h * 0.35))
                        path.addQuadCurve(to: CGPoint(x: w * 0.36, y: h * 0.82), control: CGPoint(x: w * 0.38, y: h * 0.48))
                        path.move(to: CGPoint(x: w * 0.62, y: h * 0.35))
                        path.addQuadCurve(to: CGPoint(x: w * 0.64, y: h * 0.82), control: CGPoint(x: w * 0.74, y: h * 0.46))

                    case .standingSide:
                        path.addEllipse(in: CGRect(x: w * 0.43, y: h * 0.22, width: w * 0.16, height: h * 0.13))
                        path.move(to: CGPoint(x: w * 0.45, y: h * 0.35))
                        path.addQuadCurve(to: CGPoint(x: w * 0.35, y: h * 0.82), control: CGPoint(x: w * 0.38, y: h * 0.48))
                        path.move(to: CGPoint(x: w * 0.57, y: h * 0.35))
                        path.addQuadCurve(to: CGPoint(x: w * 0.67, y: h * 0.82), control: CGPoint(x: w * 0.64, y: h * 0.48))

                    case .tableInteract:
                        path.addEllipse(in: CGRect(x: w * 0.30, y: h * 0.48, width: w * 0.32, height: h * 0.12))
                        path.move(to: CGPoint(x: w * 0.30, y: h * 0.54))
                        path.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.54), control: CGPoint(x: w * 0.46, y: h * 0.74))
                        path.move(to: CGPoint(x: w * 0.88, y: h * 0.56))
                        path.addQuadCurve(to: CGPoint(x: w * 0.64, y: h * 0.58), control: CGPoint(x: w * 0.76, y: h * 0.54))
                    }
                }
                .stroke(Color.yellow.opacity(0.65), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6]))

                Text("姿态轮廓参考 · \(title)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .padding(.top, h * 0.18)
            }
        }
        .allowsHitTesting(false)
    }
}
