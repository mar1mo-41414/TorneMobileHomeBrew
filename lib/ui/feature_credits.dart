/// Feature credits (plan 166): features adopted from outside
/// implementations, listed in the settings screen next to the
/// version label. Each entry names the feature, where it came
/// from, and what was changed on the way in. New adoptions are
/// appended to [featureCredits]; the settings tile and this
/// screen render whatever the list holds.
library;

import 'package:material_ui/material_ui.dart';

/// One adopted feature and its provenance.
class FeatureCredit {
  const FeatureCredit({
    required this.name,
    required this.source,
    required this.note,
  });

  /// The feature's name as shown to the viewer.
  final String name;

  /// Where the implementation came from.
  final String source;

  /// What the feature is and what changed during adoption.
  final String note;
}

/// All features adopted from outside implementations, in
/// adoption order.
const List<FeatureCredit> featureCredits = [
  FeatureCredit(
    name: 'ナスカ (ホーム画面のアシスタント)',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        'ホーム画面の隅に現れるアシスタント。状態に合わせたセリフを話します。'
        '取り込みにあたり、セリフの語尾を設定で自由に変更できるようにしました'
        '(語尾の設定は、ナスカを出現させると設定画面に現れます)。',
  ),
  FeatureCredit(
    name: '再生イベントログ (常時記録のリングログ)',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '再生の開始・完了・中断・再接続などの節目を、直近400件・64KB の'
        'リング形式で常時記録します。デバッグモードがオフでも残るため、'
        '不具合の報告時に再生の経緯を一緒に送れます。保存先は診断ログと'
        '同じフォルダで、共有や書き出しの経路も診断ログと共通です。',
  ),
  FeatureCredit(
    name: '録画失敗の確認済み (非表示) 管理',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        'ホーム画面の録画失敗の一覧で、確認済みの失敗を1件ずつ、または'
        'まとめて非表示にできます。nasne 本体の失敗履歴は読み取り専用で'
        '消去できないため、非表示はこのアプリ内の表示だけの扱いです'
        '(失敗の記録そのものはどこにも消えません)。',
  ),
  FeatureCredit(
    name: 'シリーズのフォルダ表示と次の話の自動再生',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '録画一覧で、同じシリーズの録画を1つのフォルダにまとめて表示します'
        '(一覧の「シリーズでまとめる」で切り替え)。再生が終わると、'
        '同じシリーズの次の話を続けて再生します (設定の「次の話を自動再生」)。'
        '再放送は再放送同士で数え、本放送の続きには数えません。',
  ),
  FeatureCredit(
    name: '追っかけ再生 (録画タイムシフト)',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '録画中の番組を、録画の先頭から再生できます。書き込みに追いつくと'
        '少し待って続きから再開し、録画が終わるとそのまま最後まで再生します。'
        '続く時間帯の番組が同じチャンネルで録画中なら、そちらへ続けて移ります。'
        '追っかけ中は速度変更とシークはできず、視聴位置の記録も行いません。',
  ),
];

/// The full list of adopted features, opened from the
/// settings screen.
class FeatureCreditsScreen extends StatelessWidget {
  const FeatureCreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('取り込み元の機能')),
      body: ListView(
        children: [
          for (final credit in featureCredits)
            ListTile(
              title: Text(credit.name),
              subtitle: Text('${credit.source}\n${credit.note}'),
              isThreeLine: true,
            ),
        ],
      ),
    );
  }
}
