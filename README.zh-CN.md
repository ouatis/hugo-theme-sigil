# hugo-theme-sigil

[English](README.md) | **简体中文** | [日本語](README.ja.md)

<p>
  <a href="https://ouatis.com/hugo-theme-sigil/">
    <img src="https://img.shields.io/badge/Live%20Demo→ouatis.com-1a73e8?style=flat-square" alt="在线演示">
  </a>
  <img src="https://img.shields.io/badge/Hugo→≥0.166.0-AD3E32?style=flat-square&label=hugo&color=ad3e32" alt="Hugo ≥ 0.166.0">
  <img src="https://img.shields.io/badge/license-MIT-2F6754?style=flat-square&label=license&color=2f6754" alt="MIT 许可证">
  <img src="https://img.shields.io/github/v/tag/ouatis/hugo-theme-sigil?style=flat-square&label=version&color=ad3e32" alt="最新 tag">
</p>

一个面向 [Hugo](https://gohugo.io/) 的克制型文学主题，基于
[PaperMod](https://github.com/adityatelange/hugo-PaperMod)。

演示站：<https://ouatis.com/hugo-theme-sigil/>

![SIGIL 亮色与暗色模式](images/sigil-preview.jpg)

**需要 [Hugo](https://gohugo.io/installation/) ≥ 0.166.0**，标准版、extended 版都可以（Hugo 0.170.0 起只发布一个版本）。

> 上方版本徽标反映的是最新**标签**；每个 tag 的说明就写在 tag 信息里（`git tag -l -n20`）。

## 特性

- 宽屏 Tufte 风格旁注，窄屏自动转为尾注
- Ghost-year 年份归档
- 圆形展开式暗色模式切换
- RSS 输出全文
- IBM Plex 字体与 CJK 字体子集
- JSON Feed 1.1(`/feed.json`,与 RSS 并存,构建期自动生成)
- 47 门界面语言，右到左感知——RTL 站点（ar/fa/he/ckb）声明 `direction = "rtl"` 后整体镜像布局，含旁注与悬浮目录
- 搜索、分类、标签、面包屑、目录、代码复制和多语言字符串
- 页面级可选:KaTeX 数学(已同捆)、Mermaid 图表(Pele 引擎,已同捆)、图片灯箱(glightbox,已同捆)
- 外链门形记号由渲染钩子按主机名判定,不写死任何域名
- `llms.txt`(可选 `llms-full.txt`)——面向 AI Agent 的机器可读站点索引
- 维护者与 Agent 请读 [AGENTS.md](AGENTS.md):构建/验证命令与已知坑;`scripts/check.sh` 是一条命令的完整验证

## 安装

以 git 子模块安装：

```bash
git submodule add https://github.com/ouatis/hugo-theme-sigil themes/hugo-theme-sigil
```

```toml
# hugo.toml
theme = "hugo-theme-sigil"
```

或以 [Hugo module](https://gohugo.io/hugo-modules/) 安装：

```bash
hugo mod init github.com/you/your-site   # 站点已有 go.mod 则跳过
```

```toml
# hugo.toml
[module]
  [[module.imports]]
    path = "github.com/ouatis/hugo-theme-sigil"
```

预览示例站：

```bash
git clone https://github.com/ouatis/hugo-theme-sigil
cd hugo-theme-sigil/exampleSite
hugo server --themesDir ../..
```

## 配置

[演示站文档](https://ouatis.com/hugo-theme-sigil/docs/) 是复制粘贴指南，涵盖首页设置、搜索、机器可读输出、页面级功能、字体和实测性能。

先看[配置示例](https://ouatis.com/hugo-theme-sigil/config-example/)，再用
[API 契约](docs/api.md) 查完整的站点参数、front matter 开关、CSS 钩子和扩展点。可运行的完整配置也在 [exampleSite/hugo.toml](exampleSite/hugo.toml) 中。

阅读辅助默认开启：目录、阅读时长、字数、面包屑、代码复制按钮、上一篇/下一篇、首页总字数和 RSS 全文。在 `[params]` 里把任一项设为 `false` 即可关闭。重功能按需开启：页面没有请求数学公式、Mermaid 或灯箱时，不会加载这些资源。

中文、日文的段落请在 Markdown 里写成一行。Hugo 把段落内的换行渲染成空格，落在两个汉字或假名之间就看得见。Goldmark 的 `eastAsianLineBreaks` 能去掉这些空格，但在 Hugo 0.167.0 里它也会吞掉链接、粗体、斜体和行内代码前的换行，把英文词粘在一起，所以演示站没有开。

## 稳定性

公开契约——参数名、`sg-*` 类名、输出格式、数据结构、扩展 partial——自**已冻结**：改名须留弃用窗口，移除等到大版本。完整契约与弃用政策见
[docs/api.md](docs/api.md)。两种安装方式（submodule 与 Hugo module）均有 CI 覆盖。

## 翻译

内置的 47 门语言大部分由机器补全。母语者的修订非常欢迎——开 issue 或提交只动 `i18n/*.yaml` 的 PR 即可；新键先入 `en`,其余语言自动回落。

## 许可证

MIT，详见 [LICENSE](LICENSE)。

基于 PaperMod；字体使用 IBM Plex（SIL OFL 1.1），图标使用 Phosphor
Icons（MIT），搜索使用 Fuse.js（Apache-2.0），数学排版使用 KaTeX（MIT，已同捆），灯箱使用 glightbox（MIT，已同捆），图表使用 Mermaid 语法、由 Pele 绘制（MIT，已同捆）。

## 书桌系列

属于 SigiL 的**书桌系列**——遵循 [Desk over panel](https://ouatis.com/2026/11/desk-over-panel/)（英文）的克制工具群，每件只做一件事、均可独立使用。

[Scriptorium](https://github.com/ouatis/obsidian-scriptorium)（Obsidian 长文读写主题） · [Desk Lamp](https://github.com/ouatis/obsidian-desklamp)（Obsidian 写作聚焦插件） · [Faircopy](https://github.com/ouatis/obsidian-qinggao)（Obsidian 中英文混排与输入插件） · [Collate](https://github.com/ouatis/obsidian-bigao)（Obsidian 原生分屏审校插件） · [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard)（Obsidian 技能维护与分发插件） · [全部项目](https://ouatis.com/projects/) · [hi@ouatis.com](mailto:hi@ouatis.com)
