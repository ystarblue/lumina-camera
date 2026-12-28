import Foundation
import CoreGraphics
import Observation

enum PhotographerId: String, CaseIterable, Identifiable, Codable {
    case romy
    case nick

    var id: String { rawValue }

    var name: String {
        switch self {
        case .romy: return "Romy"
        case .nick: return "Nick"
        }
    }

    var role: String {
        switch self {
        case .romy: return "人像构图师"
        case .nick: return "风景与美食构图师"
        }
    }

    var modeLabel: String {
        switch self {
        case .romy: return "人像 · Romy"
        case .nick: return "风景美食 · Nick"
        }
    }

    var avatarAssetName: String {
        switch self {
        case .romy: return "romy"
        case .nick: return "nick"
        }
    }

    var defaultSubjectLabel: String {
        switch self {
        case .romy: return "拍照主体"
        case .nick: return "视觉焦点"
        }
    }

    var idealDistanceRange: ClosedRange<Double> {
        switch self {
        case .romy: return 1.8...3.0
        case .nick: return 0.5...2.2
        }
    }
}

enum GuidanceStage: Equatable {
    case standby
    case distanceCheck
    case analyzing
    case aligning
    case locked
}

enum DistanceStatus: Equatable {
    case searching
    case tooClose
    case tooFar
    case ideal
}

struct NormalizedRect: Codable, Equatable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    static let defaultCenter = NormalizedRect(x: 0.25, y: 0.2, w: 0.5, h: 0.6)

    func clamped() -> NormalizedRect {
        let cw = min(max(w, 0.15), 0.96)
        let ch = min(max(h, 0.15), 0.96)
        let cx = min(max(x, 0.02), 0.98 - cw)
        let cy = min(max(y, 0.02), 0.98 - ch)
        return NormalizedRect(x: cx, y: cy, w: cw, h: ch)
    }

    func toCGRect(in size: CGSize) -> CGRect {
        CGRect(
            x: x * size.width,
            y: y * size.height,
            width: w * size.width,
            height: h * size.height
        )
    }
}

struct CompositionPlan: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var tag: String
    var recommendedZoom: Double
    var targetRect: NormalizedRect
    var offsetX: Double
    var offsetY: Double
    var pitchHint: String?
    var photographerNote: String
    var voiceScript: String
    var colorMood: String?
}

struct DeepSeekAnalysisResult: Equatable {
    enum Source: Equatable {
        case deepSeek(model: String)
        case offlineFallback
    }

    var source: Source
    var latencyMs: Int
    var sceneSummary: String
    var subjectLabel: String
    var subjectBox: NormalizedRect
    var plans: [CompositionPlan]
}

struct SubjectTrackingState: Equatable {
    var detected: Bool = false
    var label: String = "拍照主体"
    var box: NormalizedRect = .defaultCenter
    var estimatedDistanceM: Double = 2.0
    var distanceStatus: DistanceStatus = .searching
    var steadiness: Double = 0.85
    var confidence: Double = 0.0
    var usedHardwareDepth: Bool = false
}

enum PhotoFrameStyle: String, CaseIterable, Identifiable, Codable {
    case darkGallery = "dark-gallery"
    case classicPolaroid = "classic-polaroid"
    case none = "none"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .darkGallery: return "暗黑画廊"
        case .classicPolaroid: return "复古拍立得"
        case .none: return "无边框"
        }
    }
}

struct CapturedShot: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let rawImageData: Data
    let framedImageData: Data
    let zoom: Double
    let photographer: PhotographerId
    let planTitle: String?
    let photographerNote: String?
}

enum LiveCheckStatus: String, Codable, Equatable {
    case ok
    case adjust
    case sceneChanged = "scene_changed"
}

struct LiveVerificationResult: Equatable {
    var status: LiveCheckStatus
    var score: Int
    var headline: String
    var tip: String
    var adjustX: Double
    var adjustY: Double
    var checkedAt: Date
}

@Observable
final class AppSettingsStore {
    var apiKey: String {
        didSet { KeychainStore.save(apiKey, forKey: "deepseek_api_key") }
    }
    var baseUrl: String {
        didSet { UserDefaults.standard.set(baseUrl, forKey: "lumina_base_url") }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "lumina_model") }
    }
    var autoZoom: Bool {
        didSet { UserDefaults.standard.set(autoZoom, forKey: "lumina_auto_zoom") }
    }
    var voiceGuidance: Bool {
        didSet { UserDefaults.standard.set(voiceGuidance, forKey: "lumina_voice") }
    }
    var showGrid: Bool {
        didSet { UserDefaults.standard.set(showGrid, forKey: "lumina_grid") }
    }
    var continuousLiveCheck: Bool {
        didSet { UserDefaults.standard.set(continuousLiveCheck, forKey: "lumina_live_check") }
    }
    var liveCheckIntervalSec: Int {
        didSet { UserDefaults.standard.set(liveCheckIntervalSec, forKey: "lumina_live_interval") }
    }
    var watermarkFrame: Bool {
        didSet { UserDefaults.standard.set(watermarkFrame, forKey: "lumina_watermark") }
    }
    var frameStyle: PhotoFrameStyle {
        didSet { UserDefaults.standard.set(frameStyle.rawValue, forKey: "lumina_frame_style") }
    }
    var watermarkSignature: String {
        didSet { UserDefaults.standard.set(watermarkSignature, forKey: "lumina_signature") }
    }

    init() {
        let ud = UserDefaults.standard
        self.apiKey = KeychainStore.load(forKey: "deepseek_api_key") ?? ""
        self.baseUrl = ud.string(forKey: "lumina_base_url") ?? "https://api.deepseek.com/v1"
        self.model = ud.string(forKey: "lumina_model") ?? "deepseek-flash"
        self.autoZoom = ud.object(forKey: "lumina_auto_zoom") as? Bool ?? true
        self.voiceGuidance = ud.object(forKey: "lumina_voice") as? Bool ?? true
        self.showGrid = ud.object(forKey: "lumina_grid") as? Bool ?? false
        self.continuousLiveCheck = ud.object(forKey: "lumina_live_check") as? Bool ?? true
        let savedInterval = ud.integer(forKey: "lumina_live_interval")
        self.liveCheckIntervalSec = [3, 5, 8].contains(savedInterval) ? savedInterval : 5
        self.watermarkFrame = ud.object(forKey: "lumina_watermark") as? Bool ?? true
        self.frameStyle = PhotoFrameStyle(rawValue: ud.string(forKey: "lumina_frame_style") ?? "") ?? .darkGallery
        self.watermarkSignature = ud.string(forKey: "lumina_signature") ?? "Lumina"
    }
}
