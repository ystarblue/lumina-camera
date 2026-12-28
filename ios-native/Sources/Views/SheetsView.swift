import SwiftUI

struct PlanPickerSheetView: View {
    let coordinator: CameraCoordinator
    let analysis: DeepSeekAnalysisResult
    let onOpenSettings: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        switch analysis.source {
                        case .deepSeek(let model):
                            Label("DeepSeek 实时视觉 (\(model) · \(String(format: "%.1fs", Double(analysis.latencyMs) / 1000)))", systemImage: "sparkles")
                                .font(.caption)
                                .foregroundStyle(.cyan)
                        case .offlineFallback:
                            Label("离线体验引擎（填入 DeepSeek Key 即可云端读图）", systemImage: "cpu")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                            Spacer()
                            Button("去配置", action: onOpenSettings)
                                .font(.caption.bold())
                        }
                    }
                }

                Section("\(coordinator.photographer.name) 的 \(analysis.plans.count) 种拍法") {
                    ForEach(Array(analysis.plans.enumerated()), id: \.element.id) { idx, plan in
                        let selected = idx == coordinator.activePlanIndex
                        Button {
                            coordinator.selectPlan(index: idx)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(plan.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                        Text("\(String(format: "%.1fx", plan.recommendedZoom))")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.yellow.opacity(0.2), in: Capsule())
                                            .foregroundStyle(.yellow)
                                    }
                                    Text(plan.photographerNote)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.68))
                                        .lineLimit(2)
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.yellow)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("切换构图方案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct SettingsSheetView: View {
    @Bindable var settings: AppSettingsStore
    let coordinator: CameraCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var testing = false
    @State private var testResult: (ok: Bool, message: String)?

    init(coordinator: CameraCoordinator) {
        self.coordinator = coordinator
        self._settings = Bindable(wrappedValue: coordinator.settings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("DeepSeek API Key (sk-...)", text: $settings.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Base URL", text: $settings.baseUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("视觉模型名 (deepseek-flash / deepseek-v4-pro)", text: $settings.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        testing = true
                        testResult = nil
                        Task {
                            testResult = await coordinator.testConnection()
                            testing = false
                        }
                    } label: {
                        HStack {
                            if testing { ProgressView().padding(.trailing, 4) }
                            Text(testing ? "正在验证视觉接口…" : "测试 DeepSeek 视觉连接")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(testing)

                    if let res = testResult {
                        Label(res.message, systemImage: res.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(res.ok ? .green : .red)
                    }
                } header: {
                    Text("DeepSeek 视觉大模型（Keychain 安全存储）")
                } footer: {
                    Text("推荐使用官方原生视觉模型 deepseek-flash；未填写密钥时可离线体验完整交互流程。")
                }

                Section("拍摄与构图引导") {
                    Toggle("定时实时画面分析与 OK 复核", isOn: $settings.continuousLiveCheck)
                    if settings.continuousLiveCheck {
                        Picker("实时复核间隔", selection: $settings.liveCheckIntervalSec) {
                            Text("每 3 秒").tag(3)
                            Text("每 5 秒 (推荐)").tag(5)
                            Text("每 8 秒").tag(8)
                        }
                    }
                    Toggle("圆环对齐后自动切换推荐焦段", isOn: $settings.autoZoom)
                    Toggle("语音实时构图播报", isOn: $settings.voiceGuidance)
                    Toggle("常驻三分法辅助网格", isOn: $settings.showGrid)
                }

                Section("质感画框与水印") {
                    Toggle("成片自动添加画框与 SHOT ON 水印", isOn: $settings.watermarkFrame)
                    if settings.watermarkFrame {
                        Picker("画框风格", selection: $settings.frameStyle) {
                            ForEach(PhotoFrameStyle.allCases) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        TextField("水印署名 (如 Lumina)", text: $settings.watermarkSignature)
                    }
                }
            }
            .navigationTitle("AI 引擎与相机设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct PhotoGallerySheetView: View {
    let coordinator: CameraCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndex = 0
    @State private var showFramed = true

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if coordinator.photos.indices.contains(selectedIndex) {
                    let shot = coordinator.photos[selectedIndex]
                    let imgData = showFramed ? shot.framedImageData : shot.rawImageData
                    VStack(spacing: 14) {
                        if let uiImg = UIImage(data: imgData) {
                            Image(uiImage: uiImg)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .padding(.horizontal, 12)
                        }
                        if let note = shot.photographerNote {
                            Text("\(shot.photographer.name)：\(note)")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.horizontal, 18)
                                .multilineTextAlignment(.center)
                        }
                        HStack(spacing: 12) {
                            Button {
                                showFramed.toggle()
                            } label: {
                                Label(showFramed ? "查看原图" : "显示画框", systemImage: "rectangle.inset.filled")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                            }
                            let sharedImg = Image(uiImage: UIImage(data: imgData) ?? UIImage())
                            ShareLink(
                                item: sharedImg,
                                preview: SharePreview("Lumina AI 构图成片", image: sharedImg)
                            ) {
                                Label("分享 / 导出", systemImage: "square.and.arrow.up")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .navigationTitle("已拍成片（已自动写入系统相册）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
