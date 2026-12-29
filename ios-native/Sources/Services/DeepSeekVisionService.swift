import Foundation
import UIKit

enum DeepSeekVisionError: LocalizedError {
    case invalidEndpoint
    case imageEncodingFailed
    case httpError(Int, String)
    case emptyResponse
    case malformedJSON

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "API 接口地址格式无效，请检查设置页"
        case .imageEncodingFailed:
            return "取景画面压缩失败，请重试"
        case .httpError(401, _):
            return "DeepSeek API Key 无效或已过期 (401)"
        case .httpError(402, _):
            return "DeepSeek 账户余额不足 (402)"
        case .httpError(429, _):
            return "请求频率触发限流 (429)，请稍候再试"
        case .httpError(let code, let msg):
            return "接口返回错误 (\(code))：\(msg)"
        case .emptyResponse:
            return "模型返回内容为空，请确认使用支持视觉的模型（如 deepseek-flash）"
        case .malformedJSON:
            return "AI 返回的构图结构解析失败，请点击重试"
        }
    }
}

actor DeepSeekVisionService {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    func analyzeFrame(
        image: UIImage,
        photographer: PhotographerId,
        settings: AppSettingsStore,
        currentSubjectBox: NormalizedRect,
        currentZoom: Double,
        estimatedDistanceM: Double
    ) async throws -> DeepSeekAnalysisResult {
        let start = CFAbsoluteTimeGetCurrent()
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if key.isEmpty {
            try? await Task.sleep(nanoseconds: 900_000_000)
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            return Self.offlineFallbackPlans(
                photographer: photographer,
                subjectBox: currentSubjectBox,
                latencyMs: ms
            )
        }

        guard let resized = Self.downscaleImage(image, maxDimension: 768),
              let jpegData = resized.jpegData(compressionQuality: 0.80) else {
            throw DeepSeekVisionError.imageEncodingFailed
        }

        let base64Url = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let endpointURL = try Self.makeCompletionsURL(from: settings.baseUrl)
        let modelName = settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "deepseek-flash"
            : settings.model.trimmingCharacters(in: .whitespacesAndNewlines)

        let userPrompt = photographer == .romy
            ? "当前镜头倍率 \(String(format: "%.1f", currentZoom))x，估算物距约 \(String(format: "%.1f", estimatedDistanceM)) 米。请以 Romy 视角分析这张画面，严格输出 3 套手机人像构图方案 JSON。"
            : "当前镜头倍率 \(String(format: "%.1f", currentZoom))x，估算物距约 \(String(format: "%.1f", estimatedDistanceM)) 米。请以 Nick 视角分析这张画面，严格输出 3 套手机风景/静物构图方案 JSON。"

        let isDeepSeek = modelName.lowercased().contains("deepseek") || settings.baseUrl.lowercased().contains("deepseek.com")
        var body: [String: Any] = [
            "model": modelName,
            "temperature": 0.35,
            "max_tokens": 4096,
            "messages": [
                ["role": "system", "content": Self.systemPrompt(for: photographer)],
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": userPrompt],
                        ["type": "image_url", "image_url": ["url": base64Url]],
                    ],
                ],
            ],
        ]
        if isDeepSeek {
            body["thinking"] = ["type": "disabled"]
        }

        var req = URLRequest(url: endpointURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: req)
        let latencyMs = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)

        guard let http = response as? HTTPURLResponse else {
            throw DeepSeekVisionError.emptyResponse
        }

        if !(200...299).contains(http.statusCode) {
            let errText = Self.extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            throw DeepSeekVisionError.httpError(http.statusCode, errText)
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            throw DeepSeekVisionError.emptyResponse
        }

        let resolvedModel = (root["model"] as? String) ?? modelName
        let jsonStr = Self.extractJSON(from: content)
        guard let jsonData = jsonStr.data(using: .utf8),
              let dto = try? JSONDecoder().decode(DeepSeekRawDTO.self, from: jsonData) else {
            throw DeepSeekVisionError.malformedJSON
        }

        let subjectBox = (dto.subjectBox ?? currentSubjectBox).clamped()
        let plans = dto.plans.prefix(3).enumerated().map { idx, item -> CompositionPlan in
            let rect = (item.targetRect ?? NormalizedRect(x: 0.14, y: 0.12, w: 0.72, h: 0.76)).clamped()
            let snappedZoom = Self.snapZoom(item.recommendedZoom ?? 1.5)
            let rawX = min(max(item.offsetX ?? -0.16, -0.38), 0.38)
            let rawY = min(max(item.offsetY ?? 0.08, -0.32), 0.32)
            let nonZeroX = abs(rawX) < 0.06 && abs(rawY) < 0.06 ? (idx % 2 == 0 ? -0.16 : 0.15) : rawX
            let nonZeroY = abs(rawX) < 0.06 && abs(rawY) < 0.06 ? 0.08 : rawY

            return CompositionPlan(
                id: item.id ?? "ds-\(idx + 1)",
                title: item.title ?? "构图方案 \(idx + 1)",
                tag: item.tag ?? "AI 黄金构图",
                recommendedZoom: snappedZoom,
                targetRect: rect,
                offsetX: nonZeroX,
                offsetY: nonZeroY,
                pitchHint: item.pitchHint,
                photographerNote: item.photographerNote ?? "主体落在黄金三分交点，画面呼吸感更强。",
                voiceScript: item.voiceScript ?? item.photographerNote ?? "慢慢移动手机，让两个圆环重合。",
                colorMood: item.colorMood,
                recommendedFilter: FilmFilterId.fromMood(item.colorMood)
            )
        }

        guard !plans.isEmpty else {
            return Self.offlineFallbackPlans(photographer: photographer, subjectBox: subjectBox, latencyMs: latencyMs)
        }

        let poses = Self.sanitizePoses(dto.poses, photographer: photographer)

        return DeepSeekAnalysisResult(
            source: .deepSeek(model: resolvedModel),
            latencyMs: latencyMs,
            sceneSummary: dto.sceneSummary ?? "场景构图分析完成",
            subjectLabel: dto.subjectLabel ?? photographer.defaultSubjectLabel,
            subjectBox: subjectBox,
            plans: plans,
            poses: poses
        )
    }

    func generatePoseSuggestions(
        image: UIImage,
        photographer: PhotographerId,
        settings: AppSettingsStore,
        previousTitles: [String] = []
    ) async throws -> (poses: [PoseSuggestion], recommendedFilter: FilmFilterId?) {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            try? await Task.sleep(nanoseconds: 450_000_000)
            return (
                Self.offlinePoseSuggestions(for: photographer, offset: previousTitles.count),
                photographer == .romy ? .cleanGray : .classicChrome
            )
        }

        guard let resized = Self.downscaleImage(image, maxDimension: 576),
              let jpegData = resized.jpegData(compressionQuality: 0.76) else {
            throw DeepSeekVisionError.imageEncodingFailed
        }

        let base64Url = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let endpointURL = try Self.makeCompletionsURL(from: settings.baseUrl)
        let modelName = settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "deepseek-flash"
            : settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDeepSeek = modelName.lowercased().contains("deepseek") || settings.baseUrl.lowercased().contains("deepseek.com")

        let avoid = previousTitles.isEmpty
            ? "结合画面环境道具、光线与穿着给出 3 个最出片的动作。"
            : "避开之前推荐过的（\(previousTitles.joined(separator: "、"))），给出 3 个全新动作！"

        let sys = photographer == .romy
            ? """
            你是人像摄影师 Romy，用自然接地气的口令帮普通人摆出松弛高级的姿势。
            严格仅输出合法 JSON：
            {"recommendedFilter":"clean-gray"|"classic-chrome"|"warm-film"|"airy-soft"|"noir-cinema"|"teal-amber","poses":[{"id":"p1","title":"托腮松弛侧望","moodTag":"松弛感 · 显脸小","handCue":"右手轻托下巴","gazeCue":"看镜头左上方","bodyCue":"侧转30度沉肩","voiceCallout":"右手轻轻托一下下巴，看左上方，放松！","silhouette":"seated-chin"|"standing-side"|"look-back"|"lean-wall"|"table-interact"}]}
            输出 3 套姿势，\(avoid)
            """
            : """
            你是生活方式静物摄影师 Nick，擅长摆盘与手部互动入镜指导。
            严格仅输出合法 JSON：
            {"recommendedFilter":"clean-gray"|"classic-chrome"|"warm-film"|"airy-soft"|"noir-cinema"|"teal-amber","poses":[{"id":"np1","title":"轻扶杯柄互动感","moodTag":"生活气息","handCue":"单手轻扶杯柄","gazeCue":"拉花朝向镜头","bodyCue":"斜角放置道具","voiceCallout":"手从侧面轻扶杯柄别遮拉花，停两秒！","silhouette":"table-interact"}]}
            输出 3 套摆拍灵感，\(avoid)
            """

        var body: [String: Any] = [
            "model": modelName,
            "temperature": 0.65,
            "max_tokens": 1400,
            "messages": [
                ["role": "system", "content": sys],
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": "请根据当前取景画面生成 3 套姿势建议与推荐滤镜 JSON。"],
                        ["type": "image_url", "image_url": ["url": base64Url]],
                    ],
                ],
            ],
        ]
        if isDeepSeek { body["thinking"] = ["type": "disabled"] }

        var req = URLRequest(url: endpointURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let jsonData = Self.extractJSON(from: content).data(using: .utf8),
              let dto = try? JSONDecoder().decode(PoseBatchDTO.self, from: jsonData) else {
            throw DeepSeekVisionError.malformedJSON
        }

        let poses = Self.sanitizePoses(dto.poses, photographer: photographer)
        let recFilter = dto.recommendedFilter.map { FilmFilterId.fromMood($0) }
        return (poses, recFilter)
    }

    func evaluateLiveFraming(
        image: UIImage,
        photographer: PhotographerId,
        settings: AppSettingsStore,
        activePlan: CompositionPlan?,
        currentZoom: Double,
        subjectBox: NormalizedRect,
        previousFeedback: (headline: String, score: Int, round: Int)? = nil
    ) async throws -> LiveVerificationResult {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            try? await Task.sleep(nanoseconds: 350_000_000)
            return LiveVerificationResult(
                status: .ok,
                score: 91,
                headline: "构图 OK，可以拍了！",
                tip: "主体与留白比例很舒服，现在按下快门最出片。",
                adjustX: 0,
                adjustY: 0,
                checkedAt: Date()
            )
        }

        guard let resized = Self.downscaleImage(image, maxDimension: 576),
              let jpegData = resized.jpegData(compressionQuality: 0.76) else {
            throw DeepSeekVisionError.imageEncodingFailed
        }

        let base64Url = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let endpointURL = try Self.makeCompletionsURL(from: settings.baseUrl)
        let modelName = settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "deepseek-flash"
            : settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDeepSeek = modelName.lowercased().contains("deepseek") || settings.baseUrl.lowercased().contains("deepseek.com")

        let roleName = photographer == .romy ? "人像摄影指导 Romy" : "风景静物摄影指导 Nick"
        let planText = activePlan.map { "参考拍法：「\($0.title)」" } ?? "实时自由构图"
        let prevText = previousFeedback.map {
            "【上一轮第\($0.round)次复核】刚提示过「\($0.headline)」(\($0.score)分)，用户已重新移动手机，切勿机械重复同一方向，若已自然好看请果断返回 ok。"
        } ?? "这是对齐后的首次实景复核。"
        let sys = """
        你是现场实时盯屏的\(roleName)。评估最新取景画面是否调整到位可直接拍摄。
        【光学方向法则——严禁说反】主体偏在画面左侧→手机镜头应向左移（使主体向右走）；主体偏在画面右侧→手机镜头应向右移；主体偏上→镜头上抬；主体偏下→镜头下压。
        仅返回一行合法 JSON：
        {"status":"ok"|"adjust"|"scene_changed","score":88,"headline":"构图 OK，可以拍了！","tip":"简短点评","adjustX":0,"adjustY":0}
        只要主体完整无尴尬裁切且自然耐看（居中/左三分/右三分均可），果断给 score>=82 且 status="ok"；仅明显失衡时给 "adjust"，headline 须同时说明现状+方向（如“主体太靠左，镜头微左移”）。
        """

        var body: [String: Any] = [
            "model": modelName,
            "temperature": 0.25,
            "max_tokens": 512,
            "messages": [
                ["role": "system", "content": sys],
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": "\(planText)。\(prevText) 当前倍率 \(String(format: "%.1fx", currentZoom))，请复核最新画面。"],
                        ["type": "image_url", "image_url": ["url": base64Url]],
                    ],
                ],
            ],
        ]
        if isDeepSeek { body["thinking"] = ["type": "disabled"] }

        var req = URLRequest(url: endpointURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let jsonData = Self.extractJSON(from: content).data(using: .utf8),
              let dto = try? JSONDecoder().decode(LiveCheckDTO.self, from: jsonData) else {
            throw DeepSeekVisionError.malformedJSON
        }

        let score = min(max(dto.score ?? 85, 30), 99)
        let status: LiveCheckStatus = {
            if dto.status == "scene_changed" { return .sceneChanged }
            if dto.status == "ok" || score >= 82 { return .ok }
            return .adjust
        }()

        return LiveVerificationResult(
            status: status,
            score: score,
            headline: dto.headline ?? (status == .ok ? "构图 OK，可以拍了！" : "略微微调机位"),
            tip: dto.tip ?? (status == .ok ? "主体位置很舒服，现在按快门即可。" : "按方向稍微微调一点即可对齐。"),
            adjustX: status == .ok ? 0 : (dto.adjustX ?? 0),
            adjustY: status == .ok ? 0 : (dto.adjustY ?? 0),
            checkedAt: Date()
        )
    }

    func testConnection(settings: AppSettingsStore) async -> (ok: Bool, message: String) {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return (false, "请先填写 DeepSeek API Key") }

        let start = CFAbsoluteTimeGetCurrent()
        do {
            let url = try Self.makeCompletionsURL(from: settings.baseUrl)
            let modelName = settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "deepseek-flash"
                : settings.model.trimmingCharacters(in: .whitespacesAndNewlines)

            let tinyPng = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
            let isDeepSeek = modelName.lowercased().contains("deepseek") || settings.baseUrl.lowercased().contains("deepseek.com")
            var payload: [String: Any] = [
                "model": modelName,
                "max_tokens": 64,
                "messages": [[
                    "role": "user",
                    "content": [
                        ["type": "text", "text": "回复OK"],
                        ["type": "image_url", "image_url": ["url": tinyPng]],
                    ],
                ]],
            ]
            if isDeepSeek {
                payload["thinking"] = ["type": "disabled"]
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)

            let (data, resp) = try await session.data(for: req)
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            guard let http = resp as? HTTPURLResponse else {
                return (false, "未收到有效网络响应")
            }
            if (200...299).contains(http.statusCode) {
                return (true, "视觉模型连接成功 (\(ms)ms · \(modelName))")
            }
            let msg = Self.extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            return (false, "连接失败 (\(http.statusCode))：\(msg)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Helpers

    private static func makeCompletionsURL(from raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let str = trimmed.isEmpty
            ? "https://api.deepseek.com/v1/chat/completions"
            : (trimmed.hasSuffix("/chat/completions") ? trimmed : "\(trimmed)/chat/completions")
        guard let url = URL(string: str) else { throw DeepSeekVisionError.invalidEndpoint }
        return url
    }

    private static func downscaleImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage? {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return image }
        let ratio = maxDimension / longest
        let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String {
            return msg
        }
        return obj["message"] as? String
    }

    private static func extractJSON(from content: String) -> String {
        if let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}") {
            return String(content[start...end])
        }
        return content
    }

    private static func snapZoom(_ z: Double) -> Double {
        let presets: [Double] = [0.5, 1.0, 1.5, 2.0, 4.0]
        return presets.min(by: { abs($0 - z) < abs($1 - z) }) ?? 1.5
    }

    private static func systemPrompt(for photographer: PhotographerId) -> String {
        if photographer == .romy {
            return """
            你是顶级手机人像摄影大师 Romy，擅长用 iPhone 拍出极简高级的人像照片。
            分析用户相机取景画面，严格仅返回合法 JSON，包含：
            - sceneSummary, subjectLabel ("拍照主体"), subjectBox ({x,y,w,h} 0~1)
            - plans (3套明显不同的人像构图方案): 每套含 id, title, tag, recommendedZoom (0.5/1/1.5/2), targetRect ({x,y,w,h}), offsetX (-0.38..0.38), offsetY (-0.32..0.32), pitchHint, photographerNote (18~36字高级点评), voiceScript (15~26字口语播报), colorMood ("clean-gray"|"classic-chrome"|"warm-film"|"airy-soft"|"noir-cinema"|"teal-amber")。
            - poses (3套结合现场环境道具的具体姿势建议): 每套含 id, title, moodTag, handCue, gazeCue, bodyCue, voiceCallout, silhouette ("seated-chin"|"standing-side"|"look-back"|"lean-wall"|"table-interact")。
            """
        }
        return """
        你是顶级手机风景与静物摄影大师 Nick，擅长光影几何与空间秩序构图。
        分析用户相机取景画面，严格仅返回合法 JSON，包含：
        - sceneSummary, subjectLabel ("视觉焦点"), subjectBox ({x,y,w,h} 0~1)
        - plans (3套明显不同的构图方案): 每套含 id, title, tag, recommendedZoom (0.5/1/1.5/2), targetRect ({x,y,w,h}), offsetX (-0.38..0.38), offsetY (-0.32..0.32), pitchHint, photographerNote (18~36字高级点评), voiceScript (15~26字口语播报), colorMood ("clean-gray"|"classic-chrome"|"warm-film"|"airy-soft"|"noir-cinema"|"teal-amber")。
        - poses (3套摆拍与手部互动灵感): 每套含 id, title, moodTag, handCue, gazeCue, bodyCue, voiceCallout, silhouette ("table-interact")。
        """
    }

    private static func offlineFallbackPlans(
        photographer: PhotographerId,
        subjectBox: NormalizedRect,
        latencyMs: Int
    ) -> DeepSeekAnalysisResult {
        if photographer == .romy {
            return DeepSeekAnalysisResult(
                source: .offlineFallback,
                latencyMs: latencyMs,
                sceneSummary: "离线人像构图体验（填写 DeepSeek API Key 即可切换实时云端视觉大模型）",
                subjectLabel: "拍照主体",
                subjectBox: subjectBox,
                plans: [
                    CompositionPlan(
                        id: "offline-1",
                        title: "右三分全身构图",
                        tag: "三分法 · 呼吸感",
                        recommendedZoom: 1.5,
                        targetRect: NormalizedRect(x: 0.16, y: 0.12, w: 0.68, h: 0.76),
                        offsetX: -0.18,
                        offsetY: 0.08,
                        pitchHint: "保持手机垂直，切至 1.5x 压缩杂乱背景",
                        photographerNote: "采用右三分全身构图，简洁墙面成为醒目的视觉焦点，更好地呈现人物状态。",
                        voiceScript: "采用右三分全身构图，慢慢移动手机让两个圆环重合。",
                        colorMood: "clean-gray",
                        recommendedFilter: .cleanGray
                    ),
                    CompositionPlan(
                        id: "offline-2",
                        title: "居中极简氛围半身",
                        tag: "中心构图 · 电影感",
                        recommendedZoom: 2.0,
                        targetRect: NormalizedRect(x: 0.22, y: 0.14, w: 0.56, h: 0.68),
                        offsetX: 0.14,
                        offsetY: -0.10,
                        pitchHint: "微抬镜头突出面部光影与手部姿态",
                        photographerNote: "2 倍中焦居中构图减少背景干扰，强化人物情绪张力与柔焦层次。",
                        voiceScript: "切换到2倍居中半身构图，更有电影氛围感。",
                        colorMood: "warm-film",
                        recommendedFilter: .warmFilm
                    ),
                    CompositionPlan(
                        id: "offline-3",
                        title: "广角环境故事感",
                        tag: "留白 · 空间叙事",
                        recommendedZoom: 1.0,
                        targetRect: NormalizedRect(x: 0.08, y: 0.08, w: 0.84, h: 0.84),
                        offsetX: 0.15,
                        offsetY: 0.12,
                        pitchHint: "纳入更多环境线条与顶部灯具空间",
                        photographerNote: "1 倍标准焦段保留充足空间留白，松弛自然地交代人物所处环境氛围。",
                        voiceScript: "1倍环境叙事构图，对齐圆环即可拍摄。",
                        colorMood: "airy-soft",
                        recommendedFilter: .airySoft
                    ),
                ],
                poses: Self.offlinePoseSuggestions(for: .romy)
            )
        }

        return DeepSeekAnalysisResult(
            source: .offlineFallback,
            latencyMs: latencyMs,
            sceneSummary: "离线风景与静物体验引擎",
            subjectLabel: "视觉焦点",
            subjectBox: subjectBox,
            plans: [
                CompositionPlan(
                    id: "offline-n1",
                    title: "左三分光影构图",
                    tag: "三分法 · 纵深感",
                    recommendedZoom: 1.5,
                    targetRect: NormalizedRect(x: 0.14, y: 0.14, w: 0.72, h: 0.72),
                    offsetX: 0.17,
                    offsetY: 0.08,
                    pitchHint: "保留台面或建筑斜向光影延伸",
                    photographerNote: "将视觉焦点置于左三分线，让光影与留白自然展开，画面更通透。",
                    voiceScript: "采用左三分光影构图，轻轻移动手机重合圆环。",
                    colorMood: "warm-film",
                    recommendedFilter: .warmFilm
                ),
                CompositionPlan(
                    id: "offline-n2",
                    title: "2倍微距质感特写",
                    tag: "特写 · 材质细节",
                    recommendedZoom: 2.0,
                    targetRect: NormalizedRect(x: 0.22, y: 0.22, w: 0.56, h: 0.56),
                    offsetX: -0.14,
                    offsetY: -0.08,
                    pitchHint: "压缩空间聚焦纹理与高光",
                    photographerNote: "2 倍长焦裁去杂乱边缘，呈现克制纯粹的杂志感静物构图。",
                    voiceScript: "2倍质感特写构图，对齐圆环即可定格。",
                    colorMood: "classic-chrome",
                    recommendedFilter: .classicChrome
                ),
            ],
            poses: Self.offlinePoseSuggestions(for: .nick)
        )
    }

    static func offlinePoseSuggestions(for photographer: PhotographerId, offset: Int = 0) -> [PoseSuggestion] {
        let romyPool: [PoseSuggestion] = [
            PoseSuggestion(
                id: "off-r1", title: "托腮松弛侧望", moodTag: "松弛感 · 显脸小",
                handCue: "右手轻托下巴或轻贴脸颊，左手自然搭在桌沿",
                gazeCue: "视线轻看镜头斜上方，嘴唇微松不刻意抿嘴",
                bodyCue: "身体向侧方转 25°，肩膀自然下沉拉长颈线",
                voiceCallout: "右手轻轻托一下下巴，眼睛看镜头左上方，肩膀放轻松！",
                silhouette: .seatedChin
            ),
            PoseSuggestion(
                id: "off-r2", title: "轻抚发丝低头笑", moodTag: "抓拍感 · 温柔氛围",
                handCue: "指尖自然撩起一缕耳边碎发，动作放慢营造抓拍感",
                gazeCue: "目光微垂看向桌面或斜下方，自然浅笑",
                bodyCue: "头向抬手一侧微偏 10°，上半身微微前倾贴近光线",
                voiceCallout: "手轻轻撩一下耳边头发，微微低头笑一下，保持两秒！",
                silhouette: .tableInteract
            ),
            PoseSuggestion(
                id: "off-r3", title: "随性回眸定格", moodTag: "电影感 · 轮廓线",
                handCue: "双手自然垂落或轻拎包带/咖啡杯增加动态细节",
                gazeCue: "顺着肩膀方向回头直视镜头，眼神松弛有神",
                bodyCue: "侧身 45° 站立或坐姿微转，重心落在后侧更显修长",
                voiceCallout: "身体稍微侧过去，然后慢慢回头看镜头，好，定住！",
                silhouette: .lookBack
            ),
            PoseSuggestion(
                id: "off-r4", title: "靠墙慵懒剪影", moodTag: "杂志风 · 显腿长",
                handCue: "一手轻插口袋，另一手轻搭外套翻领或自然放松",
                gazeCue: "微仰下巴看远方，表现清冷克制的画报情绪",
                bodyCue: "单肩轻靠墙面，前脚往前轻迈半步拉长比例",
                voiceCallout: "肩膀轻轻靠在墙上，前脚往前伸一点点，看侧面光线方向！",
                silhouette: .leanWall
            ),
        ]

        let nickPool: [PoseSuggestion] = [
            PoseSuggestion(
                id: "off-n1", title: "轻扶杯柄互动感", moodTag: "生活叙事 · 温度",
                handCue: "单手从画面右下方自然伸入轻扶杯柄或轻拈糕点边缘",
                gazeCue: "转动杯子让拉花图案或高光面正面朝向镜头",
                bodyCue: "把墨镜、书本斜放在对角充当层次陪衬",
                voiceCallout: "手从侧面轻轻扶住杯柄，露出拉花，停住两秒！",
                silhouette: .tableInteract
            ),
            PoseSuggestion(
                id: "off-n2", title: "45° 窗光斜影构图", moodTag: "光影质感 · 通透",
                handCue: "移开边缘杂乱纸巾餐具，只留 2~3 件核心器皿",
                gazeCue: "对焦在离镜头最近的主体高光边缘",
                bodyCue: "微俯 35°~45° 拍摄，收入桌面斜向窗影",
                voiceCallout: "把旁边杂物挪开，微俯 45 度把窗光斜影一起拍进去！",
                silhouette: .tableInteract
            ),
            PoseSuggestion(
                id: "off-n3", title: "前景虚化纵深拍法", moodTag: "电影景深 · 氛围",
                handCue: "把玻璃杯或绿植叶片拉近镜头边缘当朦胧前景",
                gazeCue: "切到 2x 长焦锁定中景主体增强呼吸感",
                bodyCue: "放低手机贴近桌面齐平视角拍出杂志大片感",
                voiceCallout: "手机压低贴近桌面，用前方的杯沿做一点前景虚化！",
                silhouette: .tableInteract
            ),
        ]

        let pool = photographer == .romy ? romyPool : nickPool
        let start = offset % pool.count
        return (0..<3).map { i in pool[(start + i) % pool.count] }
    }

    private static func sanitizePoses(_ raw: [PoseDTO]?, photographer: PhotographerId) -> [PoseSuggestion] {
        let fallback = offlinePoseSuggestions(for: photographer)
        guard let raw, !raw.isEmpty else { return fallback }
        return raw.prefix(3).enumerated().map { idx, p in
            let fb = fallback[idx % fallback.count]
            return PoseSuggestion(
                id: p.id ?? "ai-pose-\(idx + 1)",
                title: p.title ?? fb.title,
                moodTag: p.moodTag ?? fb.moodTag,
                handCue: p.handCue ?? fb.handCue,
                gazeCue: p.gazeCue ?? fb.gazeCue,
                bodyCue: p.bodyCue ?? fb.bodyCue,
                voiceCallout: p.voiceCallout ?? fb.voiceCallout,
                silhouette: PoseSilhouetteType(rawValue: p.silhouette ?? "") ?? fb.silhouette
            )
        }
    }
}

private struct PoseDTO: Decodable {
    var id: String?
    var title: String?
    var moodTag: String?
    var handCue: String?
    var gazeCue: String?
    var bodyCue: String?
    var voiceCallout: String?
    var silhouette: String?
}

private struct PoseBatchDTO: Decodable {
    var recommendedFilter: String?
    var poses: [PoseDTO]?
}

private struct LiveCheckDTO: Decodable {
    var status: String?
    var score: Int?
    var headline: String?
    var tip: String?
    var adjustX: Double?
    var adjustY: Double?
}

private struct DeepSeekRawDTO: Decodable {
    var sceneSummary: String?
    var subjectLabel: String?
    var subjectBox: NormalizedRect?
    var plans: [DeepSeekPlanDTO]
    var poses: [PoseDTO]?
}

private struct DeepSeekPlanDTO: Decodable {
    var id: String?
    var title: String?
    var tag: String?
    var recommendedZoom: Double?
    var targetRect: NormalizedRect?
    var offsetX: Double?
    var offsetY: Double?
    var pitchHint: String?
    var photographerNote: String?
    var voiceScript: String?
    var colorMood: String?
}
