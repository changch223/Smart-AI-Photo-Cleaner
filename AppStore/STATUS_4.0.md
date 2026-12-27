# 4.0 の進み具合（2026-12-24）

## 提出済み（2026-12-24 23:26 ごろ）
- バージョン 4.0（ビルド 5）と課金 Remove Ads（¥300 / $1.99）を一緒に審査へ提出。承認後に自動公開
- 単体テスト 50 件と、初回起動から削除・アルバムまでの通しテスト（iPhone SE）が通過。17 Pro Max はビルド 2 で通過

## まだ確認していないこと
- 課金の購入操作（Sandbox）、iCloud にだけある写真

## 期限
- 年齢制限の追加質問への回答: 2027-01-15
- 中国本土での配信: セキュリティアセスメントと AIGC の申告: 2027-01-31
- 2027 年 4 月以降のアップロードは iOS 27 SDK（Xcode 27）が必要

## 撮り直すとき
- 画面: `-storeShots YES -uiRoute pack -packAuto <n>`、`-uiRoute album`、`-uiRoute completion`
- 通しテストの前に写真の権限をリセット: `xcrun simctl privacy <UDID> reset photos CHIA.Free-Photo-CleanUp-APP`
