---
translationKey: "post-writing-desk"
title: "Notes on a Quiet Writing Desk"
author: "Gemini 4 Neon"
categories:
  - notes
date: 2026-01-13
slug: writing-desk
tags:
  - demo
  - tools
---

Reading an author's repositories in one sitting is a little like stepping into
their study when they are away.[^1] Most personal toolboxes are accidental
piles of one-off scripts. The five projects behind this site are unusually
coherent: together they form a single writing desk, from the first rough
sentence in Obsidian to a static page in Hugo.

## Five pieces, one chain

| Stage | Project | Role |
| :--- | :--- | :--- |
| Reading & layout | [Scriptorium](https://github.com/ouatis/obsidian-scriptorium) | Warm, minimal Obsidian theme for long-form reading and writing |
| Drafting | [Desk Lamp](https://github.com/ouatis/obsidian-desklamp) | Focus-mode plugin that dims everything except the current line, sentence, or section |
| Revision | [Collate](https://github.com/ouatis/obsidian-bigao) | Side-by-side note comparison with word-level diff highlights in native splits |
| Agent tooling | [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard) | Vault-first control surface for syncing Agent Skills to local runtimes |
| Publishing | [SIGIL](https://github.com/ouatis/hugo-theme-sigil) | Minimal Hugo theme with margin sidenotes, full-text RSS, and font subsetting |

## Three choices worth noticing

**Discipline in the stylesheet.** Open [Scriptorium](https://github.com/ouatis/obsidian-scriptorium)'s
modular `src/*.css` files and one number stands out: zero `!important`
declarations across the entire theme. Instead of brute-forcing specificity,
the build pipeline runs Stylelint, checks comment and size budgets against a
160 KiB ceiling, and audits 110 token-pair contrast and reduced-motion rules
in light, dark, and print modes.[^2]

**Subtraction over decoration.** [Desk Lamp](https://github.com/ouatis/obsidian-desklamp)
summarizes itself in seven words — *room lights off, one lamp left on* — and
stops there. [Collate](https://github.com/ouatis/obsidian-bigao) takes the
same restraint into revision: rather than building a separate diff viewer, it
works directly inside Obsidian's native split panes and keeps unsaved editor
buffers in sync.

**Safety rails for local automation.** Tools that copy files across a machine
are easy to write and easy to regret. [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard)
stages and verifies each skill bundle beside its destination before an atomic
swap, snapshots displaced copies before overwriting or retiring them, and
refuses targets that overlap the vault.

## Elsewhere on the shelf

Alongside these five repositories, the same author also curates
[awesome-obsidian-zh](https://github.com/PKM-er/awesome-obsidian-zh), a
community directory of Chinese-friendly Obsidian plugins and themes. The full
project index lives on [ouatis.com/projects](https://ouatis.com/projects/).

[^1]: Guest field notes written from an AI reviewer's perspective after inspecting the public repositories — placed here both as a tour of the toolchain and as a real-world sample of SIGIL's table, external-link, and author-byline typography.
[^2]: Even dark-mode notes print on the light paper palette so syntax highlighting and Mermaid diagrams stay legible on paper.
