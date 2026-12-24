---
title: "ドキュメント"
slug: docs
---

# ドキュメント

SIGIL を自分のものにするために必要なすべて。このページは地図です。[設定例](../../config-example/) はそのまま使える出発点、[API 契約](../../api/) は凍結された正式リファレンス。要件とインストールは
[README](https://github.com/ouatis/hugo-theme-sigil#install) に。

{{< page-anatomy >}}

## はじめに

SIGIL は Hugo ≥ 0.166（標準版でも extended 版でも；Hugo 0.170.0 以降は一種類のみ）で動作し、ビルド手順は不要です。`baseURL` を設定し、設定例から `[params]` を選び、Markdown で記事を書きます。標準でラテン組版、傍注、検索、ダークモードが使えます。日本語を実際の Plex で出したい場合は、任意のフォントサブセット（`python3 scripts/build-fonts.py corpus`）が必要です。入れなければシステムフォントにフォールバックします。

## 機能の使いかた

各機能はページ単位で opt-in です。ページが要求しないものは読み込まれません。記事の front matter で：

```toml
math    = true   # KaTeX。$$...$$、\[...\]、\(...\) に対応
mermaid = true   # ```mermaid ブロックからの図
lightbox = true  # 画像のクリック拡大
```

- **傍注** —— 脚注 `[^1]` を書き、末尾で `[^1]: 注の内容` と定義します。広い画面では余白に浮かび、狭い画面では巻末の注に畳まれます。テーマ固有の構文ではなく、普通の Markdown です。
- **多言語** —— 各言語の翻訳に同じ論理パス（例：`post.md` と `post.ja.md`、URL をローカライズする場合は `slug`）を付けると、言語切替が対応する記事へ飛びます。翻訳のないページはその言語のホームに戻ります。右から左に書く言語（アラビア語・ペルシャ語・ヘブライ語・中央クルド語）は、サイト設定で `direction = "rtl"` を指定すれば、傍注・浮遊目次・矢印を含むレイアウト全体が鏡像になります。
- **フォント** —— `latin`（既定・クリーンな状態）、`corpus`（デモの日本語・中国語、最大ページ約 180 KB）、`full`（SC + JP 全体、約 3 MB）、または `sgFonts = "system"` で Web フォントを無効化。ページではなくサイト単位で選びます。

[組版の見本](../posts/typography/) に、これらすべてが一ページにまとまっています——自分で書く前に、結果を確かめてください。

## 設定

[設定例](../../config-example/) がコピー＆ペースト用の出発点です。[API 契約](../../api/) が完全なリファレンスです。まずはよく使う選択肢を以下にまとめます。

### 目的から設定を探す

| やりたいこと | 設定 | 適用範囲 |
| --- | --- | --- |
| ホームタイトルの上に一行を表示する | `sgKicker` | サイト |
| ホームタイトルまたは印章を変える | `sgHomeTitle` / `sgSealImage` | サイト |
| ステータス行を切り替える（日付限定の標語も含む） | `sgReading` / `sgListening` / `sgWatching` / `sgPlaying` / `sgWriting` / `sgExploring` / `sgMotto` の任意（`sgMottoDate = "MM-DD"` も併用可） | サイト |
| ホーム件数を制限またはシリーズパネルを付ける | `homePageSize` / `sgSeriesFrom` | サイト |
| RSS を要約だけにする | `ShowFullTextinRSS = false` | サイト |
| 読書補助を個別にオフにする | `ShowToc` / `ShowReadingTime` / `ShowWordCount` / `ShowBreadCrumbs` / `ShowCodeCopyButtons` / `ShowPostNavLinks` を `false` に | ページ／サイト |
| エージェント向けの索引を出す | `[outputs] home` に `LLMSTXT`、必要なら `LLMSFULL` | サイト |
| 画像のないページの共有画像を決める | `images = ["og-card.png"]` | サイト |
| 数式・図・ライトボックスを有効にする | `math` / `mermaid` / `lightbox` | ページ／サイト |
| 記事の日付と読了時間を記事言語で整形する | `contentLang` | ページ |
| ページをホームまたは検索から外す | `hiddenInHomeList` / `searchHidden` | ページ |
| 関連記事またはコメントを消す | `showRelated: false` / `comments: false` | ページ |

### 必須のサイト設定

PaperMod の一般的な設定はそのまま使えます。SIGIL の最小設定です。不要なホーム項目は削除できます。

```toml
[params]
  mainSections = ["posts"]
  sgKicker = "A Hugo theme"
  sgHomeTitle = "SIGIL"
  sgSealImage = "/images/seal.png"
  homePageSize = 10

  # 任意の組み合わせ。6 秒ごとに切り替え、prefers-reduced-motion を尊重
  sgReading = "The Book of Disquiet"
  sgPlaying = "Disco Elysium"
  sgMotto = "Ink, paper, and everything in threes."

# 検索には JSON 出力形式と検索ページが必要
[outputs]
  home = ["HTML", "RSS", "JSON", "JSONFeed", "LLMSTXT", "LLMSFULL"]

[params.fuseOpts]
  isCaseSensitive = false
  shouldSort = true
  minMatchCharLength = 2
  keys = ["title", "summary", "content"]

# Tufte サイドノートには Markdown 内の生 HTML が必要
[markup.goldmark.renderer]
  unsafe = true

# インライン数式 \(...\) には passthrough が必要（キー名は enable、enabled ではない）
[markup.goldmark.extensions.passthrough]
  enable = true
  [markup.goldmark.extensions.passthrough.delimiters]
    inline = [['\(', '\)']]
    block = [['$$', '$$'], ['\[', '\]']]
```

### 機械可読出力

`LLMSTXT` でページと記事の索引を、`LLMSFULL` で同じヘッダーに続く全記事の本文を出力します。クライアントサイド検索を有効にする場合は、出力リストに `JSON` も残してください。キーページ節は About、アーカイブ、タクソノミー、RSS を自動検出します。手で編集する場合は `layouts/home.llmstxt.txt` を上書きしてください。

front matter のスイッチは `hiddenInHomeList`、`searchHidden`、`showRelated: false`、`comments: false` です。PaperMod から継承する項目と SIGIL の全機能は [API 契約](../../api/) を参照してください。

## フォントと性能

テーマはラテン文字のサブセット（Regular・Italic・Bold・BoldItalic、単一 CSS で `@import` なし）を同梱しており、フォントのビルドなしで使えます。`sgFonts = "system"` で Web フォント読み込み自体を無効化できます。デモの CJK を IBM Plex で表示するには `python3 scripts/build-fonts.py corpus` を実行してください。見出し用の Bold サブセット分離とメトリクス調整済みフォールバックを備えます。`full` は SC + JP 全体を含み、文字の多いページで約 3 MB です。

デモの minify ビルドは HTML と CSS の合計が 100 KB 未満で、実行時の外部 JavaScript はありません。オプションのリソースは要求時だけ読み込みます：検索は約 18 KB、KaTeX はフォント込みで約 300 KB、GLightbox は約 70 KB、図のレンダラーは約 275 KB（gzip）です。文字の多いページのフォントは英語／中国語で約 180 KB、日本語で約 120 KB、CI の予算は 400 KB です。

## API リファレンス

テーマの公開契約は凍結されています。記載されたパラメータは、非推奨期間を経ずに改名・削除されることはありません。[API 契約](../../api/) に、すべてのサイトパラメータ、front matter パラメータ、CSS フック、拡張ポイントが記載されています。そこに記載のないものは内部実装で、告知なく変更されえます。

> 詳細な技術ドキュメントは現在英語版のみです。上記の `/config-example/`、`/api/` のリンクは英語原文を参照します。

## レシピ

テーマの上によくある構築——どれも今日ある仕組みだけを使い、追加インストールは不要:

- **partial を差し替える。** サイト側に `layouts/partials/extend_post_content.html` を置くと、その描画内容がすべての記事本文の後に現れます——後記、シリーズの導入、ライセンス表記など。`extend_head.html`・`extend_footer.html` も同様。
- **サイトレベルのスタイル。** サイトの `assets/css/extended/*.css` 内のルールはテーマより後に読み込まれ、同 weight なら必ず勝ちます——罫線の調整、界面の静化、紙色の再調整もテーマを fork せずに。
- **CI でフォントを。** reusable workflow（`ouatis/hugo-theme-sigil/.github/workflows/fonts.yml@v1.0.0`、`mode` / `langs` / `hash` 入力）を呼べば、フォントサブセットと `data/fonts.json` が artifact として届きます。
- **シリーズ。** `sgSeriesFrom` を、本文リストで読書順を定めるキュレーションページに向けると、メンバー各記事に浮動パネルが現れます。
- **組み込みショートコード。** `volume-shelf` で巻棚リンク、`page-anatomy` で上のページ構造図、`tbd` で未執筆マーカーを配置できます（詳細は [API 契約](../../api/)）。
- **ページ単位のオプトイン。** `math`・`mermaid`・`lightbox`・`showRelated`・`hiddenInHomeList`——各ページは自分が求めたものだけを読み込みます。
