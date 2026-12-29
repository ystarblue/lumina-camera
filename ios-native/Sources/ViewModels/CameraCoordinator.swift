import AVFoundation
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class CameraCoordinator {
    let settings = AppSettingsStore()
    let cameraEngine = CameraEngine()
    let motionEngine = MotionGuidanceEngine()
    let voiceCoach = VoiceCoachService()

    private let visionEngine = VisionTrackingEngine()
    private let deepSeekService = DeepSeekVisionService()

    var photographer: PhotographerId = .romy {
        didSet {
            poses = DeepSeekVisionService.offlinePoseSuggestions(for: photographer)
            activePoseIndex = 0
        }
    }
    var stage: GuidanceStage = .standby
    var zoom: Double = 1.0
    var tracking = SubjectTrackingState()
    var steadyProgress: Double = 0
    var analysis: DeepSeekAnalysisResult?
    var activePlanIndex: Int = 0
    var liveVerification: LiveVerificationResult?
    var liveChecking = false
    var liveRound = 0
    var showOkStamp = false
    var errorMessage: String?
    var planToastText: String?
    var shutterFlash = false
    var photos: [CapturedShot] = []
    var cameraPermission: AVAuthorizationStatus = .notDetermined

    // Film Filter & AI Pose Coach state
    var activeFilter: FilmFilterId = .original
    var filterIntensity: Double = 0.78
    var aiRecommendedFilter: FilmFilterId?
    var poses: [PoseSuggestion] = DeepSeekVisionService.offlinePoseSuggestions(for: .romy)
    var activePoseIndex: Int = 0
    var posesLoading = false
    var showPoseSilhouette = false

    var activePose: PoseSuggestion? {
        guard poses.indices.contains(activePoseIndex) else { return nil }
        return poses[activePoseIndex]
    }

    private var steadyStartDate: Date?
    private var liveLoopTask: Task<Void, Never>?
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let notifyHaptic = UINotificationFeedbackGenerator()

    var activePlan: CompositionPlan? {
        guard let plans = analysis?.plans, plans.indices.contains(activePlanIndex) else { return nil }
        return plans[activePlanIndex]
    }

    init() {
        cameraEngine.onPermissionStatus = { [weak self] status in
            Task { @MainActor in
                self?.cameraPermission = status
            }
        }

        cameraEngine.onVideoFrame = { [weak self] buffer, depthM in
            guard let self else { return }
            Task { @MainActor in
                guard self.stage != .analyzing else { return }
                if let next = self.visionEngine.process(
                    pixelBuffer: buffer,
                    hardwareDepthMeters: depthM,
                    photographer: self.photographer,
                    currentZoom: self.zoom
                ) {
                    self.tracking = next
                    self.evaluateAutoStartIfNeeded(next)
                }
            }
        }
    }

    func startSession() {
        cameraEngine.configureAndStart()
    }

    func stopSession() {
        motionEngine.stop()
        voiceCoach.stop()
        cameraEngine.stop()
    }

    func setZoom(_ value: Double) {
        lightHaptic.impactOccurred()
        zoom = value
        cameraEngine.setSmoothZoom(value, animated: true)
    }

    func startCompositionMode() {
        lightHaptic.impactOccurred()
        errorMessage = nil
        analysis = nil
        activePlanIndex = 0
        steadyStartDate = nil
        steadyProgress = 0
        stage = .distanceCheck

        if tracking.distanceStatus == .tooClose {
            voiceCoach.speak("再退一点，给主体周围多留些空间", enabled: settings.voiceGuidance, force: true)
        }
    }

    func exitCompositionMode() {
        lightHaptic.impactOccurred()
        liveLoopTask?.cancel()
        liveLoopTask = nil
        motionEngine.stop()
        voiceCoach.stop()
        stage = .standby
        analysis = nil
        liveVerification = nil
        showOkStamp = false
        errorMessage = nil
        steadyStartDate = nil
        steadyProgress = 0
    }

    func startDeepSeekAnalysis() {
        guard stage != .analyzing else { return }
        errorMessage = nil
        stage = .analyzing
        steadyStartDate = nil
        steadyProgress = 0

        let prompt = photographer == .romy
            ? "正在进行人像构图分析，请稳住手机，不要移动"
            : "正在进行场景光影分析，请稳住手机，不要移动"
        voiceCoach.speak(prompt, enabled: settings.voiceGuidance, force: true)

        Task {
            do {
                guard let frameImage = cameraEngine.snapshotCurrentFrame() else {
                    throw DeepSeekVisionError.imageEncodingFailed
                }
                let result = try await deepSeekService.analyzeFrame(
                    image: frameImage,
                    photographer: photographer,
                    settings: settings,
                    currentSubjectBox: tracking.box,
                    currentZoom: zoom,
                    estimatedDistanceM: tracking.estimatedDistanceM
                )
                analysis = result
                activePlanIndex = 0
                if !result.poses.isEmpty {
                    poses = result.poses
                    activePoseIndex = 0
                }
                if let recFilter = result.plans.first?.recommendedFilter {
                    aiRecommendedFilter = recFilter
                    if activeFilter == .original {
                        activeFilter = recFilter
                        filterIntensity = 0.72
                    }
                }
                beginAlignment(forIndex: 0)

                planToastText = "\(photographer.name) 的 \(result.plans.count) 种拍法"
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                planToastText = nil
            } catch {
                errorMessage = error.localizedDescription
                stage = .distanceCheck
            }
        }
    }

    func selectPlan(index: Int) {
        guard let plans = analysis?.plans, plans.indices.contains(index) else { return }
        lightHaptic.impactOccurred()
        activePlanIndex = index
        if let rec = plans[index].recommendedFilter {
            aiRecommendedFilter = rec
        }
        beginAlignment(forIndex: index)
        voiceCoach.speak("已切换到\(plans[index].title)，移动手机让两个圆环重合", enabled: settings.voiceGuidance, force: true)
    }

    func refreshPoses() {
        guard !posesLoading else { return }
        posesLoading = true
        lightHaptic.impactOccurred()
        Task {
            defer { posesLoading = false }
            do {
                guard let frameImage = cameraEngine.snapshotCurrentFrame() else {
                    poses = DeepSeekVisionService.offlinePoseSuggestions(for: photographer, offset: poses.count + 1)
                    activePoseIndex = 0
                    return
                }
                let result = try await deepSeekService.generatePoseSuggestions(
                    image: frameImage,
                    photographer: photographer,
                    settings: settings,
                    previousTitles: poses.map(\.title)
                )
                poses = result.poses
                activePoseIndex = 0
                if let rec = result.recommendedFilter {
                    aiRecommendedFilter = rec
                }
            } catch {
                errorMessage = "姿势建议刷新失败：\(error.localizedDescription)"
            }
        }
    }

    func speakPoseCallout(_ pose: PoseSuggestion) {
        lightHaptic.impactOccurred()
        voiceCoach.speak(pose.voiceCallout, enabled: true, force: true)
    }

    func capturePhoto() {
        shutterFlash = true
        lightHaptic.impactOccurred(intensity: 0.9)
        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            shutterFlash = false
        }

        Task {
            do {
                let rawCaptured = try await cameraEngine.captureHighResPhoto()
                let filteredImage = FilmFilterEngine.apply(
                    filter: activeFilter,
                    intensity: filterIntensity,
                    to: rawCaptured
                )
                let framedImage = PhotoFrameRenderer.render(
                    image: filteredImage,
                    style: settings.frameStyle,
                    enabled: settings.watermarkFrame,
                    signature: settings.watermarkSignature,
                    zoom: zoom,
                    planTitle: activePlan?.title,
                    photographerName: photographer.name
                )
                guard let rawData = filteredImage.jpegData(compressionQuality: 0.95),
                      let framedData = framedImage.jpegData(compressionQuality: 0.95) else { return }

                let shot = CapturedShot(
                    rawImageData: rawData,
                    framedImageData: framedData,
                    zoom: zoom,
                    photographer: photographer,
                    planTitle: activePlan?.title,
                    photographerNote: activePlan?.photographerNote
                )
                photos.insert(shot, at: 0)
                _ = await cameraEngine.saveToApplePhotos(settings.watermarkFrame ? framedData : rawData)
            } catch {
                errorMessage = "拍摄失败：\(error.localizedDescription)"
            }
        }
    }

    func testConnection() async -> (ok: Bool, message: String) {
        await deepSeekService.testConnection(settings: settings)
    }

    // MARK: - Private

    private func evaluateAutoStartIfNeeded(_ next: SubjectTrackingState) {
        guard stage == .distanceCheck else { return }
        if next.distanceStatus == .ideal && next.steadiness >= 0.58 {
            if steadyStartDate == nil {
                steadyStartDate = Date()
                voiceCoach.speak("距离合适，保持一下", enabled: settings.voiceGuidance)
            }
            if let start = steadyStartDate {
                let pct = min(1.0, Date().timeIntervalSince(start) / 1.15)
                steadyProgress = pct
                if pct >= 1.0 {
                    steadyStartDate = nil
                    startDeepSeekAnalysis()
                }
            }
        } else {
            steadyStartDate = nil
            steadyProgress = 0
        }
    }

    func runLiveVerificationNow() {
        guard !liveChecking, let frameImage = cameraEngine.snapshotCurrentFrame() else { return }
        liveChecking = true
        Task {
            defer { liveChecking = false }
            do {
                let prevTuple = liveVerification.map { ($0.headline, $0.score, liveRound) }
                let res = try await deepSeekService.evaluateLiveFraming(
                    image: frameImage,
                    photographer: photographer,
                    settings: settings,
                    activePlan: activePlan,
                    currentZoom: zoom,
                    subjectBox: tracking.box,
                    previousFeedback: prevTuple
                )
                if res.status == .sceneChanged {
                    liveVerification = res
                    voiceCoach.speak("检测到新画面，正在为你重新构图", enabled: settings.voiceGuidance, force: true)
                    startDeepSeekAnalysis()
                    return
                }
                let prevHeadline = liveVerification?.headline
                let wasOk = liveVerification?.status == .ok
                liveRound += 1
                liveVerification = res
                if res.status == .ok && !wasOk {
                    notifyHaptic.notificationOccurred(.success)
                    flashOkStamp()
                    voiceCoach.speak("\(res.headline)，可以按下快门了", enabled: settings.voiceGuidance, force: true)
                } else if res.status == .adjust && res.headline != prevHeadline {
                    voiceCoach.speak(res.headline, enabled: settings.voiceGuidance)
                }
            } catch {
                // Keep silent during background periodic checks
            }
        }
    }

    private func flashOkStamp() {
        showOkStamp = true
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            showOkStamp = false
        }
    }

    private func startContinuousLiveLoop() {
        liveLoopTask?.cancel()
        liveLoopTask = Task { [weak self] in
            // First check right after zoom settles
            try? await Task.sleep(nanoseconds: 850_000_000)
            guard let self, !Task.isCancelled, self.stage == .locked else { return }
            self.runLiveVerificationNow()

            while !Task.isCancelled && self.stage == .locked {
                let sec = max(3, self.settings.liveCheckIntervalSec)
                try? await Task.sleep(nanoseconds: UInt64(sec) * 1_000_000_000)
                guard !Task.isCancelled, self.stage == .locked else { break }
                if self.settings.continuousLiveCheck && self.tracking.steadiness >= 0.45 {
                    self.runLiveVerificationNow()
                }
            }
        }
    }

    private func beginAlignment(forIndex idx: Int) {
        guard let plan = analysis?.plans[idx] else { return }
        liveLoopTask?.cancel()
        liveVerification = nil
        showOkStamp = false
        stage = .aligning
        voiceCoach.speak("分析完成，慢慢移动手机，让两个圆环重合", enabled: settings.voiceGuidance)
        motionEngine.startGuiding(targetOffsetX: plan.offsetX, targetOffsetY: plan.offsetY) { [weak self] in
            guard let self else { return }
            self.stage = .locked
            self.flashOkStamp()
            if self.settings.autoZoom {
                self.setZoom(plan.recommendedZoom)
            }
            self.voiceCoach.speak("机位已对齐，正在复核当前画面", enabled: self.settings.voiceGuidance, force: true)
            self.startContinuousLiveLoop()
        }
    }
}
