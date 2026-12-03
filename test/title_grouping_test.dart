/// Series grouping and next-episode resolution (fork import):
/// the grouping rules adopted from the fork, exercised on the
/// cases its own tests pinned down.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/models/title.dart';
import 'package:tmhb/ui/title_list_filter.dart';

RecordedTitle _t(
  String id,
  String title, {
  String? start,
  bool newFlag = false,
  bool protectFlag = false,
  bool withRes = true,
}) {
  return RecordedTitle(
    id: id,
    title: title,
    scheduledStart: start == null ? null : DateTime.parse(start),
    newFlag: newFlag,
    protectFlag: protectFlag,
    res: withRes
        ? [TitleRes(url: 'http://unit/$id', protocolInfo: '')]
        : const [],
  );
}

List<TitleGroup> _groups(List<RecordedTitle> titles) =>
    groupRecordedTitles(titles, sort: TitleSortOrder.recordedNewest);

TitleGroup _folder(List<TitleGroup> groups, String label) =>
    groups.singleWhere((g) => g.isFolder && g.label == label);

void main() {
  group('extractSeriesBaseTitle', () {
    test('strips ARIB tags and episode markers', () {
      expect(
        extractSeriesBaseTitle('[新]わんだふるぷりきゅあ! #36 「おもいで」[デ][字]'),
        'わんだふるぷりきゅあ!',
      );
      expect(extractSeriesBaseTitle('ドラマ 第十二話 決戦'), 'ドラマ');
      expect(extractSeriesBaseTitle('番組 Vol.3 収録'), '番組');
    });

    test('a leading number stays part of the base', () {
      expect(extractSeriesBaseTitle('296ももクロ団 #7'), '296ももクロ団');
    });
  });

  group('groupRecordedTitles', () {
    test('folds episodes marked with #N into one folder', () {
      final groups = _groups([
        _t('1', '[新]わんだふるぷりきゅあ! #36 「おもいで」[デ][字]',
            start: '2026-11-02T09:00:00+09:00'),
        _t('2', '[新]わんだふるぷりきゅあ! #37 「つぎ」[デ][字]',
            start: '2026-11-09T09:00:00+09:00'),
      ]);
      final folder = _folder(groups, 'わんだふるぷりきゅあ!');
      expect(folder.titles.map((t) => t.id), ['2', '1']);
    });

    test('merges numbered installments by the digit transition', () {
      final groups = _groups([
        _t('1', '爆上戦隊ブンブンジャー バクアゲ36', protectFlag: true),
        _t('2', '爆上戦隊ブンブンジャー バクアゲ37', protectFlag: true),
        _t('3', '爆上戦隊ブンブンジャー バクアゲ38', protectFlag: true),
      ]);
      final folder = _folder(groups, '爆上戦隊ブンブンジャー バクアゲ');
      expect(folder.titles, hasLength(3));
      expect(folder.allProtected, isTrue);
    });

    test('merges same-prefix sports fixtures', () {
      final groups = _groups([
        _t('1', '明治安田J2リーグ 秋田×山形'),
        _t('2', '明治安田J2リーグ 秋田×仙台'),
      ]);
      expect(_folder(groups, '明治安田J2リーグ').titles, hasLength(2));
    });

    test('folds a plain title with its special edition', () {
      final groups = _groups([
        _t('1', 'ヨルタモリ'),
        _t('2', 'ヨルタモリ 特別編[字]'),
      ]);
      expect(_folder(groups, 'ヨルタモリ').titles, hasLength(2));
    });

    test('leaves unrelated titles as singletons', () {
      final groups = _groups([
        _t('1', '296ももクロ団 #7'),
        _t('2', '298ももクロ式見学ガイド もも見!! #20'),
        _t('3', '録画タイトルA'),
        _t('4', '録画タイトルB'),
        _t('5', '081モヤモヤさまぁ〜ず2'),
      ]);
      expect(groups.where((g) => g.isFolder), isEmpty);
      expect(groups, hasLength(5));
    });
  });

  group('extractEpisodeNumber', () {
    test('reads the common marker forms', () {
      expect(extractEpisodeNumber('番組 #36'), 36);
      expect(extractEpisodeNumber('番組 第12話'), 12);
      expect(extractEpisodeNumber('番組 第十二話'), 12);
      expect(extractEpisodeNumber('番組 Vol.3'), 3);
      expect(extractEpisodeNumber('番組 (5)'), 5);
    });

    test('ignores years and dates', () {
      expect(extractEpisodeNumber('特集 (2026)'), isNull);
      expect(extractEpisodeNumber('12月3日の番組'), isNull);
    });
  });

  group('resolveNextEpisodeInSeries', () {
    final ep36 = _t('36', 'アニメ #36', start: '2026-11-02T09:00:00+09:00');
    final ep37 = _t('37', 'アニメ #37', start: '2026-11-09T09:00:00+09:00');
    final ep38 = _t('38', 'アニメ #38', start: '2026-11-16T09:00:00+09:00');

    test('advances to the smallest greater episode number', () {
      expect(
        resolveNextEpisodeInSeries(
          current: ep36,
          groupTitles: [ep38, ep36, ep37],
        )?.id,
        '37',
      );
      expect(
        resolveNextEpisodeInSeries(
          current: ep38,
          groupTitles: [ep36, ep37, ep38],
        ),
        isNull,
      );
    });

    test('skips a duplicate recording of the same episode', () {
      final ep37dup = _t(
        '37b',
        'アニメ #37',
        start: '2026-11-10T09:00:00+09:00',
      );
      expect(
        resolveNextEpisodeInSeries(
          current: ep37,
          groupTitles: [ep36, ep37, ep37dup, ep38],
        )?.id,
        '38',
      );
    });

    test('rebroadcasts stay in their own lane', () {
      final re37 = _t('r37', 'アニメ[再] #37', start: '2026-11-09T15:00:00+09:00');
      final re38 = _t('r38', 'アニメ[再] #38', start: '2026-11-16T15:00:00+09:00');
      expect(
        resolveNextEpisodeInSeries(
          current: re37,
          groupTitles: [ep36, ep37, ep38, re37, re38],
        )?.id,
        'r38',
      );
      // The regular lane does not fall into the rebroadcasts.
      expect(
        resolveNextEpisodeInSeries(
          current: ep37,
          groupTitles: [ep36, ep37, re37, re38],
        ),
        isNull,
      );
    });

    test('falls back to chronological order without numbers', () {
      final a = _t('a', 'バラエティ', start: '2026-11-02T09:00:00+09:00');
      final b = _t('b', 'バラエティ', start: '2026-11-09T09:00:00+09:00');
      expect(
        resolveNextEpisodeInSeries(current: a, groupTitles: [b, a])?.id,
        'b',
      );
    });

    test('a title without a playable res is not a candidate', () {
      final noRes = _t(
        '38x',
        'アニメ #38',
        start: '2026-11-16T09:00:00+09:00',
        withRes: false,
      );
      expect(
        resolveNextEpisodeInSeries(
          current: ep37,
          groupTitles: [ep36, ep37, noRes],
        ),
        isNull,
      );
    });
  });
}
