import Foundation
import CoreGraphics
import Observation

enum FilmFilterId: String, CaseIterable, Identifiable, Codable {
    case original = "original"
    case cleanGray = "clean-gray"
    case classicChrome = "classic-chrome"
    case warmFilm = "warm-film"
    case airySoft = "airy-soft"
    case noirCinema = "noir-cinema"
    case tealAmber = "teal-amber"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .original: return "原图"
        case .cleanGray: return "极简冷灰"
        case .classicChrome: return "富士胶片"
        case .warmFilm: return "日落暖棕"
        case .airySoft: return "清透日系"
        case .noirCinema: return "黑金电影"
        case .tealAmber: return "青橙夜色"
        }
    }

    var englishName: String {
        switch self {
        case .original: return "Original"
        case .cleanGray: return "Clean Gray"
        case .classicChrome: return "Classic NC"
        case .warmFilm: return "Warm Film"
        case .airySoft: return "Airy Soft"
        case .noirCinema: return "Noir B&W"
        case .tealAmber: return "Teal & Amber"
        }
    }

    var subtitle: String {
        switch self {
        case .original: return "纯净直出，还原原生光影色彩"
        case .cleanGray: return "低饱和杂志高级灰，咖啡馆与极简人像绝配"
        case .classicChrome: return "克制暖高光与柔和暗部，经典胶片层次感"
        case .warmFilm: return "焦糖黄金时刻暖调，柔和复古人像氛围"
        case .airySoft: return "通透提亮肤色，清新干净的氧气日系感"
        case .noirCinema: return "深邃高对比黑白纪实，极具情绪张力"
        case .tealAmber: return "电影级冷暖撞色，适合夜景与室内暖灯"
        }
    }

    static func fromMood(_ mood: String?) -> FilmFilterId {
        guard let m = mood?.lowercased() else { return .cleanGray }
        if m.contains("noir") || m.contains("bw") || m.contains("mono") { return .noirCinema }
        if m.contains("warm") || m.contains("sunset") { return .warmFilm }
        if m.contains("chrome") || m.contains("fuji") || m.contains("film") { return .classicChrome }
        if m.contains("airy") || m.contains("soft") || m.contains("fresh") { return .airySoft }
        if m.contains("teal") || m.contains("night") { return .tealAmber }
        if m.contains("gray") || m.contains("clean") || m.contains("minimal") { return .cleanGray }
        return .classicChrome
    }
}

enum PoseSilhouetteType: String, Codable, Equatable {
    case seatedChin = "seated-chin"
    case standingSide = "standing-side"
    case lookBack = "look-back"
    case leanWall = "lean-wall"
    case tableInteract = "table-interact"
}

struct PoseSuggestion: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var moodTag: String
    var handCue: String
    var gazeCue: String
    var bodyCue: String
    var voiceCallout: String
    var silhouette: PoseSilhouetteType
}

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
    var recommendedFilter: FilmFilterId?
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
    var poses: [PoseSuggestion]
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
