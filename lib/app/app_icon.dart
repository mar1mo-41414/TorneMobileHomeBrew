/// Selectable app icons (plan 173): the launcher icon can be
/// switched in the settings screen between the three icons the
/// app ships. The choice is persisted by the provider in
/// app/providers.dart; this file holds the choice itself and
/// the platform switch that applies it.
///
/// Android applies the choice through activity-aliases (the
/// manifest declares one alias per icon; the platform side
/// enables the chosen one and disables the rest), iOS through
/// UIApplication's alternate-icon support. Desktop platforms
/// have no runtime launcher-icon switch: the choice is still
/// persisted and shown, it just changes nothing there.
library;

import 'dart:io';

import 'package:flutter/services.dart';

/// One selectable launcher icon.
enum AppIconChoice {
  /// The plan-173 default: Nasuka in 3D (art by nullpon19).
  newIcon('new', 'ナスカ (3D)', 'assets/icon/preview_new.png'),

  /// The plan-171 icon: the Nasuka illustration (art by
  /// nullpon19).
  illustration(
    'illustration',
    'ナスカ (イラスト)',
    'assets/icon/preview_illustration.png',
  ),

  /// The icon in use before plan 171.
  legacy('legacy', '旧アイコン', 'assets/icon/preview_legacy.png');

  const AppIconChoice(this.id, this.label, this.previewAsset);

  /// Stable id: the storage value and the argument handed to
  /// the platform side, which maps it to its own icon names.
  final String id;

  /// The choice's name as shown in the settings screen.
  final String label;

  /// Bundled preview of the icon, shown in the settings screen
  /// so the current selection is visible in-app.
  final String previewAsset;

  /// The choice stored under [id]; anything unrecognized —
  /// including no stored value — is the default.
  static AppIconChoice fromId(String? id) => switch (id) {
    'illustration' => AppIconChoice.illustration,
    'legacy' => AppIconChoice.legacy,
    _ => AppIconChoice.newIcon,
  };
}

/// Applies an [AppIconChoice] to the platform's launcher icon.
abstract interface class AppIconSwitcher {
  /// Whether this platform has a runtime icon switch at all
  /// (Android and iOS do; the desktop platforms do not).
  bool get isSupported;

  /// Applies [choice]. Returns whether the platform took it;
  /// false on an unsupported platform means "nothing to apply
  /// to", not a failure.
  Future<bool> apply(AppIconChoice choice);
}

/// [AppIconSwitcher] over the `com.markun.tmhb/app_icon`
/// method channel. The platform side owns the mapping from the
/// choice id to its icon names (Android activity-aliases, iOS
/// alternate-icon names), so the two sides cannot drift apart
/// on what an id means on a given platform.
class MethodChannelAppIconSwitcher implements AppIconSwitcher {
  MethodChannelAppIconSwitcher({
    MethodChannel? channel,
    bool? isAndroid,
    bool? isIOS,
  }) : _channel = channel ?? const MethodChannel(_channelName),
       _isAndroid = isAndroid ?? Platform.isAndroid,
       _isIOS = isIOS ?? Platform.isIOS;

  static const _channelName = 'com.markun.tmhb/app_icon';

  final MethodChannel _channel;
  final bool _isAndroid;
  final bool _isIOS;

  @override
  bool get isSupported => _isAndroid || _isIOS;

  @override
  Future<bool> apply(AppIconChoice choice) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('setIcon', choice.id) ?? false;
    } on MissingPluginException {
      // A native build predating the channel: nothing applied.
      return false;
    } on PlatformException {
      return false;
    }
  }
}
