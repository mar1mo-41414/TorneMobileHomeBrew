/// The app shell (plan 5.6 / 12.7): six destinations — home /
/// status, live viewing (plan 39), schedules, recorded titles,
/// programme guide, settings — with the navigation form switching
/// by width: a bottom navigation bar on phones, a side rail on
/// tablets and wider layouts.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/state.dart';
import '../app/variant.dart';
import 'epg_screen.dart';
import 'home_screen.dart';
import 'live_screen.dart';
import 'schedules_screen.dart';
import 'settings_screen.dart';
import 'tailscale_guard.dart';
import 'titles_screen.dart';

/// Width at or above which the shell uses a navigation rail.
const double railBreakpoint = 720;

/// Minimum top clearance guaranteed in the rail (wide) layout, in
/// logical pixels. Some environments (LiveContainer on iPad, observed
/// 2026-11-17) report a top safe-area inset smaller than the status
/// bar actually drawn over the app, which left the rail and the
/// screens' app bars flush with the top edge of the screen. The
/// screens' app bars already consume the reported inset, so the shell
/// only tops up the shortfall below this floor; where the inset is
/// reported correctly nothing is added. The phone (bottom bar) layout
/// is unaffected.
const double wideLayoutMinTopInset = 24;

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  static const _destinations = [
    (icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'ホーム'),
    (icon: Icons.live_tv_outlined, selectedIcon: Icons.live_tv, label: 'TV視聴'),
    (
      icon: Icons.event_note_outlined,
      selectedIcon: Icons.event_note,
      label: '予約',
    ),
    (
      icon: Icons.video_library_outlined,
      selectedIcon: Icons.video_library,
      label: '録画済み',
    ),
    (
      icon: Icons.view_week_outlined,
      selectedIcon: Icons.view_week,
      label: '番組表',
    ),
    (icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: '設定'),
  ];

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _destinations = AppShell._destinations;

  /// The Nasuka Easter egg (plan 166): reselecting the Home
  /// tab this many times within the window summons (or
  /// dismisses) the Home assistant.
  static const int _assistantTapThreshold = 5;
  static const Duration _assistantTapWindow = Duration(milliseconds: 2500);

  int _homeTapCount = 0;
  Timer? _homeTapResetTimer;

  /// Tabs mounted so far (startup speedup, adopted from
  /// nullpon19's fork): a tab's screen is built on its
  /// first visit and kept afterwards, instead of all six
  /// at launch. The unvisited tabs cost the launch
  /// nothing — several screens start fetches and timers
  /// the moment they mount, and paying that for screens
  /// the viewer may never open was pure startup cost.
  /// Once mounted a screen stays in the stack, so
  /// returning to a tab keeps its state exactly as the
  /// all-mounted stack did.
  final Set<int> _mountedTabs = {AppTabs.home};

  /// Whether the viewer has picked a tab themselves this
  /// launch: the start tab (state.dart) applies only
  /// until they do.
  bool _tabChosenByViewer = false;

  /// The start tab as last applied, so a later settings
  /// change does not re-apply mid-session.
  int? _appliedStartTab;

  @override
  void dispose() {
    _homeTapResetTimer?.cancel();
    super.dispose();
  }

  void _recordHomeReselectTap() {
    _homeTapResetTimer?.cancel();
    _homeTapCount++;
    if (_homeTapCount >= _assistantTapThreshold) {
      _homeTapCount = 0;
      _homeTapResetTimer = null;
      final isTv = ref.read(appVariantProvider).isTv;
      unawaited(
        ref
            .read(homeAssistantProvider.notifier)
            .toggleFromEasterEgg(autoDismissDialog: isTv),
      );
      return;
    }
    _homeTapResetTimer = Timer(_assistantTapWindow, () {
      _homeTapCount = 0;
      _homeTapResetTimer = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(tabIndexProvider);
    // The start tab (state.dart): once its stored value
    // has been read, and until the viewer picks a tab
    // themselves, the shell opens on it. Applied once per
    // launch, after the frame, so the switch lands on a
    // built shell.
    final startTab = ref.watch(startTabProvider);
    if (startTab.restored &&
        !_tabChosenByViewer &&
        _appliedStartTab != startTab.tab) {
      _appliedStartTab = startTab.tab;
      final target = startTab.tab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _tabChosenByViewer) return;
        setState(() => _mountedTabs.add(target));
        ref.read(tabIndexProvider.notifier).select(target);
      });
    }
    const allScreens = [
      HomeScreen(),
      LiveScreen(),
      SchedulesScreen(),
      TitlesScreen(),
      EpgScreen(),
      SettingsScreen(),
    ];
    final screens = [
      for (var i = 0; i < allScreens.length; i++)
        if (_mountedTabs.contains(i) || i == tab)
          allScreens[i]
        else
          const SizedBox.shrink(),
    ];
    void select(int index) {
      // A tap on the already-selected Home destination is a
      // reselection: it counts toward the Easter egg instead
      // of being a plain (no-op) tab switch.
      if (index == AppTabs.home && tab == AppTabs.home) {
        _recordHomeReselectTap();
      }
      _tabChosenByViewer = true;
      setState(() => _mountedTabs.add(index));
      ref.read(tabIndexProvider.notifier).select(index);
    }

    // The Tailscale startup gate (plan 175) wraps the shell:
    // where it applies it holds the screens until a unit
    // reached over the tailnet answers; everywhere else it is
    // a pass-through.
    return TailscaleGuard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final body = IndexedStack(index: tab, children: screens);
          if (constraints.maxWidth >= railBreakpoint) {
            final reportedTopInset = MediaQuery.paddingOf(context).top;
            final extraTop = wideLayoutMinTopInset > reportedTopInset
                ? wideLayoutMinTopInset - reportedTopInset
                : 0.0;
            return Scaffold(
              body: Padding(
                padding: EdgeInsets.only(top: extraTop),
                child: Row(
                  children: [
                    NavigationRail(
                      selectedIndex: tab,
                      onDestinationSelected: select,
                      labelType: NavigationRailLabelType.all,
                      destinations: [
                        for (final d in _destinations)
                          NavigationRailDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selectedIcon),
                            label: Text(d.label),
                          ),
                      ],
                    ),
                    const VerticalDivider(thickness: 1, width: 1),
                    Expanded(child: body),
                  ],
                ),
              ),
            );
          }
          return Scaffold(
            body: body,
            bottomNavigationBar: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: select,
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: d.label,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
