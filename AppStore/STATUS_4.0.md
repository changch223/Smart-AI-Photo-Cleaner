# 4.0 の進み具合（2026-12-24）

## 済み
- 実装（対戦、答え合わせ、結果カード、ベストアルバム、見本つき初回画面、5 言語）
- 単体テスト 44 件と、初回起動から削除・アルバムまでの通しテスト（iPhone 17 Pro Max、iPhone SE）が通過
- ASC: バージョン 4.0 の文面、サブタイトル、審査メモ、スクリーンショット（6.3 インチ、4 言語 × 6 枚）を保存済み。リリース方法は「承認後に自動」

## 残り
1. Xcode に Apple ID でサインイン（Settings… → Accounts）。未サインインだと `exportArchive No Accounts` で失敗する
2. Release をアーカイブし、`-exportArchive`（method: app-store-connect、destination: upload）でアップロード
3. ASC でビルド 4.0 (1) を選び、審査へ提出

## 撮り直すとき
- 画面: `-storeShots YES -uiRoute pack -packAuto <n>`、`-uiRoute album`、`-uiRoute completion`
- 通しテストの前に写真の権限をリセット: `xcrun simctl privacy <UDID> reset photos CHIA.Free-Photo-CleanUp-APP`
