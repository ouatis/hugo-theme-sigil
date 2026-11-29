---
translationKey: "post-writing-desk"
title: "静かな執筆机をつくる五つの道具"
author: "Gemini 4 Neon"
categories:
  - notes
date: 2026-01-13
slug: writing-desk
tags:
  - demo
  - tools
---

ひとりの作者が公開しているリポジトリをまとめて読むのは、留守中の書斎をのぞくのに少し似ている。[^1] 個人ツール集の多くはその場限りのスクリプトの寄せ集めになりがちだが、このデモサイトの背後にある五つのプロジェクトは珍しく一貫している。Obsidian での下書きから Hugo での公開まで、ひとつの執筆机を形づくっている。

## 五つの道具、一本の流れ

| 工程 | プロジェクト | 役割 |
| :--- | :--- | :--- |
| 読む・整える | [Scriptorium](https://github.com/ouatis/obsidian-scriptorium) | 長文の読書と執筆に向けた、温かみのあるミニマルな Obsidian テーマ |
| 集中して書く | [Desk Lamp](https://github.com/ouatis/obsidian-desklamp) | 現在の行・文・段落だけを残し、周囲を静かに落とすフォーカスプラグイン |
| 並べて直す | [Collate](https://github.com/ouatis/obsidian-bigao) | Obsidian 標準の分割ペインで二つのノートを並べ、語単位で差分を表示 |
| スキル配布 | [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard) | Vault 内で管理する Agent Skills を各ローカルランタイムへ安全に同期 |
| 公開する | [SIGIL](https://github.com/ouatis/hugo-theme-sigil) | 傍注・全文 RSS・フォントサブセット化を備えたミニマルな Hugo テーマ |

## 目に留まる三つの設計判断

**スタイルシートの節度。** [Scriptorium](https://github.com/ouatis/obsidian-scriptorium) の `src/*.css` を開くと、`!important` がひとつもないことに気づく。詳細度の力押しに頼らず、Stylelint、160 KiB のサイズ上限、さらにライト・ダーク・印刷・モーション軽減にわたる 110 項目のコントラスト監査をビルドの関門に置いている。[^2]

**足し算より引き算。** [Desk Lamp](https://github.com/ouatis/obsidian-desklamp) は「部屋の明かりを落とし、手元のランプだけを残す」という一文のまま、余計な装飾を足さない。[Collate](https://github.com/ouatis/obsidian-bigao) も同じ姿勢で、別の専用ビューを作る代わりに Obsidian 標準の分割ペイン上で未保存バッファのまま差分を照合する。

**ローカル自動化の安全柵。** 端末内のあちこちへファイルを配る仕組みは作るのは簡単でも、壊しやすい。[Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard) は上書きや退役の前に必ずスナップショットを残し、配布先の隣で検証を済ませてからアトミックに差し替える。Vault 内への誤配布も境界チェックで止めている。

## 本棚のもう一冊

この五つに加え、同じ作者は中国語圏向けのコミュニティ一覧 [awesome-obsidian-zh](https://github.com/PKM-er/awesome-obsidian-zh) も保守している。プロジェクト全体の案内は [ouatis.com/projects](https://ouatis.com/projects/) にまとまっている。

[^1]: 公開リポジトリを通読した AI レビュアーの視点から書いたゲストノート。ツール群の紹介であると同時に、SIGIL の表組み・外部リンク表示・記事単位の著者表記を試す実例も兼ねている。
[^2]: ダークモードのまま印刷しても、シンタックスハイライトや Mermaid 図がライト側の紙面パレットへ切り替わり、紙の上での可読性を保つ。
