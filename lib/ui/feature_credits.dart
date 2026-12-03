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
    name: 'アプリアイコン (ナスカ)',
    source: 'nullpon19 の作画',
    note:
        'ホーム画面に表示されるアプリアイコンです。'
        '既定の 3D レンダリング版のほか、イラスト版と、'
        'それ以前のアイコンを設定画面から選べます。',
  ),
  FeatureCredit(
    name: '予約済み番組の表示スタイル選択',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '番組表で予約済みの番組につける印を、赤塗り / 赤枠 / 赤枠 + ドットから'
        '選べるようにしました。設定 → 番組表の「予約済み番組の表示」から変更できます。'
        '既定は従来どおりの赤枠です。',
  ),
  FeatureCredit(
    name: '放送マークのミニバッジ',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '番組タイトルに含まれる放送マーク ([字] [二] [再] など) を小さなバッジに'
        '分離して表示し、[新] [終] [初] はタイトル先頭の色付きチップにしました。'
        '番組表・番組検索・録画済み一覧と詳細・TV 視聴の詳細で表示します。',
  ),
  FeatureCredit(
    name: '録画済みクイックメニューと一括削除',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '録画済み一覧の長押し (右クリック) でクイックメニューを開き、'
        '削除・保護の切り替えに加えて、複数のタイトルを選んで'
        'まとめて削除できます。保護中・録画中のタイトルは'
        '一括削除の対象外で、確認ダイアログは対象のタイトルを'
        '名前で明示します。',
  ),
  FeatureCredit(
    name: 'アンテナ受信レベル確認と視聴開始失敗時の自動診断',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '設定の「アンテナ受信レベル」で物理チャンネルごとの受信レベルと '
        'BER を測定できます。また TV 視聴の開始に失敗したときは、'
        '到達性・B-CAS・チューナーの競合を確認し、必要に応じて'
        'そのチャンネルの受信レベルを測って原因の見当を表示します。',
  ),
  FeatureCredit(
    name: '全チャンネルミニ番組表',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        'TV 視聴中にツールバーのボタン (または G キー) で、全チャンネルの'
        '「今」と「次」の番組を一覧表示します。番組を選ぶと番組表と'
        '同じ詳細カードが開き、予約や、そのチャンネルへの切り替えが'
        'できます。',
  ),
  FeatureCredit(
    name: '番組表のピンチ拡縮',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        '番組表をピンチ (トラックパッドのピンチ含む) で拡縮できます。'
        '拡縮は指の下の番組がその場に留まるようにスクロール位置を'
        '合わせ直します。ドラッグでの移動は従来どおり両方向に'
        '自由に動きます。',
  ),
  FeatureCredit(
    name: '起動高速化と開始画面設定',
    source: 'nullpon19 のフォーク (TorneMobileHomeBrew フォーク) から取り込み',
    note:
        'タブの画面を初めて開いたときにだけ作るようにして、起動時に'
        '全画面を組み立てるコストをなくしました。設定の「起動時に'
        '開く画面」で、次回起動に最初に開くタブを選べます。',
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
