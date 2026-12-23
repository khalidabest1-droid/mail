//! The app's menus as AppKit's own, on a Mac. A window asks for a menu with
//! what is in it (`SystemMenus` in ui/looks/apple/system-menu.slint), gets a
//! number for it, and hears under that number what became of it.
//!
//! AppKit runs a loop of its own while a menu is open. winit hands on nothing
//! that happens inside one of its own events until that event is over, so a
//! menu that opened there would hold up the window's drawing. A menu opens
//! from the run loop instead, once the event that asked for it is over, and in
//! the loop's default mode alone: one that opens inside another menu's loop
//! doesn't show. Firefox does the same
//! (widget/cocoa/MOZMenuOpeningCoordinator.mm).
//!
//! A menu at a point opens as a right click's does. One of a button or a
//! field opens from a pop-up button's cell, on a view in the place of what the
//! app draws, as in Firefox and Chromium. The call that NSMenu itself has for
//! that gives menus a wrong width (<https://crbug.com/401443090>).
//!
//! The menus say what the app's own say, with what macOS makes of a menu: no
//! icons and no keys beside the titles, the capital letters titles have in
//! some languages, and a right click's menu without what can't be chosen now
//! (<https://developer.apple.com/design/human-interface-guidelines/context-menus>).

use crate::{MenuAnswer, MenuPlace, MenuRequest, PopupMenuEntry, SystemMenus};
use block2::RcBlock;
use objc2::rc::Retained;
use objc2::runtime::{Bool, NSObject, NSObjectProtocol};
use objc2::{AnyThread, MainThreadMarker, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{
    NSApplication, NSBezelStyle, NSBezierPath, NSColor, NSControlStateValueOn, NSEvent,
    NSEventModifierFlags, NSEventType, NSFont, NSImage, NSMenu, NSMenuItem, NSMenuItemBadge,
    NSPopUpButtonCell, NSView,
};
use objc2_foundation::{
    NSDefaultRunLoopMode, NSInteger, NSPoint, NSProcessInfo, NSRect, NSRectEdge,
    NSRunLoopCommonModes, NSSize, NSString, ns_string,
};
use slint::{Color, ComponentHandle, Global, Model, ModelRc, SharedString, Weak};
use std::cell::{Cell, OnceCell, RefCell};
use std::rc::Rc;

/// The size of the text in AppKit's menus.
const TEXT_SIZE: f64 = 13.0;
/// The longest title or header in letters. A menu is as wide as its longest.
const LONGEST: usize = 64;
/// How deep pages go. An entry that opened its own page would go on forever.
const DEEPEST: usize = 3;

/// What `PopupMenu` hears of an entry that was chosen.
#[derive(Clone, Default)]
struct Choice {
    id: SharedString,
    index: i32,
}

/// The menu that is open, or opens in a moment.
struct Open {
    number: i32,
    menu: Retained<NSMenu>,
}

thread_local! {
    static OPEN: RefCell<Option<Open>> = const { RefCell::new(None) };
    static LAST: Cell<i32> = const { Cell::new(0) };
    /// The tag of the item that was chosen.
    static CHOSEN: Cell<Option<NSInteger>> = const { Cell::new(None) };
    static TARGET: OnceCell<Retained<Target>> = const { OnceCell::new() };
}

define_class!(
    /// What the items tell that they were chosen.
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "FlectarMailLookMenuTarget"]
    struct Target;

    impl Target {
        #[unsafe(method(choose:))]
        fn choose(&self, item: &NSMenuItem) {
            CHOSEN.set(Some(item.tag()));
        }
    }

    unsafe impl NSObjectProtocol for Target {}
);

/// Items don't keep their target, so there is one for all of them.
fn target(main_thread: MainThreadMarker) -> Retained<Target> {
    TARGET.with(|target| {
        target
            // SAFETY: `init` is NSObject's designated initializer.
            .get_or_init(|| unsafe { msg_send![Target::alloc(main_thread), init] })
            .clone()
    })
}

/// Show the menus of `window` as AppKit's.
pub(super) fn serve<'a, W>(window: &'a W)
where
    W: ComponentHandle + 'static,
    SystemMenus<'a>: Global<'a, W, StaticSelf = SystemMenus<'static>>,
{
    let menus = SystemMenus::get(window);
    menus.on_show({
        let window = window.as_weak();
        let menus = menus.as_weak();
        move |request| match open(&window, &menus, request) {
            Some(number) => super::Held::new(number, close),
            None => ModelRc::default(),
        }
    });
    menus.set_live(true);
}

