//! FFI limited to plain data and non-owning strings.
use crate::{ascii_normalized, ascii_parts, language_prefix, newer_parts};

#[repr(C)]
struct PanelString {
    base: *const u8,
    size: usize,
}

impl PanelString {
    unsafe fn bytes(&self) -> &[u8] {
        if self.size == 0 || self.base.is_null() {
            return &[];
        }
        // SAFETY: only called synchronously inside Swift String.withUTF8.
        unsafe { std::slice::from_raw_parts(self.base, self.size) }
    }

    unsafe fn ascii(&self) -> Option<&str> {
        // SAFETY: same borrow as bytes; non-ASCII returns to the Swift parser.
        let bytes = unsafe { self.bytes() };
        if !bytes.is_ascii() {
            return None;
        }
        std::str::from_utf8(bytes).ok()
    }
}

#[repr(C)]
struct PanelSpan {
    start: usize,
    length: usize,
}

#[unsafe(no_mangle)]
unsafe extern "C" fn panel_language(tag: PanelString) -> u8 {
    // SAFETY: callers keep tag alive until return.
    match language_prefix(unsafe { tag.bytes() }) {
        Some("zh") => 2,
        Some("en") => 1,
        _ => 0,
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn panel_normalized(raw: PanelString, out: &mut PanelSpan) -> bool {
    // SAFETY: no borrowed memory escapes. Report byte indices into the same input.
    let Some(text) = (unsafe { raw.ascii() }) else {
        return false;
    };
    let result = ascii_normalized(text);
    out.length = result.len();
    out.start = if result.is_empty() {
        0
    } else {
        result.as_ptr() as usize - text.as_ptr() as usize
    };
    true
}

#[unsafe(no_mangle)]
unsafe extern "C" fn panel_newer(a: PanelString, b: PanelString, out: &mut bool) -> bool {
    // SAFETY: both Swift withUTF8 scopes cover this call.
    let (Some(remote), Some(local)) = (unsafe { (a.ascii(), b.ascii()) }) else {
        return false;
    };
    *out = newer_parts(ascii_parts(remote), ascii_parts(local));
    true
}

#[repr(C)]
#[derive(Default, Clone, Copy)]
struct PanelRect {
    x: f64,
    y: f64,
    w: f64,
    h: f64,
}

const EDGE: f64 = 10.0;
const GAP: f64 = 6.0;

#[unsafe(no_mangle)]
extern "C" fn panel_anchor(
    button: PanelRect,
    visible: PanelRect,
    full: PanelRect,
    w: f64,
    h: f64,
    out: &mut PanelRect,
) -> bool {
    let top = visible.y + visible.h;
    if !(button.w >= 8.0
        && button.h >= 8.0
        && button.y + button.h >= top - 4.0
        && button.y >= top - 64.0
        && button.x >= full.x
        && button.x + button.w <= full.x + full.w + 4.0)
    {
        return false;
    }
    let mut x = button.x + button.w * 0.5 - w * 0.5;
    if x + w > visible.x + visible.w - EDGE {
        x = visible.x + visible.w - w - EDGE;
    }
    x = x.max(visible.x + EDGE);
    let y = (visible.y + EDGE).max(button.y.min(top) - GAP - h);
    *out = PanelRect {
        x: x.round(),
        y: y.round(),
        w,
        h,
    };
    true
}

#[unsafe(no_mangle)]
extern "C" fn panel_corner(v: PanelRect, w: f64, h: f64) -> PanelRect {
    PanelRect {
        x: (v.x + v.w - w - EDGE).round(),
        y: (v.y + v.h - h - GAP).round(),
        w,
        h,
    }
}

// Only skip a redundant periodic badge query while both lifecycle
// observers are installed and no visible or explicitly requested update is due.
#[unsafe(no_mangle)]
extern "C" fn panel_refresh_badge(visible: bool, forced: bool, has_observers: bool) -> bool {
    visible || forced || !has_observers
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hidden_badge_needs_both_observers() {
        for visible in [false, true] {
            for forced in [false, true] {
                for observed in [false, true] {
                    assert_eq!(
                        panel_refresh_badge(visible, forced, observed),
                        !matches!((visible, forced, observed), (false, false, true))
                    );
                }
            }
        }
    }
}
