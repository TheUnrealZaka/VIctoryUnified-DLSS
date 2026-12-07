// Ported from Darner (GPL-3.0); GIMZZY - modified build, 2026-12-05
//! Mouse and keyboard play (`LARP_KEYBOARD=1`): 1:1 mouse camera aiming and
//! mouse buttons on top of the keyboard's stand-in gamepad.
//!
//! The camera part is Darner's native mouse hook (`mousehook.rs`), reduced to
//! the look hook: on return from the title's look input function the mouse's
//! movement is added to the camera's heading and pitch. Movement comes from
//! raw input on a thread of ours. While captured the pointer is held in the
//! middle of the title's window. F2 releases and takes it again; the F10 menu
//! and losing focus release it.
//!
//! While the weapon wheel is held (Tab, left shoulder) the mouse points the
//! right stick instead of turning the camera.
//!
//! The title (an Xbox build) has no pointer of its own: with no camera turning
//! (title screen, pause menu, map) the mouse drives the left stick, left click
//! is A and right click B. The wheel taps the triggers there (map zoom) and the
//! d-pad's up and down in the world.

use std::cell::RefCell;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::{LazyLock, Mutex, PoisonError};

use larp_loader::callhook::{self, Regs};
use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows_sys::Win32::Graphics::Gdi::ClientToScreen;
use windows_sys::Win32::System::Threading::GetCurrentProcessId;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::GetAsyncKeyState;
use windows_sys::Win32::UI::Input::{
    GetRawInputData, HRAWINPUT, RAWINPUT, RAWINPUTDEVICE, RAWINPUTHEADER, RID_INPUT, RIDEV_INPUTSINK,
    RIM_TYPEMOUSE, RegisterRawInputDevices,
};
use windows_sys::Win32::UI::WindowsAndMessaging as wm;

/// The title's look input function and its first bytes (build 1.0.2.1, the
/// same executable hash as larp's hooks).
const LOOK_PULL: usize = 0x00e4_e3d0;
const LOOK_PULL_PROLOGUE: [u8; 8] = [0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53];
/// The engine's millisecond clock.
const ENGINE_TIME_MS: usize = 0x0abb_ef40;
const DEFAULT_SENS: f32 = 0.0015;

static BASE: AtomicUsize = AtomicUsize::new(0);
static AFTER: AtomicUsize = AtomicUsize::new(0);
static DX: AtomicI32 = AtomicI32::new(0);
static DY: AtomicI32 = AtomicI32::new(0);
static CAPTURED: AtomicBool = AtomicBool::new(false);
static MENU_OPEN: AtomicBool = AtomicBool::new(false);
/// Pad play: the mouse's movement (in counts) and button presses since the loop last looked.
static MOVED: AtomicI32 = AtomicI32::new(0);
static CLICKED: AtomicBool = AtomicBool::new(false);
static WHEEL_HELD: AtomicBool = AtomicBool::new(false);
static WHEEL: Mutex<(f32, f32)> = Mutex::new((0.0, 0.0));
/// The wheel's turn not yet sent, in Windows' units (120 a notch), and the tap being sent.
static SCROLL: AtomicI32 = AtomicI32::new(0);
static TAP: Mutex<Tap> = Mutex::new(Tap { press: 0, gap: 0, dir: 0, queued: 0 });
/// When the title last ran its look function, in ms after [`CLOCK`].
static LOOKED: AtomicU64 = AtomicU64::new(0);
static CLOCK: LazyLock<std::time::Instant> = LazyLock::new(std::time::Instant::now);
static IN_MENU: AtomicBool = AtomicBool::new(false);
/// No look call for this long: no camera, a menu or the map is in front.
const MENU_AFTER_MS: u64 = 150;
/// Mouse counts in one poll that push the left stick all the way.
const MENU_FULL: f32 = 12.0;

/// What `LARP_KEYBOARD` (options.ini's `keyboard`) asked for at the start.
static AT_START: LazyLock<bool> = LazyLock::new(|| std::env::var_os("LARP_KEYBOARD").is_some_and(|v| v == "1"));
/// Keyboard and mouse play now: live input (a pad, a key, the mouse), F6 and the menu change it while the title runs.
static ENABLED: LazyLock<AtomicBool> = LazyLock::new(|| AtomicBool::new(*AT_START));
/// Pad play: the pointer is hidden and kept inside the focused window.
static HIDDEN: AtomicBool = AtomicBool::new(false);
static SENS: LazyLock<f32> = LazyLock::new(|| {
    std::env::var("LARP_MOUSE_SENS")
        .ok()
        .and_then(|v| v.trim().parse::<f32>().ok())
        .filter(|v| v.is_finite())
        .unwrap_or(DEFAULT_SENS)
        .clamp(0.00005, 0.05)
});
static INVERT_Y: LazyLock<bool> =
    LazyLock::new(|| std::env::var_os("LARP_MOUSE_INVERT_Y").is_some_and(|v| v == "1"));

