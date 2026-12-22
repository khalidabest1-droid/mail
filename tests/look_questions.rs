//! Each system's look asks a question as that system does: which answer comes
//! first, and which one Return gives before Tab has chosen another.
use i_slint_core::accessibility::AccessibleStringProperty;
use i_slint_core::item_tree::ItemRc;
use i_slint_core::window::WindowInner;
use slint::ComponentHandle;
use slint::platform::{
    Key, Platform, WindowAdapter, WindowEvent,
    software_renderer::{MinimalSoftwareWindow, RepaintBufferType},
};
use std::{ops::ControlFlow, rc::Rc};

mod windows {
    slint::slint! {
        #[edition = "1.19"]
        #[library_path(look) = "ui/looks/windows"]
        import { ConfirmationDialog } from "../ui/components/confirmation-dialog.slint";

        export component Question inherits Window {
            in-out property <bool> open;
            in-out property <string> answer;
            in property <string> alternative;
            in property <bool> destructive;
            preferred-width: 800px;
            preferred-height: 480px;

            if root.open : ConfirmationDialog {
                open <=> root.open;
                title: "Question";
                confirm-label: "Confirm";
                alternative-label: root.alternative;
                cancel-label: "Cancel";
                destructive: root.destructive;
                cancelled => { root.answer = "Cancel"; }
                confirmed => { root.answer = "Confirm"; }
                alternative-confirmed => { root.answer = "Alternative"; }
            }
        }
    }
}

mod apple {
    slint::slint! {
        #[edition = "1.19"]
        #[library_path(look) = "ui/looks/apple"]
        import { ConfirmationDialog } from "../ui/components/confirmation-dialog.slint";

        export component Question inherits Window {
            in-out property <bool> open;
            in-out property <string> answer;
            in property <string> alternative;
            in property <bool> destructive;
            preferred-width: 800px;
            preferred-height: 480px;

            if root.open : ConfirmationDialog {
                open <=> root.open;
                title: "Question";
                confirm-label: "Confirm";
                alternative-label: root.alternative;
                cancel-label: "Cancel";
                destructive: root.destructive;
                cancelled => { root.answer = "Cancel"; }
                confirmed => { root.answer = "Confirm"; }
                alternative-confirmed => { root.answer = "Alternative"; }
            }
        }
    }
}

mod material {
    slint::slint! {
        #[edition = "1.19"]
        #[library_path(look) = "ui/looks/material"]
        import { ConfirmationDialog } from "../ui/components/confirmation-dialog.slint";

        export component Question inherits Window {
            in-out property <bool> open;
            in-out property <string> answer;
            in property <string> alternative;
            in property <bool> destructive;
            preferred-width: 800px;
            preferred-height: 480px;

            if root.open : ConfirmationDialog {
                open <=> root.open;
                title: "Question";
                confirm-label: "Confirm";
                alternative-label: root.alternative;
                cancel-label: "Cancel";
                destructive: root.destructive;
                cancelled => { root.answer = "Cancel"; }
                confirmed => { root.answer = "Confirm"; }
                alternative-confirmed => { root.answer = "Alternative"; }
            }
        }
    }
}

struct Headless(Rc<MinimalSoftwareWindow>);

impl Platform for Headless {
    fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
        Ok(self.0.clone())
    }
}

/// An answer as screen readers meet it, with its left and top in the window.
#[derive(Debug)]
struct Answer {
    label: String,
    left: f32,
    top: f32,
}

fn answers(window: &slint::Window) -> Vec<Answer> {
    let mut found: Vec<Answer> = Vec::new();
    ItemRc::new_root(WindowInner::from_pub(window).component()).visit_descendants(|item| {
        if let Some(label) = item.accessible_string_property(AccessibleStringProperty::Label)
            && ["Confirm", "Alternative", "Cancel"].contains(&label.as_str())
            && item.is_visible()
            && found.last().is_none_or(|last| last.label != label.as_str())
        {
            let place = item.map_to_window(item.geometry().origin);
            found.push(Answer {
                label: label.to_string(),
                left: place.x,
                top: place.y,
            });
        }
        ControlFlow::<()>::Continue(())
    });
    found
}

