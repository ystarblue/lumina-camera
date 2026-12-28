# Lumina 相机 · AI 实时构图指导（Web/PWA + 原生 iOS 双端工程）

高还原参考视频（Doka 相机风格）核心交互体验的 AI 构图相机工程，原生支持接入 **DeepSeek 视觉大模型 (`deepseek-flash`)**，并同时交付：

1. **`web-pwa/`** — 手机 Safari / 桌面浏览器可直接打开运行的高还原 **Mobile Web / PWA 原型**（内置局域网 HTTPS + 防跨域 CORS 安全代理 + 交互式模拟机位）。
2. **`ios-native/`** — 完整规范的 **原生 iOS SwiftUI + AVFoundation + Vision + CoreMotion + LiDAR Depth** 工程源码（含 `project.yml` XcodeGen 一键生成 `.xcodeproj`）。

---

## 核心特性一览

- **双 AI 摄影师模式**：`人像 · Romy`（三分法全身、留白呼吸感）与 `风景美食 · Nick`（光影几何、局部微距）。
- **端侧实时主体追踪 + 测距提示**：自动框选 `拍照主体`，实时提示 `再退一点（约 1.4 米）` → `距离合适，保持一下（约 2.1 米 ✓）`，并支持 `无法后退，就这样构图` 一键跳过。
- **DeepSeek 视觉大模型分析 (`deepseek-flash`)**：手机持稳后自动抓帧调用 DeepSeek 原生视觉接口，一次返回 2~3 套构图方案（含推荐焦段、目标取景框、平移/俯仰向量与摄影师点评）；未填密钥时自动提供「离线体验引擎」演示全流程。
- **60fps 双圆环空间对齐引导**：结合手机陀螺仪（桌面端支持拖动画面模拟机位）实时驱动动态圆环与连接虚线，重合瞬间吸附锁定并触发震动/提示音。
- **自动平滑切焦 + 霓虹定格构图框 + 语音指导**：圆环对齐后自动切换推荐焦段（如 `1x → 1.5x`），展示炫彩流光定格框与顶部点评卡片，支持一键开关中文语音播报。
- **零延迟切换构图方案**：点击底部 `切换构图方案` 可在多套拍法间即时切换，无需重复请求 API。
- **质感画框与 `SHOT ON Lumina` 水印导出**：支持「暗黑画廊」「复古拍立得」「无边框原图」，iPhone Safari 支持直接调起系统分享菜单存入苹果相册；原生 iOS 端直接写入 `PHPhotoLibrary`。

---

## 一、立即运行 Web / PWA 版（Windows 电脑 & iPhone 真机）

### 1. 启动本地 HTTPS 服务（支持 iPhone 局域网访问）
```powershell
cd web-pwa
npm install
npm run dev
```

启动后终端会输出本机地址与局域网 HTTPS 地址（例如 `https://192.168.x.x:5173`）：
- **在 Windows 电脑浏览器预览**：直接打开 `https://localhost:5173`（自签名证书提示点「高级 → 继续前往」）。若电脑无摄像头，点击「进入交互式模拟机位体验」，即可通过滑动距离条、拖动画面体验完整 AI 构图闭环，也可以在设置页上传自己的照片实测 DeepSeek！
- **在 iPhone 真机 Safari 体验**：
  1. 确保 iPhone 与电脑连在同一个 Wi-Fi 下。
  2. Safari 打开电脑显示的 `https://<电脑局域网IP>:5173`，首次提示证书不受信任时点「显示详细信息 → 访问此网站」。
  3. 允许相机权限，并在首次进入 AI 构图时允许陀螺仪权限。
  4. 点击 Safari 底部分享按钮 → **「添加到主屏幕」**，即可获得全屏无地址栏的类原生 App 体验！

### 2. 配置 DeepSeek API Key
1. 点击右上角 **设置 ⚙️** 图标。
2. 填入你的 DeepSeek API Key（`sk-...`），接口地址默认 `https://api.deepseek.com/v1`，模型默认 `deepseek-flash`（也兼容自定义任何 OpenAI 格式视觉模型）。
3. 保持 **「经由本地安全代理转发（防跨域 CORS）」** 开启（密钥仅存在浏览器本地，代理不会落盘）。
4. 点击 **「测试 DeepSeek 视觉连接」** 验证连通性与耗时，通过后即可实时调用 DeepSeek 视觉读图！

---

## 二、编译原生 iOS App（macOS + Xcode）

将 `ios-native/` 目录拷贝到装有 Xcode 16+ 的 Mac 上：

```bash
cd ios-native

# 方式 A：使用 XcodeGen 一键生成 .xcodeproj（推荐）
brew install xcodegen
xcodegen generate
open LuminaCamera.xcodeproj
```

在 Xcode 中：
1. 选中 `LuminaCamera` Target → **Signing & Capabilities** → 选择你的 Apple ID / Team（免费 Apple ID 即可真机调试安装到自己的 iPhone）。
2. 连接 iPhone 真机（相机、多镜头无缝变焦、LiDAR 测距与陀螺仪需真机测试），点击 **Run (⌘R)** 即可安装运行！