/// Whether mouse and keyboard play is on now.
pub fn enabled() -> bool {
    ENABLED.load(Relaxed)
}

/// Switches mouse and keyboard play; `None` goes back to what options.ini asked for.
pub fn ask(on: Option<bool>) {
    let on = on.unwrap_or(*AT_START);
    if ENABLED.swap(on, Relaxed) != on {
        // Prompts follow: key pictures with the keyboard, the pad's without it.
        larp_game::prompts::use_controller_pictures(!on);
        tracing::info!(on, "keyboard and mouse play");
    }
}

/// The menu's line: what is on now (F6 changes it without the menu's value).
pub fn status() -> String {
    if enabled() { "on now (F6 switches)".into() } else { "off now: pad play (F6 switches)".into() }
}

/// Whether the mouse turns the camera now (keyboard and mouse play).
pub(crate) fn captured() -> bool {
    CAPTURED.load(Relaxed)
}

/// Whether the title's window shows no pointer now: captured, or hidden in pad play.
pub(crate) fn hides_pointer() -> bool {
    CAPTURED.load(Relaxed) || HIDDEN.load(Relaxed)
}

/// The settings menu takes the input, or has given it back.
pub(crate) fn menu_open(open: bool) {
    MENU_OPEN.store(open, Relaxed);
}

/// What the mouse adds to the keyboard's stand-in gamepad.
#[derive(Default)]
pub(crate) struct Mouse {
    pub left_trigger: bool,
    pub right_trigger: bool,
    pub right_stick_click: bool,
    /// The right stick while the weapon wheel is held.
    pub wheel: Option<(f32, f32)>,
    /// No camera: the mouse drives the left stick, left click is A, right B.
    pub menu: bool,
    pub left_stick: Option<(f32, f32)>,
    pub select: bool,
    pub back: bool,
    /// The wheel now: 1 up, -1 down, 0 neither (a short tap per notch).
    pub scroll: i8,
}

fn down(vk: i32) -> bool {
    // SAFETY: a plain query.
    unsafe { GetAsyncKeyState(vk) < 0 }
}

pub(crate) fn sample(wheel_held: bool) -> Mouse {
    if !captured() {
        WHEEL_HELD.store(false, Relaxed);
        SCROLL.store(0, Relaxed);
        *TAP.lock().unwrap_or_else(PoisonError::into_inner) = Tap::default();
        return Mouse::default();
    }
    let scroll = {
        let notches = SCROLL.load(Relaxed) / 120;
        SCROLL.fetch_sub(notches * 120, Relaxed);
        let mut tap = TAP.lock().unwrap_or_else(PoisonError::into_inner);
        tap.queued = (tap.queued + notches).clamp(-5, 5);
        tap.next()
    };
    let menu = in_menu();
    if IN_MENU.swap(menu, Relaxed) != menu {
        tracing::info!(menu, "mouse: no camera, the mouse drives the menu");
    }
    if menu {
        let (dx, dy) = (DX.swap(0, Relaxed) as f32, DY.swap(0, Relaxed) as f32);
        let stick = |v: f32| (v / MENU_FULL).clamp(-1.0, 1.0);
        return Mouse {
            menu,
            left_stick: (dx != 0.0 || dy != 0.0).then(|| (stick(dx), stick(-dy))),
            select: down(1),
            back: down(2),
            scroll,
            ..Mouse::default()
        };
    }
    let was = WHEEL_HELD.swap(wheel_held, Relaxed);
    let wheel = wheel_held.then(|| {
        let mut at = WHEEL.lock().unwrap_or_else(PoisonError::into_inner);
        if !was {
            *at = (0.0, 0.0);
            DX.store(0, Relaxed);
            DY.store(0, Relaxed);
        }
        let x = at.0 + DX.swap(0, Relaxed) as f32 / 120.0;
        let y = at.1 - DY.swap(0, Relaxed) as f32 / 120.0;
        let length = x.hypot(y).max(1.0);
        *at = (x / length, y / length);
        *at
    });
    // Windows reports the buttons by place on the desktop: swapped buttons swap here too.
    Mouse {
        left_trigger: down(2),
        right_trigger: down(1),
        right_stick_click: down(4),
        wheel,
        scroll,
        ..Mouse::default()
    }
}

