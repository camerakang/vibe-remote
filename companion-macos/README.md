# Vibe Remote Companion（macOS 极轻原生伴侣）

面向 **Vibe Coding 单手语音 AI 编程控制器** 的 macOS 原生 SwiftUI 伴侣应用（macOS 14+），参考 `zfdang/remote-buddy` 的清爽界面，去除第三方多品牌遥控器与虚拟声卡驱动包袱，100% 聚焦自研硬件。

## 核心特点与极致轻量指标
- **整包体积仅 ~884 KB**：纯原生系统框架（`SwiftUI / AppKit / IOKit / CoreAudio / ApplicationServices / ServiceManagement`，已移除 `AVFoundation`），零第三方二进制依赖、紧凑矢量图标（`16 KB`），Release 采用 LLVM Full LTO (`-Osize -wmo -lto=llvm-full -internalize-at-link -disable-reflection-metadata -enable-machine-outliner=always -dead_strip -dead_strip_dylibs`) + `strip`。
- **菜单栏后台常驻物理内存仅 ~14 MB**：菜单栏采用纯矢量 `NSBezierPath` 图标避免后台加载 SF Symbols 资产库；`ButtonMappingStore` 与 `CoreAudio HAL` 按需延迟初始化；关闭主设置窗口即销毁 `NSHostingController` 并通过 `malloc_zone_pressure_relief` 主动回收页内存；悬浮毛玻璃语音胶囊与右上角微标签均为按需创建、淡出即释放，空闲 0 轮询定时器。
- **免驱原生 UAC 1.0 + 防抢麦守护**：无需安装 BlackHole 虚拟声卡；插上 2.4G 接收器或 Type-C 线时自动保护原系统默认麦不被抢占。
- **内置硬件模拟联调模式**：在 PCB 未焊接/固件未烧录前自动进入模拟模式，完整走通 64 字节 Vendor HID 报文（`CRC16-CCITT`）、画布按键高亮、左右手镜像、Layer 0/1 切换与毛玻璃 11 柱声纹 HUD。

## 快速构建与测试

```bash
cd companion-macos

# 1. 编译并运行 62 项核心协议/映射/防抢麦单元测试
swift build
swift run VibeRemoteSelfTest

# 2. 打包体积优化版原生应用（输出 dist/Vibe Remote.app）
./scripts/build-app.sh

# 3. 打包标准可安装分发包（输出 dist/Vibe-Remote-1.0.0-arm64.dmg 与 .pkg）
./scripts/package-installer.sh

# 4. 运行应用（正常打开设置窗口；加 --background 仅启动菜单栏后台常驻）
open "dist/Vibe Remote.app"
```
