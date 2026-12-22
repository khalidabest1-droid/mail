//! The accent color chosen in Windows, in the shades Windows makes from it.
//!
//! Windows 11 draws with a darker shade of the chosen color on the light
//! theme and with a lighter one on the dark, and hands apps every shade. The
//! look takes them as they are (`WindowsAccent`,
//! ui/looks/windows/tokens.slint), so its buttons and switches are the ones
//! of the apps beside it. Until Windows says otherwise it has the shades of
//! the default blue.
//!
//! Windows tells the settings object of a new accent whether or not the app
//! has a window then, as when it is closed to the tray.

use crate::{AppWindow, WindowsAccent};
use slint::{Color, ComponentHandle, Global};
use std::sync::OnceLock;
use windows::Foundation::TypedEventHandler;
use windows::UI::ViewManagement::{UIColorType, UISettings};

/// The shades the look draws with.
#[derive(Clone, Copy, PartialEq)]
struct Shades {
    light_3: Color,
    light_2: Color,
    base: Color,
    dark_1: Color,
    dark_2: Color,
}

impl Shades {
    /// The shades of the accent in use.
    fn read(settings: &UISettings) -> windows::core::Result<Self> {
        let shade = |name| {
            settings
                .GetColorValue(name)
                .map(|color| Color::from_rgb_u8(color.R, color.G, color.B))
        };
        Ok(Self {
            light_3: shade(UIColorType::AccentLight3)?,
            light_2: shade(UIColorType::AccentLight2)?,
            base: shade(UIColorType::Accent)?,
            dark_1: shade(UIColorType::AccentDark1)?,
            dark_2: shade(UIColorType::AccentDark2)?,
        })
    }

    /// The shades a window draws with.
    fn shown(look: &WindowsAccent<'_>) -> Self {
        Self {
            light_3: look.get_light_3(),
            light_2: look.get_light_2(),
            base: look.get_base(),
            dark_1: look.get_dark_1(),
            dark_2: look.get_dark_2(),
        }
    }

    fn show(self, look: &WindowsAccent<'_>) {
        look.set_light_3(self.light_3);
        look.set_light_2(self.light_2);
        look.set_base(self.base);
        look.set_dark_1(self.dark_1);
        look.set_dark_2(self.dark_2);
    }
}

/// Windows tells of a new accent for as long as this lives.
static SETTINGS: OnceLock<UISettings> = OnceLock::new();

/// Draw with Windows' accent, now and as it changes.
pub(super) fn follow(app: &AppWindow) {
    let Ok(settings) = UISettings::new() else {
        return;
    };
    if let Ok(shades) = Shades::read(&settings) {
        shades.show(&app.global::<WindowsAccent>());
    }
    // Windows calls this on a thread of its own.
    let _ = settings.ColorValuesChanged(&TypedEventHandler::new(|_, _| {
        let _ = slint::invoke_from_event_loop(changed);
        Ok(())
    }));
    let _ = SETTINGS.set(settings);
}

/// Windows' colors changed: the accent, or only the light or dark mode,
/// which leaves the shades as they are. The windows beside the main one
/// follow it.
fn changed() {
    let shades = SETTINGS.get().and_then(|it| Shades::read(it).ok());
    let (Some(app), Some(shades)) = (super::app(), shades) else {
        return;
    };
    let look = app.global::<WindowsAccent>();
    if shades != Shades::shown(&look) {
        shades.show(&look);
        app.invoke_appearance_changed();
    }
}

/// Draw `window`, which has globals of its own, with the main window's
/// accent.
pub(crate) fn copy<'a, W>(app: &AppWindow, window: &'a W)
where
    WindowsAccent<'a>: Global<'a, W>,
{
    Shades::shown(&app.global::<WindowsAccent>()).show(&WindowsAccent::get(window));
}