thread_local! {
    /// Look calls running on this thread: the real return address and the block.
    static CALLS: RefCell<Vec<(u64, u64)>> = const { RefCell::new(Vec::new()) };
}

unsafe extern "C" fn look_entered(regs: *mut Regs) {
    // SAFETY: `callhook`'s saved registers and return slot.
    let regs = unsafe { &mut *regs };
    let block = regs.rcx;
    if block < 0x1_0000 || block >> 47 != 0 || block & 3 != 0 {
        return;
    }
    CALLS.with(|c| c.borrow_mut().push((regs.ret, block)));
    regs.ret = AFTER.load(Relaxed) as u64;
}

unsafe extern "C" fn look_returned(_rax: u64, slot: *mut u64) {
    let Some((ret, block)) = CALLS.with(|c| c.borrow_mut().pop()) else {
        std::process::abort();
    };
    // SAFETY: `after_stub`'s return address slot.
    unsafe { *slot = ret };
    LOOKED.store(CLOCK.elapsed().as_millis() as u64, Relaxed);
    if !captured() || WHEEL_HELD.load(Relaxed) {
        return;
    }
    let (dx, dy) = (DX.swap(0, Relaxed), DY.swap(0, Relaxed));
    if dx == 0 && dy == 0 {
        return;
    }
    let base = BASE.load(Relaxed);
    // SAFETY: `block` is the look block the function just filled; the offsets
    // are the ones Darner's hook writes on this build, and the clock lies in
    // the image's data.
    unsafe {
        let at = block as *mut u8;
        let scale = |offset: usize| {
            let zoom = at.add(offset).cast::<f32>().read_unaligned();
            if zoom.is_finite() && (0.02..=2.0).contains(&zoom) { zoom } else { 1.0 }
        };
        let heading = -(dx as f32) * *SENS * scale(0x30);
        let up = if *INVERT_Y { dy as f32 } else { -(dy as f32) };
        let pitch = up * *SENS * scale(0x34);
        for (offset, add) in [(0usize, heading), (4, pitch)] {
            let value = at.add(offset).cast::<f32>();
            let now = value.read_unaligned();
            value.write_unaligned(if now.is_finite() { now + add } else { add });
        }
        let now_ms = ((base + ENGINE_TIME_MS) as *const u32).read_unaligned();
        at.add(0x8c).cast::<f32>().write_unaligned(1.0);
        at.add(0x90).cast::<u32>().write_unaligned(now_ms);
        at.add(0x94).write(1);
    }
}

/// Places the look hook, whichever play is on at the start (F6 and the menu
/// switch it later), and starts the pointer thread.
///
/// # Safety
/// `base` is the mapped image of the supported build and no title thread runs yet.
pub unsafe fn install(base: usize) {
    match callhook::after_stub(look_returned) {
        Ok(stub) => {
            AFTER.store(stub, Relaxed);
            BASE.store(base, Relaxed);
            // SAFETY: the caller's promise; `hook_entry` checks the first bytes.
            match unsafe { callhook::hook_entry(base + LOOK_PULL, &LOOK_PULL_PROLOGUE, look_entered) } {
                Ok(()) => println!("mouse          look hook placed (F2 releases the pointer, F6 switches keyboard and mouse)"),
                Err(error) => tracing::warn!(%error, "mouse look not installed: the title's code differs"),
            }
        }
        Err(error) => tracing::warn!(%error, "mouse look not installed"),
    }
    start();
}

/// Starts the pointer thread (once): it holds or hides the pointer and reads F2 and F6.
pub fn start() {
    static STARTED: std::sync::Once = std::sync::Once::new();
    STARTED.call_once(|| {
        std::thread::spawn(mouse_thread);
    });
}