/// Open a menu once the event that asks for it is over. The number stands for
/// it from now on.
fn open<W: ComponentHandle + 'static>(
    window: &Weak<W>,
    menus: &Weak<SystemMenus<'static>>,
    request: MenuRequest,
) -> Option<i32> {
    let main_thread = MainThreadMarker::new()?;
    let view = crate::window_chrome::view(window.upgrade()?.window())?;
    let mut choices = Vec::new();
    let menu = build(&request, &mut choices, main_thread)?;
    let number = LAST.get().checked_add(1).unwrap_or(1);
    LAST.set(number);
    let before = OPEN.replace(Some(Open {
        number,
        menu: menu.clone(),
    }));
    if let Some(before) = before {
        before.menu.cancelTracking();
    }
    let press = NSApplication::sharedApplication(main_thread).currentEvent();

    let (window, menus) = (window.clone(), menus.clone());
    let choices = Rc::new(choices);
    // SAFETY: the name of a mode is a constant of AppKit's.
    super::soon(unsafe { NSDefaultRunLoopMode }, move || {
        CHOSEN.set(None);
        // It can be closed before it opens, or take the place of another.
        if is_open(number)
            && let Some(window) = window.upgrade()
            && let Some(native) = view.window()
        {
            if let Some(press) = &press {
                release(press, &view);
            }
            // Slint's pixels are AppKit's, unless a scale of its own is set.
            let scale = f64::from(window.window().scale_factor()) / native.backingScaleFactor();
            show(&menu, &request, &view, scale, main_thread);
        }
        let chosen = CHOSEN
            .take()
            .and_then(|tag| usize::try_from(tag).ok())
            .and_then(|tag| choices.get(tag).cloned());
        if is_open(number) {
            OPEN.set(None);
        }
        let _ = menus.upgrade_in_event_loop(move |menus| {
            let Choice { id, index } = chosen.clone().unwrap_or_default();
            menus.set_answer(MenuAnswer {
                menu: number,
                chosen: chosen.is_some(),
                id,
                index,
            });
        });
    });
    Some(number)
}

fn is_open(number: i32) -> bool {
    OPEN.with_borrow(|open| open.as_ref().is_some_and(|open| open.number == number))
}

/// Close the menu of that number, or keep it from opening. Its window can be in
/// the middle of letting go of a part of itself, so an open one closes a moment
/// later, in the menu's own loop.
fn close(number: i32) {
    let open = OPEN.try_with(|open| open.borrow_mut().take_if(|open| open.number == number));
    if let Ok(Some(open)) = open {
        // SAFETY: the name of the modes is a constant of AppKit's.
        super::soon(unsafe { NSRunLoopCommonModes }, move || {
            open.menu.cancelTracking();
        });
    }
}

/// Let the window hear the release of the button whose press opens a menu. The
/// menu's own loop gets the real one.
fn release(press: &NSEvent, view: &NSView) {
    let kind = match press.r#type() {
        NSEventType::LeftMouseDown => NSEventType::LeftMouseUp,
        NSEventType::RightMouseDown => NSEventType::RightMouseUp,
        _ => return,
    };
    let release = mouse_event(
        kind,
        press.locationInWindow(),
        press.modifierFlags(),
        press.windowNumber(),
    );
    match release {
        Some(release) if kind == NSEventType::LeftMouseUp => view.mouseUp(&release),
        Some(release) => view.rightMouseUp(&release),
        None => {}
    }
}

/// An event of the mouse that is happening now.
fn mouse_event(
    kind: NSEventType,
    location: NSPoint,
    modifiers: NSEventModifierFlags,
    window: NSInteger,
) -> Option<Retained<NSEvent>> {
    NSEvent::mouseEventWithType_location_modifierFlags_timestamp_windowNumber_context_eventNumber_clickCount_pressure(
        kind,
        location,
        modifiers,
        NSProcessInfo::processInfo().systemUptime(),
        window,
        None,
        0,
        1,
        0.0,
    )
}