/// Asks in a look's own form in a wide window. `$orders` has the answers of a
/// question with two and of one with three, as they are read and as they stand,
/// from left to right or from the top. `$cases` has whether there are three,
/// whether the one that confirms destroys something, the keys pressed, and what
/// they answer.
macro_rules! check {
    ($look:ident, $orders:expr, $cases:expr) => {{
        let window = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
        slint::platform::set_platform(Box::new(Headless(window.clone()))).unwrap();
        let ui = $look::Question::new().unwrap();
        ui.show().unwrap();
        ui.window().set_size(slint::PhysicalSize::new(800, 480));
        let draw = || {
            slint::platform::update_timers_and_animations();
            let mut pixels = vec![slint::Rgb8Pixel::default(); 800 * 480];
            window.request_redraw();
            window.draw_if_needed(|renderer| {
                renderer.render(&mut pixels, 800);
            });
        };
        let (two, three): (&[&str], &[&str]) = $orders;
        let cases: &[(bool, bool, &[Key], &str)] = $cases;
        for (has_three, destructive, keys, answer) in cases {
            ui.set_alternative(if *has_three { "Alternative" } else { "" }.into());
            ui.set_destructive(*destructive);
            ui.set_answer("".into());
            ui.set_open(true);
            draw();
            let shown = answers(ui.window());
            let read: Vec<&str> = shown.iter().map(|answer| answer.label.as_str()).collect();
            assert_eq!(read, if *has_three { three } else { two });
            assert!(
                shown.is_sorted_by(|one, next| (one.top, one.left) < (next.top, next.left)),
                "they are seen in the order they are read in: {shown:?}"
            );
            for key in *keys {
                let text: slint::SharedString = (*key).into();
                ui.window()
                    .dispatch_event(WindowEvent::KeyPressed { text: text.clone() });
                ui.window()
                    .dispatch_event(WindowEvent::KeyReleased { text });
                slint::platform::update_timers_and_animations();
            }
            assert_eq!(
                ui.get_answer(),
                *answer,
                "{:?}",
                (has_three, destructive, keys)
            );
            assert_eq!(
                ui.get_open(),
                answer.is_empty(),
                "it stays until it is answered"
            );
            ui.set_open(false);
            draw();
        }
    }};
}

/// A ContentDialog has the button that acts on the left and the safe one on the
/// right, and Return presses the one in the accent color.
#[test]
fn windows_starts_with_the_answer_that_confirms() {
    check!(
        windows,
        (
            &["Confirm", "Cancel"],
            &["Confirm", "Alternative", "Cancel"]
        ),
        &[
            (false, false, &[Key::Return], "Confirm"),
            (false, true, &[Key::Return], "Cancel"),
            (false, true, &[Key::Tab, Key::Return], "Confirm"),
            (true, true, &[Key::Tab, Key::Return], "Confirm"),
            (true, true, &[Key::Backtab, Key::Return], "Alternative"),
            (true, false, &[Key::Escape], "Cancel"),
        ]
    );
}

/// An alert's row ends with its default button. One that destroys something is
/// never the default.
#[test]
fn apple_has_no_default_answer_that_destroys() {
    check!(
        apple,
        (
            &["Cancel", "Confirm"],
            &["Confirm", "Alternative", "Cancel"]
        ),
        &[
            (false, false, &[Key::Return], "Confirm"),
            (false, true, &[Key::Return], ""),
            (false, true, &[Key::Tab, Key::Return], "Cancel"),
            (false, true, &[Key::Backtab, Key::Return], "Confirm"),
            (true, false, &[Key::Return], "Confirm"),
            (true, true, &[Key::Tab, Key::Return], "Confirm"),
            (true, true, &[Key::Backtab, Key::Return], "Cancel"),
            (true, true, &[Key::Escape], "Cancel"),
        ]
    );
}

/// Material marks no answer, so Return gives none until Tab has chosen one.
#[test]
fn material_waits_for_a_choice() {
    check!(
        material,
        (
            &["Cancel", "Confirm"],
            &["Cancel", "Alternative", "Confirm"]
        ),
        &[
            (false, false, &[Key::Return], ""),
            (false, true, &[Key::Return], ""),
            (false, false, &[Key::Tab, Key::Return], "Cancel"),
            (
                true,
                false,
                &[Key::Tab, Key::Tab, Key::Return],
                "Alternative"
            ),
            (true, false, &[Key::Backtab, Key::Return], "Confirm"),
            (true, true, &[Key::Escape], "Cancel"),
        ]
    );
}
