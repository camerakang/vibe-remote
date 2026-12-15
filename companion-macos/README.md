# Vibe Remote Companion v2.0.0（macOS 原生极轻伴侣 + Metal GPU 本地语音识别）

面向 **Vibe Coding 单手语音 AI 编程控制器** 的 macOS 原生 SwiftUI 伴侣应用（macOS 14+），全面升级至 **v2.0.0**：在保留原生 SwiftUI 极低待机内存与免驱 UAC 1.0 防抢麦优势的同时，**原生内嵌 `transcribe.cpp v0.6.0`（静态链接 Apple Metal GPU 后端）**，开箱即享毫秒级 100% 离线语音转写与静默上屏。

## v2.0.0 核心特性
- **三模式语音引擎自由切换**：
  1. **本地离线极速（GGUF · Apple Metal GPU）**：进程内直跑 `SenseVoiceSmall (Q8_0 / Q5_K_M)`、`Qwen3-ASR 0.6B`、`Fun-ASR-Nano 2512`，零 Python 依赖、零弹窗、零联网，支持国内镜像 `hf-mirror` 一键下载、进度取消与热加载管理。
  2. **云端 API 静默直出**：直连硅基流动 SenseVoice、Groq Whisper、OpenAI 或自建 `whisper-server`，同样通过 CoreAudio 无弹窗直采 + 无损剪贴板静默落字。
  3. **零冲突热键桥接**：兼容豆包输入法、微信输入法、Wispr Flow、Typeless、Superwhisper，内置 `F19 / F20` 零冲突虚拟键与「3 秒延时发送虚拟热键」录入助手。
- **原生 SwiftUI + 极致轻量**：仅链接系统原生 Framework 与静态 `CTranscribe.xcframework`（内嵌 Metal Shader），关闭设置窗口即释放 `NSHostingController` 显存，悬浮毛玻璃语音胶囊与右上角微标签按需创建、淡出即释放。
- **免驱原生 UAC 1.0 + 防抢麦守护**：无需安装 BlackHole 虚拟声卡；插上 2.4G 接收器或 Type-C 线时自动保护原系统默认麦不被抢占；USB 直连支持临时会议常开麦模式。
- **实时硬件映射画布与模拟联调**：支持 64 字节 Vendor HID（`CRC16-CCITT`）双向读写与校验、左右手镜像、Layer 0/1 切换、每应用 Profile 自动切层与离线模拟联调。

## 快速构建与测试

```bash
cd companion-macos

# 1. 编译并运行核心协议 / 映射 / 防抢麦 / ASR 编解码单元测试
swift build
swift run VibeRemoteSelfTest

# 2. 打包体积优化版原生应用（输出 dist/Vibe Remote.app）
./scripts/build-app.sh

# 3. 运行应用（正常打开设置窗口；加 --background 仅启动菜单栏后台常驻）
open "dist/Vibe Remote.app"
```

## 权限说明

- **辅助功能（Accessibility）**：用于无损剪贴板静默粘贴（`⌘V`）以及外置热键模式发送 `F19` 等全局快捷键。
- **输入监控（Input Monitoring）**：用于读取 Vibe Remote 复合 HID 事件并在按键映射画布实时高亮按下的实体键。
- **麦克风访问（Microphone）**：用于本地 Metal GPU 离线语音识别与硬件麦拾音检测；本地模式下音频 100% 在本机内存处理，不落盘、不上传。
