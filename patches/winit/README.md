# The vendored winit

The vendored winit differs from the published one in four things. On macOS
these are the accent menu of a held key, where the window buttons sit and what
the application learns when a window leaves full screen, and on Windows how
winit learns whether apps are light or dark.

## The accent menu of a held key

Holding a letter key opens a menu of its accented letters, such as ü
for u. In Flectar Mail the menu never opened: holding u typed uuuu, and ü could
only be typed with a dead key such as Option-U.

AppKit opens the menu only for a text view that reports where its cursor is.
winit 0.30's view always answers `selectedRange` with `{NSNotFound, 0}`, so
AppKit kept the menu closed and sent each repeat as another u. When the menu
is open, AppKit keeps the held key's repeats and the keys that work the menu
without calling the view back, and gives the picked letter to
`insertText:replacementRange:` with the range of the u before the cursor,
outside any key event when it is clicked. winit sent those keys to the
application anyway and dropped such text.

Upstream has these changes for it:

- [winit#4748](https://github.com/rust-windowing/winit/pull/4748) (main)
  reports the cursor and delivers text sent outside a key event, which fixes
  the emoji picker and Dictation. The menu then opens, but picking ü types uü,
  since winit doesn't know the text before the cursor.
  [winit#4749](https://github.com/rust-windowing/winit/pull/4749) backports it
  to 0.30.
- [winit#4785](https://github.com/rust-windowing/winit/pull/4785) (main)
  answers `selectedRange` and `attributedSubstringForProposedRange` from the
  text the application gives as surrounding text, and reports the replacement
  ranges of `insertText` and `setMarkedText` as `Ime::DeleteSurrounding`.
- [winit#4903](https://github.com/rust-windowing/winit/pull/4903), stacked on
  #4748 and #4785, keeps the menu's keys from the application.

## The window buttons

The integrated window frame has the application's own toolbars at the top of
the window, with AppKit's window buttons over them, in the middle of the top
row as in Finder and Mail. An application can't move the buttons there itself:
AppKit puts them back whenever it lays the title bar out, and the ×, − and +
they show under the pointer stay where they were. AppKit centres them in the
title bar, though, and an empty toolbar in the unified style makes that as
high as the row, 52pt.

[winit#3960](https://github.com/rust-windowing/winit/pull/3960) (main) adds
that to winit as `with_unified_titlebar` and `set_unified_titlebar`.

## A window that left full screen

After full screen, Flectar Mail opened maximized the next time. AppKit gives a
window its old size about half a second before it says that the window left full
screen. An application can only read the window's state when it resizes
([winit#2334](https://github.com/rust-windowing/winit/issues/2334)), and at
that last resize `fullscreen` still answers that the window is in full screen.
Slint therefore took it to be so until the next resize.

## The apps' mode on Windows

With the app's theme on System, a change of the default app mode in Windows
could leave the app in the mode before
([winit#4161](https://github.com/rust-windowing/winit/issues/4161)). Windows
announces the change with `WM_SETTINGCHANGE`, and winit asks uxtheme's
undocumented `ShouldAppsUseDarkMode` while it handles that message. uxtheme
still gives the old answer then, on Windows 11 24H2 and 25H2, and the new one
only from the next such message on. The registry has the new mode at once.

[winit#4453](https://github.com/rust-windowing/winit/pull/4453) (main) reads
the registry and asks uxtheme only where the value is missing.

## Sources and adaptation

`crates/winit` is the published 0.30.13 archive, revision
`e9809ef54b18499bb4f2cac945719ecc2a61061b`, plus six patches.

`0001-dependency-scanner.patch` lists four dependencies that `cargo machete`
can't see used: `cfg_aliases`, which only the build script imports, and `ndk`,
`wayland-backend` and `wayland-protocols`, which this release doesn't import.

`0002-macos-emoji-picker-and-dictation.patch` is winit#4749 unchanged.

`0003-macos-accent-menu-of-a-held-key.patch` brings winit#4785 and the key
handling of winit#4903 to 0.30:

- `WindowExtMacOS::set_ime_surrounding_text` takes the text around the cursor,
  without preedit, with the cursor and selection as byte offsets.
  `selectedRange`, `markedRange` and `attributedSubstringForProposedRange`
  answer from it, with the marked text at the cursor.
- The replacement ranges of `insertText` and `setMarkedText` go out as the new
  `Ime::DeleteSurrounding`, winit 0.31's event, right before the commit or
  preedit. A range apart from the selection is skipped, since it would also
  delete the text in between. Text given with a replacement range, or outside a key event, is
  committed, and the key that picked it is not sent.
- A held key's repeats and, while the accent menu is open, the keys that work
  it are not sent to the application when `interpretKeyEvents` calls nothing
  back. The menu counts as open once AppKit asks for the cursor during the
  hold. Keys pressed with Cmd are always sent, since AppKit calls nothing back
  for Cmd shortcuts either.

`0004-macos-unified-titlebar.patch` brings winit#3960 to 0.30, with two
additions:

- The toolbar shows icons only. By default it keeps room for a label under
  each item, which makes the title bar 66pt high.
- In full screen the toolbar hides and shows with the menu bar, through
  `NSApplicationPresentationAutoHideToolbar`. Without it the empty bar stays
  over the top of the content.

`0005-windows-the-apps-mode-from-the-registry.patch` is winit#4453 for 0.30.

`0006-macos-resize-after-full-screen.patch` sends one more `Resized` once the
window has left full screen, or couldn't enter it. Upstream has no change for
this yet.

For patch 0003, Slint's winit backend gives the text and handles `Ime::DeleteSurrounding`
(`patches/slint-winit/0012-macos-surrounding-text-for-the-input-method.patch`).

`Cargo.toml.orig` is kept unchanged for provenance. The standalone lockfile is
omitted, and the application lockfiles resolve the patched crate.

## Verification and removal

```sh
python3 scripts/verify-winit.py
```

The verifier downloads the checksum-pinned archive, checks its revision,
applies the patches, and compares every file with the vendored crate. It also
checks that the root, Android and OpenHarmony workspaces patch the crate and
that their lockfiles resolve it locally.

When a winit release that Slint uses has winit#4748, winit#4785 and winit#4903,
and Slint gives winit the surrounding text, patches 0002 and 0003 can go, with
Slint winit patch 0012. Patch 0004 can go once such a release has winit#3960
and both additions, or once `src/window_chrome/macos.rs` makes them itself on
the window's toolbar and delegate. Patch 0005 can go once such a release has
winit#4453, and patch 0006 once winit announces a window's new state after the
change, as winit#2334 asks.

After the last of them, remove the vendored crate, this directory, the three
manifest patches, the root workspace exclusion, the `.gitignore` and
`.gitattributes` entries, the verifier, its CI step and its paragraph in
`THIRD_PARTY_NOTICES.md`. Then update the three lockfiles and
`packaging/flatpak/cargo-sources.json`.
