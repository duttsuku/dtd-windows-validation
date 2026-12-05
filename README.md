# DTD Windows 公開検証レーン

Windows上でデュッツクダンス（DTD）をビルドして動作を確認する、公開用の暫定検証構成です。一般配布版ではありません。

GitHub Actionsの「Build and smoke-test public DTD」を手動実行できます。標準 Windows ランナーで、固定した公開のMikuDanceStudioソースにDTDの差分を適用し、自作素材を使ったアプリのビルドと、自作モデルの表示を検証します。実行ファイル・原版配布物・テスト画像や生データを公開成果物として出力しません。

依存先のコードは[MikuDanceStudio v10.19の固定コミット](https://github.com/jstzwj/MikuDanceStudio/tree/1e07d1c3ea61921c5a6c3d928fb9bdee4563955b)。[MITの原文](LICENSE-MDS)を保持しています。ビルド時、依存先のGit作業コピーから原版描画・UI素材を除いたうえで、自作のUI・トゥーン・暫定シェーダーだけを埋め込みます。元のMMDに含まれる素材の再配布許可を示すものではありません。

これは描画互換の最終版ではありません。残りのウィンドウ素材の置換と実Windowsの確認が必要です。CPU計測用の自作サンプルと集計テストも含みますが、それだけでDTD本体の原因を特定したとは扱いません。
