/// Home / status screen (plan 5.6 item 1): a summary of the selected
/// nasne — device information, HDD usage, live status (now/next
/// programmes and CA/EMM messages), recording failures, network and
/// B-CAS information. Each section fetches independently and offers
/// its own retry; the app bar refresh reloads everything.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'format.dart';
import 'home_assistant_overlay.dart';
import 'initial_setup_screen.dart';
import 'tv_focus.dart';
import 'widgets.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Whether the status list is scrolled to its bottom; the
  /// Nasuka overlay (plan 166) lifts itself out of the way of
  /// the last sections while it is.
  final ValueNotifier<bool> _nearBottom = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _nearBottom.dispose();
    super.dispose();
  }

  void _updateNearBottom(bool nearBottom) {
    if (_nearBottom.value != nearBottom) {
      _nearBottom.value = nearBottom;
    }
  }

  @override
  Widget build(BuildContext context) {
    final registrations = ref.watch(registrationsProvider);
    final selected = ref.watch(selectedRegistrationProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('torne mobile HB'),
        actions: [
          if (selected != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '更新',
              onPressed: () => invalidateDeviceData(ref, selected),
            ),
        ],
      ),
      body: Stack(
        children: [
          registrations.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: '登録情報の読み込みに失敗しました。',
              onRetry: () => ref.read(registrationsProvider.notifier).reload(),
            ),
            data: (_) {
              if (selected == null) {
                return NoDeviceView(
                  onRegister: () => ref
                      .read(tabIndexProvider.notifier)
                      .select(AppTabs.settings),
                );
              }
              return _StatusList(
                reg: selected,
                onNearBottomChanged: _updateNearBottom,
              );
            },
          ),
          HomeAssistantOverlay(
            reg: selected,
            avoidBottomListenable: _nearBottom,
          ),
        ],
      ),
    );
  }
}

class _StatusList extends ConsumerStatefulWidget {
  const _StatusList({required this.reg, this.onNearBottomChanged});

  final RegisteredNasne reg;
  final ValueChanged<bool>? onNearBottomChanged;

  @override
  ConsumerState<_StatusList> createState() => _StatusListState();
}

class _StatusListState extends ConsumerState<_StatusList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_notifyNearBottom);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifyNearBottom();
    });
  }

  @override
  void didUpdateWidget(covariant _StatusList oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifyNearBottom();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_notifyNearBottom);
    _scrollController.dispose();
    super.dispose();
  }

  void _notifyNearBottom() {
    final cb = widget.onNearBottomChanged;
    if (cb == null || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final nearBottom =
        pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 32.0;
    cb(nearBottom);
  }

  @override
  Widget build(BuildContext context) {
    final reg = widget.reg;
    return RefreshIndicator(
      onRefresh: () async => invalidateDeviceData(ref, reg),
      child: ListView(
        scrollCacheExtent: tvScrollCacheExtent(context),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // TV: the status list is display-only content; its
          // first and last sections hold focus (TvFocusAnchor)
          // so D-pad traversal can scroll through the whole
          // list (plan 123).
          TvFocusAnchor(child: _DeviceSection(reg: reg)),
          _HddSection(reg: reg),
          _LiveSection(reg: reg),
          _RecNgSection(reg: reg),
          _NetworkSection(reg: reg),
          TvFocusAnchor(child: _BcasSection(reg: reg)),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _DeviceSection extends ConsumerWidget {
  const _DeviceSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(deviceInfoProvider(reg));
    final displayNames = ref.watch(nasneDisplayNamesProvider);
    final displayName = resolveNasneDisplayName(reg, displayNames);
    return SectionCard(
      title: '本体情報',
      icon: Icons.router_outlined,
      child: asyncSection(
        info,
        (d) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldRow(label: '名称', value: displayName),
            if (displayName != d.name) FieldRow(label: '機器名', value: d.name),
            FieldRow(
              label: 'ソフトウェア',
              value: softwareVersionLabel(d.softwareVersion),
            ),
            if (d.currDate != null) FieldRow(label: '本体時刻', value: d.currDate!),
            if (d.pref != null || d.areaIdentifierCode != null)
              FieldRow(
                label: '地域',
                value: areaLabel(d.areaIdentifierCode, d.pref),
              ),
            FieldRow(label: 'アドレス', value: reg.host),
            if (d.updateExists == true)
              const FieldRow(label: '更新', value: 'ソフトウェア更新があります'),
            // Initial setup (plan 230): an unfinished unit
            // gets the prominent banner; a finished one
            // keeps a quiet re-scan entry beside the area
            // it would change.
            if (d.finishSetup == false)
              InitialSetupBanner(
                reg: reg,
                padding: const EdgeInsets.only(top: 12),
              )
            else if (d.finishSetup == true)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => InitialSetupScreen(reg: reg),
                    ),
                  ),
                  icon: const Icon(Icons.settings_input_antenna_outlined),
                  label: const Text('地域変更・チャンネル再スキャン'),
                ),
              ),
          ],
        ),
        onRetry: () => ref.invalidate(deviceInfoProvider(reg)),
      ),
    );
  }
}