/// Open the menu in its place, and come back when it is closed.
fn show(
    menu: &NSMenu,
    request: &MenuRequest,
    view: &NSView,
    scale: f64,
    main_thread: MainThreadMarker,
) {
    let points = |length: f32| f64::from(length) * scale;
    let origin = NSPoint::new(points(request.x), points(request.y));
    let size = NSSize::new(points(request.width), points(request.height));
    if request.place == MenuPlace::At {
        at_point(menu, view, origin);
        return;
    }
    let mut frame = NSRect::new(origin, size);
    let over = request.place == MenuPlace::Over;
    let cell = NSPopUpButtonCell::initTextCell_pullsDown(
        NSPopUpButtonCell::alloc(main_thread),
        ns_string!(""),
        !over,
    );
    cell.setAutoenablesItems(false);
    cell.setAltersStateOfSelectedItem(false);
    cell.setFont(Some(&NSFont::menuFontOfSize(TEXT_SIZE)));
    if over {
        // The chosen title lies right on the field's, where the look has it as
        // the cell does.
        menu.setMinimumWidth(size.width);
        cell.setMenu(Some(menu));
        cell.selectItemAtIndex(request.current as NSInteger);
    } else {
        // With this one a menu opens right under its button.
        cell.setBezelStyle(NSBezelStyle::SmallSquare);
        if request.align_end {
            let width = menu.size().width;
            frame.origin.x += frame.size.width - width;
            frame.size.width = width;
        }
        // The first item of such a menu is its button's title, and never
        // shows.
        let title = NSMenuItem::new(main_thread);
        title.setEnabled(false);
        menu.insertItem_atIndex(&title, 0);
        cell.setMenu(Some(menu));
        if request.place == MenuPlace::Above {
            cell.setPreferredEdge(NSRectEdge::MaxY);
        }
    }
    let button = NSView::initWithFrame(NSView::alloc(main_thread), frame);
    view.addSubview(&button);
    cell.attachPopUpWithFrame_inView(button.bounds(), &button);
    cell.performClickWithFrame_inView(button.bounds(), &button);
    button.removeFromSuperview();
}

/// Open the menu as a right click's at that point, which keeps it on the
/// screen as AppKit does.
fn at_point(menu: &NSMenu, view: &NSView, point: NSPoint) {
    let Some(window) = view.window() else {
        return;
    };
    let click = mouse_event(
        NSEventType::RightMouseDown,
        view.convertPoint_toView(point, None),
        NSEventModifierFlags::empty(),
        window.windowNumber(),
    );
    if let Some(click) = click {
        NSMenu::popUpContextMenu_withEvent_forView(menu, &click, view);
    }
}

/// The menu's lists as one, as `PopupMenu` has them, with the index that it
/// hears of an entry that was chosen.
fn entries(request: &MenuRequest) -> Vec<(PopupMenuEntry, i32)> {
    let from_model = request.model.iter().map(|entry| PopupMenuEntry {
        disabled: entry.disabled || request.model_disabled,
        parent: request.model_page.clone(),
        ..entry
    });
    let from_titles = request.model_titles.iter().map(|title| PopupMenuEntry {
        title,
        disabled: request.model_titles_disabled,
        parent: request.model_titles_page.clone(),
        ..PopupMenuEntry::default()
    });
    let fixed = |entry| (entry, -1);
    let entries = request.entries.iter().map(fixed);
    entries
        .chain(from_model.chain(from_titles).zip(0..))
        .chain(request.trailing.iter().map(fixed))
        .filter(|(entry, _)| request.place != MenuPlace::At || !unavailable(entry))
        .collect()
}

/// What can't be chosen now, but for the commands that are expected in a right
/// click's menu and for what a menu only says, as `PopupMenu` has it.
fn unavailable(entry: &PopupMenuEntry) -> bool {
    let only_says = entry.id.is_empty() && entry.submenu.is_empty();
    let expected = matches!(
        entry.id.as_str(),
        "cut" | "copy" | "copy-selection" | "paste"
    );
    entry.disabled && !only_says && !expected
}

/// The menu with its items, or none when nothing is in it.
fn build(
    request: &MenuRequest,
    choices: &mut Vec<Choice>,
    main_thread: MainThreadMarker,
) -> Option<Retained<NSMenu>> {
    let entries = entries(request);
    let menu = page(&entries, "", DEEPEST, choices, main_thread);
    if menu.numberOfItems() == 0 {
        return None;
    }
    if request.place == MenuPlace::Over
        && let Some(item) = menu.itemAtIndex(request.current as NSInteger)
    {
        item.setState(NSControlStateValueOn);
    }
    if !request.header.is_empty() {
        let header = NSMenuItem::sectionHeaderWithTitle(ns_string!(""), main_thread);
        name(&header, &request.header);
        menu.insertItem_atIndex(&header, 0);
    }
    menu.setTitle(&NSString::from_str(&request.label));
    Some(menu)
}

