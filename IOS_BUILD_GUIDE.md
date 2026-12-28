# 零 Mac 免费云端打包 iOS `.ipa` 并安装到 iPhone 完整指南（方案 A）

本仓库已内置全自动云端 macOS 编译流水线：`.github/workflows/build-ios-ipa.yml`。你只需要把代码推到自己的 GitHub 仓库，GitHub 免费云端 Mac 会自动编译生成 **`LuminaCamera.ipa`**，然后你在 Windows 上用免费工具 **Sideloadly** 就能直接装到自己的 iPhone 上！

---

## 第 1 步：在 Chrome 里新建一个 GitHub 空仓库（30 秒）

1. 打开你已经登录的谷歌浏览器，访问：`https://github.com/new`
2. **Repository name** 填：`lumina-camera`
3. 权限选择：
   - 推荐选 **Public（公开）**：GitHub Actions 的 macOS 编译完全免费且不限分钟数（仓库里**不包含**你的 DeepSeek API Key，非常安全）。
   - 如果选 **Private（私有）**：每月也有约 200 分钟免费 macOS 额度，足够打包 30+ 次。
4. **不要勾选** `Add a README file` / `.gitignore`（保持完全空仓库），直接点绿色按钮 **Create repository**。
5. 创建后会看到你的仓库地址，例如：`https://github.com/<你的用户名>/lumina-camera.git`。

---

## 第 2 步：一键推送本地代码到 GitHub（10 秒）

本地 Git 仓库与初始提交已经帮你准备好了。打开 PowerShell，运行下面两行命令（把 `<你的用户名>` 换成你自己的 GitHub 用户名）：

```powershell
cd C:\Users\Administrator\.gemini\antigravity\scratch\lumina-camera
git remote add origin https://github.com/<你的用户名>/lumina-camera.git
git push -u origin main
```

> 首次 `git push` 时 Windows 会弹出 GitHub 登录窗口，点「Sign in with your browser」在已登录的 Chrome 里点一下授权即可完成推送！

---

## 第 3 步：在 GitHub 网页一键下载编译好的 `LuminaCamera.ipa`（约 3~5 分钟）

1. 推送成功后，刷新你的 GitHub 仓库页面，点击顶部导航栏的 **Actions** 标签页。
2. 你会看到 **`Build Lumina Camera iOS (.ipa)`** 正在自动运行（黄色转圈 → 约 3~5 分钟变成绿色对勾 `✅`）。
   - *（如果没有自动触发，点左侧 `Build Lumina Camera iOS (.ipa)` → 右侧 **Run workflow** 按钮手动触发一次即可。）*
3. 点进这条绿色的运行记录，拉到页面最底部的 **Artifacts** 区域。
4. 点击 **`LuminaCamera-iOS-IPA`** 下载压缩包，解压后即可得到真正的 iOS 安装包：**`LuminaCamera.ipa`**！

---

## 第 4 步：在 Windows 上把 `LuminaCamera.ipa` 安装到 iPhone（Sideloadly）

1. 在 Windows 上安装 **iTunes（非微软商店版）** 和 **iCloud**（苹果官方驱动），然后下载安装免费签名工具 **Sideloadly**（官网：`https://sideloadly.io`）。
2. 用数据线将 iPhone 连接到 Windows 电脑，手机上点「信任此电脑」。
3. 打开 **Sideloadly**：
   - 把解压出来的 **`LuminaCamera.ipa`** 拖进左侧 IPA 图标框。
   - 确认 **iDevice** 已识别出你的 iPhone。
   - 在 **Apple Account** 里输入你自己的免费 Apple ID 邮箱。
   - 点击 **Start**（首次会要求输入 Apple ID 密码与手机上的 6 位双重验证码，仅用于向苹果服务器申请个人测试签名证书）。
4. 等待约 30 秒提示 **Done**，桌面就会出现 **「Lumina 相机」** 图标！
5. **首次打开前的系统信任（iOS 必做）**：
   - 打开 iPhone **设置 → 通用 → VPN 与设备管理 → 开发者 App** → 点击你的 Apple ID → 点击 **信任**。
   - *（iOS 16+ 如果提示需开启开发者模式：进入 **设置 → 隐私与安全性 → 开发者模式** 打开并重启一次即可。）*
6. 打开 **Lumina 相机** → 右上角 **⚙️ 设置** 填入你的 DeepSeek API Key，即可享受 **原厂多镜头无缝变焦 + LiDAR 深度测距 + 60Hz 原生陀螺仪 + DeepSeek 实时盯屏构图**！

> 提示：免费 Apple ID 签名有效期为 7 天，Sideloadly 支持同 Wi-Fi 下自动无感续签；如果你有付费苹果开发者账号（\$99/年），签名有效期为 1 年。
