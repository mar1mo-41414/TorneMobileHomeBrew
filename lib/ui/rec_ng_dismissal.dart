/// Dismissal of recording-failure entries (fork import).
///
/// The unit's failure list (`status/recNgListGet`) is read-only:
/// there is no call that clears it, so a failure the viewer has
/// seen and dealt with stays on the list forever and the home
/// screen keeps reporting it. The fork's answer — adopted here —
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
