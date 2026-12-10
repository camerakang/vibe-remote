//! Windows 10/11 native app profiles, keymaps (Ctrl/Alt/Win conventions),
//! Left-Hand Mirror transform, voice hotkeys, prompt macros, and JSON persistence.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ControlId {
    Dial,
    Nav,
    Ok,
    Wheel,
    SideLeft,
    SideRight,
    K1,
    K2,
    K3,
    K4,
    K5,
    K6,
    K7,
    K8,
}

impl ControlId {
    pub fn mirrored(self) -> Self {
        match self {
            Self::SideLeft => Self::SideRight,
            Self::SideRight => Self::SideLeft,
            Self::K1 => Self::K2,
            Self::K2 => Self::K1,
            Self::K3 => Self::K4,
            Self::K4 => Self::K3,
            Self::K5 => Self::K6,
            Self::K6 => Self::K5,
            Self::K7 => Self::K8,
            Self::K8 => Self::K7,
            other => other,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct VoiceHotkeyWin {
    pub display: String,
    /// Windows Virtual-Key code (e.g. 0x48='H', 0x44='D', 0x52='R', 0xA5=VK_RMENU)
    pub vk_code: u16,
    pub ctrl: bool,
    pub shift: bool,
    pub alt: bool,
    pub win: bool,
    pub tap_to_toggle: bool,
}

impl VoiceHotkeyWin {
    pub fn presets() -> Vec<Self> {
        vec![
            Self { display: "Win + H (Windows 原生语音输入)".into(), vk_code: 0x48, ctrl: false, shift: false, alt: false, win: true, tap_to_toggle: true },
            Self { display: "Ctrl + Shift + D (T3 Code 听写)".into(), vk_code: 0x44, ctrl: true, shift: true, alt: false, win: false, tap_to_toggle: false },
            Self { display: "Ctrl + Shift + R (豆包 / 通用听写)".into(), vk_code: 0x52, ctrl: true, shift: true, alt: false, win: false, tap_to_toggle: false },
            Self { display: "右 Alt (按住说话)".into(), vk_code: 0xA5, ctrl: false, shift: false, alt: true, win: false, tap_to_toggle: false },
        ]
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PromptMacroWin {
    pub slot_wire_id: u8, // 0=K8长按, 1=Fn+K3, 2=Fn+K4, 3=Fn+K6, 4=Fn+K7
    pub short_label: String,
    pub full_prompt: String,
    pub auto_send_enter: bool,
}

impl PromptMacroWin {
    pub fn defaults() -> Vec<Self> {
        vec![
            Self { slot_wire_id: 0, short_label: "继续执行".into(), full_prompt: "继续执行下一步，完成后汇总改动并运行验证。".into(), auto_send_enter: true },
            Self { slot_wire_id: 1, short_label: "先给计划".into(), full_prompt: "先不要改代码，请列出清晰的修改计划与影响范围等我确认。".into(), auto_send_enter: true },
            Self { slot_wire_id: 2, short_label: "跑测试".into(), full_prompt: "请运行完整的构建与单元测试，并汇报通过/失败结果。".into(), auto_send_enter: true },
            Self { slot_wire_id: 3, short_label: "查边界".into(), full_prompt: "请仔细检查边界条件、异常处理与潜在回归风险。".into(), auto_send_enter: true },
            Self { slot_wire_id: 4, short_label: "总结改动".into(), full_prompt: "请简明总结本次所有文件改动与验证结果。".into(), auto_send_enter: true },
        ]
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct WinProfile {
    pub id: String,
    pub hardware_index: u8,
    pub name: String,
    /// Lowercase Windows executable names matched against foreground window process.
    pub process_names: Vec<String>,
    /// Human-readable summary of Layer 0 + Layer 1 Fn Windows shortcuts.
    pub bindings: BTreeMap<String, String>,
}

pub fn built_in_profiles() -> Vec<WinProfile> {
    vec![
        WinProfile {
            id: "global".into(),
            hardware_index: 0,
            name: "全局默认（Windows 基线）".into(),
            process_names: vec![],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一项 (Alt+↑) / 下一项 (Alt+↓)"),
                ("OK 单/双/长", "Enter 发送 / Space / Shift+Enter 换行"),
                ("滚轮 滑/中/长", "垂直平滑滚 / 切滚动倍率 / 跳至底部 (Ctrl+End)"),
                ("K1 (⌫)", "Backspace · 双击 Ctrl+Z · 长按 Ctrl+A ⌫"),
                ("K2 (⎋)", "Esc · 长按 Ctrl+C 强杀"),
                ("K3 (⇥)", "Tab · 长按 Shift+Tab"),
                ("K4 (⌘)", "Ctrl+K 面板 · 双击 Ctrl+P 搜文件"),
                ("K5 (⧉)", "Alt+Tab 切软件 · 双击 Win+Tab 任务视图"),
                ("K6 (↻)", "Ctrl+R 刷新 · 长按 Ctrl+Shift+R 硬刷"),
                ("K7 (Paste)", "Ctrl+V 粘贴 · 双击 Ctrl+X · 长按 Ctrl+C"),
                ("K8 (+)", "Ctrl+N 新建 · 双击切 Profile · 长按宏:继续执行"),
                ("Fn 扩展层", "旋钮=音量 · 摇杆=鼠标 · OK=左键 · 滚轮=缩放(Ctrl+/-)"),
            ]),
        },
        WinProfile {
            id: "t3code".into(),
            hardware_index: 1,
            name: "T3 Code".into(),
            process_names: vec!["t3-code.exe".into(), "t3code.exe".into(), "t3 code.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一线程 (Ctrl+Shift+[) / 下一线程 (Ctrl+Shift+])"),
                ("OK 单/双/长", "Enter 发送 / Ctrl+Enter 队列插话 / Shift+Enter 换行"),
                ("滚轮 滑/中/长", "平滑滚 Diff / Ctrl+D 开关 Diff / Ctrl+End 底部"),
                ("K1 (⌫)", "Backspace · 双击 Ctrl+Z · Fn+双 Ctrl+S 存草稿 · Fn+长 Alt+↑ 改队列"),
                ("K2 (⎋)", "Esc 打断 AI · 双击 Ctrl+Shift+S 完结线程 · Fn+双 Ctrl+Shift+P 置顶"),
                ("K3 (⇥)", "Tab · 双击 Ctrl+Shift+E 推理强度 · 长按 Shift+Tab 切 Plan · Fn+单 Ctrl+Shift+M 选模型"),
                ("K4 (⌘)", "Ctrl+K 命令面板 · 双击 Ctrl+P 搜文件 · Fn+单 Ctrl+Shift+F 搜项目"),
                ("K5 (⧉)", "Alt+Tab · 双击 Ctrl+B 侧边栏 · 长按 Ctrl+J 开关终端 · Fn+长 Ctrl+Shift+G 选分支"),
                ("K6 (↻)", "Ctrl+R 刷新预览 · 双击 Ctrl+Shift+J 开关预览 · 长按 Ctrl+O 编辑器打开"),
                ("K7 (Paste)", "Ctrl+V 粘贴 · 双击 Ctrl+Shift+C 复制 PR 链接 · Fn+双 Ctrl+Shift+K 复制 PR 号"),
                ("K8 (+)", "Ctrl+Shift+O 新线程 · 双击切 Profile · 长按宏:继续执行 · Fn+长 Ctrl+Alt+N 无项目线程"),
            ]),
        },
        WinProfile {
            id: "cursor".into(),
            hardware_index: 2,
            name: "Cursor / VS Code".into(),
            process_names: vec!["cursor.exe".into(), "code.exe".into(), "code - insiders.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一标签 (Ctrl+PgUp) / 下一标签 (Ctrl+PgDn)"),
                ("OK 单/双/长", "Enter / Ctrl+Enter 接受发送 / Shift+Enter 换行"),
                ("滚轮 滑/中/长", "平滑滚代码 / Ctrl+\\ 分屏 / Ctrl+End 底部"),
                ("K2 (⎋)", "Esc 取消 · 双击 Ctrl+W 关标签 · Fn+双 Ctrl+Shift+T 恢复关页"),
                ("K3 (⇥)", "Tab · 双击 Ctrl+. 快速修复 · 长按 Shift+Tab Agent 模式"),
                ("K4 (⌘)", "Ctrl+K 内联编辑 · 双击 Ctrl+P 搜文件 · 长按 Ctrl+L 唤 Chat"),
                ("K5 (⧉)", "Alt+Tab · 双击 Ctrl+B 侧边栏 · 长按 Ctrl+` 开关终端"),
                ("K6 (↻)", "Ctrl+Shift+P 命令面板 · 双击 Ctrl+Shift+F 全局搜 · 长按 Ctrl+S 保存"),
                ("K7 (Paste)", "Ctrl+V · 双击 Ctrl+/ 注释行 · 长按 Ctrl+C"),
                ("K8 (+)", "Ctrl+I Composer · 双击切 Profile · 长按宏:继续执行"),
            ]),
        },
        WinProfile {
            id: "claude".into(),
            hardware_index: 3,
            name: "Claude Code / Desktop".into(),
            process_names: vec!["claude.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一对话 (Ctrl+Shift+[) / 下一对话 (Ctrl+Shift+])"),
                ("OK 单/双/长", "Enter / Ctrl+Enter 发送 / Shift+Enter 换行"),
                ("滚轮 中键", "Ctrl+\\ 开关侧栏"),
                ("K2 (⎋)", "Esc 停止生成 · 双击 Ctrl+Shift+K 快捷对话"),
                ("K4 (⌘)", "Ctrl+K 搜索对话 · 双击 Ctrl+F 页内查找"),
                ("K6 (↻)", "Ctrl+R 刷新 · 双击 Ctrl+Shift+C 复制回复"),
                ("K8 (+)", "Ctrl+N 新对话 · Fn+K3 Alt+Space 快捷浮窗"),
            ]),
        },
        WinProfile {
            id: "terminal".into(),
            hardware_index: 4,
            name: "Windows Terminal / PowerShell".into(),
            process_names: vec!["windowsterminal.exe".into(), "wt.exe".into(), "pwsh.exe".into(), "powershell.exe".into(), "cmd.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一标签 (Ctrl+Shift+Tab) / 下一标签 (Ctrl+Tab)"),
                ("滚轮 中键", "Alt+Shift+D 智能分屏"),
                ("K1 (⌫)", "Backspace · 双击 Ctrl+W 删前词 · 长按 Ctrl+U 清行"),
                ("K2 (⎋)", "Esc · 双击 Ctrl+Shift+W 关窗格 · 长按 Ctrl+C 强杀"),
                ("K3 (⇥)", "Tab 补全 · 双击 Ctrl+R 搜历史命令"),
                ("K4 (⌘)", "Ctrl+L 清屏 · 双击 Ctrl+Shift+F 搜输出"),
                ("K8 (+)", "Ctrl+Shift+T 新标签 · 长按宏:继续执行"),
            ]),
        },
        WinProfile {
            id: "chrome".into(),
            hardware_index: 5,
            name: "Chrome / Edge / Firefox".into(),
            process_names: vec!["chrome.exe".into(), "msedge.exe".into(), "firefox.exe".into(), "brave.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一标签 (Ctrl+PgUp) / 下一标签 (Ctrl+PgDn)"),
                ("K1 (⌫)", "Alt+← 后退 · 双击 Ctrl+Shift+T 恢复关页 · 长按 Alt+→ 前进"),
                ("K2 (⎋)", "Ctrl+W 关标签 · 双击 Esc 停止加载"),
                ("K3 (⇥)", "Tab · 双击 Ctrl+D 收藏 · 长按 F12 开发者工具"),
                ("K4 (⌘)", "Ctrl+L 地址栏 · 双击 Ctrl+F 查找 · 长按 Ctrl+Shift+A 搜标签"),
                ("K6 (↻)", "Ctrl+R 刷新 · 长按 Ctrl+Shift+R 硬刷"),
                ("K8 (+)", "Ctrl+T 新标签 · 长按 Ctrl+Shift+N 无痕窗口"),
            ]),
        },
        WinProfile {
            id: "wechat".into(),
            hardware_index: 6,
            name: "微信 WeChat".into(),
            process_names: vec!["wechat.exe".into(), "weixin.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一会话 (Ctrl+Shift+Tab) / 下一会话 (Ctrl+Tab)"),
                ("OK 单/长", "Enter 发送 / Ctrl+Enter 换行"),
                ("K2 (⎋)", "Esc 关预览 · 双击 Ctrl+W 隐藏窗口"),
                ("K3 (⇥)", "Alt+A 微信截图 · 长按 Win+Shift+S 系统截图"),
                ("K4 (⌘)", "Ctrl+F 搜联系人 · 双击 Ctrl+Shift+F 搜记录"),
                ("K8 (+)", "Ctrl+N 发起群聊 · 长按 Ctrl+L 锁定微信"),
            ]),
        },
    ]
}

