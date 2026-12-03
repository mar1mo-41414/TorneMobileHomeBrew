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
    name: 'ニコニコ実況オーバーレイ',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '視聴・再生中の映像にニコニコ実況のコメントを重ねて表示します。'
        'コメントは NX-Jikkyo (ニコニコ実況の互換ミラー) から取得し、'
        '録画再生では過去ログを再生位置に同期させます。'
        '初期状態はオフで、設定または再生画面から有効にできます。'
        '取り込みにあたり、同期オフセットを設定として永続化する形に変え、'
        'Live の遅延補正には本家の再生バッファ設定を加算するようにしました。',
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
