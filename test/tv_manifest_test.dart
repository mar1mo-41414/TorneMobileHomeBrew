/// TV edition launcher declarations (plan 224): the Android TV
/// home lists only MAIN + LEANBACK_LAUNCHER entries and shows
/// the android:banner artwork. The TV flavor was missing both,
/// so it installed as a system app and disappeared from the
/// home row after a reboot. These tests pin the declarations
/// in the flavor manifest — and their absence from the main
/// manifest, so the standard edition's launcher behaviour
/// stays exactly as it was — plus the banner resources the
/// declarations point at.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// The icon-switch aliases (plan 173) and the banner each one
/// carries on the TV home.
const _aliasBanners = {
  'com.markun.tmhb.IconNew': 'tv_banner',
  'com.markun.tmhb.IconIllustration': 'tv_banner_illustration',
  'com.markun.tmhb.IconLegacy': 'tv_banner_legacy',
};

String _read(String path) => File(path).readAsStringSync();

/// The `<activity-alias ...>...</activity-alias>` block that
/// declares [name] in [manifest], or null when there is none.
String? _aliasBlock(String manifest, String name) {
  final match = RegExp(
    '<activity-alias[^>]*android:name="${RegExp.escape(name)}"'
    r'[^>]*>.*?</activity-alias>',
    dotAll: true,
  ).firstMatch(manifest);
  return match?[0];
}

void main() {
  final mainManifest = _read('android/app/src/main/AndroidManifest.xml');
  final tvManifest = _read('android/app/src/tv/AndroidManifest.xml');

  group('TV flavor manifest', () {
    test('declares leanback and touchscreen as not required', () {
      expect(tvManifest, contains('android.software.leanback'));
      expect(tvManifest, contains('android.hardware.touchscreen'));
      expect(
        'android:required="false"'.allMatches(tvManifest),
        hasLength(2),
      );
    });

    test('the application carries a banner', () {
      expect(tvManifest, contains('android:banner="@drawable/tv_banner"'));
    });

    for (final entry in _aliasBanners.entries) {
      test('${entry.key} is a leanback entry with its banner', () {
        final block = _aliasBlock(tvManifest, entry.key);
        expect(block, isNotNull, reason: 'no alias block for ${entry.key}');
        expect(block, contains('android.intent.action.MAIN'));
        expect(
          block,
          contains('android.intent.category.LEANBACK_LAUNCHER'),
        );
        expect(block, contains('android:banner="@drawable/${entry.value}"'));
      });
    }
  });

  group('main manifest (standard edition)', () {
    test('has no leanback declarations', () {
      expect(mainManifest, isNot(contains('LEANBACK_LAUNCHER')));
      expect(mainManifest, isNot(contains('android:banner')));
      expect(mainManifest, isNot(contains('android.software.leanback')));
    });

    for (final name in _aliasBanners.keys) {
      test('$name keeps its LAUNCHER entry for Fire TV / phones', () {
        final block = _aliasBlock(mainManifest, name);
        expect(block, isNotNull, reason: 'no alias block for $name');
        expect(block, contains('android.intent.action.MAIN'));
        expect(block, contains('android.intent.category.LAUNCHER'));
        expect(block, contains('android:targetActivity='));
      });
    }

    test('exactly the default alias starts enabled', () {
      for (final name in _aliasBanners.keys) {
        final block = _aliasBlock(mainManifest, name)!;
        final enabled = name.endsWith('IconNew') ? 'true' : 'false';
        expect(block, contains('android:enabled="$enabled"'));
      }
    });
  });

  group('banner resources', () {
    for (final banner in _aliasBanners.values.toSet()) {
      test('$banner is a 320x180 PNG in the tv source set', () async {
        final file = File(
          'android/app/src/tv/res/drawable-xhdpi/$banner.png',
        );
        expect(file.existsSync(), isTrue, reason: '${file.path} missing');
        final codec = await ui.instantiateImageCodec(
          await file.readAsBytes(),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 320);
        expect(frame.image.height, 180);
        frame.image.dispose();
        codec.dispose();
      });
    }
  });
}
