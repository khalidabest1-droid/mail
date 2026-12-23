//! The app's questions as AppKit's own alerts, on a Mac. A window asks for one
//! with what the question says (`SystemAlerts` in
//! ui/looks/apple/system-alert.slint), gets a number for it, and hears under
//! that number what someone answered.
//!
//! An alert is a sheet of its window, so it holds up that window alone. AppKit
//! gives it its form and the order of its buttons. Return presses the first
//! one, and none where that one destroys something or asks for care, so that
//! people read the question
//! (<https://developer.apple.com/design/human-interface-guidelines/alerts>).

use crate::{AlertAnswer, AlertRequest, SystemAlerts};
use block2::RcBlock;
use objc2::MainThreadMarker;
use objc2::rc::Retained;
use objc2_app_kit::{NSAlert, NSButton, NSModalResponse, NSWindow};
use objc2_foundation::{NSDefaultRunLoopMode, NSRunLoopCommonModes, NSString, ns_string};
use slint::{ComponentHandle, Global, ModelRc, Weak};
use std::cell::{Cell, RefCell};

/// The answers, as `SystemAlert` has them.
const CANCEL: i32 = 0;
const ALTERNATIVE: i32 = 1;
const CONFIRM: i32 = 2;

/// An alert that is open, or opens in a moment.
struct Open {
    number: i32,
    alert: Retained<NSAlert>,
    window: Retained<NSWindow>,
}

thread_local! {
    static OPEN: RefCell<Vec<Open>> = const { RefCell::new(Vec::new()) };
    static LAST: Cell<i32> = const { Cell::new(0) };
}

/// Ask the questions of `window` with AppKit's alerts.
pub(super) fn serve<'a, W>(window: &'a W)
where
    W: ComponentHandle + 'static,
    SystemAlerts<'a>: Global<'a, W, StaticSelf = SystemAlerts<'static>>,
{
    let alerts = SystemAlerts::get(window);
    alerts.on_show({
        let window = window.as_weak();
        let alerts = alerts.as_weak();
        move |request| match open(&window, &alerts, &request) {
            Some(number) => super::Held::new(number, close),
            None => ModelRc::default(),
        }
    });
    alerts.set_live(true);
}

/// Open an alert once the event that asks for it is over. The number stands
/// for it from now on. A window that doesn't show can't have a sheet, and then
/// the app draws the question itself.
fn open<W: ComponentHandle + 'static>(
    window: &Weak<W>,
    alerts: &Weak<SystemAlerts<'static>>,
    request: &AlertRequest,
) -> Option<i32> {
    let main_thread = MainThreadMarker::new()?;
    let window = crate::window_chrome::view(window.upgrade()?.window())?.window()?;
    if !window.isVisible() || window.isMiniaturized() {
        return None;
    }
    let number = LAST.get().checked_add(1).unwrap_or(1);
    LAST.set(number);
    let alert = build(request, main_thread);
    OPEN.with_borrow_mut(|open| {
        open.push(Open {
            number,
            alert,
            window,
        });
    });
    let alerts = alerts.clone();
    // SAFETY: the name of a mode is a constant of AppKit's.
    super::soon(unsafe { NSDefaultRunLoopMode }, move || {
        begin(number, &alerts);
    });
    Some(number)
}

/// Put the alert on its window, unless the question was taken back.
fn begin(number: i32, alerts: &Weak<SystemAlerts<'static>>) {
    let found = OPEN.with_borrow(|open| {
        let open = open.iter().find(|open| open.number == number)?;
        Some((open.alert.clone(), open.window.clone()))
    });
    let Some((alert, window)) = found else {
        return;
    };
    let alerts = alerts.clone();
    let answered = RcBlock::new(move |response: NSModalResponse| {
        OPEN.with_borrow_mut(|open| open.retain(|open| open.number != number));
        // AppKit has codes of its own for a sheet that closed without an
        // answer.
        let answer = match i32::try_from(response) {
            Ok(answer @ (ALTERNATIVE | CONFIRM)) => answer,
            _ => CANCEL,
        };
        let _ = alerts.upgrade_in_event_loop(move |alerts| {
            alerts.set_answer(AlertAnswer {
                alert: number,
                answer,
            });
        });
    });
    alert.beginSheetModalForWindow_completionHandler(&window, Some(&answered));
}

/// Take back the question of that number, if it still waits for its answer. Its
/// window can be in the middle of letting go of a part of itself, so the alert
/// closes a moment later.
fn close(number: i32) {
    let open = OPEN.try_with(|open| {
        let mut open = open.borrow_mut();
        let at = open.iter().position(|open| open.number == number)?;
        Some(open.remove(at))
    });
    if let Ok(Some(Open { alert, window, .. })) = open {
        // SAFETY: the name of the modes is a constant of AppKit's.
        super::soon(unsafe { NSRunLoopCommonModes }, move || {
            let sheet = alert.window();
            if sheet.sheetParent().is_some() {
                window.endSheet(&sheet);
            }
        });
    }
}

fn build(request: &AlertRequest, main_thread: MainThreadMarker) -> Retained<NSAlert> {
    let alert = NSAlert::new(main_thread);
    alert.setMessageText(&NSString::from_str(&request.title));
    let texts = [&request.subject, &request.description, &request.detail];
    let texts: Vec<&str> = texts
        .into_iter()
        .map(|text| text.as_str())
        .filter(|text| !text.is_empty())
        .collect();
    alert.setInformativeText(&NSString::from_str(&texts.join("\n\n")));

    // AppKit wants them from the most to the least prominent.
    let confirm = (CONFIRM, &request.confirm_label);
    let alternative = (ALTERNATIVE, &request.alternative_label);
    let order = if request.alternative_first {
        [alternative, confirm]
    } else {
        [confirm, alternative]
    };
    for (answer, label) in order {
        if label.is_empty() {
            continue;
        }
        let button = add(&alert, answer, label);
        if answer == CONFIRM {
            button.setHasDestructiveAction(request.destructive);
            if request.destructive || request.safe_default {
                button.setKeyEquivalent(ns_string!(""));
            }
        }
    }
    // AppKit gives Escape only to a button that says Cancel in English.
    add(&alert, CANCEL, &request.cancel_label).setKeyEquivalent(ns_string!("\u{1b}"));
    alert
}

/// Add a button, whose tag is what the alert answers with.
fn add(alert: &NSAlert, answer: i32, label: &str) -> Retained<NSButton> {
    let button = alert.addButtonWithTitle(&NSString::from_str(label));
    button.setTag(answer as isize);
    button
}
