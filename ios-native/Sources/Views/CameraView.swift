import AVFoundation
import SwiftUI

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    var onTapPoint: (CGPoint) -> Void

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onTapPoint = onTapPoint
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.previewLayer.session = session
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onTapPoint: ((CGPoint) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            addGestureRecognizer(tap)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            let loc = gesture.location(in: self)
            let devicePt = previewLayer.captureDevicePointConverted(fromLayerPoint: loc)
            onTapPoint?(devicePt)
        }
    }
}

struct CameraView: View {
    enum ActiveDrawer {
        case none
        case filter
        case pose
    }

    @State private var coordinator = CameraCoordinator()
    @State private var showSettings = false
    @State private var showPlanPicker = false
    @State private var showGallery = false
    @State private var activeDrawer: ActiveDrawer = .none

    private let zoomPresets: [Double] = [0.5, 1.0, 1.5, 2.0, 4.0]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                viewfinderSection
                bottomDeck
            }
            .padding(.bottom, 8)
        }
        .onAppear { coordinator.startSession() }
        .onDisappear { coordinator.stopSession() }
        .sheet(isPresented: $showSettings) {
            SettingsSheetView(coordinator: coordinator)
        }
        .sheet(isPresented: $showPlanPicker) {
            if let analysis = coordinator.analysis {
                PlanPickerSheetView(
                    coordinator: coordinator,
                    analysis: analysis,
                    onOpenSettings: {
                        showPlanPicker = false
                        showSettings = true
                    }
                )
                .presentationDetents([.medium, .large])
            }
        }
        .fullScreenCover(isPresented: $showGallery) {
            PhotoGallerySheetView(coordinator: coordinator)
        }
    }

    // MARK: - Top Control Chrome

    private var topBar: some View {
        HStack {
            HStack(spacing: 8) {
                circleIconButton(
                    systemName: coordinator.settings.voiceGuidance ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    active: coordinator.settings.voiceGuidance
                ) {
                    coordinator.settings.voiceGuidance.toggle()
                    if !coordinator.settings.voiceGuidance {
                        coordinator.voiceCoach.stop()
                    }
                }

                circleIconButton(
                    systemName: "grid",
                    active: coordinator.settings.showGrid,
                    accent: .yellow
                ) {
                    coordinator.settings.showGrid.toggle()
                }
            }

            Spacer()

            Button {
                showSettings = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(coordinator.settings.apiKey.isEmpty ? Color.orange : Color.green)
                        .frame(width: 6, height: 6)
                    Text(coordinator.settings.apiKey.isEmpty ? "DeepSeek 未配置 · 离线体验" : coordinator.settings.model)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
            }

            Spacer()

            circleIconButton(systemName: "gearshape.fill", active: true) {
                showSettings = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    // MARK: - 3:4 Camera Viewfinder

    private var viewfinderSection: some View {
        GeometryReader { geo in
            let previewParams = FilmFilterEngine.previewParams(
                for: coordinator.activeFilter,
                intensity: coordinator.filterIntensity
            )
            ZStack {
                CameraPreviewRepresentable(session: coordinator.cameraEngine.session) { pt in
                    coordinator.cameraEngine.focus(at: pt)
                }
                .saturation(previewParams.saturation)
                .contrast(previewParams.contrast)
                .brightness(previewParams.brightness)

                FilmFilterLiveOverlayView(
                    filter: coordinator.activeFilter,
                    intensity: coordinator.filterIntensity
                )

                if coordinator.showPoseSilhouette, let pose = coordinator.activePose {
                    PoseSilhouetteOverlayView(type: pose.silhouette, title: pose.title)
                }

                if coordinator.settings.showGrid && coordinator.stage != .aligning {
                    RuleOfThirdsGridOverlay()
                }

                if coordinator.stage == .standby || coordinator.stage == .distanceCheck {
                    SubjectBracketOverlayView(
                        box: coordinator.tracking.box,
                        label: coordinator.tracking.label,
                        detected: coordinator.tracking.detected,
                        subtle: coordinator.stage == .standby
                    )
                }

                if coordinator.stage == .analyzing {
                    AnalyzingScanOverlay()
                }

                if coordinator.stage == .aligning, let plan = coordinator.activePlan {
                    DualRingOverlayView(
                        motion: coordinator.motionEngine,
                        pitchHint: plan.pitchHint
                    )
                }

                if coordinator.stage == .locked, let plan = coordinator.activePlan {
                    RainbowLockFrameView(rect: plan.targetRect)
                        .id("\(plan.id)-\(coordinator.activePlanIndex)")

                    if activeDrawer == .none {
                        LiveVerificationOverlayView(
                            verification: coordinator.liveVerification,
                            checking: coordinator.liveChecking,
                            continuousEnabled: coordinator.settings.continuousLiveCheck,
                            showOkStamp: coordinator.showOkStamp,
                            onToggleContinuous: { coordinator.settings.continuousLiveCheck.toggle() },
                            onRefreshNow: { coordinator.runLiveVerificationNow() }
                        )
                    }
                }

                // Top floating Romy / Nick prompt pill
                if let bannerText = topBannerText {
                    VStack {
                        TopGuidancePillView(
                            photographer: coordinator.photographer,
                            planTitle: coordinator.stage == .locked ? coordinator.activePlan?.title : nil,
                            text: bannerText,
                            isAnalyzing: coordinator.stage == .analyzing
                        )
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                        Spacer()
                    }
                }

                // Error toast
                if let err = coordinator.errorMessage {
                    VStack {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.white)
                            Spacer()
                            Button("关闭") { coordinator.errorMessage = nil }
                                .font(.caption.bold())
                                .foregroundStyle(.yellow)
                        }
                        .padding(12)
                        .background(Color.red.opacity(0.32), in: RoundedRectangle(cornerRadius: 16))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .padding(12)
                        Spacer()
                    }
                }

                // Distance check card
                if coordinator.stage == .distanceCheck && activeDrawer == .none {
                    VStack {
                        Spacer()
                        DistanceGuidanceCardView(
                            photographer: coordinator.photographer,
                            tracking: coordinator.tracking,
                            steadyProgress: coordinator.steadyProgress,
                            onForceAnalyze: { coordinator.startDeepSeekAnalysis() }
                        )
                        .padding(.horizontal, 14)
                        .padding(.bottom, 54)
                    }
                }

                // Floating Film Filter / AI Pose Coach Drawers
                if activeDrawer == .filter {
                    VStack {
                        Spacer()
                        FilterStripDrawerView(coordinator: coordinator) {
                            activeDrawer = .none
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 54)
                    }
                } else if activeDrawer == .pose {
                    VStack {
                        Spacer()
                        PoseCoachDrawerView(coordinator: coordinator) {
                            activeDrawer = .none
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 54)
                    }
                }

                // Celebratory plan count toast
                if let toast = coordinator.planToastText {
                    VStack {
                        Spacer()
                        VStack(spacing: 2) {
                            Text(toast)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("可以逐个试拍，多拍几种更容易出片")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .padding(.bottom, 70)
                    }
                }

                // Zoom pill bar (.5  1x  1.5x  2  4)
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(zoomPresets, id: \.self) { z in
                            let isActive = abs(coordinator.zoom - z) < 0.05
                            Button {
                                coordinator.setZoom(z)
                            } label: {
                                Text(z == 0.5 ? ".5" : (isActive ? "\(formatZoom(z))x" : formatZoom(z)))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isActive ? .yellow : .white.opacity(0.75))
                                    .frame(minWidth: 30, minHeight: 28)
                                    .background(
                                        Circle()
                                            .fill(isActive ? Color.yellow.opacity(0.2) : .clear)
                                    )
                                    .overlay(
                                        Circle()
                                            .stroke(isActive ? Color.yellow.opacity(0.55) : .clear, lineWidth: 1)
                                    )
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.48), in: Capsule())
                    .padding(.bottom, 12)
                }

                if coordinator.shutterFlash {
                    Color.white.opacity(0.85)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: min(geo.size.height, geo.size.width * 4 / 3))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Bottom Camera Deck

    private var bottomDeck: some View {
        VStack(spacing: 14) {
            // Contextual pill row: [滤镜] [Center Mode / Plans] [姿势]
            HStack(spacing: 8) {
                Button {
                    activeDrawer = (activeDrawer == .filter) ? .none : .filter
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.filters")
                            .font(.system(size: 11.5))
                        Text(coordinator.activeFilter == .original ? "滤镜" : coordinator.activeFilter.name)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(activeDrawer == .filter || coordinator.activeFilter != .original ? .yellow : .white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        activeDrawer == .filter || coordinator.activeFilter != .original
                            ? Color.yellow.opacity(0.16)
                            : Color.white.opacity(0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(
                            activeDrawer == .filter || coordinator.activeFilter != .original
                                ? Color.yellow.opacity(0.5)
                                : Color.white.opacity(0.14),
                            lineWidth: 1
                        )
                    )
                }

                Spacer(minLength: 0)

                Group {
                    if coordinator.stage != .standby, let analysis = coordinator.analysis {
                        Button {
                            showPlanPicker = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(.yellow)
                                Text("构图方案")
                                Text("\(coordinator.activePlanIndex + 1)/\(analysis.plans.count)")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.white.opacity(0.15), in: Capsule())
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule())
                        }
                    } else if coordinator.stage == .standby {
                        HStack(spacing: 3) {
                            ForEach(PhotographerId.allCases) { pid in
                                let selected = coordinator.photographer == pid
                                Button {
                                    coordinator.photographer = pid
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(pid.avatarAssetName)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 16, height: 16)
                                            .clipShape(Circle())
                                        Text(pid.name)
                                            .font(.system(size: 11.5, weight: .medium))
                                    }
                                    .foregroundStyle(selected ? .black : .white.opacity(0.72))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(selected ? Color.white : Color.clear, in: Capsule())
                                }
                            }
                        }
                        .padding(3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    } else {
                        Text(coordinator.stage == .analyzing ? "AI 解读场景中…" : "调整机位距离")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }

                Spacer(minLength: 0)

                Button {
                    activeDrawer = (activeDrawer == .pose) ? .none : .pose
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 11.5))
                        Text("姿势")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(activeDrawer == .pose || coordinator.showPoseSilhouette ? .yellow : .white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        activeDrawer == .pose || coordinator.showPoseSilhouette
                            ? Color.yellow.opacity(0.16)
                            : Color.white.opacity(0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(
                            activeDrawer == .pose || coordinator.showPoseSilhouette
                                ? Color.yellow.opacity(0.5)
                                : Color.white.opacity(0.14),
                            lineWidth: 1
                        )
                    )
                }
            }
            .padding(.horizontal, 16)

            // 3-Column Shutter Row
            HStack {
                // Gallery Thumbnail
                Button {
                    if !coordinator.photos.isEmpty { showGallery = true }
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        if let latest = coordinator.photos.first,
                           let uiImg = UIImage(data: latest.framedImageData) {
                            Image(uiImage: uiImg)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.white.opacity(0.08)
                            Image(systemName: "photo")
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    .frame(width: 50, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.22), lineWidth: 1))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Center Shutter
                Button {
                    coordinator.capturePhoto()
                } label: {
                    if coordinator.stage != .standby {
                        ZStack {
                            Circle()
                                .strokeBorder(
                                    coordinator.stage == .locked
                                        ? AnyShapeStyle(AngularGradient(colors: [.cyan, .purple, .pink, .orange, .yellow, .cyan], center: .center))
                                        : AnyShapeStyle(Color.white.opacity(0.85)),
                                    lineWidth: 3.5
                                )
                                .frame(width: 74, height: 74)
                            Image(coordinator.photographer.avatarAssetName)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 62, height: 62)
                                .clipShape(Circle())
                        }
                    } else {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.white, lineWidth: 3.5)
                                .frame(width: 72, height: 72)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 60, height: 60)
                        }
                    }
                }
                .disabled(coordinator.stage == .analyzing)

                // Right: Start / Exit AI Composition
                Group {
                    if coordinator.stage != .standby {
                        Button {
                            coordinator.exitCompositionMode()
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 16, weight: .semibold))
                                    .frame(width: 44, height: 44)
                                    .background(Color.white.opacity(0.12), in: Circle())
                                Text("退出构图")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(.white.opacity(0.85))
                        }
                    } else {
                        HStack(spacing: 10) {
                            Button {
                                coordinator.cameraEngine.switchCamera()
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath.camera")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .frame(width: 40, height: 40)
                                    .background(Color.white.opacity(0.1), in: Circle())
                            }

                            Button {
                                coordinator.startCompositionMode()
                            } label: {
                                VStack(spacing: 4) {
                                    ZStack {
                                        Circle()
                                            .strokeBorder(
                                                AngularGradient(colors: [.cyan, .purple, .pink, .yellow, .cyan], center: .center),
                                                lineWidth: 2.5
                                            )
                                            .frame(width: 48, height: 48)
                                        Image(coordinator.photographer.avatarAssetName)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 41, height: 41)
                                            .clipShape(Circle())
                                    }
                                    Text("AI 构图")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.yellow)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 22)
        }
    }

    private var topBannerText: String? {
        switch coordinator.stage {
        case .analyzing:
            return coordinator.photographer == .romy
                ? "正在进行人像构图分析，请稳住手机，不要移动"
                : "正在进行光影构图分析，请稳住手机，不要移动"
        case .aligning:
            return "慢慢移动手机，让两个圆环重合"
        case .locked:
            return coordinator.liveVerification?.tip ?? coordinator.activePlan?.photographerNote
        default:
            return nil
        }
    }

    private func circleIconButton(
        systemName: String,
        active: Bool,
        accent: Color = .white,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(active ? accent : .white.opacity(0.48))
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(active ? 0.12 : 0.05), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    private func formatZoom(_ z: Double) -> String {
        z.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(z)) : String(format: "%.1f", z)
    }
}
