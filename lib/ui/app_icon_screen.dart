/// App icon selection (plan 173): a settings tile showing the
/// icon in force, and the picker screen behind it. The tile is
/// always shown — unlike the Nasuka speech suffix it is not
/// part of an Easter egg. On platforms with no runtime icon
/// switch (the desktop builds) the picker still records the
/// choice; the screen says plainly that the icon itself only
/// changes on Android / iOS.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_icon.dart';
import '../app/providers.dart';

/// Short note shown under a choice in the picker.
String _choiceNote(AppIconChoice choice) => switch (choice) {
  AppIconChoice.newIcon => 'デフォルト',
  AppIconChoice.illustration => '先代のデフォルトアイコン',
  AppIconChoice.legacy => 'ナスカ以前のアイコン',
};

/// A rounded preview of an icon choice, as bundled in
/// assets/icon (plan 173).
class _IconPreview extends StatelessWidget {
  const _IconPreview(this.choice, {required this.size});

  final AppIconChoice choice;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: Image.asset(choice.previewAsset, width: size, height: size),
    );
  }
}

/// The settings-screen tile for the app icon (plan 173): the
/// leading preview and the subtitle both show the icon in
/// force.
class AppIconSetting extends ConsumerWidget {
  const AppIconSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(appIconChoiceProvider);
    return ListTile(
      leading: _IconPreview(choice, size: 40),
      title: const Text('アプリアイコン'),
      subtitle: Text('現在: ${choice.label}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const AppIconScreen()),
      ),
    );
  }
}

/// The icon picker (plan 173): the three shipped icons with
/// previews; tapping one persists the choice and applies it
/// through the platform switch.
class AppIconScreen extends ConsumerWidget {
  const AppIconScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appIconChoiceProvider);
    final supported = ref.watch(appIconSwitcherProvider).isSupported;
    return Scaffold(
      appBar: AppBar(title: const Text('アプリアイコン')),
      body: ListView(
        children: [
          for (final choice in AppIconChoice.values)
            ListTile(
              leading: _IconPreview(choice, size: 48),
              title: Text(choice.label),
              subtitle: Text(_choiceNote(choice)),
              trailing: current == choice ? const Icon(Icons.check) : null,
              selected: current == choice,
              onTap: () => _select(context, ref, choice),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              supported
                  ? '選んだアイコンはホーム画面のアイコンに反映されます。'
                  : 'デスクトップ版ではアイコンは切り替わりません。'
                        '切り替えは Android / iOS・TV 版で行えます。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    AppIconChoice choice,
  ) async {
    final applied = await ref.read(appIconChoiceProvider.notifier).set(choice);
    if (!context.mounted) return;
    // On an unsupported platform "not applied" is the expected
    // outcome (see the footer's note), not an error to report.
    if (ref.read(appIconSwitcherProvider).isSupported && !applied) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('アイコンを変更できませんでした')));
    }
  }
}
