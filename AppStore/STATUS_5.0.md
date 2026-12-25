# 5.0 の進み具合（2026-12-25）

ブランチ `feature/5.0`、バージョン 5.0（ビルド 6）。まだ提出もアップロードもしていない。

## 入れたもの
- ウィジェット（ホーム画面 小・中、ロック画面 2 種、ベストアルバム 小・大）。写真の表示は設定でオンにしたときだけ
- 曜日と時刻を選べるお知らせ。4.0 で月 1 回をオンにしていた人は、変えるまで月 1 回のまま
- 端末に本体がある写真を優先するパック
- 月の決勝戦（今月の 1 枚）、年間カレンダー、友だちに聞く「どっち？」
- 好みの学習（端末内だけ。20〜80%。20 組以上で元の判定より当たらなければ自動で戻す）
- 着せ替え 3 種（買い切り 1 商品）
- 利用状況の計測（送り先の ID が空の間は、画面にも出さず何も送らない）

## 提出の前に、持ち主の判断・操作が必要なもの
1. **着せ替えの課金商品**: App Store Connect で非消耗型 `CHIA.FreePhotoCleanUp.themes` を作る。値段は未定
2. **App Group とウィジェットの ID**: `group.CHIA.Free-Photo-CleanUp-APP` と `CHIA.Free-Photo-CleanUp-APP.BestOneWidget`。
   Xcode の自動署名でアーカイブすると、開発者アカウントに登録される
3. **計測を使う場合だけ**: TelemetryDeck のアカウントを作り、`Free-Photo-CleanUp-APP-Info.plist` の
   `TelemetryDeckAppID` と `TelemetryDeckNamespace` に入れる。同時に次の 3 つも必要
   - `PrivacyInfo.xcprivacy` に「製品の操作」「デバイス ID」（追跡なし・個人と結び付けない・分析目的）を追加
   - App Store Connect のプライバシー回答を同じ内容に更新
   - 公開中のプライバシーポリシーに計測の説明を追加（いまは「データを受け取るサーバーはない」と書いてある）
4. **プライバシーポリシーの公開**: `AppStore/site/privacy.html` を直した（通知、購入、端末内の保存）。発効日を入れて公開する
5. 新しい画面のストア画像と説明文

## 提出前に実機で確認すること
- 課金 2 種の購入・復元（Sandbox / TestFlight）、iCloud にだけある写真、実機のホーム画面とロック画面のウィジェット、通知が届いて押すとパックが開くこと

## テスト
- 単体テスト: `Free Photo CleanUp APPTests`
- 画面: `GameFlowUITests`（初回起動から削除まで）、`FiveFlowUITests`（5.0 の画面。最後の 1 件は日本語のシミュレータ用）
- 確認用の起動引数: `-seedAlbum YES`（アルバムを見本で置き換える）、`-uiRoute final|calendar|themes|taste|widgets`
