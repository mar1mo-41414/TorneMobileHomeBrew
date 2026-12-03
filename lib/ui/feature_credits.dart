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
    name: 'Live タイムシフトと追いつき再生',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        'TV 視聴中に一時停止しても、その間も裏で受信をため続け、'
        '再開すると遅れ分を少し速い速度で再生して生放送に追いつきます。'
        'ためられる長さは設定の「再生バッファ」と連動します。'
        'フォークの実装はプレイヤーのキャッシュを使う方式でしたが、'
        '本家ではプロキシ側にためる方式に合わせて作り直しました。',
  ),
  FeatureCredit(
    name: 'Live フリーズ時の自動再同期',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) mod.12 の知見を取り込み',
    note:
        'TV 視聴中に映像が止まったまま再生位置が12秒間進まないと、'
        'セッションを作り直して生放送の先端から自動で再開します。'
        '繰り返し失敗する場合は自動再開を止め、中断の案内を表示します。',
  ),
  FeatureCredit(
    name: 'Tailscale 連携',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        'Tailscale 経由で nasne につなぐ環境向けの起動時ガードです。'
        'VPN が上がる前に通信を始めると発見や接続が長く固まるため、'
        'nasne の応答が確認できるまで画面を待たせ、必要なら Tailscale の'
        '自動接続や起動を案内します。接続が回復したら、古い接続を捨てて'
        '情報を取り直します。設定画面から Tailscale アプリを開くこともできます。',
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