extern "system" fn raw_proc(hwnd: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if message == wm::WM_INPUT {
        let mut raw = RAWINPUT::default();
        let mut size = size_of::<RAWINPUT>() as u32;
        // SAFETY: room for one mouse record, its size given.
        let read = unsafe {
            GetRawInputData(
                lparam as HRAWINPUT,
                RID_INPUT,
                (&raw mut raw).cast(),
                &mut size,
                size_of::<RAWINPUTHEADER>() as u32,
            )
        };
        if read != u32::MAX && raw.header.dwType == RIM_TYPEMOUSE {
            // SAFETY: the record is a mouse's.
            let mouse = unsafe { raw.data.mouse };
            // Relative movement only.
            let relative = mouse.usFlags & 1 == 0;
            if relative && captured() {
                DX.fetch_add(mouse.lLastX, Relaxed);
                DY.fetch_add(mouse.lLastY, Relaxed);
            } else if relative {
                MOVED.fetch_add(mouse.lLastX.saturating_abs().saturating_add(mouse.lLastY.saturating_abs()), Relaxed);
            }
            // SAFETY: the button half of the record's union, always written.
            let buttons = unsafe { mouse.Anonymous.Anonymous };
            // Any button's down flag (left, right, middle, 4, 5) or the wheel (0x400).
            if !captured() && buttons.usButtonFlags & 0x555 != 0 {
                CLICKED.store(true, Relaxed);
            }
            if buttons.usButtonFlags & 0x400 != 0 {
                // The wheel's turn, signed, in the button data.
                SCROLL.fetch_add(i32::from(buttons.usButtonData as i16), Relaxed);
            }
        }
    }
    // SAFETY: the system's own arguments.
    unsafe { wm::DefWindowProcW(hwnd, message, wparam, lparam) }
}

/// Our foreground window, if the one in front is ours.
fn our_window() -> Option<HWND> {
    let mut process = 0;
    // SAFETY: plain queries.
    unsafe {
        let window = wm::GetForegroundWindow();
        wm::GetWindowThreadProcessId(window, &mut process);
        (process == GetCurrentProcessId()).then_some(window)
    }
}

fn hold_pointer(window: HWND) {
    let mut area = RECT::default();
    let mut corner = POINT::default();
    // SAFETY: a window of ours; the structures are ours.
    unsafe {
        if wm::GetClientRect(window, &mut area) == 0 || ClientToScreen(window, &mut corner) == 0 {
            return;
        }
        let (x, y) = (corner.x + area.right / 2, corner.y + area.bottom / 2);
        let middle = RECT { left: x, top: y, right: x + 1, bottom: y + 1 };
        wm::ClipCursor(&middle);
    }
}

/// Mouse movement under this many counts within [`JITTER_WINDOW`] is desk jitter, not play.
const JITTER: i32 = 6;
const JITTER_WINDOW: std::time::Duration = std::time::Duration::from_millis(200);

fn mouse_thread() {
    let class: Vec<u16> = "larp mouse".encode_utf16().chain(Some(0)).collect();
    // SAFETY: a message-only window of our own class, then raw mouse input to it.
    let registered = unsafe {
        let description = wm::WNDCLASSW {
            lpfnWndProc: Some(raw_proc),
            lpszClassName: class.as_ptr(),
            ..std::mem::zeroed()
        };
        wm::RegisterClassW(&description);
        let window = wm::CreateWindowExW(
            0,
            class.as_ptr(),
            class.as_ptr(),
            0,
            0,
            0,
            0,
            0,
            wm::HWND_MESSAGE,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            std::ptr::null(),
        );
        let device = RAWINPUTDEVICE { usUsagePage: 1, usUsage: 2, dwFlags: RIDEV_INPUTSINK, hwndTarget: window };
        !window.is_null() && RegisterRawInputDevices(&device, 1, size_of::<RAWINPUTDEVICE>() as u32) != 0
    };
    if !registered {
        tracing::warn!("mouse: no raw input; the pointer is left alone");
        return;
    }
    let (mut released, mut f2, mut f6) = (false, false, false);
    let (mut moved, mut since) = (0_i32, std::time::Instant::now());
    loop {
        let mut message = wm::MSG::default();
        // SAFETY: this thread's own queue.
        unsafe {
            wm::MsgWaitForMultipleObjects(0, std::ptr::null(), 0, 8, wm::QS_ALLINPUT);
            while wm::PeekMessageW(&mut message, std::ptr::null_mut(), 0, 0, wm::PM_REMOVE) != 0 {
                wm::DispatchMessageW(&message);
            }
        }
        // F2 (0x71) frees the pointer and takes it again; F6 (0x75) switches keyboard and mouse play.
        let (pressed_f2, pressed_f6) = (down(0x71), down(0x75));
        if our_window().is_some() {
            if pressed_f2 && !f2 {
                released = !released;
            }
            if pressed_f6 && !f6 {
                ask(Some(!enabled()));
            }
        }
        (f2, f6) = (pressed_f2, pressed_f6);
        // The menu, another window in front or F2 give the pointer back.
        let window = our_window().filter(|_| !released && !MENU_OPEN.load(Relaxed));
        // Pad play: a click or the mouse moved past desk jitter in a short while takes keyboard and mouse play.
        let (counts, clicked) = (MOVED.swap(0, Relaxed), CLICKED.swap(false, Relaxed));
        if since.elapsed() > JITTER_WINDOW {
            (moved, since) = (0, std::time::Instant::now());
        }
        moved = if window.is_some() && !enabled() { moved.saturating_add(counts) } else { 0 };
        if window.is_some() && !enabled() && (clicked || moved >= JITTER) {
            moved = 0;
            ask(Some(true));
        }
        match window {
            Some(window) if enabled() => {
                HIDDEN.store(false, Relaxed);
                CAPTURED.store(true, Relaxed);
                hold_pointer(window);
            }
            Some(window) => {
                let_go();
                HIDDEN.store(true, Relaxed);
                keep_inside(window);
            }
            None => {
                let_go();
                if HIDDEN.swap(false, Relaxed) {
                    // SAFETY: gives the pointer back.
                    unsafe { wm::ClipCursor(std::ptr::null()) };
                }
            }
        }
    }
}