class _HddSection extends ConsumerWidget {
  const _HddSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hdds = ref.watch(hddDetailsProvider(reg));
    return SectionCard(
      title: 'HDD',
      icon: Icons.storage_outlined,
      child: asyncSection(
        hdds,
        (list) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final detail in list) _HddTile(detail: detail),
            if (list.isEmpty) const Text('HDD が見つかりません'),
          ],
        ),
        onRetry: () => ref.invalidate(hddDetailsProvider(reg)),
      ),
    );
  }
}

class _HddTile extends StatelessWidget {
  const _HddTile({required this.detail});

  final HddDetail detail;

  @override
  Widget build(BuildContext context) {
    final entry = detail.entry;
    final info = detail.info;
    // Drives are told apart by id (id 0 is internal): the list
    // response's internalFlag is inverted from its name, so
    // HddEntry.internal must not drive this label (plan 89.8/116).
    final label = entry.id == 0 ? '内蔵 HDD' : '外付け HDD';
    // An external entry that is not mounted or not registered is
    // shown as not connected, like the official UI, instead of
    // as a detail fetch failure (plan 116).
    if (entry.id != 0 && (!entry.mounted || !entry.registered)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Text('外付け HDD (未接続)'),
      );
    }
    if (info == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text('$label (詳細を取得できませんでした)'),
      );
    }
    final ratio = info.totalBytes > 0 ? info.usedBytes / info.totalBytes : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.name.isEmpty ? label : '$label: ${info.name}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: ratio.clamp(0.0, 1.0)),
          const SizedBox(height: 6),
          Text(
            '空き ${formatBytes(info.freeBytes)} / 全体 ${formatBytes(info.totalBytes)}'
            ' (使用 ${formatBytes(info.usedBytes)})',
          ),
        ],
      ),
    );
  }
}

class _LiveSection extends ConsumerWidget {
  const _LiveSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveStatusProvider(reg));
    return SectionCard(
      title: 'ライブ状態',
      icon: Icons.live_tv_outlined,
      child: asyncSection(live, (status) {
        final eit = status.eitPf;
        final messages = [...status.caMessages, ...status.emmMessages];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (eit.populated) ...[
              if (eit.present != null)
                FieldRow(label: '現在の番組', value: _programText(eit.present!)),
              if (eit.following != null)
                FieldRow(label: '次の番組', value: _programText(eit.following!)),
            ] else
              const Text('現在・次の番組情報は取得できませんでした'),
            const SizedBox(height: 4),
            if (messages.isEmpty)
              const Text('メッセージはありません')
            else
              for (final m in messages)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_outlined, size: 18),
                      const SizedBox(width: 6),
                      Expanded(child: Text(m)),
                    ],
                  ),
                ),
          ],
        );
      }, onRetry: () => ref.invalidate(liveStatusProvider(reg))),
    );
  }

  String _programText(ProgramInfo p) {
    final title = p.title ?? '(番組名なし)';
    if (p.startTime == null) return title;
    return '$title (${formatTimeJst(p.startTime!)})';
  }
}

