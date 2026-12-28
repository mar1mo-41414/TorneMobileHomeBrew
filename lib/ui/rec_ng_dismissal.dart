/// Dismissal of recording-failure entries (fork import).
///
/// A failure the viewer has seen and dealt with stays on the
/// unit's failure list (`status/recNgListGet`) and the home
/// screen keeps reporting it. The unit does have a deletion
/// call (`POST /config/recNgListDelete`, `id=<id>` deletes one
/// entry, `id=0` clears all; verified on a real unit
/// 2026-12-28), but this app deliberately does not use it:
/// the unit's history is the record, and erasing it from a
/// viewing app would destroy it for every other client. The
/// fork's answer — adopted here —
/// is an app-side dismissal set: entries the viewer marks as
/// confirmed are hidden from the app's displays, while the
/// unit's own history is never touched (the data-preservation
/// rule: the record itself is not deleted anywhere; only this
/// app's view of it changes, and a reinstall shows it again).
library;

import '../core/models/device.dart';
import '../core/models/live_status.dart';

/// The persistence key of one failure entry. The unit's list
/// can carry several entries with the same `id`, so the key
/// combines the owning host with the entry's identifying
/// fields; two entries that agree on all of them are, for
/// display purposes, the same failure.
String recNgDismissKey(RegisteredNasne reg, RecNgItem item) =>
    '${reg.host}|${item.id}|'
    '${item.startTime?.toUtc().millisecondsSinceEpoch ?? ''}|'
    '${item.serviceId ?? ''}|${item.title ?? ''}';

/// The failure entries still shown: [items] without the ones
/// whose key is in [dismissedKeys]. Order is the unit's.
List<RecNgItem> visibleRecNgItems(
  RegisteredNasne reg,
  List<RecNgItem> items,
  Set<String> dismissedKeys,
) => [
  for (final item in items)
    if (!dismissedKeys.contains(recNgDismissKey(reg, item))) item,
];