fn btree(items: &[(&str, &str)]) -> BTreeMap<String, String> {
    items.iter().map(|(k, v)| ((*k).to_string(), (*v).to_string())).collect()
}

pub fn match_profile_for_process<'a>(profiles: &'a [WinProfile], exe_name: &str) -> &'a WinProfile {
    let lower = exe_name.to_ascii_lowercase();
    profiles
        .iter()
        .find(|p| p.process_names.iter().any(|n| n == &lower))
        .unwrap_or(&profiles[0])
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WinSettings {
    pub active_profile_id: String,
    pub mirror_left_hand: bool,
    pub meeting_mic_mode: bool,
    pub protect_default_mic: bool,
    pub auto_switch_profile: bool,
    pub launch_at_login: bool,
    pub voice_hotkey: VoiceHotkeyWin,
    pub macros: Vec<PromptMacroWin>,
}

impl Default for WinSettings {
    fn default() -> Self {
        Self {
            active_profile_id: "t3code".into(),
            mirror_left_hand: false,
            meeting_mic_mode: false,
            protect_default_mic: true,
            auto_switch_profile: true,
            launch_at_login: false,
            voice_hotkey: VoiceHotkeyWin::presets().remove(0),
            macros: PromptMacroWin::defaults(),
        }
    }
}