class _RecNgSection extends ConsumerWidget {
  const _RecNgSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recNg = ref.watch(recNgProvider(reg));
    return SectionCard(
      title: '録画失敗',
      icon: Icons.videocam_off_outlined,
      child: asyncSection(recNg, (items) {
        if (items.isEmpty) {
          return const Text('録画失敗はありません');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '${item.startTime != null ? formatDateTimeJst(item.startTime!) : ''}'
                        ' ${item.title ?? '(タイトルなし)'}',
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'この録画失敗を削除する',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _deleteOne(context, ref, item),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _deleteAll(context, ref, items.length),
                child: const Text('すべて削除する'),
              ),
            ),
          ],
        );
      }, onRetry: () => ref.invalidate(recNgProvider(reg))),
    );
  }

  Future<void> _deleteOne(
    BuildContext context,
    WidgetRef ref,
    RecNgItem item,
  ) async {
    // Deletion erases the unit's own history and cannot be
    // undone (plan 229), so it asks first — the old app-side
    // dismissal needed no dialog because it had an undo.
    final ok = await confirmDialog(
      context,
      title: '録画失敗を削除する',
      message:
          '「${item.title ?? '(タイトルなし)'}」の録画失敗を、'
          'nasne 本体の履歴から削除しますか？\n'
          '(元に戻すことはできません)',
      confirmLabel: '削除する',
    );
    if (!ok) return;
    final diag = ref.read(diagLogProvider);
    try {
      await ref
          .read(deviceServicesProvider(reg))
          .deviceInfo
          .deleteRecNg(item.id);
      diag(DiagCategory.recNgDelete, 'deleted one entry id=${item.id}');
    } catch (e) {
      diag(DiagCategory.recNgDelete, 'delete one failed id=${item.id}: $e');
      if (context.mounted) showSnack(context, '録画失敗の削除に失敗しました');
      return;
    }
    ref.invalidate(recNgProvider(reg));
    if (context.mounted) showSnack(context, '録画失敗を削除しました');
  }

  Future<void> _deleteAll(
    BuildContext context,
    WidgetRef ref,
    int count,
  ) async {
    final ok = await confirmDialog(
      context,
      title: '録画失敗をすべて削除する',
      message:
          '録画失敗 $count 件をすべて、nasne 本体の履歴から削除しますか？\n'
          '(元に戻すことはできません)',
      confirmLabel: 'すべて削除する',
    );
    if (!ok) return;
    final diag = ref.read(diagLogProvider);
    try {
      // The section shows the unit's whole list (no app-side
      // hidden set any more), so "all" is the unit's clear-all
      // (id=0), not a per-entry loop.
      await ref.read(deviceServicesProvider(reg)).deviceInfo.deleteAllRecNg();
      diag(DiagCategory.recNgDelete, 'deleted all entries count=$count');
    } catch (e) {
      diag(DiagCategory.recNgDelete, 'delete all failed count=$count: $e');
      if (context.mounted) showSnack(context, '録画失敗の削除に失敗しました');
      return;
    }
    ref.invalidate(recNgProvider(reg));
    if (context.mounted) showSnack(context, '録画失敗をすべて削除しました');
  }
}

class _NetworkSection extends ConsumerWidget {
  const _NetworkSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final network = ref.watch(networkInfoProvider(reg));
    return SectionCard(
      title: 'ネットワーク',
      icon: Icons.lan_outlined,
      child: asyncSection(
        network,
        (n) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldRow(label: 'IP アドレス', value: n.ipv4Addr),
            if (n.gateway != null) FieldRow(label: 'ゲートウェイ', value: n.gateway!),
            FieldRow(label: 'DHCP', value: n.dhcpEnabled ? '有効' : '無効'),
            FieldRow(label: 'MAC アドレス', value: maskMac(n.macAddr)),
          ],
        ),
        onRetry: () => ref.invalidate(networkInfoProvider(reg)),
      ),
    );
  }
}

class _BcasSection extends ConsumerWidget {
  const _BcasSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bcas = ref.watch(bcasInfoProvider(reg));
    return SectionCard(
      title: 'B-CAS',
      icon: Icons.badge_outlined,
      child: asyncSection(
        bcas,
        (b) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (b.cardId != null)
              FieldRow(label: 'カード ID', value: maskTail(b.cardId!)),
            if (b.status != null) FieldRow(label: '状態', value: b.status!),
            if (b.info != null) FieldRow(label: '情報', value: b.info!),
            if (b.cardId == null && b.status == null && b.info == null)
              const Text('B-CAS 情報を取得できませんでした'),
          ],
        ),
        onRetry: () => ref.invalidate(bcasInfoProvider(reg)),
      ),
    );
  }
}
