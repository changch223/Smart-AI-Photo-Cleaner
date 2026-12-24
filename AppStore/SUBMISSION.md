# バージョン 3.0 App Store 提出ガイド

App Store Connect（以下 ASC）に入力する内容と、提出までの手順をまとめたものです。

## 1. このフォルダの中身

| パス | 内容 |
|---|---|
| `metadata/<言語>/` | ASC に貼り付ける文面（言語ごと） |
| `ASC_INPUT.md` | ASC の入力欄の順に、貼り付ける内容をまとめたシート |
| `screenshots/6.3/<言語>/` | ASC にアップロードするスクリーンショット 6 枚（1206×2622、PNG） |
| `screenshots/6.9/<言語>/` | 同じ画像の 6.9 インチ版（1320×2868、予備） |
| `site/` | 公開済みのサポート／プライバシーポリシーページの原稿 |
| `tools/compose_screenshots.py` | スクリーンショットにキャプションを付けるスクリプト |

言語フォルダと ASC の言語の対応は次のとおりです。

| フォルダ | ASC の言語 |
|---|---|
| `en-US` | 英語（アメリカ） |
| `ja` | 日本語 |
| `zh-Hans` | 中国語（簡体字） |
| `zh-Hant` | 中国語（繁体字） |

ASC に英語しか登録していない場合は、「言語を追加」から残りの 3 言語を追加できます。追加しない言語の国では英語の内容が表示されます。

## 2. URL（公開済み）

| 項目 | URL |
|---|---|
| サポート URL | https://changch223.github.io/Smart-AI-Photo-Cleaner/ |
| プライバシーポリシー URL | https://changch223.github.io/Smart-AI-Photo-Cleaner/privacy.html |
| ユーザプライバシー選択 URL（任意） | https://changch223.github.io/Smart-AI-Photo-Cleaner/privacy.html |
| マーケティング URL（任意） | https://changch223.github.io/Smart-AI-Photo-Cleaner/ |

- ページは GitHub リポジトリの `gh-pages` ブランチから配信しています。内容を直すときは `site/` を編集して `gh-pages` に push します。
- プライバシーポリシー URL は、ASC の「アプリ情報」→「アプリのプライバシー」で設定します（バージョンページではありません）。
- 問い合わせ先は GitHub Issues にしています。メールアドレスを載せたい場合は `site/index.html` と `site/privacy.html` に追記してください。

## 3. バージョンページに入力する内容

各言語について、`metadata/<言語>/` のファイルを次の欄に貼り付けます。

| ASC の欄 | ファイル | 上限 |
|---|---|---|
| プロモーション用テキスト | `promotional_text.txt` | 170 文字 |
| 概要 | `description.txt` | 4,000 文字 |
| このバージョンの最新情報 | `release_notes.txt` | 4,000 文字 |
| キーワード | `keywords.txt` | 100 文字 |
| サポート URL | `support_url.txt` | – |
| マーケティング URL | `marketing_url.txt` | – |

「アプリ情報」側の欄は次のとおりです。

| ASC の欄 | ファイル | 上限 |
|---|---|---|
| 名前 | `name.txt`（現在の名前のままで構いません） | 30 文字 |
| サブタイトル | `subtitle.txt` | 30 文字 |
| プライバシーポリシー URL | `privacy_url.txt` | – |

現在の概要には「Selfies, Portraits のカテゴリ別整理」「数秒でスキャン」という記述がありますが、3.0 にはその機能がないため、新しい概要では削除しています。

## 4. スクリーンショット

- スクリーンショットは 2 つの枠に入れます。どちらも 6 枚を番号順にアップロードします。
  - 6.9 インチの枠：`screenshots/6.9/<言語>/`（1320×2868）。審査では主にこの枠が見られます。古いバージョンの画像が残っていると、ガイドライン 2.3.3 で却下されます。
  - 「Dynamic Island搭載iPhone（中型ディスプレイ）」の枠：`screenshots/6.3/<言語>/`（1206×2622）。この枠に 6.9 インチ版を入れると「サイズが無効」になります。
- 6.5 インチや 5.5 インチの枠に古い画像が残っている場合は、削除してください。空にしておけば、6.9 インチの画像が縮小して使われます。
- 枠は「メディアマネージャですべてのサイズを表示」から開けます。言語ごとに枠が分かれているので、4 言語すべてで確認してください。
- このアプリは iPhone 専用なので、iPad 用は不要です。
- 画面に写っている写真は Unsplash の写真（商用利用可のライセンス）を加工したサンプルで、個人の写真は含みません。
- 「スクリーンショット」カテゴリは、シミュレータでサンプルを用意できなかったため「見つかりませんでした」と表示されています。実機の画面に差し替えたい場合は、実機で撮った画像を `compose_screenshots.py` に渡せば同じ体裁で作れます。

## 5. App 内課金（提出前に必須）

「広告を非表示にする」は、ASC に商品がないと設定画面で「現在ご利用いただけません」と表示されます。この状態で審査に出すと、機能が動かないとして却下される可能性が高いので、先に商品を作ってください。

1. ASC →「収益化」→「App 内課金」→「＋」で作成します。
   - タイプ：非消耗型
   - 製品 ID：`CHIA.FreePhotoCleanUp.removeads`（コードと一致させる必要があります）
   - 参照名：Remove Ads
2. 価格を決めます（例：300 円前後の買い切り）。
3. 表示名と説明を言語ごとに入力します。

