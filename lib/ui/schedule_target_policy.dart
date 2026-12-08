/// Which device a new reservation is created on (plan 191).
///
/// Until now the create form always targeted the device the
/// user had selected in the app shell — the form carried no
/// destination of its own. With several devices registered the
/// form now offers the target explicitly. The policy here is
/// the pure part: when the selector is offered at all, and how
/// a chosen host resolves back to a registration.
///
/// Scope decisions (plan 191):
///  * Manual create — including the weekly batch built on it —
///    may target any registered device. Every check that
///    follows (the target's channel table, its 100-reservation
///    cap, its conflict list) runs against the target, because
///    the form reads all of them through the target device.
///  * A create prefilled from the programme guide may NOT
///    switch: the prefill's channel and event id belong to the
///    device the guide was fetched from, and another unit's
///    channel table cannot be assumed to carry the same
///    service, so the correspondence would be invented.
///  * Edit / time-change never switch: the reservation already
///    exists on its device.
///  * With a single registered device there is nothing to
///    choose, so the form shows no extra UI, as before.
library;

import '../core/core.dart';

/// Whether the create form offers the target-device selector.
bool canSelectReservationTarget({
  required int registrationCount,
  required bool isCreate,
  required bool hasPrefill,
}) => isCreate && !hasPrefill && registrationCount >= 2;

/// The registration a [host] selection names, or [fallback]
/// when the host is null or no longer registered (a device
/// removed while the form was open must not strand the form).
RegisteredNasne resolveReservationTarget(
  List<RegisteredNasne> registrations,
  String? host,
  RegisteredNasne fallback,
) {
  for (final reg in registrations) {
    if (reg.host == host) return reg;
  }
  for (final reg in registrations) {
    if (reg.host == fallback.host) return fallback;
  }
  return registrations.isEmpty ? fallback : registrations.first;
}

/// True when [a] and [b] are different devices (by host, the
/// registration identity the selection is keyed on).
bool reservationTargetChanged(RegisteredNasne a, RegisteredNasne b) =>
    a.host != b.host;
