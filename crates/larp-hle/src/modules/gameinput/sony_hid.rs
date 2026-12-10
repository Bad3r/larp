//! Direct-HID Sony PlayStation controller (DualSense & DualShock 4) input
//! source wrapper for `gameinput.dll`.
//!
//! When a Sony controller is live on Wine's `Z:\dev\hidrawN`, slot 0 is served
//! directly from [`larp_loader::sony_pad`] and slot 0 rumble is routed to the
//! same HID output writer (preventing competing output reports from SDL/XInput
//! and keeping rumble synchronized with RGB light bar, adaptive triggers, and
//! 4-ch USB audio haptics). When no Sony controller is live — or on native
//! Windows, or when `LARP_SONY_PAD=0` — everything transparently delegates to
//! the inner host source (SDL3 or XInput).

use super::{
    A, B, DOWN, KeyState, LEFT, Packets, PadSource, PadState, RIGHT, Rumbler, Source, UP, host,
};

struct SonyHid {
    inner: Box<dyn Source>,
    packets: Packets,
    was_live: bool,
}

impl Source for SonyHid {
    fn pad(&mut self, slot: usize) -> Option<PadState> {
        if slot == 0 {
            if let Some(st) = larp_loader::sony_pad::read_state() {
                let pad = PadState {
                    buttons: without_blocked_nav(st.buttons, vicehook::pad_nav_blocked()),
                    left_trigger: st.left_trigger,
                    right_trigger: st.right_trigger,
                    left_x: st.left_x,
                    left_y: st.left_y,
                    right_x: st.right_x,
                    right_y: st.right_y,
                };
                let down = u32::from(host::xinput_buttons(pad.buttons))
                    | (u32::from(pad.left_trigger >= 0.5) << 16)
                    | (u32::from(pad.right_trigger >= 0.5) << 17);
                self.packets.read(0, st.packet, down, &pad, PadSource::PlayStation);
                self.was_live = true;
                return Some(pad);
            }
            if self.was_live {
                self.packets.gone(0);
                self.was_live = false;
            }
        }
        self.inner.pad(slot)
    }

    fn keys(&mut self) -> Vec<KeyState> {
        self.inner.keys()
    }

    fn rumbler(&self) -> Rumbler {
        let mut inner = self.inner.rumbler();
        let mut prev_sony = false;
        Box::new(move |slot, low, high| {
            if slot == 0 && larp_loader::sony_pad::read_state().is_some() {
                if !prev_sony {
                    inner(0, 0, 0);
                    prev_sony = true;
                }
                larp_loader::sony_pad::set_rumble((low >> 8) as u8, (high >> 8) as u8);
            } else {
                if slot == 0 && prev_sony {
                    larp_loader::sony_pad::set_rumble(0, 0);
                    prev_sony = false;
                }
                inner(slot, low, high);
            }
        })
    }
}

/// The buttons ViceHook keeps from the title while a plugin's menu is open
/// (`VH_BLOCK_PAD_NAV`): the d-pad, A / cross and B / circle.
const NAV: u32 = UP | DOWN | LEFT | RIGHT | A | B;

fn without_blocked_nav(buttons: u32, blocked: bool) -> u32 {
    if blocked { buttons & !NAV } else { buttons }
}

/// ViceHook (a mod's plugin host) blocks pads by hooking XInput and SDL 3, which
/// the direct-HID pad never goes through, so this asks it instead.
mod vicehook {
    use std::sync::OnceLock;
    use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};
    use std::time::Instant;

    const PAD_NAV: u32 = 2; // VH_BLOCK_PAD_NAV
    const LOOK_EVERY_MS: u64 = 2000;

    static QUERY: AtomicUsize = AtomicUsize::new(0);
    static NEXT_LOOK_MS: AtomicU64 = AtomicU64::new(0);
    static START: OnceLock<Instant> = OnceLock::new();

    type Query = unsafe extern "C" fn(u32) -> i32;

    enum Found {
        Nothing,
        /// A ViceHook build without the `gameInputBlocked` export.
        NoExport,
        Query(usize),
    }

    #[cfg(windows)]
    fn find() -> Found {
        use windows_sys::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress};
        let name: Vec<u16> = "ViceHook.dll\0".encode_utf16().collect();
        // SAFETY: NUL-terminated names; plain lookups that change nothing.
        unsafe {
            let module = GetModuleHandleW(name.as_ptr());
            if module.is_null() {
                return Found::Nothing;
            }
            GetProcAddress(module, c"gameInputBlocked".as_ptr().cast())
                .map_or(Found::NoExport, |f| Found::Query(f as usize))
        }
    }

    #[cfg(not(windows))]
    fn find() -> Found {
        Found::Nothing
    }

    /// Whether ViceHook keeps the pad's d-pad, A and B from the title now.
    pub(super) fn pad_nav_blocked() -> bool {
        let mut query = QUERY.load(Ordering::Relaxed);
        if query == 0 {
            let now = START.get_or_init(Instant::now).elapsed().as_millis() as u64;
            if now < NEXT_LOOK_MS.load(Ordering::Relaxed) {
                return false;
            }
            NEXT_LOOK_MS.store(now + LOOK_EVERY_MS, Ordering::Relaxed);
            query = match find() {
                Found::Nothing => return false,
                Found::NoExport => {
                    NEXT_LOOK_MS.store(u64::MAX, Ordering::Relaxed);
                    tracing::warn!(
                        "sony-pad: ViceHook.dll has no gameInputBlocked export: its menus cannot keep \
                         the d-pad, cross and circle from the title"
                    );
                    return false;
                }
                Found::Query(query) => query,
            };
            QUERY.store(query, Ordering::Relaxed);
            tracing::info!(
                "sony-pad: ViceHook found: its menus keep the d-pad, cross and circle from the title"
            );
        }
        // SAFETY: ViceHook's `BOOL gameInputBlocked(uint32_t)`, a mod DLL that stays loaded.
        unsafe { std::mem::transmute::<usize, Query>(query)(PAD_NAV) != 0 }
    }
}

/// Wraps the host input source with native DualSense & DualShock 4 direct-HID
/// support on slot 0 (no-op when `LARP_SONY_PAD=0`).
pub(super) fn wrap(inner: Box<dyn Source>) -> Box<dyn Source> {
    if !larp_loader::sony_pad::enabled() {
        return inner;
    }
    larp_loader::sony_pad::start();
    Box::new(SonyHid {
        inner,
        packets: Packets::default(),
        was_live: false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::modules::gameinput::{MENU, RIGHT_SHOULDER, X, Y};

    #[test]
    fn a_vicehook_block_drops_only_the_menu_buttons() {
        let held = UP | LEFT | A | B | X | Y | MENU | RIGHT_SHOULDER;
        assert_eq!(
            without_blocked_nav(held, true),
            X | Y | MENU | RIGHT_SHOULDER
        );
        assert_eq!(without_blocked_nav(held, false), held);
    }
}
