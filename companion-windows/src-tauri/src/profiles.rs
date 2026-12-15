//! Cross-platform app profiles, complete editable Layer 0 / Layer 1 keymaps,
//! Left-Hand Mirror transform, voice hotkeys, dual-layer prompt macros, DSP/feedback
//! configs, app integrations, and backwards-compatible JSON persistence.

use crate::protocol::{
    is_valid_hardware_ascii, AudioDspWire, FeedbackWire, HardwareAction, HardwareMappingPage,
    PttMode,
};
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
    pub const ALL: [Self; 14] = [
        Self::Dial,
        Self::Nav,
        Self::Ok,
        Self::Wheel,
        Self::SideLeft,
        Self::SideRight,
        Self::K1,
        Self::K2,
        Self::K3,
        Self::K4,
        Self::K5,
        Self::K6,
        Self::K7,
        Self::K8,
    ];

    pub fn wire_index(self) -> u8 {
        match self {
            Self::Dial => 0,
            Self::Nav => 1,
            Self::Ok => 2,
            Self::Wheel => 3,
            Self::SideLeft => 4,
            Self::SideRight => 5,
            Self::K1 => 6,
            Self::K2 => 7,
            Self::K3 => 8,
            Self::K4 => 9,
            Self::K5 => 10,
            Self::K6 => 11,
            Self::K7 => 12,
            Self::K8 => 13,
        }
    }

    pub fn from_wire_index(idx: u8) -> Option<Self> {
        Self::ALL.get(idx as usize).copied()
    }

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

    pub fn logical(self, mirror_left_hand: bool) -> Self {
        if mirror_left_hand {
            self.mirrored()
        } else {
            self
        }
    }

    pub fn hardware_triggers(self, layer: MappingLayer) -> &'static [TriggerKind] {
        match self {
            Self::Dial => &[TriggerKind::Ccw, TriggerKind::Cw],
            Self::Nav => &[TriggerKind::Single],
            Self::SideLeft | Self::SideRight => {
                if layer == MappingLayer::Layer0 {
                    &[TriggerKind::Hold]
                } else {
                    &[]
                }
            }
            _ => &[TriggerKind::Single, TriggerKind::Double, TriggerKind::Long],
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum MappingLayer {
    Layer0 = 0,
    Layer1Fn = 1,
}

impl MappingLayer {
    pub const ALL: [Self; 2] = [Self::Layer0, Self::Layer1Fn];

    pub fn wire_index(self) -> u8 {
        self as u8
    }

    pub fn from_wire_index(v: u8) -> Option<Self> {
        match v {
            0 => Some(Self::Layer0),
            1 => Some(Self::Layer1Fn),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum TriggerKind {
    Single,
    Double,
    Long,
    Ccw,
    Cw,
    Scroll,
    Hold,
    DualSideHold,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ActionCategory {
    Shortcut,
    Navigation,
    PromptMacro,
    System,
    Mouse,
    Disabled,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(default)]
pub struct KeyAction {
    pub label: String,
    pub category: ActionCategory,
    pub shortcut_display: Option<String>,
    pub prompt_macro_id: Option<String>,
    pub hardware_action: Option<HardwareAction>,
}

impl Default for KeyAction {
    fn default() -> Self {
        Self::disabled()
    }
}

impl KeyAction {
    pub fn disabled() -> Self {
        Self {
            label: "未设置".into(),
            category: ActionCategory::Disabled,
            shortcut_display: None,
            prompt_macro_id: None,
            hardware_action: Some(HardwareAction::DISABLED),
        }
    }

    pub fn shortcut(label: &str, shortcut: &str) -> Self {
        Self {
            label: label.into(),
            category: ActionCategory::Shortcut,
            shortcut_display: Some(shortcut.into()),
            prompt_macro_id: None,
            hardware_action: HardwareAction::parse_shortcut(shortcut),
        }
    }

    pub fn nav(label: &str, shortcut: Option<&str>) -> Self {
        Self {
            label: label.into(),
            category: ActionCategory::Navigation,
            shortcut_display: shortcut.map(str::to_string),
            prompt_macro_id: None,
            hardware_action: shortcut.and_then(HardwareAction::parse_shortcut),
        }
    }

    pub fn system(label: &str, hw: Option<HardwareAction>) -> Self {
        Self {
            label: label.into(),
            category: ActionCategory::System,
            shortcut_display: None,
            prompt_macro_id: None,
            hardware_action: hw,
        }
    }

    pub fn mouse(label: &str, hw: Option<HardwareAction>) -> Self {
        Self {
            label: label.into(),
            category: ActionCategory::Mouse,
            shortcut_display: None,
            prompt_macro_id: None,
            hardware_action: hw,
        }
    }

    pub fn prompt_macro(label: &str, macro_id: &str, slot: Option<u8>) -> Self {
        Self {
            label: label.into(),
            category: ActionCategory::PromptMacro,
            shortcut_display: None,
            prompt_macro_id: Some(macro_id.into()),
            hardware_action: slot.map(|s| HardwareAction::new(3, s, 0)),
        }
    }

    pub fn offline_ascii(slot: u8) -> Self {
        Self {
            label: format!("脱机宏 #{}", slot + 1),
            category: ActionCategory::PromptMacro,
            shortcut_display: None,
            prompt_macro_id: None,
            hardware_action: Some(HardwareAction::new(6, slot.min(4), 0)),
        }
    }

    pub fn encode_hardware(&self, macros: &[PromptMacroWin]) -> Option<HardwareAction> {
        if let Some(hw) = self.hardware_action {
            if hw.is_valid() {
                return Some(hw);
            }
        }
        if self.category == ActionCategory::Disabled {
            return Some(HardwareAction::DISABLED);
        }
        if let Some(ref mid) = self.prompt_macro_id {
            if let Some(slot) = macros
                .iter()
                .find(|m| &m.id == mid)
                .and_then(|m| m.slot_wire_id)
            {
                return Some(HardwareAction::new(3, slot, 0));
            }
            return None;
        }
        if let Some(ref sc) = self.shortcut_display {
            if let Some(parsed) = HardwareAction::parse_shortcut(sc) {
                return Some(parsed);
            }
        }
        match self.label.as_str() {
            "聚焦对话框" | "聚焦输入框" => Some(HardwareAction::new(3, 0, 1)),
            "切 Profile" => Some(HardwareAction::new(3, 0, 3)),
            "音量 +" => Some(HardwareAction::new(2, 233, 0)),
            "音量 -" => Some(HardwareAction::new(2, 234, 0)),
            "播放 / 暂停" => Some(HardwareAction::new(2, 205, 0)),
            "鼠标左键" => Some(HardwareAction::new(4, 1, 1)),
            "鼠标右键" => Some(HardwareAction::new(4, 2, 1)),
            "鼠标中键" => Some(HardwareAction::new(4, 4, 1)),
            "左键双击" => Some(HardwareAction::new(4, 1, 2)),
            _ => None,
        }
    }

    pub fn from_hardware(hw: HardwareAction, macros: &[PromptMacroWin]) -> Self {
        match hw.kind {
            1 => {
                let sc = hw
                    .format_shortcut()
                    .unwrap_or_else(|| format!("HID {}", hw.b));
                Self {
                    label: sc.clone(),
                    category: ActionCategory::Shortcut,
                    shortcut_display: Some(sc),
                    prompt_macro_id: None,
                    hardware_action: Some(hw),
                }
            }
            2 => {
                let usage = (hw.a as u16) | ((hw.b as u16) << 8);
                let lbl = match usage {
                    233 => "音量 +".to_string(),
                    234 => "音量 -".to_string(),
                    205 => "播放 / 暂停".to_string(),
                    _ => format!("媒体键 {}", usage),
                };
                Self {
                    label: lbl,
                    category: ActionCategory::Mouse,
                    shortcut_display: None,
                    prompt_macro_id: None,
                    hardware_action: Some(hw),
                }
            }
            3 => {
                if hw.b == 0 {
                    if let Some(m) = macros.iter().find(|m| m.slot_wire_id == Some(hw.a)) {
                        return Self {
                            label: format!("宏: {}", m.short_label),
                            category: ActionCategory::PromptMacro,
                            shortcut_display: None,
                            prompt_macro_id: Some(m.id.clone()),
                            hardware_action: Some(hw),
                        };
                    }
                    return Self {
                        label: format!("伴侣宏 #{}", hw.a + 1),
                        category: ActionCategory::PromptMacro,
                        shortcut_display: None,
                        prompt_macro_id: None,
                        hardware_action: Some(hw),
                    };
                }
                let lbl = match hw.b {
                    1 => "聚焦输入框",
                    2 => "语音热键",
                    3 => "切 Profile",
                    4 => "锁定提示",
                    _ => "伴侣动作",
                };
                Self {
                    label: lbl.into(),
                    category: ActionCategory::System,
                    shortcut_display: None,
                    prompt_macro_id: None,
                    hardware_action: Some(hw),
                }
            }
            4 => {
                let lbl = match (hw.a, hw.b) {
                    (1, 2) => "左键双击".to_string(),
                    (1, _) => "鼠标左键".to_string(),
                    (2, _) => "鼠标右键".to_string(),
                    (4, _) => "鼠标中键".to_string(),
                    _ => format!("鼠标 {}", hw.a),
                };
                Self {
                    label: lbl,
                    category: ActionCategory::Mouse,
                    shortcut_display: None,
                    prompt_macro_id: None,
                    hardware_action: Some(hw),
                }
            }
            5 => Self::disabled(),
            6 => Self::offline_ascii(hw.a),
            _ => Self {
                label: format!("硬件动作 {}", hw.kind),
                category: ActionCategory::System,
                shortcut_display: None,
                prompt_macro_id: None,
                hardware_action: Some(hw),
            },
        }
    }
}

pub fn mapping_key_id(layer: MappingLayer, control: ControlId, trigger: TriggerKind) -> String {
    format!("{}:{:?}:{:?}", layer.wire_index(), control, trigger)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct ButtonMappingStore {
    pub global_bindings: BTreeMap<String, KeyAction>,
    pub profile_overrides: BTreeMap<String, BTreeMap<String, KeyAction>>,
}

impl Default for ButtonMappingStore {
    fn default() -> Self {
        Self {
            global_bindings: Self::default_global_bindings(),
            profile_overrides: Self::default_profile_overrides(),
        }
    }
}

impl ButtonMappingStore {
    pub fn action(
        &self,
        profile_id: &str,
        layer: MappingLayer,
        physical_control: ControlId,
        trigger: TriggerKind,
        mirror_left_hand: bool,
    ) -> KeyAction {
        let logical = physical_control.logical(mirror_left_hand);
        let k = mapping_key_id(layer, logical, trigger);
        if profile_id != "global" {
            if let Some(ov) = self
                .profile_overrides
                .get(profile_id)
                .and_then(|m| m.get(&k))
            {
                return ov.clone();
            }
        }
        self.global_bindings
            .get(&k)
            .cloned()
            .unwrap_or_else(KeyAction::disabled)
    }

    pub fn is_overridden(
        &self,
        profile_id: &str,
        layer: MappingLayer,
        physical_control: ControlId,
        trigger: TriggerKind,
        mirror_left_hand: bool,
    ) -> bool {
        if profile_id == "global" {
            return false;
        }
        let logical = physical_control.logical(mirror_left_hand);
        let k = mapping_key_id(layer, logical, trigger);
        self.profile_overrides
            .get(profile_id)
            .map(|m| m.contains_key(&k))
            .unwrap_or(false)
    }

    pub fn set_action(
        &mut self,
        profile_id: &str,
        layer: MappingLayer,
        physical_control: ControlId,
        trigger: TriggerKind,
        mirror_left_hand: bool,
        action: KeyAction,
    ) {
        let logical = physical_control.logical(mirror_left_hand);
        let k = mapping_key_id(layer, logical, trigger);
        if profile_id == "global" {
            self.global_bindings.insert(k, action);
        } else {
            let global_val = self.global_bindings.get(&k);
            let entry = self
                .profile_overrides
                .entry(profile_id.to_string())
                .or_default();
            if global_val == Some(&action) {
                entry.remove(&k);
            } else {
                entry.insert(k, action);
            }
        }
    }

    pub fn reset_single(
        &mut self,
        profile_id: &str,
        layer: MappingLayer,
        physical_control: ControlId,
        trigger: TriggerKind,
        mirror_left_hand: bool,
    ) {
        let logical = physical_control.logical(mirror_left_hand);
        let k = mapping_key_id(layer, logical, trigger);
        if profile_id == "global" {
            if let Some(def) = Self::default_global_bindings().remove(&k) {
                self.global_bindings.insert(k, def);
            } else {
                self.global_bindings.remove(&k);
            }
        } else {
            let defs = Self::default_profile_overrides();
            let def_ov = defs.get(profile_id).and_then(|m| m.get(&k)).cloned();
            let entry = self
                .profile_overrides
                .entry(profile_id.to_string())
                .or_default();
            if let Some(d) = def_ov {
                entry.insert(k, d);
            } else {
                entry.remove(&k);
            }
        }
    }

    pub fn reset_profile(&mut self, profile_id: &str) {
        if profile_id == "global" {
            self.global_bindings = Self::default_global_bindings();
        } else {
            let mut defs = Self::default_profile_overrides();
            if let Some(def_map) = defs.remove(profile_id) {
                self.profile_overrides
                    .insert(profile_id.to_string(), def_map);
            } else {
                self.profile_overrides.remove(profile_id);
            }
        }
    }

    pub fn build_hardware_pages(
        &self,
        profile_id: &str,
        hw_profile_idx: u8,
        macros: &[PromptMacroWin],
    ) -> Vec<HardwareMappingPage> {
        let defaults = Self::default_global_bindings();
        let mut pages = Vec::new();
        for layer in MappingLayer::ALL {
            for ctrl in ControlId::ALL {
                let triggers = ctrl.hardware_triggers(layer);
                if triggers.is_empty() {
                    continue;
                }
                let mut page = HardwareMappingPage {
                    profile: hw_profile_idx,
                    layer: layer.wire_index(),
                    control: ctrl.wire_index(),
                    actions: [HardwareAction::INHERIT; 3],
                };
                for (slot, &trig) in triggers.iter().enumerate() {
                    let k = mapping_key_id(layer, ctrl, trig);
                    let local = if hw_profile_idx == 0 {
                        self.global_bindings.get(&k)
                    } else {
                        self.profile_overrides
                            .get(profile_id)
                            .and_then(|m| m.get(&k))
                    };
                    if let Some(act) = local {
                        if hw_profile_idx == 0 && defaults.get(&k) == Some(act) {
                            page.actions[slot] = HardwareAction::INHERIT;
                        } else if let Some(enc) = act.encode_hardware(macros) {
                            page.actions[slot] = enc;
                        }
                    }
                }
                pages.push(page);
            }
        }
        pages
    }

    pub fn apply_hardware_page(
        &mut self,
        page: HardwareMappingPage,
        profile_id: &str,
        macros: &[PromptMacroWin],
    ) {
        let Some(layer) = MappingLayer::from_wire_index(page.layer) else {
            return;
        };
        let Some(ctrl) = ControlId::from_wire_index(page.control) else {
            return;
        };
        let defaults = Self::default_global_bindings();
        for (slot, &trig) in ctrl.hardware_triggers(layer).iter().enumerate() {
            let k = mapping_key_id(layer, ctrl, trig);
            let hw = page.actions[slot];
            if page.profile == 0 {
                if hw == HardwareAction::INHERIT {
                    if let Some(d) = defaults.get(&k) {
                        self.global_bindings.insert(k, d.clone());
                    }
                } else {
                    self.global_bindings
                        .insert(k, KeyAction::from_hardware(hw, macros));
                }
            } else {
                let entry = self
                    .profile_overrides
                    .entry(profile_id.to_string())
                    .or_default();
                if hw == HardwareAction::INHERIT {
                    entry.remove(&k);
                } else {
                    entry.insert(k, KeyAction::from_hardware(hw, macros));
                }
            }
        }
    }

    pub fn default_global_bindings() -> BTreeMap<String, KeyAction> {
        let mut m = BTreeMap::new();
        let mut set = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            m.insert(mapping_key_id(l, c, t), a);
        };

        set(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一页", "Alt+Left"));
        set(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一页", "Alt+Right"));
        set(MappingLayer::Layer0, ControlId::Nav, TriggerKind::Single, KeyAction::nav("方向键 ↑↓←→", None));
        set(MappingLayer::Layer0, ControlId::Nav, TriggerKind::Long, KeyAction::nav("连续连发导航", None));
        set(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Single, KeyAction::shortcut("Enter 发送", "Enter"));
        set(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Double, KeyAction::shortcut("Space 空格", "Space"));
        set(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Long, KeyAction::shortcut("Shift+Enter 换行", "Shift+Enter"));
        set(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Scroll, KeyAction::nav("垂直平滑滚动", None));
        set(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Single, KeyAction::nav("切滚动倍率", None));
        set(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Double, KeyAction::nav("跳至顶部", Some("Ctrl+Home")));
        set(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Long, KeyAction::nav("跳至底部", Some("Ctrl+End")));
        set(MappingLayer::Layer0, ControlId::SideLeft, TriggerKind::Hold, KeyAction::system("按住切 Fn 扩展层", None));
        set(MappingLayer::Layer0, ControlId::SideLeft, TriggerKind::DualSideHold, KeyAction::system("双侧2s 查电量", None));
        set(MappingLayer::Layer0, ControlId::SideRight, TriggerKind::Hold, KeyAction::system("语音直驱 PTT", None));
        set(MappingLayer::Layer0, ControlId::SideRight, TriggerKind::DualSideHold, KeyAction::system("双侧2s 会议常开麦", None));

        set(MappingLayer::Layer0, ControlId::K1, TriggerKind::Single, KeyAction::shortcut("Backspace", "Backspace"));
        set(MappingLayer::Layer0, ControlId::K1, TriggerKind::Double, KeyAction::shortcut("Ctrl+Z 撤销", "Ctrl+Z"));
        set(MappingLayer::Layer0, ControlId::K1, TriggerKind::Long, KeyAction::shortcut("Ctrl+Shift+Z 重做", "Ctrl+Shift+Z"));

        set(MappingLayer::Layer0, ControlId::K2, TriggerKind::Single, KeyAction::shortcut("Esc 打断", "Esc"));
        set(MappingLayer::Layer0, ControlId::K2, TriggerKind::Double, KeyAction::shortcut("Ctrl+W 关标签", "Ctrl+W"));
        set(MappingLayer::Layer0, ControlId::K2, TriggerKind::Long, KeyAction::shortcut("Ctrl+C 强杀", "Ctrl+C"));

        set(MappingLayer::Layer0, ControlId::K3, TriggerKind::Single, KeyAction::shortcut("Tab 补全", "Tab"));
        set(MappingLayer::Layer0, ControlId::K3, TriggerKind::Double, KeyAction::shortcut("Ctrl+. 修复", "Ctrl+."));
        set(MappingLayer::Layer0, ControlId::K3, TriggerKind::Long, KeyAction::shortcut("Shift+Tab 反切", "Shift+Tab"));

        set(MappingLayer::Layer0, ControlId::K4, TriggerKind::Single, KeyAction::shortcut("Ctrl+K 命令面板", "Ctrl+K"));
        set(MappingLayer::Layer0, ControlId::K4, TriggerKind::Double, KeyAction::shortcut("Ctrl+P 搜文件", "Ctrl+P"));
        set(MappingLayer::Layer0, ControlId::K4, TriggerKind::Long, KeyAction::system("聚焦输入框", Some(HardwareAction::new(3, 0, 1))));

        set(MappingLayer::Layer0, ControlId::K5, TriggerKind::Single, KeyAction::shortcut("Alt+Tab 切软件", "Alt+Tab"));
        set(MappingLayer::Layer0, ControlId::K5, TriggerKind::Double, KeyAction::shortcut("Win+Tab 视图", "Win+Tab"));
        set(MappingLayer::Layer0, ControlId::K5, TriggerKind::Long, KeyAction::shortcut("Ctrl+J 终端", "Ctrl+J"));

        set(MappingLayer::Layer0, ControlId::K6, TriggerKind::Single, KeyAction::shortcut("Ctrl+R 刷新", "Ctrl+R"));
        set(MappingLayer::Layer0, ControlId::K6, TriggerKind::Double, KeyAction::shortcut("Ctrl+F 查找", "Ctrl+F"));
        set(MappingLayer::Layer0, ControlId::K6, TriggerKind::Long, KeyAction::shortcut("Ctrl+Shift+R 强刷", "Ctrl+Shift+R"));

        set(MappingLayer::Layer0, ControlId::K7, TriggerKind::Single, KeyAction::shortcut("Ctrl+V 粘贴", "Ctrl+V"));
        set(MappingLayer::Layer0, ControlId::K7, TriggerKind::Double, KeyAction::shortcut("Ctrl+X 剪切", "Ctrl+X"));
        set(MappingLayer::Layer0, ControlId::K7, TriggerKind::Long, KeyAction::shortcut("Ctrl+C 复制", "Ctrl+C"));

        set(MappingLayer::Layer0, ControlId::K8, TriggerKind::Single, KeyAction::shortcut("Ctrl+N 新建", "Ctrl+N"));
        set(MappingLayer::Layer0, ControlId::K8, TriggerKind::Double, KeyAction::system("切 Profile", Some(HardwareAction::new(3, 0, 3))));
        set(MappingLayer::Layer0, ControlId::K8, TriggerKind::Long, KeyAction::prompt_macro("宏: 继续执行", "macro-continue", Some(0)));

        set(MappingLayer::Layer1Fn, ControlId::Dial, TriggerKind::Ccw, KeyAction::mouse("音量 -", Some(HardwareAction::new(2, 234, 0))));
        set(MappingLayer::Layer1Fn, ControlId::Dial, TriggerKind::Cw, KeyAction::mouse("音量 +", Some(HardwareAction::new(2, 233, 0))));
        set(MappingLayer::Layer1Fn, ControlId::Nav, TriggerKind::Single, KeyAction::mouse("模拟鼠标移动", None));
        set(MappingLayer::Layer1Fn, ControlId::Nav, TriggerKind::Long, KeyAction::mouse("加速鼠标移动", None));
        set(MappingLayer::Layer1Fn, ControlId::Ok, TriggerKind::Single, KeyAction::mouse("鼠标左键", Some(HardwareAction::new(4, 1, 1))));
        set(MappingLayer::Layer1Fn, ControlId::Ok, TriggerKind::Double, KeyAction::mouse("左键双击", Some(HardwareAction::new(4, 1, 2))));
        set(MappingLayer::Layer1Fn, ControlId::Ok, TriggerKind::Long, KeyAction::mouse("鼠标右键", Some(HardwareAction::new(4, 2, 1))));
        set(MappingLayer::Layer1Fn, ControlId::Wheel, TriggerKind::Scroll, KeyAction::nav("页面缩放 Ctrl+/-", None));
        set(MappingLayer::Layer1Fn, ControlId::Wheel, TriggerKind::Single, KeyAction::shortcut("Ctrl+0 复位缩放", "Ctrl+0"));
        set(MappingLayer::Layer1Fn, ControlId::Wheel, TriggerKind::Double, KeyAction::mouse("播放 / 暂停", Some(HardwareAction::new(2, 205, 0))));
        set(MappingLayer::Layer1Fn, ControlId::Wheel, TriggerKind::Long, KeyAction::shortcut("Ctrl+Shift+T 恢复关页", "Ctrl+Shift+T"));
        set(MappingLayer::Layer1Fn, ControlId::SideLeft, TriggerKind::Hold, KeyAction::system("Fn 扩展层激活中", None));
        set(MappingLayer::Layer1Fn, ControlId::SideRight, TriggerKind::Hold, KeyAction::system("语音直驱 PTT", None));

        set(MappingLayer::Layer1Fn, ControlId::K1, TriggerKind::Single, KeyAction::shortcut("Del 前删", "Del"));
        set(MappingLayer::Layer1Fn, ControlId::K1, TriggerKind::Double, KeyAction::shortcut("Ctrl+S 保存", "Ctrl+S"));
        set(MappingLayer::Layer1Fn, ControlId::K1, TriggerKind::Long, KeyAction::shortcut("Ctrl+A 全选", "Ctrl+A"));
        set(MappingLayer::Layer1Fn, ControlId::K2, TriggerKind::Single, KeyAction::shortcut("Win+Shift+S 截图", "Win+Shift+S"));
        set(MappingLayer::Layer1Fn, ControlId::K2, TriggerKind::Double, KeyAction::shortcut("Ctrl+Shift+P 面板", "Ctrl+Shift+P"));
        set(MappingLayer::Layer1Fn, ControlId::K2, TriggerKind::Long, KeyAction::shortcut("Alt+F4 关闭窗口", "Alt+F4"));
        set(MappingLayer::Layer1Fn, ControlId::K3, TriggerKind::Single, KeyAction::prompt_macro("宏: 先给计划", "macro-plan", Some(1)));
        set(MappingLayer::Layer1Fn, ControlId::K3, TriggerKind::Double, KeyAction::shortcut("Ctrl+Shift+E 推理", "Ctrl+Shift+E"));
        set(MappingLayer::Layer1Fn, ControlId::K3, TriggerKind::Long, KeyAction::shortcut("Ctrl+Shift+M 选模型", "Ctrl+Shift+M"));
        set(MappingLayer::Layer1Fn, ControlId::K4, TriggerKind::Single, KeyAction::prompt_macro("宏: 跑测试", "macro-test", Some(2)));
        set(MappingLayer::Layer1Fn, ControlId::K4, TriggerKind::Double, KeyAction::shortcut("Ctrl+Shift+F 全局搜", "Ctrl+Shift+F"));
        set(MappingLayer::Layer1Fn, ControlId::K4, TriggerKind::Long, KeyAction::shortcut("F12 开发者工具", "F12"));
        set(MappingLayer::Layer1Fn, ControlId::K5, TriggerKind::Single, KeyAction::shortcut("Ctrl+B 侧边栏", "Ctrl+B"));
        set(MappingLayer::Layer1Fn, ControlId::K5, TriggerKind::Double, KeyAction::shortcut("Win+D 显示桌面", "Win+D"));
        set(MappingLayer::Layer1Fn, ControlId::K5, TriggerKind::Long, KeyAction::shortcut("Ctrl+Shift+G 分支", "Ctrl+Shift+G"));
        set(MappingLayer::Layer1Fn, ControlId::K6, TriggerKind::Single, KeyAction::prompt_macro("宏: 查边界", "macro-edge", Some(3)));
        set(MappingLayer::Layer1Fn, ControlId::K6, TriggerKind::Double, KeyAction::shortcut("F5 刷新", "F5"));
        set(MappingLayer::Layer1Fn, ControlId::K6, TriggerKind::Long, KeyAction::shortcut("Ctrl+O 打开", "Ctrl+O"));
        set(MappingLayer::Layer1Fn, ControlId::K7, TriggerKind::Single, KeyAction::prompt_macro("宏: 总结改动", "macro-summary", Some(4)));
        set(MappingLayer::Layer1Fn, ControlId::K7, TriggerKind::Double, KeyAction::shortcut("Ctrl+Shift+C 复制链", "Ctrl+Shift+C"));
        set(MappingLayer::Layer1Fn, ControlId::K7, TriggerKind::Long, KeyAction::shortcut("Win+V 剪贴板历史", "Win+V"));
        set(MappingLayer::Layer1Fn, ControlId::K8, TriggerKind::Single, KeyAction::shortcut("Ctrl+Shift+N 新窗口", "Ctrl+Shift+N"));
        set(MappingLayer::Layer1Fn, ControlId::K8, TriggerKind::Double, KeyAction::system("会议常开麦", None));
        set(MappingLayer::Layer1Fn, ControlId::K8, TriggerKind::Long, KeyAction::offline_ascii(0));

        m
    }

    pub fn default_profile_overrides() -> BTreeMap<String, BTreeMap<String, KeyAction>> {
        let mut all = BTreeMap::new();

        let mut t3 = BTreeMap::new();
        let mut set_t3 = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            t3.insert(mapping_key_id(l, c, t), a);
        };
        set_t3(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一线程", "Ctrl+Shift+["));
        set_t3(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一线程", "Ctrl+Shift+]"));
        set_t3(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Double, KeyAction::shortcut("队列插话", "Ctrl+Enter"));
        set_t3(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Single, KeyAction::shortcut("开关 Diff", "Ctrl+D"));
        set_t3(MappingLayer::Layer0, ControlId::K2, TriggerKind::Double, KeyAction::shortcut("完结线程", "Ctrl+Shift+S"));
        set_t3(MappingLayer::Layer0, ControlId::K3, TriggerKind::Double, KeyAction::shortcut("推理强度", "Ctrl+Shift+E"));
        set_t3(MappingLayer::Layer0, ControlId::K3, TriggerKind::Long, KeyAction::shortcut("切 Plan 模式", "Shift+Tab"));
        set_t3(MappingLayer::Layer0, ControlId::K5, TriggerKind::Double, KeyAction::shortcut("开关侧栏", "Ctrl+B"));
        set_t3(MappingLayer::Layer0, ControlId::K6, TriggerKind::Double, KeyAction::shortcut("开关预览", "Ctrl+Shift+J"));
        set_t3(MappingLayer::Layer0, ControlId::K7, TriggerKind::Double, KeyAction::shortcut("复制 PR 链", "Ctrl+Shift+C"));
        set_t3(MappingLayer::Layer0, ControlId::K8, TriggerKind::Single, KeyAction::shortcut("新建线程", "Ctrl+Shift+O"));
        set_t3(MappingLayer::Layer1Fn, ControlId::K2, TriggerKind::Double, KeyAction::shortcut("置顶线程", "Ctrl+Shift+P"));
        set_t3(MappingLayer::Layer1Fn, ControlId::K8, TriggerKind::Long, KeyAction::shortcut("无项目线程", "Ctrl+Alt+N"));
        all.insert("t3code".to_string(), t3);

        let mut cur = BTreeMap::new();
        let mut set_cur = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            cur.insert(mapping_key_id(l, c, t), a);
        };
        set_cur(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一标签", "Ctrl+PgUp"));
        set_cur(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一标签", "Ctrl+PgDn"));
        set_cur(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Double, KeyAction::shortcut("接受发送", "Ctrl+Enter"));
        set_cur(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Single, KeyAction::shortcut("分屏视图", "Ctrl+\\"));
        set_cur(MappingLayer::Layer0, ControlId::K3, TriggerKind::Long, KeyAction::shortcut("Agent 模式", "Shift+Tab"));
        set_cur(MappingLayer::Layer0, ControlId::K4, TriggerKind::Long, KeyAction::shortcut("唤出 Chat", "Ctrl+L"));
        set_cur(MappingLayer::Layer0, ControlId::K5, TriggerKind::Long, KeyAction::shortcut("开关终端", "Ctrl+`"));
        set_cur(MappingLayer::Layer0, ControlId::K6, TriggerKind::Single, KeyAction::shortcut("命令面板", "Ctrl+Shift+P"));
        set_cur(MappingLayer::Layer0, ControlId::K6, TriggerKind::Long, KeyAction::shortcut("保存文件", "Ctrl+S"));
        set_cur(MappingLayer::Layer0, ControlId::K7, TriggerKind::Double, KeyAction::shortcut("注释行", "Ctrl+/"));
        set_cur(MappingLayer::Layer0, ControlId::K8, TriggerKind::Single, KeyAction::shortcut("Composer", "Ctrl+I"));
        all.insert("cursor".to_string(), cur);

        let mut cl = BTreeMap::new();
        let mut set_cl = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            cl.insert(mapping_key_id(l, c, t), a);
        };
        set_cl(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一对话", "Ctrl+Shift+["));
        set_cl(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一对话", "Ctrl+Shift+]"));
        set_cl(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Double, KeyAction::shortcut("Ctrl+Enter", "Ctrl+Enter"));
        set_cl(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Single, KeyAction::shortcut("开关侧栏", "Ctrl+\\"));
        set_cl(MappingLayer::Layer0, ControlId::K2, TriggerKind::Double, KeyAction::shortcut("快捷对话", "Ctrl+Shift+K"));
        set_cl(MappingLayer::Layer0, ControlId::K6, TriggerKind::Double, KeyAction::shortcut("复制回复", "Ctrl+Shift+C"));
        all.insert("claude".to_string(), cl);

        let mut term = BTreeMap::new();
        let mut set_term = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            term.insert(mapping_key_id(l, c, t), a);
        };
        set_term(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一标签", "Ctrl+Shift+Tab"));
        set_term(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一标签", "Ctrl+Tab"));
        set_term(MappingLayer::Layer0, ControlId::Wheel, TriggerKind::Single, KeyAction::shortcut("智能分屏", "Alt+Shift+D"));
        set_term(MappingLayer::Layer0, ControlId::K1, TriggerKind::Double, KeyAction::shortcut("删前词", "Ctrl+W"));
        set_term(MappingLayer::Layer0, ControlId::K1, TriggerKind::Long, KeyAction::shortcut("清整行", "Ctrl+U"));
        set_term(MappingLayer::Layer0, ControlId::K2, TriggerKind::Double, KeyAction::shortcut("关窗格", "Ctrl+Shift+W"));
        set_term(MappingLayer::Layer0, ControlId::K3, TriggerKind::Double, KeyAction::shortcut("搜历史", "Ctrl+R"));
        set_term(MappingLayer::Layer0, ControlId::K4, TriggerKind::Single, KeyAction::shortcut("清屏", "Ctrl+L"));
        set_term(MappingLayer::Layer0, ControlId::K8, TriggerKind::Single, KeyAction::shortcut("新标签", "Ctrl+Shift+T"));
        all.insert("terminal".to_string(), term);

        let mut br = BTreeMap::new();
        let mut set_br = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            br.insert(mapping_key_id(l, c, t), a);
        };
        set_br(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一标签", "Ctrl+PgUp"));
        set_br(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一标签", "Ctrl+PgDn"));
        set_br(MappingLayer::Layer0, ControlId::K1, TriggerKind::Single, KeyAction::shortcut("后退", "Alt+Left"));
        set_br(MappingLayer::Layer0, ControlId::K1, TriggerKind::Double, KeyAction::shortcut("恢复关页", "Ctrl+Shift+T"));
        set_br(MappingLayer::Layer0, ControlId::K1, TriggerKind::Long, KeyAction::shortcut("前进", "Alt+Right"));
        set_br(MappingLayer::Layer0, ControlId::K2, TriggerKind::Single, KeyAction::shortcut("关标签", "Ctrl+W"));
        set_br(MappingLayer::Layer0, ControlId::K3, TriggerKind::Double, KeyAction::shortcut("收藏页", "Ctrl+D"));
        set_br(MappingLayer::Layer0, ControlId::K3, TriggerKind::Long, KeyAction::shortcut("开发者工具", "F12"));
        set_br(MappingLayer::Layer0, ControlId::K4, TriggerKind::Single, KeyAction::shortcut("地址栏", "Ctrl+L"));
        set_br(MappingLayer::Layer0, ControlId::K8, TriggerKind::Single, KeyAction::shortcut("新标签", "Ctrl+T"));
        all.insert("chrome".to_string(), br);

        let mut wx = BTreeMap::new();
        let mut set_wx = |l: MappingLayer, c: ControlId, t: TriggerKind, a: KeyAction| {
            wx.insert(mapping_key_id(l, c, t), a);
        };
        set_wx(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Ccw, KeyAction::shortcut("上一会话", "Ctrl+Shift+Tab"));
        set_wx(MappingLayer::Layer0, ControlId::Dial, TriggerKind::Cw, KeyAction::shortcut("下一会话", "Ctrl+Tab"));
        set_wx(MappingLayer::Layer0, ControlId::Ok, TriggerKind::Long, KeyAction::shortcut("Ctrl+Enter 换行", "Ctrl+Enter"));
        set_wx(MappingLayer::Layer0, ControlId::K3, TriggerKind::Single, KeyAction::shortcut("微信截图", "Alt+A"));
        set_wx(MappingLayer::Layer0, ControlId::K3, TriggerKind::Long, KeyAction::shortcut("系统截图", "Win+Shift+S"));
        set_wx(MappingLayer::Layer0, ControlId::K4, TriggerKind::Single, KeyAction::shortcut("搜联系人", "Ctrl+F"));
        set_wx(MappingLayer::Layer0, ControlId::K8, TriggerKind::Long, KeyAction::shortcut("锁定微信", "Ctrl+L"));
        all.insert("wechat".to_string(), wx);

        all
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct VoiceHotkeyWin {
    pub display: String,
    pub vk_code: u16,
    pub ctrl: bool,
    pub shift: bool,
    pub alt: bool,
    pub win: bool,
    pub tap_to_toggle: bool,
}

impl Default for VoiceHotkeyWin {
    fn default() -> Self {
        Self::presets().remove(0)
    }
}

pub fn vk_to_name(vk: u16) -> String {
    match vk {
        0x41..=0x5A => format!("{}", (vk as u8) as char),
        0x30..=0x39 => format!("{}", (vk as u8) as char),
        0x70..=0x87 => format!("F{}", vk - 0x70 + 1),
        0x20 => "Space".into(),
        0x0D => "Enter".into(),
        0x1B => "Esc".into(),
        0x09 => "Tab".into(),
        0x08 => "Backspace".into(),
        0xA5 => "Right Alt".into(),
        0xA3 => "Right Ctrl".into(),
        0xC0 => "`".into(),
        0xBC => ",".into(),
        0xBE => ".".into(),
        0xBF => "/".into(),
        0 => "组合修饰键".into(),
        _ => format!("VK 0x{:02X}", vk),
    }
}

impl VoiceHotkeyWin {
    pub fn shortcut_text(&self) -> String {
        if self.vk_code == 0xA5 && !self.ctrl && !self.shift && !self.win {
            return "Right Alt".into();
        }
        let mut parts = Vec::new();
        if self.win { parts.push("Win".to_string()); }
        if self.ctrl { parts.push("Ctrl".to_string()); }
        if self.shift { parts.push("Shift".to_string()); }
        if self.alt && self.vk_code != 0xA5 { parts.push("Alt".to_string()); }
        if self.vk_code != 0 {
            parts.push(vk_to_name(self.vk_code));
        }
        if parts.is_empty() {
            "未绑定".into()
        } else {
            parts.join(" + ")
        }
    }

    pub fn presets() -> Vec<Self> {
        vec![
            Self { display: "零冲突 F19（推荐 · 第三方语音工具改绑此键）".into(), vk_code: 0x82, ctrl: false, shift: false, alt: false, win: false, tap_to_toggle: false },
            Self { display: "零冲突 F20（点按开关 · 适合切换式听写）".into(), vk_code: 0x83, ctrl: false, shift: false, alt: false, win: false, tap_to_toggle: true },
            Self { display: "零冲突 Ctrl + F19（高兼容组合）".into(), vk_code: 0x82, ctrl: true, shift: false, alt: false, win: false, tap_to_toggle: false },
            Self { display: "右 Alt 按住说话（带防弹菜单掩码）".into(), vk_code: 0xA5, ctrl: false, shift: false, alt: true, win: false, tap_to_toggle: false },
            Self { display: "Windows 原生语音听写".into(), vk_code: 0x48, ctrl: false, shift: false, alt: false, win: true, tap_to_toggle: true },
            Self { display: "豆包 / 讯飞悬浮听写".into(), vk_code: 0x52, ctrl: true, shift: true, alt: false, win: false, tap_to_toggle: false },
            Self { display: "T3 Code 语音听写".into(), vk_code: 0x44, ctrl: true, shift: true, alt: false, win: false, tap_to_toggle: false },
            Self { display: "微信输入法语音转文字".into(), vk_code: 0x20, ctrl: false, shift: false, alt: true, win: false, tap_to_toggle: false },
            Self { display: "闪电说 (Ctrl+Win+Shift)".into(), vk_code: 0, ctrl: true, shift: true, alt: false, win: true, tap_to_toggle: true },
            Self { display: "Wispr Flow / Superwhisper".into(), vk_code: 0x20, ctrl: true, shift: false, alt: false, win: true, tap_to_toggle: false },
        ]
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum VoiceDeliveryMode {
    /// 100% local in-process GGUF inference via transcribe.cpp (SenseVoiceSmall / Qwen3-ASR / Fun-ASR-Nano)
    LocalOffline,
    /// Zero-popup direct capture + built-in ASR + receipt-sequenced paste (inspired by Handy)
    BuiltInDirect,
    /// Drive external dictation app via low-conflict masked SendInput hotkey (F13-F24 recommended)
    ExternalHotkey,
}

impl Default for VoiceDeliveryMode {
    fn default() -> Self {
        Self::LocalOffline
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct LocalAsrSettings {
    /// Active local GGUF model id from catalog
    pub active_model_id: String,
    /// Compute accelerator preference: "auto" (GPU first, CPU fallback) | "gpu" | "cpu"
    pub accelerator: String,
    /// Language hint ("zh", "en", "" for auto)
    pub language: String,
    /// Use domestic HuggingFace mirror (hf-mirror.com) when downloading GGUF models
    pub use_china_mirror: bool,
    /// Enable ITN (punctuation, digits, capitalization)
    pub enable_itn: bool,
    /// Automatically press Enter after receipt-confirmed silent paste
    pub auto_send_enter: bool,
    /// Prefer Vibe Remote Hardware UAC Mic when capturing
    pub prefer_vibe_mic: bool,
    /// CPU thread count (0 = automatic optimal count)
    pub threads: i32,
    /// Keep model hot-loaded in RAM after app startup
    pub preload_on_start: bool,
}

impl Default for LocalAsrSettings {
    fn default() -> Self {
        Self {
            active_model_id: "sensevoice-small-q8".into(),
            accelerator: "auto".into(),
            language: "zh".into(),
            use_china_mirror: true,
            enable_itn: true,
            auto_send_enter: false,
            prefer_vibe_mic: true,
            threads: 0,
            preload_on_start: true,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct BuiltInAsrSettings {
    /// Provider preset id: "siliconflow" | "groq" | "openai" | "local" | "custom"
    pub provider: String,
    /// Full OpenAI-compatible audio transcription endpoint URL
    pub endpoint: String,
    pub api_key: String,
    pub model: String,
    /// Language hint ("zh", "en", "" for auto)
    pub language: String,
    /// Optional vocabulary/style hint prompt
    pub prompt: String,
    /// Automatically press Enter after pasting transcript
    pub auto_send_enter: bool,
    /// Prefer Vibe Remote Mic when capturing audio (falls back to system default if unplugged)
    pub prefer_vibe_mic: bool,
}

impl Default for BuiltInAsrSettings {
    fn default() -> Self {
        Self {
            provider: "siliconflow".into(),
            endpoint: "https://api.siliconflow.cn/v1/audio/transcriptions".into(),
            api_key: String::new(),
            model: "FunAudioLLM/SenseVoiceSmall".into(),
            language: "zh".into(),
            prompt: String::new(),
            auto_send_enter: false,
            prefer_vibe_mic: true,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct PromptMacroWin {
    pub id: String,
    pub slot_wire_id: Option<u8>,
    pub short_label: String,
    pub full_prompt: String,
    pub hardware_ascii_fallback: String,
    pub auto_send_enter: bool,
}

impl Default for PromptMacroWin {
    fn default() -> Self {
        Self {
            id: "macro-custom".into(),
            slot_wire_id: None,
            short_label: "自定义宏".into(),
            full_prompt: String::new(),
            hardware_ascii_fallback: String::new(),
            auto_send_enter: true,
        }
    }
}

impl PromptMacroWin {
    pub fn is_ascii_valid(&self) -> bool {
        is_valid_hardware_ascii(&self.hardware_ascii_fallback)
    }

    pub fn sanitize_ascii(s: &str) -> String {
        s.bytes()
            .filter(|b| (32..=126).contains(b))
            .take(48)
            .map(|b| b as char)
            .collect()
    }

    pub fn defaults() -> Vec<Self> {
        vec![
            Self {
                id: "macro-continue".into(),
                slot_wire_id: Some(0),
                short_label: "继续执行".into(),
                full_prompt: "请按当前计划继续执行下一步，并在完成后给出验证结果。".into(),
                hardware_ascii_fallback: "Continue with the plan.".into(),
                auto_send_enter: true,
            },
            Self {
                id: "macro-plan".into(),
                slot_wire_id: Some(1),
                short_label: "先给计划".into(),
                full_prompt: "先不要直接改代码，请先给出最小改动方案和涉及文件清单，等我确认后再实施。".into(),
                hardware_ascii_fallback: "Give me the plan first.".into(),
                auto_send_enter: true,
            },
            Self {
                id: "macro-test".into(),
                slot_wire_id: Some(2),
                short_label: "跑测试并修错".into(),
                full_prompt: "运行当前项目的构建和测试套件，如果有报错或警告请直接定位并修复。".into(),
                hardware_ascii_fallback: "Run tests and fix failures.".into(),
                auto_send_enter: true,
            },
            Self {
                id: "macro-edge".into(),
                slot_wire_id: Some(3),
                short_label: "查边界与回归".into(),
                full_prompt: "请审查刚才的改动，重点检查并发、空值、异常路径与潜在回归风险。".into(),
                hardware_ascii_fallback: "Review edge cases and regressions.".into(),
                auto_send_enter: true,
            },
            Self {
                id: "macro-summary".into(),
                slot_wire_id: Some(4),
                short_label: "总结本次改动".into(),
                full_prompt: "用简洁清单总结本次改动的核心文件、行为变化与验证结果。".into(),
                hardware_ascii_fallback: "Summarize all changes concisely.".into(),
                auto_send_enter: true,
            },
        ]
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WinProfile {
    pub id: String,
    pub hardware_index: u8,
    pub name: String,
    pub process_names: Vec<String>,
    pub bindings: BTreeMap<String, String>,
}

pub fn built_in_profiles() -> Vec<WinProfile> {
    vec![
        WinProfile {
            id: "global".into(),
            hardware_index: 0,
            name: "全局默认".into(),
            process_names: vec![],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一页 (Alt+Left) / 下一页 (Alt+Right)"),
                ("OK 单/双/长", "Enter / Space / Shift+Enter"),
            ]),
        },
        WinProfile {
            id: "t3code".into(),
            hardware_index: 1,
            name: "T3 Code".into(),
            process_names: vec!["t3-code.exe".into(), "t3code.exe".into(), "t3 code.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一线程 / 下一线程"),
                ("OK 单/双/长", "Enter / 队列插话 / 换行"),
            ]),
        },
        WinProfile {
            id: "cursor".into(),
            hardware_index: 2,
            name: "Cursor / VS Code".into(),
            process_names: vec!["cursor.exe".into(), "code.exe".into(), "code - insiders.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一标签 / 下一标签"),
                ("OK 单/双/长", "Enter / Ctrl+Enter / Shift+Enter"),
            ]),
        },
        WinProfile {
            id: "claude".into(),
            hardware_index: 3,
            name: "Claude Code / Desktop".into(),
            process_names: vec!["claude.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一对话 / 下一对话"),
                ("OK 单/双/长", "Enter / Ctrl+Enter / Shift+Enter"),
            ]),
        },
        WinProfile {
            id: "terminal".into(),
            hardware_index: 4,
            name: "Windows Terminal / PowerShell".into(),
            process_names: vec!["windowsterminal.exe".into(), "wt.exe".into(), "pwsh.exe".into(), "powershell.exe".into(), "cmd.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一标签 / 下一标签"),
                ("滚轮中键", "Alt+Shift+D 智能分屏"),
            ]),
        },
        WinProfile {
            id: "chrome".into(),
            hardware_index: 5,
            name: "Chrome / Edge / Firefox".into(),
            process_names: vec!["chrome.exe".into(), "msedge.exe".into(), "firefox.exe".into(), "brave.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一标签 / 下一标签"),
                ("K2", "Ctrl+W 关标签"),
            ]),
        },
        WinProfile {
            id: "wechat".into(),
            hardware_index: 6,
            name: "微信 WeChat".into(),
            process_names: vec!["wechat.exe".into(), "weixin.exe".into()],
            bindings: btree(&[
                ("DIAL 逆/顺", "上一会话 / 下一会话"),
                ("K3", "Alt+A 微信截图"),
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

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct AudioDspSettings {
    pub ptt_mode: PttMode,
    pub auto_stop_sec: u16,
    pub mic_gain_db: u8,
    pub soft_mute_ms: u8,
    pub tail_hold_ms: u16,
    pub release_declick_ms: u8,
}

impl Default for AudioDspSettings {
    fn default() -> Self {
        Self {
            ptt_mode: PttMode::PushToTalk,
            auto_stop_sec: 300,
            mic_gain_db: 6,
            soft_mute_ms: 20,
            tail_hold_ms: 140,
            release_declick_ms: 16,
        }
    }
}

impl AudioDspSettings {
    pub fn to_wire(&self) -> AudioDspWire {
        AudioDspWire {
            mic_gain_db: self.mic_gain_db.min(18),
            soft_mute_ms: self.soft_mute_ms.min(60),
            release_declick_ms: self.release_declick_ms.min(40),
            tail_hold_ms: self.tail_hold_ms.min(300),
            ptt_mode: self.ptt_mode,
            auto_stop_sec: self.auto_stop_sec.clamp(60, 1800),
        }
    }

    pub fn apply_wire(&mut self, w: AudioDspWire) {
        self.mic_gain_db = w.mic_gain_db;
        self.soft_mute_ms = w.soft_mute_ms;
        self.release_declick_ms = w.release_declick_ms;
        self.tail_hold_ms = w.tail_hold_ms;
        self.ptt_mode = w.ptt_mode;
        self.auto_stop_sec = w.auto_stop_sec;
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct FeedbackSettings {
    pub haptic_level: u8,
    pub led_brightness: u8,
    pub led_rms_breath: bool,
}

impl Default for FeedbackSettings {
    fn default() -> Self {
        Self {
            haptic_level: 2,
            led_brightness: 65,
            led_rms_breath: true,
        }
    }
}

impl FeedbackSettings {
    pub fn to_wire(&self, mirror_left_hand: bool, meeting_mic_mode: bool) -> FeedbackWire {
        FeedbackWire {
            mirror_left_hand,
            haptic_level: self.haptic_level.min(3),
            led_brightness: self.led_brightness.min(100),
            led_rms_breath: self.led_rms_breath,
            meeting_mic_mode,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct AppIntegrationWin {
    pub id: String,
    pub name: String,
    pub profile_id: String,
    pub description: String,
    pub process_names: Vec<String>,
    pub auto_switch_profile: bool,
    pub auto_focus_composer: bool,
    pub is_custom: bool,
}

impl Default for AppIntegrationWin {
    fn default() -> Self {
        Self {
            id: "custom".into(),
            name: "自定义应用".into(),
            profile_id: "global".into(),
            description: String::new(),
            process_names: Vec::new(),
            auto_switch_profile: true,
            auto_focus_composer: false,
            is_custom: true,
        }
    }
}

impl AppIntegrationWin {
    pub fn defaults() -> Vec<Self> {
        vec![
            Self {
                id: "t3code".into(),
                name: "T3 Code".into(),
                profile_id: "t3code".into(),
                description: "线程切换、Diff 滚动、Plan 切模式与队列插话".into(),
                process_names: vec!["t3-code.exe".into(), "t3code.exe".into(), "t3 code.exe".into()],
                auto_switch_profile: true,
                auto_focus_composer: true,
                is_custom: false,
            },
            Self {
                id: "cursor".into(),
                name: "Cursor / VS Code".into(),
                profile_id: "cursor".into(),
                description: "内联编辑 Ctrl+K、Chat 面板、Composer 与标签页切换".into(),
                process_names: vec!["cursor.exe".into(), "code.exe".into(), "code - insiders.exe".into()],
                auto_switch_profile: true,
                auto_focus_composer: true,
                is_custom: false,
            },
            Self {
                id: "claude".into(),
                name: "Claude Code / Desktop".into(),
                profile_id: "claude".into(),
                description: "对话切换、快捷浮窗与复制回复".into(),
                process_names: vec!["claude.exe".into()],
                auto_switch_profile: true,
                auto_focus_composer: true,
                is_custom: false,
            },
            Self {
                id: "terminal".into(),
                name: "Windows Terminal / PowerShell".into(),
                profile_id: "terminal".into(),
                description: "智能分屏、历史命令搜索 Ctrl+R 与强杀 Ctrl+C".into(),
                process_names: vec!["windowsterminal.exe".into(), "wt.exe".into(), "pwsh.exe".into(), "powershell.exe".into(), "cmd.exe".into()],
                auto_switch_profile: true,
                auto_focus_composer: false,
                is_custom: false,
            },
            Self {
                id: "chrome".into(),
                name: "Chrome / Edge / Firefox".into(),
                profile_id: "chrome".into(),
                description: "标签页切换、前进后退、恢复关页与开发者工具".into(),
                process_names: vec!["chrome.exe".into(), "msedge.exe".into(), "firefox.exe".into(), "brave.exe".into()],
                auto_switch_profile: true,
                auto_focus_composer: false,
                is_custom: false,
            },
            Self {
                id: "wechat".into(),
                name: "微信 WeChat".into(),
                profile_id: "wechat".into(),
                description: "会话切换、微信截图 Alt+A 与搜索联系人".into(),
                process_names: vec!["wechat.exe".into(), "weixin.exe".into()],
                auto_switch_profile: true,
                auto_focus_composer: true,
                is_custom: false,
            },
        ]
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct WinSettings {
    pub active_profile_id: String,
    pub mirror_left_hand: bool,
    #[serde(skip)]
    pub meeting_mic_mode: bool,
    pub protect_default_mic: bool,
    pub auto_switch_profile: bool,
    pub launch_at_login: bool,
    pub show_floating_hud: bool,
    pub show_micro_toast: bool,
    pub hud_position: String,
    pub dark_mode: bool,
    pub enable_diagnostics_log: bool,
    pub completed_onboarding: bool,
    pub launch_count: u32,
    pub dismissed_discoveries: Vec<String>,
    pub voice_delivery_mode: VoiceDeliveryMode,
    pub local_asr: LocalAsrSettings,
    pub built_in_asr: BuiltInAsrSettings,
    /// Off by default: avoids blindly injecting Ctrl+K / Ctrl+L into unrelated windows
    pub experimental_focus_chord: bool,
    pub voice_hotkey: VoiceHotkeyWin,
    pub macros: Vec<PromptMacroWin>,
    pub mapping_store: ButtonMappingStore,
    pub audio_dsp: AudioDspSettings,
    pub feedback: FeedbackSettings,
    pub app_integrations: Vec<AppIntegrationWin>,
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
            show_floating_hud: true,
            show_micro_toast: true,
            hud_position: "bottom".into(),
            dark_mode: true,
            enable_diagnostics_log: true,
            completed_onboarding: false,
            launch_count: 1,
            dismissed_discoveries: Vec::new(),
            voice_delivery_mode: VoiceDeliveryMode::LocalOffline,
            local_asr: LocalAsrSettings::default(),
            built_in_asr: BuiltInAsrSettings::default(),
            experimental_focus_chord: false,
            voice_hotkey: VoiceHotkeyWin::presets().remove(0),
            macros: PromptMacroWin::defaults(),
            mapping_store: ButtonMappingStore::default(),
            audio_dsp: AudioDspSettings::default(),
            feedback: FeedbackSettings::default(),
            app_integrations: AppIntegrationWin::defaults(),
        }
    }
}

impl WinSettings {
    pub fn config_path() -> PathBuf {
        let base = std::env::var_os("APPDATA")
            .or_else(|| std::env::var_os("HOME"))
            .map(PathBuf::from)
            .unwrap_or_else(|| std::env::temp_dir());
        base.join("VibeRemote").join("settings.json")
    }

    pub fn load() -> Self {
        let path = Self::config_path();
        let mut s: Self = fs::read_to_string(&path)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default();
        s.meeting_mic_mode = false;
        if s.mapping_store.global_bindings.is_empty() {
            s.mapping_store = ButtonMappingStore::default();
        }
        for (idx, m) in s.macros.iter_mut().enumerate() {
            if m.id.trim().is_empty() {
                m.id = format!("macro-{}", idx);
            }
        }
        s.launch_count = s.launch_count.saturating_add(1);
        s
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
        for c in ControlId::ALL {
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
        assert!(!back.mapping_store.global_bindings.is_empty());
        assert!(!back.meeting_mic_mode);
    }

    #[test]
    fn mapping_store_hardware_page_roundtrip() {
        let mut store = ButtonMappingStore::default();
        let macros = PromptMacroWin::defaults();
        store.set_action(
            "t3code",
            MappingLayer::Layer0,
            ControlId::K4,
            TriggerKind::Single,
            false,
            KeyAction::shortcut("Ctrl+Shift+K", "Ctrl+Shift+K"),
        );
        let pages = store.build_hardware_pages("t3code", 1, &macros);
        assert!(pages.len() >= 20);
        let k4_page = pages
            .iter()
            .find(|p| p.layer == 0 && p.control == ControlId::K4.wire_index())
            .unwrap();
        assert_eq!(k4_page.actions[0], HardwareAction::parse_shortcut("Ctrl+Shift+K").unwrap());
        let mut restored = ButtonMappingStore::default();
        restored.apply_hardware_page(*k4_page, "t3code", &macros);
        let act = restored.action("t3code", MappingLayer::Layer0, ControlId::K4, TriggerKind::Single, false);
        assert_eq!(act.shortcut_display.as_deref(), Some("Ctrl+Shift+K"));
    }
}
