//! Keyboard targets for the visible mailbox projection, independent of widgets.

use crate::{MailListEntry, MailNavigationTarget};
use slint::{Model, ModelRc, SharedString};

/// The messages from `anchor` to `target` in the order the list shows them,
/// both included, for Shift to check them all (#710). Headers are left out.
/// When the anchor isn't in the list, the range is the target alone, and
/// when the target isn't, it's empty.
pub(super) fn range(
    entries: &impl Model<Data = MailListEntry>,
    anchor: i32,
    target: i32,
) -> Vec<i32> {
    let ids = (0..entries.row_count())
        .filter_map(|index| entries.row_data(index))
        .filter(|entry| !entry.is_header)
        .map(|entry| entry.email.id)
        .collect::<Vec<_>>();
    let Some(end) = ids.iter().position(|id| *id == target) else {
        return Vec::new();
    };
    let start = ids.iter().position(|id| *id == anchor).unwrap_or(end);
    ids[start.min(end)..=start.max(end)].to_vec()
}

/// The message `movement` leads to. It starts at `current_id`, or at the open
/// message when that one isn't in the list. Without either, "kept" is none,
/// and all the others but "last" lead to the first message.
pub(super) fn target(
    entries: ModelRc<MailListEntry>,
    current_id: i32,
    movement: SharedString,
    step: i32,
) -> MailNavigationTarget {
    let mut count = 0_usize;
    let mut current = None;
    let mut selected = None;
    for index in 0..entries.row_count() {
        let Some(entry) = entries.row_data(index) else {
            continue;
        };
        if !entry.is_header {
            if entry.email.selected {
                selected = Some(count);
            }
            if entry.email.id == current_id && current.is_none() {
                current = Some(count);
            }
            count += 1;
        }
    }
    let current = current.or(selected);
    if count == 0 || (movement == "kept" && current.is_none()) {
        return MailNavigationTarget {
            id: -1,
            entry_index: -1,
            ..Default::default()
        };
    }
    let last = count - 1;
    let step = step.max(1) as usize;
    let index = match movement.as_str() {
        "next" => current.map_or(0, |index| index.saturating_add(step).min(last)),
        "previous" => current.map_or(0, |index| index.saturating_sub(step)),
        "first" => 0,
        "last" => last,
        _ => current.unwrap_or(0),
    };
    let mut messages = 0;
    for entry_index in 0..entries.row_count() {
        let Some(entry) = entries.row_data(entry_index) else {
            continue;
        };
        if !entry.is_header {
            if messages == index {
                return MailNavigationTarget {
                    id: entry.email.id,
                    entry_index: entry_index as i32,
                    checked: entry.email.checked,
                };
            }
            messages += 1;
        }
    }
    // A model can be backed by a dynamic source; tolerate a row disappearing
    // between the two reads instead of selecting an unrelated message.
    MailNavigationTarget {
        id: -1,
        entry_index: -1,
        ..Default::default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn navigation_skips_headers() {
        let rows = vec![
            MailListEntry {
                is_header: true,
                ..Default::default()
            },
            MailListEntry {
                email: crate::EmailRow {
                    id: 2,
                    selected: true,
                    ..Default::default()
                },
                ..Default::default()
            },
            MailListEntry {
                is_header: true,
                ..Default::default()
            },
            MailListEntry {
                email: crate::EmailRow {
                    id: 3,
                    checked: true,
                    ..Default::default()
                },
                ..Default::default()
            },
        ];
        let model = ModelRc::new(slint::VecModel::from(rows));
        let next = target(model.clone(), -1, "next".into(), 1);
        assert_eq!(next.id, 3);
        assert_eq!(next.entry_index, 3);
        assert!(next.checked);
        assert_eq!(target(model.clone(), 3, "previous".into(), i32::MAX).id, 2);
        assert_eq!(target(model.clone(), 3, "first".into(), 0).id, 2);
        assert_eq!(target(model, 2, "last".into(), 1).id, 3);
        assert_eq!(target(ModelRc::default(), -1, "next".into(), 1).id, -1);
    }

    #[test]
    fn a_cursor_is_kept_on_its_message_or_the_open_one_only() {
        let row = |id, selected| MailListEntry {
            email: crate::EmailRow {
                id,
                selected,
                ..Default::default()
            },
            ..Default::default()
        };
        let kept = |cursor, open| {
            let rows = vec![row(1, false), row(2, open), row(3, false)];
            let model = ModelRc::new(slint::VecModel::from(rows));
            target(model, cursor, "kept".into(), 1).id
        };
        assert_eq!(kept(3, true), 3);
        assert_eq!(kept(9, true), 2);
        assert_eq!(kept(9, false), -1);
        // The keys start at the first message then.
        let model = ModelRc::new(slint::VecModel::from(vec![row(1, false), row(2, false)]));
        for movement in ["next", "previous", "first", "current"] {
            assert_eq!(target(model.clone(), 9, movement.into(), 1).id, 1);
        }
    }

    #[test]
    fn a_range_runs_in_list_order_either_way_and_skips_headers() {
        let row = |id| MailListEntry {
            email: crate::EmailRow {
                id,
                ..Default::default()
            },
            ..Default::default()
        };
        let header = || MailListEntry {
            is_header: true,
            ..Default::default()
        };
        // Oldest first or by date, the list's order is what counts, not ids.
        let model =
            slint::VecModel::from(vec![header(), row(30), row(10), header(), row(20), row(40)]);
        assert_eq!(range(&model, 10, 40), vec![10, 20, 40]);
        assert_eq!(range(&model, 40, 10), vec![10, 20, 40]);
        assert_eq!(range(&model, 20, 20), vec![20]);
        // An anchor no longer in the list leaves the target alone, and a
        // target that's gone leaves nothing.
        assert_eq!(range(&model, 99, 30), vec![30]);
        assert_eq!(range(&model, 30, 99), Vec::<i32>::new());
    }
}