/// The entries of one page, with a line between two groups.
fn page(
    entries: &[(PopupMenuEntry, i32)],
    name: &str,
    deepest: usize,
    choices: &mut Vec<Choice>,
    main_thread: MainThreadMarker,
) -> Retained<NSMenu> {
    let menu = NSMenu::new(main_thread);
    menu.setAutoenablesItems(false);
    // Services and Writing Tools are for what AppKit itself shows.
    menu.setAllowsContextMenuPlugIns(false);
    if menu.respondsToSelector(sel!(setAutomaticallyInsertsWritingToolsItems:)) {
        menu.setAutomaticallyInsertsWritingToolsItems(false);
    }
    let mut group = None;
    for (entry, index) in entries {
        if entry.hidden || entry.parent != name {
            continue;
        }
        if group.is_some_and(|group| group != entry.group) {
            menu.addItem(&NSMenuItem::separatorItem(main_thread));
        }
        group = Some(entry.group);
        let item = item(entry, main_thread);
        if entry.submenu.is_empty() {
            // SAFETY: `target` has that method, and stays as long as the app.
            unsafe {
                item.setTarget(Some(&target(main_thread)));
                item.setAction(Some(sel!(choose:)));
            }
            item.setTag(choices.len() as NSInteger);
            choices.push(Choice {
                id: entry.id.clone(),
                index: *index,
            });
        } else if deepest > 0 {
            let inner = page(entries, &entry.submenu, deepest - 1, choices, main_thread);
            item.setSubmenu(Some(&inner));
        }
        menu.addItem(&item);
    }
    menu
}

fn item(entry: &PopupMenuEntry, main_thread: MainThreadMarker) -> Retained<NSMenuItem> {
    // Names stay as they are: the ones from a list of titles, and those with
    // a color of their own. So does what an entry without an id only says.
    let named = entry.dot.alpha() > 0;
    let title = if named || entry.id.is_empty() && entry.submenu.is_empty() {
        entry.title.to_string()
    } else {
        crate::menu_bar::title(&entry.title)
    };
    let item = NSMenuItem::new(main_thread);
    name(&item, &title);
    item.setEnabled(!entry.disabled);
    if entry.checkable && entry.checked {
        item.setState(NSControlStateValueOn);
    }
    if named {
        item.setImage(Some(&dot(entry.dot)));
    }
    if !entry.detail.is_empty() {
        let detail = NSString::from_str(&entry.detail);
        item.setBadge(Some(&NSMenuItemBadge::initWithString(
            NSMenuItemBadge::alloc(),
            &detail,
        )));
    }
    item
}

/// A dot of that color where an item has its image.
fn dot(color: Color) -> Retained<NSImage> {
    let draw = RcBlock::new(move |area: NSRect| {
        let part = |value: u8| f64::from(value) / 255.0;
        NSColor::colorWithSRGBRed_green_blue_alpha(
            part(color.red()),
            part(color.green()),
            part(color.blue()),
            part(color.alpha()),
        )
        .setFill();
        let shape = NSRect::new(
            NSPoint::new(area.origin.x + 1.0, area.origin.y + 1.0),
            NSSize::new(area.size.width - 2.0, area.size.height - 2.0),
        );
        NSBezierPath::bezierPathWithOvalInRect(shape).fill();
        Bool::YES
    });
    NSImage::imageWithSize_flipped_drawingHandler(NSSize::new(12.0, 12.0), false, &draw)
}

/// Give an item its title, on one line. A long one leaves out its middle, and
/// is there in full while the pointer rests on it.
fn name(item: &NSMenuItem, title: &str) {
    let letters: Vec<char> = title
        .chars()
        .map(|letter| if letter.is_control() { ' ' } else { letter })
        .collect();
    let shown: String = if letters.len() <= LONGEST {
        letters.iter().collect()
    } else {
        item.setToolTip(Some(&NSString::from_str(title)));
        let start = &letters[..LONGEST * 2 / 3];
        let end = &letters[letters.len() - LONGEST / 3..];
        start.iter().chain(&['…']).chain(end).collect()
    };
    item.setTitle(&NSString::from_str(&shown));
}