| 言語 | 表示名 | 説明 |
|---|---|---|
| 英語 | Remove Ads | Removes all ads from the app. One-time purchase. |
| 日本語 | 広告を非表示にする | アプリ内のすべての広告を非表示にします。買い切りです。 |
| 簡体字 | 移除广告 | 移除应用内的所有广告。一次性购买。 |
| 繁体字 | 移除廣告 | 移除 App 內的所有廣告。一次性購買。 |

4. 審査用スクリーンショットとして、アプリの設定画面（「広告を非表示にする」の行が見える状態）を 1 枚添付します。
5. バージョン 3.0 のページの「App 内課金とサブスクリプション」で、この商品を選択して一緒に提出します。最初の App 内課金は、アプリのバージョンと同時に審査へ出す必要があります。
6. 「契約／税金／口座情報」で有料アプリの契約が有効になっているかを確認してください。無効だと商品を取得できません。

## 6. アプリのプライバシー（栄養ラベル）

2.0 の時点で広告（AdMob）を使っているので、既存の回答が正しければ変更は不要です。念のため、次の内容になっているか確認してください。

- アプリ自体は、写真や個人情報を収集しません（解析は端末内、サーバーなし、アカウントなし）。
- AdMob SDK が収集するデータは申告が必要です。Google の案内に沿うと、おおむね次のとおりです。

| データの種類 | 用途 | ユーザーに関連付け | トラッキング |
|---|---|---|---|
| おおよその位置情報（IP アドレス由来） | サードパーティ広告、分析 | いいえ | いいえ |
| デバイス ID | サードパーティ広告、分析 | いいえ | いいえ |
| 製品の操作（広告の表示・タップ） | サードパーティ広告、分析 | いいえ | いいえ |
| 広告データ | サードパーティ広告、分析 | いいえ | いいえ |
| クラッシュデータ、パフォーマンスデータ | 分析 | いいえ | いいえ |

- このアプリはトラッキングの許可（ATT）を求めず、IDFA を使いません。そのため「トラッキング」は「いいえ」です。
- 正式な項目は Google の「Apple のプライバシーに関する開示要件」のページで、最新の内容を確認してください。

## 7. そのほかの審査項目

| 項目 | 回答 |
|---|---|
| 輸出コンプライアンス（暗号化） | 質問は出ません（`ITSAppUsesNonExemptEncryption = NO` を設定済み） |
| 広告識別子（IDFA） | 使用しない |
| コンテンツ配信権 | サードパーティのコンテンツは含まない |
| 年齢制限 | 「広告」（Advertising）を「はい」にする。それ以外は該当なし。広告を含むため、子ども向けカテゴリにはしない |
| サインイン情報 | 不要（アカウント機能なし） |

### 審査メモ（「App Review に関する情報」→「メモ」に貼り付け）

```
Version 3.0 is a full redesign of the app. No account or login is required.

How to test:
1. Launch the app and allow photo access (Full Access is recommended).
2. The app scans the photo library automatically. Results appear on the Home screen as four categories: Similar photos, Blurry photos, Screenshots and Large videos.
3. Open a category, choose items, and confirm. iOS shows its standard deletion dialog. Deleted items go to "Recently Deleted" in the Photos app.

Notes:
- All photo analysis runs on the device (Vision / Core ML). No photos are uploaded and the app has no backend server.
- The test device needs some photos in its library. Similar photos appear when the library contains near-identical shots (for example burst photos).
- In-app purchase: Settings (gear icon on Home) > Remove Ads. Product ID: CHIA.FreePhotoCleanUp.removeads (non-consumable). "Restore Purchase" is on the same screen.
- Ads: Google AdMob. A banner on the Home screen and at most one interstitial per session after a cleanup is completed. The app does not use the IDFA and does not show the tracking permission prompt.
- The optional monthly reminder is a local notification. Permission is requested only when the user turns it on in Settings.
```

## 8. ビルドの作成とアップロード

1. Xcode で `Free Photo CleanUp APP.xcworkspace` を開きます。
2. バージョンは 3.0、ビルド番号は 2 に設定済みです（ガイドライン 5.1.1(iv) の修正版）。さらにアップロードする場合は 3、4 と上げてください。
3. 実行先を「Any iOS Device (arm64)」にして、Product → Archive を実行します。
4. Organizer → Distribute App → App Store Connect → Upload を選びます。
5. 処理が終わると、ASC のバージョンページの「ビルド」で選択できるようになります。

## 9. 提出前のチェックリスト

- [ ] 実機で一通り動かした（スキャン、似ている写真の確定、削除、完了画面）
- [ ] App 内課金の商品を作成し、Sandbox アカウントで購入と復元を確認した
- [ ] 4 言語の文面とスクリーンショットを ASC に入力した
- [ ] サポート URL とプライバシーポリシー URL を新しいものに差し替えた
- [ ] アプリのプライバシーの回答を確認した
- [ ] 審査メモを貼り付けた
- [ ] ビルドをアップロードし、バージョンページで選択した
- [ ] App 内課金をバージョンに紐付けた

## 10. AdMob の ID について

- `ca-app-pub-9275380963550837~2081105873` は AdMob の「アプリ ID」（`~` 区切り）です。`Info.plist` の `GADApplicationIdentifier` に設定済みで、このままで正しいです。
- 広告枠ごとの「広告ユニット ID」（`/` 区切り）は別のものです。AdMob にあるのはバナー `…/9201898058` とインタースティシャル `…/7469163929` の 2 つで、どちらもコードの設定と一致しています。
- 「アプリ起動」形式の広告ユニットは AdMob に無いため、3.0 の本番ビルドではアプリ起動広告を出しません。出したい場合は AdMob で「アプリ起動」ユニットを作成し、その ID を `AppOpenAdManager.swift` の `adUnitID` に設定してください。
