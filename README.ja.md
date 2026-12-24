# hugo-theme-sigil

[English](README.md) | [简体中文](README.zh-CN.md) | **日本語**

<p>
  <a href="https://ouatis.com/hugo-theme-sigil/">
    <img src="https://img.shields.io/badge/Live%20Demo→ouatis.com-1a73e8?style=flat-square" alt="ライブデモ">
  </a>
  <img src="https://img.shields.io/badge/Hugo→≥0.166.0-AD3E32?style=flat-square&label=hugo&color=ad3e32" alt="Hugo ≥ 0.166.0">
  <img src="https://img.shields.io/badge/license-MIT-2F6754?style=flat-square&label=license&color=2f6754" alt="MIT ライセンス">
  <img src="https://img.shields.io/github/v/tag/ouatis/hugo-theme-sigil?style=flat-square&label=version&color=ad3e32" alt="最新タグ">
</p>

[Hugo](https://gohugo.io/) 向けの控えめな文学系テーマです。[PaperMod](https://github.com/adityatelange/hugo-PaperMod) をベースにしています。

デモ：<https://ouatis.com/hugo-theme-sigil/>

![SIGIL ライト／ダークモード](images/sigil-preview.jpg)

**[Hugo](https://gohugo.io/installation/) ≥ 0.166.0 が必要です**。標準版でも extended 版でも動きます（Hugo 0.170.0 以降は一種類のみ）。

> 上部のバージョンバッジは最新の**タグ**を反映します。各タグの内容はタグメッセージ自体に記録しています（`git tag -l -n20`）。

## 特徴

- ワイド画面の Tufte 風サイドノートと狭い画面の脚注
- Ghost-year 年別アーカイブ
- 円形リビール式ダークモード
- 全文 RSS
- IBM Plex と CJK フォントサブセット
- JSON Feed 1.1(`/feed.json`、RSS と並存、ビルド時に自動生成)
- 47 言語のインターフェース、右横書き対応——RTL サイト（ar/fa/he/ckb）は `direction = "rtl"` の宣言でレイアウト全体を鏡像化（サイドノートと浮遊目次を含む）
- 検索、分類、タグ、パンくず、目次、コードコピー、多言語文字列
- ページ単位で有効化:KaTeX 数式(同梱)、Mermaid 図(Pele エンジン、同梱)、画像ライトボックス(glightbox、同梱)
- 外部リンクの扉マークはレンダーフックがホスト名で判定(ドメイン直書きなし)
- `llms.txt`(任意で `llms-full.txt`)— AI エージェント向けの機械可読サイトインデックス
- メンテナとエージェントは [AGENTS.md](AGENTS.md) へ:ビルド/検証コマンドと既知の落とし穴。`scripts/check.sh` が一回きりの検証

## インストール

git サブモジュールとして：

```bash
git submodule add https://github.com/ouatis/hugo-theme-sigil themes/hugo-theme-sigil
```

```toml
# hugo.toml
theme = "hugo-theme-sigil"
```

または [Hugo モジュール](https://gohugo.io/hugo-modules/) として：

```bash
hugo mod init github.com/you/your-site   # サイトに既に go.mod があれば不要
```

```toml
# hugo.toml
[module]
  [[module.imports]]
    path = "github.com/ouatis/hugo-theme-sigil"
```

サンプルサイトのプレビュー：

```bash
git clone https://github.com/ouatis/hugo-theme-sigil
cd hugo-theme-sigil/exampleSite
hugo server --themesDir ../..
```

## 設定

[デモのドキュメント](https://ouatis.com/hugo-theme-sigil/docs/) がコピー＆ペースト用のガイドです。ホーム設定、検索、機械可読出力、ページ機能、フォント、実測性能を説明します。

まず[設定例](https://ouatis.com/hugo-theme-sigil/config-example/)を確認し、完全なサイトパラメータ、front matter のスイッチ、CSS フック、拡張ポイントは
[API 契約](docs/api.md)で調べてください。動作する設定全体は
[exampleSite/hugo.toml](exampleSite/hugo.toml)にもあります。

読書補助は最初から有効です。目次、読了時間、文字数、パンくず、コードのコピーボタン、前後の記事へのリンク、ホームの総文字数、RSS の全文配信が含まれます。不要なものは
`[params]` で `false` にすれば無効になります。重い機能は必要なときだけ有効になります。数式、Mermaid、ライトボックスを要求しないページは、それらのアセットを読み込みません。

中国語・日本語の段落は Markdown で一行に書いてください。Hugo は段落内の改行を空白として出力し、漢字や仮名のあいだではそれが目に見えます。Goldmark の `eastAsianLineBreaks` はこの空白を消しますが、Hugo 0.167.0 ではリンク・太字・斜体・インラインコードの前の改行まで消してしまい、英単語がくっつくため、デモでは有効にしていません。

## 安定性

公開契約——パラメータ名、`sg-*` クラス名、出力フォーマット、データ構造、拡張 partial——は **凍結済み**：改名には非推奨期間を設け、削除はメジャーリリースまで待ちます。契約の全文と非推奨ポリシーは
[docs/api.md](docs/api.md) を参照。両インストール方式（submodule と Hugo
module）は CI で検証されています。

## 翻訳

同梱の 47 言語は大部分が機械補完です。母語話者による修正を歓迎します——`i18n/*.yaml` のみを変更した issue / PR をどうぞ;新しいキーはまず `en` に入り、他言語はフォールバックします。

## ライセンス

MIT。詳細は [LICENSE](LICENSE) を参照してください。

PaperMod ベース。フォントは IBM Plex（SIL OFL 1.1）、アイコンは Phosphor
Icons（MIT）、検索は Fuse.js（Apache-2.0）、数式は KaTeX（MIT、同梱）、ライトボックスは glightbox（MIT、同梱）、図は Mermaid 記法を Pele で描画（MIT、同梱）。

## デスクシリーズ

SigiL の**デスクシリーズ**の一部です。[Desk over panel](https://ouatis.com/2026/11/desk-over-panel/)（英語）の設計思想に沿い、いずれも単体で動作します。

[Scriptorium](https://github.com/ouatis/obsidian-scriptorium)（Obsidian 長文テーマ） · [Desk Lamp](https://github.com/ouatis/obsidian-desklamp)（Obsidian 執筆フォーカスプラグイン） · [Faircopy](https://github.com/ouatis/obsidian-qinggao)（Obsidian 日中英混植整形・入力プラグイン） · [Collate](https://github.com/ouatis/obsidian-bigao)（Obsidian 分割校正プラグイン） · [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard)（Obsidian スキル管理・配布プラグイン） · [プロジェクト一覧](https://ouatis.com/ja/projects/) · [hi@ouatis.com](mailto:hi@ouatis.com)