/// Ends the mouse's camera turning, if it was on.
fn let_go() {
    if CAPTURED.swap(false, Relaxed) {
        DX.store(0, Relaxed);
        DY.store(0, Relaxed);
        // SAFETY: gives the pointer back.
        unsafe { wm::ClipCursor(std::ptr::null()) };
    }
}

/// Pad play: the pointer stays inside the window's picture (its client area), hidden there.
fn keep_inside(window: HWND) {
    let mut area = RECT::default();
    let mut corner = POINT::default();
    // SAFETY: a window of ours; the structures are ours.
    unsafe {
        if wm::GetClientRect(window, &mut area) == 0 || ClientToScreen(window, &mut corner) == 0 {
            return;
        }
        let inside = RECT {
            left: corner.x,
            top: corner.y,
            right: corner.x + area.right,
            bottom: corner.y + area.bottom,
        };
        wm::ClipCursor(&inside);
    }
}

/// No camera now: the look function has not run for [`MENU_AFTER_MS`].
fn in_menu() -> bool {
    // Without the look hook (another build) there is no telling: never.
    AFTER.load(Relaxed) != 0
        && (CLOCK.elapsed().as_millis() as u64).saturating_sub(LOOKED.load(Relaxed)) > MENU_AFTER_MS
}

/// The wheel's taps: each notch holds its input [`Tap::PRESS`] polls, then lets go
/// [`Tap::GAP`] polls so the title sees separate presses.
#[derive(Default)]
struct Tap {
    press: u8,
    gap: u8,
    dir: i8,
    queued: i32,
}

impl Tap {
    const PRESS: u8 = 6;
    const GAP: u8 = 4;

    fn next(&mut self) -> i8 {
        if self.press > 0 {
            self.press -= 1;
            if self.press == 0 {
                self.gap = Self::GAP;
            }
            return self.dir;
        }
        if self.gap > 0 {
            self.gap -= 1;
            return 0;
        }
        if self.queued == 0 {
            return 0;
        }
        self.dir = self.queued.signum() as i8;
        self.queued -= self.queued.signum();
        self.press = Self::PRESS - 1;
        self.dir
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn switches_play_and_goes_back_to_the_start() {
        let start = *AT_START;
        ask(Some(!start));
        assert_eq!(enabled(), !start);
        assert!(status().contains(if start { "off" } else { "on" }));
        ask(None);
        assert_eq!(enabled(), start);
    }

    #[test]
    fn wheel_notches_are_separate_taps() {
        let mut tap = Tap { queued: 2, ..Tap::default() };
        let seen: Vec<i8> = (0..30).map(|_| tap.next()).collect();
        let presses = seen.windows(2).filter(|w| w[0] == 0 && w[1] == 1).count() + usize::from(seen[0] == 1);
        assert_eq!(presses, 2);
        assert_eq!(seen.iter().filter(|&&d| d == 1).count(), 2 * usize::from(Tap::PRESS));
        tap.queued = -1;
        assert!((0..20).map(|_| tap.next()).any(|d| d == -1));
    }
}
