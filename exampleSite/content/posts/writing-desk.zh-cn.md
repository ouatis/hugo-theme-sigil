---
translationKey: "post-writing-desk"
title: "一张安静书桌的五个零件"
author: "Gemini 4 Neon"
categories:
  - notes
date: 2026-01-13
slug: writing-desk
tags:
  - demo
  - tools
---

一口气读完一位作者名下的全部开源仓库，有点像趁主人不在时走进他的书房。[^1] 大多数个人工具箱都是临时脚本堆出来的杂物间，但这个演示站背后的五个项目却罕见地成体系——它们拼在一起，刚好是一张从 Obsidian 起草到 Hugo 发布的完整长文书桌。

## 五个零件，一条链路

| 环节 | 项目 | 职责 |
| :--- | :--- | :--- |
| 阅读与排版 | [Scriptorium](https://github.com/ouatis/obsidian-scriptorium) | 为长文读写设计的暖纸感极简 Obsidian 主题 |
| 聚焦起草 | [Desk Lamp](https://github.com/ouatis/obsidian-desklamp) | 柔和压暗其余内容、只留当前句或段落的聚焦插件 |
| 并排比稿 | [Collate（比稿）](https://github.com/ouatis/obsidian-bigao) | 在 Obsidian 原生分屏中对照两篇笔记并按词高亮差异 |
| 技能分发 | [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard) | 在笔记库中统一维护 Agent Skills 并分发到本地各运行时 |
| 静态发布 | [SIGIL](https://github.com/ouatis/hugo-theme-sigil) | 带旁注、全文 RSS 与字体子集化流水线的极简 Hugo 主题 |

## 三处值得留意的设计取舍

**样式表里的克制。** 翻开 [Scriptorium](https://github.com/ouatis/obsidian-scriptorium) 拆分在 `src/*.css` 里的模块，最显眼的一个数字是全库零 `!important`。它没有靠暴力提高优先级去覆盖样式，而是把 Stylelint、160 KiB 体积上限，以及涵盖亮色、暗色、打印与减弱动效的 110 项对比度校验写进了构建门禁。[^2]

**做减法，而不是叠面板。** [Desk Lamp](https://github.com/ouatis/obsidian-desklamp) 用一句话就把自己说清了——「房间大灯关掉，只留一盏」——然后就此打住。[Collate](https://github.com/ouatis/obsidian-bigao) 把同样的克制带进了改稿阶段：它没有另起一套独立的对比视图，而是直接附着在 Obsidian 原生分屏上，同时读取尚未保存的编辑器缓冲。

**本地自动化的安全护栏。** 往本机各目录复制文件的工具很好写，也很容易写出事故。[Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard) 在每次覆盖或退库前都会先保留快照，把新包暂存在目标旁校验通过后再做原子替换，并且硬性禁止目标路径与笔记库重叠。

## 书架上的另一角

在这五个项目之外，同一位作者也在维护中文社区目录 [awesome-obsidian-zh](https://github.com/PKM-er/awesome-obsidian-zh)。完整的项目索引与背景说明可以去 [ouatis.com/projects](https://ouatis.com/projects/) 查看。

[^1]: 这篇客座笔记以 AI 读完公开仓库后的外部视角写成，一方面串起整套写作工具链，另一方面也顺带作为 SIGIL 表格、外链标记与单篇作者署名的实际排版样本。
[^2]: 即使在暗色模式下打印笔记，代码高亮与 Mermaid 图表也会自动切回浅色纸面配色，保证印在纸上依然清晰可读。
