//! Default Mic Guard state machine (shared policy with macOS companion).

use crate::protocol::VIBE_MIC_MARKER;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MicDevice {
    pub id: String,
    pub name: String,
}

impl MicDevice {
    pub fn is_vibe_mic(&self) -> bool {
        self.name.to_ascii_lowercase().contains(&VIBE_MIC_MARKER.to_ascii_lowercase())
    }
}

#[derive(Debug, Default)]
pub struct MicGuardPolicy {
    preferred_non_vibe_id: Option<String>,
}

impl MicGuardPolicy {
    pub fn on_default_changed(
        &mut self,
        current_default: Option<&MicDevice>,
        available: &[MicDevice],
        guard_enabled: bool,
        meeting_mic_mode: bool,
    ) -> Option<String> {
        let cur = current_default?;
        if !cur.is_vibe_mic() {
            self.preferred_non_vibe_id = Some(cur.id.clone());
            return None;
        }
        if !guard_enabled || meeting_mic_mode {
            return None;
        }
        if let Some(ref pref) = self.preferred_non_vibe_id {
            if available.iter().any(|d| &d.id == pref && !d.is_vibe_mic()) {
                return Some(pref.clone());
            }
        }
        available.iter().find(|d| !d.is_vibe_mic()).map(|d| d.id.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn restores_previous_mic_when_vibe_hijacks_default() {
        let mut policy = MicGuardPolicy::default();
        let airpods = MicDevice { id: "dev-1".into(), name: "Realtek Microphone Array".into() };
        let vibe = MicDevice { id: "dev-vibe".into(), name: "Vibe Remote Mic".into() };
        let list = vec![airpods.clone(), vibe.clone()];

        assert_eq!(policy.on_default_changed(Some(&airpods), &list, true, false), None);
        assert_eq!(policy.on_default_changed(Some(&vibe), &list, true, false), Some("dev-1".into()));
        // Meeting mode allows Vibe Remote Mic as default
        assert_eq!(policy.on_default_changed(Some(&vibe), &list, true, true), None);
    }
}
