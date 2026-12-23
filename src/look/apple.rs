//! The Apple-style look on the systems it is made for: its icons are the
//! system's own symbols, and on a Mac its sidebar (`sidebar`), its menus
//! (`menus`) and its questions (`alerts`) are AppKit's, and its colors and
//! scroll bars are as chosen in System Settings (`settings`).
//!
//! `ui/looks/apple/symbols.tsv` names the symbol of each icon, and
//! `scripts/check-looks.py` writes `roles` from it. The look's own drawings
//! are its icons on other systems.

#[cfg(appkit_look)]
mod alerts;
#[cfg(appkit_look)]
mod menus;
mod roles;
#[cfg(appkit_look)]
pub(crate) mod settings;
#[cfg(appkit_look)]
pub(crate) mod sidebar;

use crate::Icons;
use crate::platform::system_symbols;
#[cfg(appkit_look)]
use block2::RcBlock;
#[cfg(appkit_look)]
use objc2_foundation::{NSArray, NSRunLoop, NSRunLoopMode};
use slint::{ComponentHandle, Global, Image};
#[cfg(appkit_look)]
use slint::{Model, ModelRc, ModelTracker};
use std::cell::RefCell;
use std::collections::HashMap;

/// An icon's size where the interface gives it none, in logical pixels.
/// The look's own drawings are that size.
const NATURAL_SIZE: u32 = 24;

thread_local! {
    /// The image of each list of names asked for so far. Icons with the
    /// same symbol show one image, in every window, and the image keeps
    /// what it drew.
    static SYMBOLS: RefCell<HashMap<&'static [&'static str], Image>> =
        RefCell::new(HashMap::new());
}

/// Show the system's symbols as `window`'s icons. Each window has icons of
/// its own, so each one calls this as it opens, before it draws. The system
/// is asked for a symbol only when an icon that shows it is drawn.
pub(crate) fn show<'a, W>(window: &'a W)
where
    W: ComponentHandle,
    Icons<'a>: Global<'a, W>,
{
    roles::set(&Icons::get(window), symbol);
}

/// Give the main window AppKit's sidebar, menus and alerts, and draw with what
/// the user chose in System Settings. Startup calls it before the window is
/// made.
#[cfg(appkit_look)]
pub(crate) fn follow(app: &crate::AppWindow) {
    settings::follow(app);
    sidebar::follow(app);
    serve(app);
}

/// Show `window`'s menus and ask its questions with AppKit's own. Each window
/// has globals of its own, so each one calls this as it opens.
#[cfg(appkit_look)]
pub(crate) fn serve<'a, W>(window: &'a W)
where
    W: ComponentHandle + 'static,
    crate::SystemMenus<'a>: Global<'a, W, StaticSelf = crate::SystemMenus<'static>>,
    crate::SystemAlerts<'a>: Global<'a, W, StaticSelf = crate::SystemAlerts<'static>>,
{
    menus::serve(window);
    alerts::serve(window);
}

/// What a part of a window holds while AppKit shows a menu or a question for
/// it: the number that the answer will have. What is shown closes with the last
/// of it, so also when that part of the window goes.
#[cfg(appkit_look)]
struct Held {
    number: i32,
    close: fn(i32),
}

#[cfg(appkit_look)]
impl Held {
    fn new(number: i32, close: fn(i32)) -> ModelRc<i32> {
        ModelRc::new(Self { number, close })
    }
}

#[cfg(appkit_look)]
impl Model for Held {
    type Data = i32;

    fn row_count(&self) -> usize {
        1
    }

    fn row_data(&self, row: usize) -> Option<i32> {
        (row == 0).then_some(self.number)
    }

    fn model_tracker(&self) -> &dyn ModelTracker {
        &()
    }
}

#[cfg(appkit_look)]
impl Drop for Held {
    fn drop(&mut self) {
        (self.close)(self.number);
    }
}

/// Do `work` from the run loop, in `mode`, once the event at hand is over.
#[cfg(appkit_look)]
fn soon(mode: &NSRunLoopMode, work: impl Fn() + 'static) {
    let work = RcBlock::new(work);
    // SAFETY: the block runs in this thread's own run loop.
    unsafe {
        NSRunLoop::currentRunLoop().performInModes_block(&NSArray::from_slice(&[mode]), &work);
    }
}

/// The image of the newest of `names` that this system has.
fn symbol(names: &'static [&'static str]) -> Image {
    SYMBOLS.with_borrow_mut(|symbols| {
        symbols
            .entry(names)
            .or_insert_with(|| system_symbols::image(names, NATURAL_SIZE))
            .clone()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::AppWindow;
    use slint::platform::software_renderer::{MinimalSoftwareWindow, RepaintBufferType};
    use slint::platform::{Platform, WindowAdapter};
    use std::rc::Rc;

    struct Headless(Rc<MinimalSoftwareWindow>);

    impl Platform for Headless {
        fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
            Ok(self.0.clone())
        }
    }

    #[test]
    fn a_window_shows_the_systems_symbols() {
        let window = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
        slint::platform::set_platform(Box::new(Headless(window))).unwrap();
        let app = AppWindow::new().unwrap();
        let icons = app.global::<Icons>();
        let own = icons.get_archive();

        show(&app);

        let shown = icons.get_archive();
        assert!(shown != own);
        let size = shown.size();
        assert_eq!((size.width, size.height), (NATURAL_SIZE, NATURAL_SIZE));
        // The system draws it at the size asked.
        let pixels = shown.to_rgba8_premultiplied().unwrap();
        assert_eq!(
            (pixels.width(), pixels.height()),
            (NATURAL_SIZE, NATURAL_SIZE)
        );
        assert!(pixels.as_slice().iter().any(|pixel| pixel.a == 255));
        // Icons with the same symbol show one image, and so does a window
        // that opens later.
        assert!(icons.get_archive_filled() == shown);
        assert!(symbol(&["archivebox"]) == shown);
    }
}
