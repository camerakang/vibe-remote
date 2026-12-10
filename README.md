# Vibe Remote Companion（macOS & Windows 跨平台原生伴侣）

面向 **Vibe Coding 单手语音 AI 编程控制器** 的极轻跨平台伴侣套件：

- **macOS 14+ 原生版 (`companion-macos/`)**：纯 SwiftUI + AppKit + CoreAudio HAL（整包 **916 KB**，后台常驻 **~14 MB RAM**），提供 `.dmg` 与 `.pkg` 安装包。
- **Windows 10/11 原生版 (`companion-windows/`)**：纯 Rust + Win32 API（零 Electron / 零 .NET 运行时，单文件 `.exe` 仅 **~500 KB**），支持系统托盘、原生 HID、前台 `.exe` 自动切层、`SendInput` 语音热键与无损剪贴板中文宏，提供 Inno Setup 安装包与绿色便携 `.zip`。
- **WebHID 网页改键器 (`web-configurator/`)**：Windows / macOS / Linux 下使用 Chrome / Edge 零安装直连硬件改键。

## 内置 6 大常用软件快捷键层（自动识别前台应用）
- **T3 Code**（官方默认快捷键全覆盖：旋钮切线程、Diff、终端、预览、新线程、模型/推理强度/权限选择）
- **Cursor / VS Code** · **Claude Code / Desktop** · **终端（Ghostty / iTerm2 / Windows Terminal / PowerShell）** · **Chrome / Safari / Edge** · **微信 WeChat**

## 下载安装
前往 [Releases](https://github.com/camerakang/vibe-remote/releases/latest) 下载对应平台安装包：
- **macOS (Apple Silicon)**：`Vibe-Remote-1.0.0-arm64.dmg` 或 `Vibe-Remote-1.0.0-arm64.pkg`
- **Windows 10/11 (x64)**：`Vibe-Remote-1.0.0-win64-setup.exe` 或 `Vibe-Remote-1.0.0-win64-portable.zip`
