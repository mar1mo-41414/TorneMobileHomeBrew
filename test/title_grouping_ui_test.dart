/// Series folder rows in the recorded titles list (fork
/// import): with grouping on, same-series recordings fold into
/// one folder row that expands inline; with grouping off, the
/// list is the flat rows it always was.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/titles_screen.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

final _titles = [
  RecordedTitle(
    id: '1',
    title: 'アニメ #1',
    scheduledStart: DateTime.parse('2026-11-02T09:00:00+09:00'),
  ),
  RecordedTitle(
    id: '2',
    title: 'アニメ #2',
    scheduledStart: DateTime.parse('2026-11-09T09:00:00+09:00'),
  ),
  const RecordedTitle(id: '3', title: '単独の映画'),
];

class _StaticTitlesNotifier extends TitlesNotifier {
  _StaticTitlesNotifier(super.reg);

  @override
  Stream<TitleListProgress> build() =>
      Stream.value(TitleListProgress(_titles, complete: true));
}

Future<void> _pumpTitles(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        registrationStoreProvider.overrideWithValue(
          InMemoryRegistrationStore(const [_reg]),
        ),
        titlesProvider.overrideWith2((reg) => _StaticTitlesNotifier(reg)),
        titleCountsProvider.overrideWith(
          (ref, reg) async => const TitleCounts(3, 3000),
        ),
        channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
        titleThumbnailProvider.overrideWith((ref, key) async => null),
        credentialSummaryProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: TitlesScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('grouping on folds the series into one folder row', (
    tester,
  ) async {
    await _pumpTitles(tester);
    // The folder header shows; the episodes do not (collapsed).
    expect(find.text('アニメ'), findsOneWidget);
    expect(find.text('全 2 本'), findsOneWidget);
    expect(find.text('アニメ #1'), findsNothing);
    expect(find.text('単独の映画'), findsOneWidget);

    // Expanding shows the episodes inline.
    await tester.tap(find.text('アニメ'));
    await tester.pumpAndSettle();
    expect(find.text('アニメ #1'), findsOneWidget);
    expect(find.text('アニメ #2'), findsOneWidget);
  });

  testWidgets('grouping off shows the flat list', (tester) async {
    await _pumpTitles(tester);
    await tester.tap(find.text('シリーズでまとめる'));
    await tester.pumpAndSettle();
    expect(find.text('アニメ'), findsNothing);
    expect(find.text('アニメ #1'), findsOneWidget);
    expect(find.text('アニメ #2'), findsOneWidget);
    expect(find.text('単独の映画'), findsOneWidget);
  });
}