impl WinSettings {
    pub fn config_path() -> PathBuf {
        let base = std::env::var_os("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| std::env::temp_dir());
        base.join("VibeRemote").join("settings.json")
    }

    pub fn load() -> Self {
        let path = Self::config_path();
        fs::read_to_string(&path)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default()
    }

    pub fn save(&self) {
        let path = Self::config_path();
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string_pretty(self) {
            let _ = fs::write(&path, json);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_six_apps_match_process_names() {
        let profiles = built_in_profiles();
        assert_eq!(match_profile_for_process(&profiles, "T3-Code.exe").id, "t3code");
        assert_eq!(match_profile_for_process(&profiles, "Cursor.exe").id, "cursor");
        assert_eq!(match_profile_for_process(&profiles, "Code.exe").id, "cursor");
        assert_eq!(match_profile_for_process(&profiles, "Claude.exe").id, "claude");
        assert_eq!(match_profile_for_process(&profiles, "WindowsTerminal.exe").id, "terminal");
        assert_eq!(match_profile_for_process(&profiles, "chrome.exe").id, "chrome");
        assert_eq!(match_profile_for_process(&profiles, "msedge.exe").id, "chrome");
        assert_eq!(match_profile_for_process(&profiles, "WeChat.exe").id, "wechat");
        assert_eq!(match_profile_for_process(&profiles, "notepad.exe").id, "global");
    }

    #[test]
    fn left_hand_mirror_is_involution() {
        let all = [
            ControlId::Dial, ControlId::Nav, ControlId::Ok, ControlId::Wheel,
            ControlId::SideLeft, ControlId::SideRight,
            ControlId::K1, ControlId::K2, ControlId::K3, ControlId::K4,
            ControlId::K5, ControlId::K6, ControlId::K7, ControlId::K8,
        ];
        for c in all {
            assert_eq!(c.mirrored().mirrored(), c);
        }
        assert_eq!(ControlId::K1.mirrored(), ControlId::K2);
        assert_eq!(ControlId::SideLeft.mirrored(), ControlId::SideRight);
    }

    #[test]
    fn settings_json_roundtrip() {
        let s = WinSettings::default();
        let json = serde_json::to_string(&s).unwrap();
        let back: WinSettings = serde_json::from_str(&json).unwrap();
        assert_eq!(back.active_profile_id, "t3code");
        assert_eq!(back.macros.len(), 5);
    }
}
