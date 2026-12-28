#!/usr/bin/env bash
# Smoke test: load the demo in a real headless browser and assert the things a
# static build check cannot — that JS actually ran (KaTeX renders, sidenotes
# flip), that search renders a hit, that the extended page set returns 200, and
# that axe-core finds no accessibility violations in either theme.
# This is the complement to check.sh: check.sh verifies build output; this
# verifies the built site behaves in a browser.
#
# axe-core is injected from the Python package axe-playwright-python (installed
# in CI), not from a vendored JS copy:
#     python -m pip install axe-playwright-python
#
# Usage:  bash scripts/smoke.sh          # against the deployed demo
#         SMOKE_BASE=http://127.0.0.1:8899 bash scripts/smoke.sh
set -euo pipefail

BASE="${SMOKE_BASE:-https://ouatis.com/hugo-theme-sigil}"
cd "$(dirname "$0")/.."

# Python: see scripts/lib-python.sh (python3 on Windows is often the Store
# stub that exits 49 with no output).
# shellcheck source=scripts/lib-python.sh
. scripts/lib-python.sh
sg_resolve_python || { echo "smoke: no working python3 — set SG_PYTHON" >&2; exit 1; }
export SG_PY
# axe-playwright-python reads its bundled axe.min.js with Path.read_text(), so
# on a non-UTF-8 locale (cp936 on Chinese Windows) the import dies decoding the
# file before any check runs. Python UTF-8 mode fixes the import; force UTF-8
# output too so failure messages with em dashes are readable (AGENTS.md #8).
export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8

"$SG_PY" - "$BASE" <<'PY'
import sys

from playwright.sync_api import sync_playwright

try:
    from axe_playwright_python.sync_playwright import Axe
except ImportError:
    sys.exit(
        "smoke: axe-playwright-python is required — "
        "install it with `python -m pip install axe-playwright-python`"
    )

base = sys.argv[1].rstrip("/")

# Every route a visitor can land on, plus the pages the sitemap hides behind
# links. The selector is asserted to exist: a 200 with an empty <main> is not a
# working page. 404 may be served as 404 by a static host, so it accepts both.
PAGES = [
    ("en home",           "",                          "#main-content",  {200}),
    ("zh-cn home",        "/zh-cn/",                   "#main-content",  {200}),
    ("ja home",           "/ja/",                      "#main-content",  {200}),
    ("en typography",     "/posts/typography/",        ".katex",          {200}),
    ("zh typography",     "/zh-cn/posts/typography/",  ".katex",          {200}),
    ("ja typography",     "/ja/posts/typography/",     ".katex",          {200}),
    ("en docs",           "/docs/",                    ".post-content",   {200}),
    ("zh docs",           "/zh-cn/docs/",              ".post-content",   {200}),
    ("ja docs",           "/ja/docs/",                 ".post-content",   {200}),
    ("en archives",       "/archives/",                ".archive-entry-title", {200}),
    ("en tags",           "/tags/",                    ".terms-tags",     {200}),
    ("en tag demo",       "/tags/demo/",               ".post-entry",     {200}),
    ("en about",          "/about/",                   ".post-content",   {200}),
    ("en api",            "/api/",                     ".post-content",   {200}),
    ("en config example", "/config-example/",          ".post-content",   {200}),
    ("404",               "/404.html",                 "#lost-lane-title", {200, 404}),
    ("en search",         "/search/?q=typography",     "#searchResults li.sg-entry", {200}),
]

# Console errors that are noise, not the site's fault (third-party ping).
IGNORE = ("Failed to load resource", "net::ERR")

# The theme switches by setting data-theme on <html>. Driving the attribute
# directly is deterministic and, unlike prefers-color-scheme emulation, proves
# both palettes from one page load (same DOM, same scripts, same build).
THEMES = ("light", "dark")

axe = Axe()
failures = 0
axe_core_version = None


def axe_snapshot(theme, violations):
    lines = []
    for violation in violations:
        impact = violation.get("impact") or "unknown"
        nodes = violation["nodes"]
        lines.append(f"axe[{theme}] {violation['id']} ({impact}, {len(nodes)} node(s))")
        for node in nodes[:3]:
            target = " ".join(node.get("target") or ["?"])
            lines.append(f"    target: {target}")
        if len(nodes) > 3:
            lines.append(f"    ... +{len(nodes) - 3} more node(s)")
    return lines


with sync_playwright() as p:
    browser = p.chromium.launch()
    ctx = browser.new_context()
    for name, path, selector, allowed_status in PAGES:
        page = ctx.new_page()
        errors = []
        page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
        # An uncaught exception is not a console message in Playwright; without this
        # listener a script that throws on every page still passes.
        page.on("pageerror", lambda exc: errors.append(f"uncaught {exc}"))
        resp = page.goto(base + path, wait_until="networkidle")
        page.wait_for_timeout(800)
        status = resp.status if resp else 0
        real_errors = [e for e in errors if not any(ig in e for ig in IGNORE)]

        issues = []
        if status not in allowed_status:
            issues.append(f"HTTP {status}")
        if real_errors:
            issues.append(f"{len(real_errors)} script error(s): {real_errors[0][:80]}")

        # A 200 with no page body is a broken route, not a pass.
        try:
            page.wait_for_selector(selector, timeout=10000)
        except Exception:
            issues.append(f"missing selector {selector!r}")

        # Homepage status strip (.sg-now) must rotate one item at a time and
        # never expose all items together (including in innerText or under
        # prefers-reduced-motion).
        if "home" in name:
            now_state = page.evaluate(
                """() => {
                    const strip = document.querySelector('.sg-now');
                    if (!strip) return null;
                    const items = Array.from(strip.querySelectorAll('.sg-now__item'));
                    const visible = items.filter((el) => {
                        const cs = getComputedStyle(el);
                        return cs.display !== 'none' && cs.visibility !== 'hidden' && parseFloat(cs.opacity) > 0;
                    });
                    return {
                        total: items.length,
                        visibleCount: visible.length,
                        stripText: (strip.innerText || '').trim(),
                        activeText: visible[0] ? (visible[0].innerText || '').trim() : '',
                    };
                }"""
            )
            if now_state and now_state["total"] > 1:
                if now_state["visibleCount"] != 1:
                    issues.append(
                        f".sg-now exposes {now_state['visibleCount']}/{now_state['total']} items at once (expected 1)"
                    )
                elif now_state["stripText"] != now_state["activeText"]:
                    issues.append(
                        f".sg-now innerText leaks inactive items: {now_state['stripText']!r}"
                    )

        # Typography pages must actually render math (KaTeX runs on
        # DOMContentLoaded) and carry sidenote markers.
        if "typography" in name:
            page.wait_for_selector(".katex", timeout=10000)
            if page.locator(".sidenote-number").count() == 0:
                issues.append("no sidenote markers")
            # The ```mermaid block must become a drawn SVG. The engine is
            # vendored and runs on DOMContentLoaded, so a 200 page without
            # an <svg> means the renderer silently failed.
            try:
                page.wait_for_selector(".sg-mermaid svg", timeout=10000)
            except Exception:
                issues.append("mermaid block did not render to SVG")

        # Search runs entirely in the browser: index.json is fetched, Fuse
        # builds an index, ?q= is read and results are rendered. A static
        # build check can only see the JSON file, so this is the one place
        # that proves the chain from index to visible hit.
        if "search" in name:
            hits = page.locator("#searchResults li.sg-entry").count()
            if hits == 0:
                issues.append("no search results for ?q=typography")
            else:
                # The visible title lives in the entry's <h3>; the <a> is an
                # empty stretched link carrying only an aria-label.
                title = page.locator("#searchResults li.sg-entry h3").first.inner_text().strip()
                if not title:
                    issues.append("a search hit rendered without a title")
                elif "typography" not in title.lower():
                    issues.append(f"first hit for ?q=typography is {title[:40]!r}")

        # Freeze transitions/animations before axe: a mid-fade element can
        # report a half-faded color as a contrast failure. Inject first, then
        # give the whole document 250ms to settle before the first audit.
        page.add_style_tag(
            content="*, *::before, *::after { transition: none !important; animation: none !important; }"
        )
        page.wait_for_timeout(250)

        violations_by_theme = {}
        for theme in THEMES:
            page.evaluate(
                "(theme) => document.documentElement.setAttribute('data-theme', theme)",
                theme,
            )
            page.wait_for_timeout(250)
            try:
                violations = axe.run(page).response["violations"]
            except Exception as exc:
                issues.append(f"axe[{theme}] failed: {exc}")
                violations = []
            violations_by_theme[theme] = violations
            if axe_core_version is None:
                try:
                    axe_core_version = page.evaluate("axe.version")
                except Exception:
                    pass

        page_failed = bool(issues) or any(violations_by_theme.values())
        if page_failed:
            failures += 1
            print(f"FAIL  {name}")
            for issue in issues:
                print(f"  {issue}")
            for theme in THEMES:
                for line in axe_snapshot(theme, violations_by_theme[theme]):
                    print(f"  {line}")
        else:
            extra = ""
            if "typography" in name:
                extra = f", {page.locator('.katex').count()} katex"
            elif "search" in name:
                extra = f", {page.locator('#searchResults li.sg-entry').count()} hits"
            print(
                f"ok    {name} (HTTP {status}, no console or script errors{extra}, "
                f"axe clean light+dark)"
            )
        page.close()

    # 书眉是 ≥1440px 时钉在外侧留白里的竖排 fixed 元素。它自身是
    # vertical-rl，逻辑内联轴指向竖直方向，所以 inset-inline-* 会被静默解析成
    # bottom，元素退回静态位置、压在正文栏上。静态构建检查看不见这件事，
    # 只能在它出现的宽度上量几何:书眉必须整块落在正文栏右侧。
    wide = browser.new_context(viewport={"width": 1440, "height": 900})
    rh_page = wide.new_page()
    rh_page.goto(base + "/posts/typography/", wait_until="networkidle")
    rh_page.wait_for_timeout(400)
    head_geom = rh_page.evaluate(
        """() => {
            const head = document.querySelector('.sg-running-head');
            const body = document.querySelector('.post-content');
            if (!head || !body) return null;
            const h = head.getBoundingClientRect();
            const b = body.getBoundingClientRect();
            return {
                display: getComputedStyle(head).display,
                headLeft: h.left, headRight: h.right,
                bodyLeft: b.left, bodyRight: b.right,
            };
        }"""
    )
    rh_issues = []
    if head_geom is None:
        rh_issues.append("running head or .post-content missing at 1440px")
    else:
        if head_geom["display"] == "none":
            rh_issues.append("running head is display:none at 1440px")
        if head_geom["headLeft"] < head_geom["bodyRight"]:
            rh_issues.append(
                "running head overlaps the article column "
                f"(left {head_geom['headLeft']:.0f} < "
                f"body right {head_geom['bodyRight']:.0f})"
            )
    if rh_issues:
        failures += 1
        print("FAIL  running head margin (1440px)")
        for issue in rh_issues:
            print(f"  {issue}")
    else:
        print(
            "ok    running head margin (1440px, "
            f"left {head_geom['headLeft']:.0f} ≥ "
            f"body right {head_geom['bodyRight']:.0f})"
        )
    wide.close()

    # 移动端列表行（≤640px）：桌面端的四列网格在窄屏下把序号与日期合并到标题上方
    # 的同一行（左序号、右日期，下一行才是标题与元信息）。静态 HTML 一模一样，
    # 只有在窄视口下量几何与 innerText 分隔，才能证明序号与日期既没重叠、也没和
    # 标题粘连成同一个词。
    narrow = browser.new_context(viewport={"width": 390, "height": 844})
    mob_page = narrow.new_page()
    mob_page.goto(base + "/", wait_until="networkidle")
    mob_page.wait_for_timeout(400)
    mob_entry = mob_page.evaluate(
        """() => {
            const entry = document.querySelector('.sg-entry');
            const num = entry && entry.querySelector('.sg-entry__number');
            const date = entry && entry.querySelector('.sg-entry__date');
            const main = entry && entry.querySelector('.sg-entry__main');
            const title = entry && entry.querySelector('h3');
            if (!entry || !num || !date || !main || !title) return null;
            const n = num.getBoundingClientRect();
            const d = date.getBoundingClientRect();
            const m = main.getBoundingClientRect();
            return {
                numRight: n.right,
                numBottom: n.bottom,
                dateLeft: d.left,
                dateBottom: d.bottom,
                mainTop: m.top,
                text: entry.innerText,
                numText: (num.innerText || '').trim(),
                dateText: (date.innerText || '').trim(),
                titleText: (title.innerText || '').trim(),
            };
        }"""
    )
    mob_issues = []
    if mob_entry is None:
        mob_issues.append(".sg-entry parts missing at 390px")
    else:
        if mob_entry["numRight"] >= mob_entry["dateLeft"]:
            mob_issues.append(
                "mobile entry number overlaps date "
                f"(number right {mob_entry['numRight']:.0f} ≥ "
                f"date left {mob_entry['dateLeft']:.0f})"
            )
        top_row_bottom = max(mob_entry["numBottom"], mob_entry["dateBottom"])
        if top_row_bottom > mob_entry["mainTop"] + 1:
            mob_issues.append(
                "mobile entry number/date row overlaps title block "
                f"(top row bottom {top_row_bottom:.0f} > "
                f"title top {mob_entry['mainTop']:.0f})"
            )
        glued_num_date = mob_entry["numText"] + mob_entry["dateText"]
        glued_date_title = mob_entry["dateText"] + mob_entry["titleText"]
        if glued_num_date in mob_entry["text"] or glued_date_title in mob_entry["text"]:
            mob_issues.append("mobile entry innerText lacks whitespace separation between number, date, and title")
    if mob_issues:
        failures += 1
        print("FAIL  mobile entry layout (390px)")
        for issue in mob_issues:
            print(f"  {issue}")
    else:
        print(
            "ok    mobile entry layout (390px, "
            f"number right {mob_entry['numRight']:.0f} < "
            f"date left {mob_entry['dateLeft']:.0f}, "
            f"header row ≤ title top {mob_entry['mainTop']:.0f})"
        )
    narrow.close()

    # 首页状态条每 6 秒自己换一条,所以必须能停(WCAG 2.2.2):有暂停键,
    # 不再用 aria-live 播报每一次轮换;指针停在上面、按下暂停键之后都不换;
    # 开了「减少动态效果」时一开始就停着。用 page.clock 快进,不真等。
    status_js = """() => {
        const strip = document.querySelector('.sg-now');
        if (!strip) return null;
        const items = Array.from(strip.querySelectorAll('.sg-now__item'));
        const toggle = strip.querySelector('.sg-now__toggle');
        const active = items.find((el) => el.classList.contains('is-active'));
        const box = toggle ? toggle.getBoundingClientRect() : null;
        return {
            total: items.length,
            live: strip.getAttribute('aria-live'),
            active: active ? (active.innerText || '').trim() : null,
            toggle: toggle ? {
                hidden: toggle.hidden,
                label: (toggle.getAttribute('aria-label') || '').trim(),
                pressed: toggle.getAttribute('aria-pressed'),
                width: box.width, height: box.height,
            } : null,
        };
    }"""
    now_issues = []
    for motion in ("no-preference", "reduce"):
        rot = browser.new_context(
            viewport={"width": 1440, "height": 900}, reduced_motion=motion
        )
        rp = rot.new_page()
        rp.clock.install()
        rp.goto(base + "/", wait_until="networkidle")
        st = rp.evaluate(status_js)
        if st is None or st["total"] < 2:
            now_issues.append(f"[{motion}] homepage status line missing or has < 2 items")
            rot.close()
            continue
        tog = st["toggle"]
        if st["live"] is not None:
            now_issues.append(f"[{motion}] .sg-now still has aria-live={st['live']!r}")
        if tog is None or tog["hidden"] or not tog["label"]:
            now_issues.append(f"[{motion}] pause button missing, hidden or unlabelled: {tog!r}")
            rot.close()
            continue
        if tog["width"] < 24 or tog["height"] < 24:
            now_issues.append(f"[{motion}] pause button is {tog['width']:.0f}×{tog['height']:.0f}px (< 24×24)")
        strip_box = rp.locator(".sg-now").bounding_box()
        if motion == "reduce":
            if tog["pressed"] != "true":
                now_issues.append("[reduce] status line should start paused (aria-pressed='true')")
            first = st["active"]
            rp.clock.run_for(13000)
            if rp.evaluate(status_js)["active"] != first:
                now_issues.append("[reduce] status line rotated by itself")
            rot.close()
            continue
        if tog["pressed"] != "false":
            now_issues.append(f"[no-preference] status line should start running, aria-pressed={tog['pressed']!r}")
        first = st["active"]
        rp.clock.run_for(6100)
        second = rp.evaluate(status_js)["active"]
        if second == first:
            now_issues.append("[no-preference] status line did not rotate after 6 s")
        rp.mouse.move(
            strip_box["x"] + strip_box["width"] / 2, strip_box["y"] + strip_box["height"] / 2
        )
        rp.clock.run_for(13000)
        if rp.evaluate(status_js)["active"] != second:
            now_issues.append("[no-preference] status line rotated under the pointer")
        rp.locator(".sg-now__toggle").click()
        rp.mouse.move(0, 0)
        held = rp.evaluate(status_js)
        rp.clock.run_for(13000)
        after = rp.evaluate(status_js)
        if held["toggle"]["pressed"] != "true" or after["active"] != held["active"]:
            now_issues.append("[no-preference] pause button did not stop the rotation")
        rp.locator(".sg-now__toggle").click()
        rp.mouse.move(0, 0)
        rp.clock.run_for(6100)
        resumed = rp.evaluate(status_js)
        if resumed["toggle"]["pressed"] != "false" or resumed["active"] == after["active"]:
            now_issues.append("[no-preference] pressing the button again did not resume the rotation")
        rot.close()
    if now_issues:
        failures += 1
        print("FAIL  status line pause (WCAG 2.2.2)")
        for issue in now_issues:
            print(f"  {issue}")
    else:
        print(
            "ok    status line pause (no aria-live; button stops it, pointer holds it, "
            "reduced motion starts paused)"
        )

    # 「减少动态效果」下:载入后没有任何动画在跑,也没有元素(含 ::before/::after)
    # 带着位移类过渡。不减少时入场动画必须还在,免得整段删掉也算通过。
    # 动效要写在 no-preference 里,不靠 reduce 下再抵消:抵消规则排在动画规则
    # 前面时会静默失效,body 淡入就这样在 reduce 下一直播着。
    motion_js = r"""() => {
        const MOTION = /^(all|transform|translate|scale|rotate|top|right|bottom|left|inset(-[a-z-]+)?|margin(-[a-z-]+)?|padding(-[a-z-]+)?|width|height|max-height|grid-template-rows|offset-distance)$/;
        const secs = (s) => s.split(',').map((x) => {
            x = x.trim();
            return x.endsWith('ms') ? parseFloat(x) / 1000 : parseFloat(x);
        });
        const name = (el) => el.tagName.toLowerCase()
            + (el.id ? '#' + el.id : '')
            + (el.classList.length ? '.' + Array.from(el.classList).slice(0, 2).join('.') : '');
        const found = [];
        for (const el of document.querySelectorAll('*')) {
            for (const pseudo of [null, '::before', '::after']) {
                const cs = getComputedStyle(el, pseudo);
                if (pseudo && (cs.content === 'none' || cs.content === 'normal')) continue;
                const durs = secs(cs.transitionDuration);
                cs.transitionProperty.split(',').forEach((prop, i) => {
                    prop = prop.trim();
                    if (durs[i % durs.length] > 0 && MOTION.test(prop)) {
                        found.push(name(el) + (pseudo || '') + ' transitions ' + prop);
                    }
                });
                if (cs.animationName && cs.animationName !== 'none') {
                    found.push(name(el) + (pseudo || '') + ' animates ' + cs.animationName);
                }
            }
        }
        const running = document.getAnimations().map((a) =>
            (a.animationName || a.transitionProperty || 'animation') + ' on '
            + (a.effect && a.effect.target ? name(a.effect.target) : '?'));
        return { found: Array.from(new Set(found)), running };
    }"""
    rm_issues = []
    rm_pages = ("/", "/posts/typography/", "/docs/", "/zh-cn/", "/404.html")
    for width in (1440, 390):
        rmc = browser.new_context(
            viewport={"width": width, "height": 900}, reduced_motion="reduce"
        )
        for path in rm_pages:
            pg = rmc.new_page()
            pg.goto(base + path, wait_until="networkidle")
            pg.wait_for_timeout(150)
            got = pg.evaluate(motion_js)
            for line in got["running"] + got["found"]:
                rm_issues.append(f"[reduce {width}px] {path}: {line}")
            pg.close()
        rmc.close()
    npc = browser.new_context(
        viewport={"width": 1440, "height": 900}, reduced_motion="no-preference"
    )
    pg = npc.new_page()
    pg.goto(base + "/", wait_until="networkidle")
    names = pg.evaluate(
        """() => {
            const entry = document.querySelector('.sg-entry');
            return [getComputedStyle(document.body).animationName,
                    entry ? getComputedStyle(entry).animationName : 'missing'];
        }"""
    )
    if names != ["sg-fade-in", "sg-rise"]:
        rm_issues.append(f"[no-preference] entrance animations missing: body/entry = {names}")
    npc.close()
    if rm_issues:
        failures += 1
        print("FAIL  reduced motion")
        for issue in rm_issues[:12]:
            print(f"  {issue}")
    else:
        print(
            f"ok    reduced motion ({len(rm_pages)} pages × 2 widths: nothing animates "
            "or slides; entrance animations still on without the preference)"
        )

    # 顶栏:三个语言链接同一字号;每个 view-transition-name 全页只出现一次。
    # 过渡名一重复,Chromium 就放弃整个 View Transition:语言链接曾和站名
    # 共用 site-brand,主题切换的圆形揭示和同源翻页淡入因此从未播过。
    vt_issues = []
    header_js = r"""() => {
        const names = {};
        for (const el of document.querySelectorAll('*')) {
            const n = getComputedStyle(el).viewTransitionName;
            if (n && n !== 'none') names[n] = (names[n] || 0) + 1;
        }
        const sizes = Array.from(document.querySelectorAll('.lang-switch a'))
            .map((a) => [a.textContent.trim(), getComputedStyle(a).fontSize]);
        return { dup: Object.entries(names).filter(([, c]) => c > 1), sizes };
    }"""
    vt_pages = ("/", "/posts/typography/", "/zh-cn/posts/typography/", "/ja/posts/typography/")
    for width in (1440, 390):
        hc = browser.new_context(viewport={"width": width, "height": 900})
        for path in vt_pages:
            pg = hc.new_page()
            pg.goto(base + path, wait_until="networkidle")
            got = pg.evaluate(header_js)
            for vt_name, count in got["dup"]:
                vt_issues.append(
                    f"[{width}px] {path}: view-transition-name {vt_name} on {count} elements"
                )
            if len({size for _, size in got["sizes"]}) > 1:
                vt_issues.append(f"[{width}px] {path}: language links differ in size {got['sizes']}")
            pg.close()
        hc.close()
    # 不减少动态效果时,点主题切换要真的走到圆形揭示(transition.ready 兑现),
    # 点站名翻到首页时新页面要收到同源过渡。
    vt_hook = r"""
    (() => {
        window.__sgVT = [];
        const hook = () => {
            if (!document.startViewTransition || document.__sgVTHooked) return;
            document.__sgVTHooked = true;
            const start = document.startViewTransition.bind(document);
            document.startViewTransition = (cb) => {
                const t = start(cb);
                t.ready.then(() => __sgVT.push('ready'), (e) => __sgVT.push(e.name + ': ' + e.message));
                return t;
            };
        };
        hook();
        document.addEventListener('DOMContentLoaded', hook);
        window.addEventListener('pagereveal', (e) => {
            sessionStorage.setItem('sg-reveal', e.viewTransition ? 'transition' : 'none');
        });
    })();
    """
    tc = browser.new_context(
        viewport={"width": 1440, "height": 900}, reduced_motion="no-preference"
    )
    pg = tc.new_page()
    pg.add_init_script(vt_hook)
    pg.goto(base + "/posts/typography/", wait_until="networkidle")
    if pg.evaluate("typeof document.startViewTransition === 'function'"):
        pg.wait_for_timeout(600)
        pg.click("#theme-toggle")
        pg.wait_for_timeout(700)
        toggle = pg.evaluate("window.__sgVT")
        if toggle != ["ready"]:
            vt_issues.append(f"theme toggle transition did not start: {toggle}")
        pg.click(".logo > a")
        pg.wait_for_load_state("networkidle")
        pg.wait_for_timeout(400)
        reveal = pg.evaluate("sessionStorage.getItem('sg-reveal')")
        if reveal != "transition":
            vt_issues.append(f"page-to-page transition did not run (pagereveal: {reveal})")
    tc.close()
    if vt_issues:
        failures += 1
        print("FAIL  header and view transitions")
        for issue in vt_issues[:12]:
            print(f"  {issue}")
    else:
        print(
            f"ok    header and view transitions ({len(vt_pages)} pages × 2 widths: language "
            "links one size, no repeated transition names; toggle and page transitions run)"
        )

    # 字阶:页面上看得见的字只取九级字号。SVG 图内文字、代码、KaTeX 与只给读屏的
    # 标题不在此列。浏览器自带的默认字号(表单控件 13.33px、h2 的 1.5em、上标的
    # smaller)也会被抓出来——它们不经过主题的样式表,只有渲染后才看得见。
    scale = {
        1440: {12, 14, 18, 22, 28, 36, 46, 72, 132},
        390: {12, 14, 17, 20, 24, 28, 32, 40, 72},
    }
    scale_js = r"""() => {
        const skip = 'svg, pre, code, kbd, samp, .katex, .sg-visually-hidden';
        const label = (e) => e.tagName.toLowerCase()
            + (e.classList.length ? '.' + Array.from(e.classList).join('.') : '');
        const found = {};
        const note = (el, size, pseudo) => {
            const where = (el.parentElement ? label(el.parentElement) + '>' : '') + label(el) + pseudo;
            (found[size] = found[size] || new Set()).add(where);
        };
        for (const el of document.body.querySelectorAll('*')) {
            if (el.closest(skip)) continue;
            if (!el.checkVisibility({ visibilityProperty: true, checkVisibilityCSS: true })) continue;
            const box = el.getBoundingClientRect();
            if (box.width === 0 || box.height === 0) continue;
            const cs = getComputedStyle(el);
            if (Array.from(el.childNodes).some((n) => n.nodeType === 3 && n.textContent.trim())) {
                note(el, cs.fontSize, '');
            }
            for (const pseudo of ['::before', '::after']) {
                const ps = getComputedStyle(el, pseudo);
                const content = ps.content === 'none' || ps.content === 'normal' ? '' : ps.content;
                if (ps.display !== 'none' && /[^\s"']/.test(content)) note(el, ps.fontSize, pseudo);
            }
            if (cs.display === 'list-item' && cs.listStyleType !== 'none') {
                note(el, getComputedStyle(el, '::marker').fontSize, '::marker');
            }
        }
        return Object.fromEntries(
            Object.entries(found).map(([size, where]) => [size, Array.from(where).slice(0, 3)])
        );
    }"""
    scale_issues = []
    for width, steps in scale.items():
        sc = browser.new_context(viewport={"width": width, "height": 900}, reduced_motion="reduce")
        for name, path, selector, allowed_status in PAGES:
            pg = sc.new_page()
            pg.goto(base + path, wait_until="networkidle")
            for size, where in pg.evaluate(scale_js).items():
                if round(float(size.removesuffix("px")), 2) not in steps:
                    scale_issues.append(f"[{width}px] {path or '/'}: {size} on {', '.join(where)}")
            pg.close()
        sc.close()
    if scale_issues:
        failures += 1
        print("FAIL  type scale")
        for issue in scale_issues[:12]:
            print(f"  {issue}")
        print(f"  allowed: {sorted(scale[1440])} at 1440px, {sorted(scale[390])} at 390px")
    else:
        print(
            f"ok    type scale ({len(PAGES)} pages × 2 widths: every rendered size is "
            "one of the nine steps)"
        )

    # 三色墨各守一职:朱砂给会回应的,墨绿给传递信息的(导航也算),琥珀给发光的。
    # 静止时(无悬停、无焦点)逐页查三条:朱砂只落在导航以外的可交互元素、读者
    # 亲手选中的状态(.is-selected / .is-pointed / aria-pressed)或插图里;琥珀
    # 不落在任何可交互元素上;可交互元素上的墨绿只出现在导航里(脚注回链算页内
    # 导航)。滚过 700px 再查,阅读进度条与目录当前节都在场。
    ink_js = r"""() => {
        const probe = document.createElement('span');
        document.body.appendChild(probe);
        const rgb = (v) => { probe.style.color = v; return getComputedStyle(probe).color; };
        const triple = (c) => (c.match(/[\d.]+/g) || []).slice(0, 3).map(Number).join(',');
        const inks = {
            vermilion: triple(rgb('var(--sg-red)')),
            green: triple(rgb('var(--sg-green)')),
            amber: getComputedStyle(document.documentElement).getPropertyValue('--sg-amber-rgb').replace(/\s/g, ''),
        };
        probe.remove();
        const carries = (value, ink) => {
            for (const m of (value || '').matchAll(/rgba?\(([^)]*)\)/g)) {
                const parts = m[1].split(/[\s,\/]+/).filter(Boolean).map(Number);
                if (parts.slice(0, 3).join(',') === inks[ink] && (parts.length < 4 || parts[3] > 0)) return true;
            }
            return false;
        };
        const INTERACTIVE = 'a[href], button, summary, input, select, textarea, label, '
            + '[tabindex]:not([tabindex="-1"]), [role="button"], [role="link"], [role="tab"]';
        const NAV = 'nav, [role="navigation"], #menu, .lang-switch, .toc, .sg-toc, .paginav, .post-tags, '
            + '.sg-pagination, .pagination, .terms-tags, .sg-series, .footnote-backref';
        const CHOSEN = '.is-selected, .is-pointed, [aria-pressed="true"]';
        const FIGURE = '.sg-figure, .sg-index--illustrated, .sg-bookshelf, .sg-mermaid';
        const label = (e) => e.tagName.toLowerCase()
            + (e.classList && e.classList.length ? '.' + Array.from(e.classList).join('.') : '');
        const SHAPES = new Set(['path', 'circle', 'rect', 'line', 'polyline', 'polygon', 'ellipse', 'text', 'use']);
        const found = new Set();
        const judge = (el, pseudo, prop, ink) => {
            const active = !!el.closest(INTERACTIVE);
            const nav = !!el.closest(NAV);
            let wrong = '';
            if (ink === 'vermilion' && !((active && !nav) || el.closest(CHOSEN) || el.closest(FIGURE))) {
                wrong = nav ? 'vermilion at rest in navigation' : 'vermilion on something that does not respond';
            } else if (ink === 'amber' && active) {
                wrong = 'amber on something interactive';
            } else if (ink === 'green' && active && !nav) {
                wrong = 'ink-green on an interactive element outside navigation';
            }
            if (wrong) {
                const where = (el.parentElement ? label(el.parentElement) + '>' : '') + label(el) + pseudo;
                found.add(`${wrong}: ${where} (${prop})`);
            }
        };
        const scan = (el, cs, pseudo, text, shape) => {
            for (const ink of Object.keys(inks)) {
                if (text && carries(cs.color, ink)) judge(el, pseudo, 'color', ink);
                if (carries(cs.backgroundColor, ink) || carries(cs.backgroundImage, ink)) judge(el, pseudo, 'background', ink);
                for (const side of ['top', 'right', 'bottom', 'left']) {
                    const style = cs.getPropertyValue(`border-${side}-style`);
                    if (style !== 'none' && style !== 'hidden'
                        && parseFloat(cs.getPropertyValue(`border-${side}-width`)) > 0
                        && carries(cs.getPropertyValue(`border-${side}-color`), ink)) judge(el, pseudo, `border-${side}`, ink);
                }
                if (cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0 && carries(cs.outlineColor, ink)) judge(el, pseudo, 'outline', ink);
                if (text && cs.textDecorationLine !== 'none' && carries(cs.textDecorationColor, ink)) judge(el, pseudo, 'underline', ink);
                if (shape && carries(cs.fill, ink)) judge(el, pseudo, 'fill', ink);
                if (shape && cs.stroke !== 'none' && parseFloat(cs.strokeWidth) > 0 && carries(cs.stroke, ink)) judge(el, pseudo, 'stroke', ink);
            }
        };
        for (const el of document.body.querySelectorAll('*')) {
            if (!el.checkVisibility({ visibilityProperty: true, opacityProperty: true, checkVisibilityCSS: true })) continue;
            const box = el.getBoundingClientRect();
            if (box.width === 0 && box.height === 0) continue;
            const cs = getComputedStyle(el);
            const shape = SHAPES.has(el.tagName.toLowerCase());
            const text = shape || Array.from(el.childNodes).some((n) => n.nodeType === 3 && n.textContent.trim());
            scan(el, cs, '', text, shape);
            for (const pseudo of ['::before', '::after']) {
                const ps = getComputedStyle(el, pseudo);
                if (ps.display === 'none' || ps.content === 'none' || ps.content === 'normal') continue;
                if (ps.opacity === '0' || ps.visibility === 'hidden') continue;
                scan(el, ps, pseudo, /[^\s"']/.test(ps.content), false);
            }
            if (cs.display === 'list-item' && cs.listStyleType !== 'none') {
                const marker = getComputedStyle(el, '::marker');
                for (const ink of Object.keys(inks)) if (carries(marker.color, ink)) judge(el, '::marker', 'color', ink);
            }
        }
        return Array.from(found);
    }"""
    ink_issues = []
    for width in (1440, 390):
        ic = browser.new_context(viewport={"width": width, "height": 900}, reduced_motion="reduce")
        for name, path, selector, allowed_status in PAGES:
            pg = ic.new_page()
            pg.goto(base + path, wait_until="networkidle")
            pg.evaluate("window.scrollTo(0, 700)")
            pg.wait_for_timeout(300)
            for theme in THEMES:
                pg.evaluate("(t) => document.documentElement.setAttribute('data-theme', t)", theme)
                pg.wait_for_timeout(100)
                for issue in pg.evaluate(ink_js):
                    ink_issues.append(f"[{width}px {theme}] {path or '/'}: {issue}")
            pg.close()
        ic.close()
    if ink_issues:
        failures += 1
        print("FAIL  ink roles")
        for issue in sorted(set(ink_issues))[:12]:
            print(f"  {issue}")
    else:
        print(
            f"ok    ink roles ({len(PAGES)} pages × 2 widths × {len(THEMES)} palettes: vermilion "
            "only where something responds, ink-green on navigation, amber never on a control)"
        )

    # 纸纹在字底下:2.8% 的噪点画在 body 与页眉的背景里,字、图片和代码块都压在它
    # 上面。曾有一层 fixed 全屏的 body::before(z-index 500)盖在整页之上,只因
    # print.css 里一条漏在 @media print 外的 display: none 才一直没露面;那条规则
    # 收回 @media print 之后,噪点就压到了字上。逐页查两件事:body 与 .header 的
    # 背景里有噪点;没有 fixed 元素或 ::before/::after 以 z-index ≥ 0 盖住半屏以上。
    grain_js = r"""() => {
        const label = (e) => e.tagName.toLowerCase()
            + (e.id ? '#' + e.id : '')
            + (e.classList.length ? '.' + Array.from(e.classList).join('.') : '');
        const issues = [];
        for (const [name, el] of [['body', document.body], ['.header', document.querySelector('.header')]]) {
            if (el && !/feTurbulence/.test(getComputedStyle(el).backgroundImage)) {
                issues.push(`no paper grain in the ${name} background`);
            }
        }
        const half = innerWidth * innerHeight / 2;
        const covers = (cs) => {
            if (cs.position !== 'fixed' || cs.visibility === 'hidden' || parseFloat(cs.opacity) === 0) return false;
            if ((cs.zIndex === 'auto' ? 0 : parseInt(cs.zIndex, 10)) < 0) return false;
            return parseFloat(cs.width) * parseFloat(cs.height) >= half;
        };
        for (const el of [document.documentElement, ...document.documentElement.querySelectorAll('*')]) {
            if (!el.checkVisibility({ checkVisibilityCSS: true })) continue;
            const cs = getComputedStyle(el);
            if (covers(cs)) {
                issues.push(`${label(el)} is a fixed layer over the page (z-index ${cs.zIndex}, ${cs.width} × ${cs.height})`);
            }
            for (const pseudo of ['::before', '::after']) {
                const ps = getComputedStyle(el, pseudo);
                if (ps.display === 'none' || ps.content === 'none' || ps.content === 'normal') continue;
                if (covers(ps)) {
                    issues.push(`${label(el)}${pseudo} is a fixed layer over the page (z-index ${ps.zIndex}, ${ps.width} × ${ps.height})`);
                }
            }
        }
        return issues;
    }"""
    grain_issues = []
    for width in (1440, 390):
        gc = browser.new_context(viewport={"width": width, "height": 900}, reduced_motion="reduce")
        for name, path, selector, allowed_status in PAGES:
            pg = gc.new_page()
            pg.goto(base + path, wait_until="networkidle")
            pg.evaluate("window.scrollTo(0, 700)")
            pg.wait_for_timeout(300)
            for theme in THEMES:
                pg.evaluate("(t) => document.documentElement.setAttribute('data-theme', t)", theme)
                for issue in pg.evaluate(grain_js):
                    grain_issues.append(f"[{width}px {theme}] {path or '/'}: {issue}")
            pg.close()
        gc.close()
    if grain_issues:
        failures += 1
        print("FAIL  paper grain")
        for issue in sorted(set(grain_issues))[:12]:
            print(f"  {issue}")
    else:
        print(
            f"ok    paper grain ({len(PAGES)} pages × 2 widths × {len(THEMES)} palettes: the grain sits "
            "in the body and header backgrounds, no fixed layer covers the page)"
        )

    # 表格,390px 下量两件事。中日文按字断行:PaperMod 的 reset 给 table 设了
    # word-break: keep-all,中日文没有空格,单元格只能在标点处断:文档页的任务表
    # 在手机上宽到 598px,日文版在桌面上也溢出 720px 的正文栏;zh-cn 与 ja 页面里
    # 的每张表都要算出 word-break: normal。放得下:PaperMod 给每个单元格的
    # min-width: 80px 和行内代码的左右外边距曾让英文文档页的任务表宽出 7px;
    # 每张表都不能比正文栏宽。API 参考除外:它的表以参数名为列,在自己的框里横向滚动。
    cjk_issues = []
    cjc = browser.new_context(viewport={"width": 390, "height": 844}, reduced_motion="reduce")
    cjk_tables = 0
    fit_tables = 0
    for name, path, selector, allowed_status in PAGES:
        cjk = path.startswith(("/zh-cn/", "/ja/"))
        pg = cjc.new_page()
        pg.goto(base + path, wait_until="networkidle")
        tables = pg.evaluate(
            """() => [...document.querySelectorAll('.post-content table')].map((t, i) => ({
                i, wb: getComputedStyle(t).wordBreak, scroll: t.scrollWidth, client: t.clientWidth }))"""
        )
        if cjk:
            cjk_tables += len(tables)
        if path != "/api/":
            fit_tables += len(tables)
        for t in tables:
            if cjk and t["wb"] != "normal":
                cjk_issues.append(f"{path}: table #{t['i']} has word-break: {t['wb']}")
            if path != "/api/" and t["scroll"] > t["client"]:
                cjk_issues.append(
                    f"{path}: table #{t['i']} is {t['scroll']}px wide in a {t['client']}px column"
                )
        pg.close()
    cjc.close()
    if cjk_tables == 0:
        cjk_issues.append("no table found on the zh-cn and ja pages; the check measured nothing")
    if fit_tables <= cjk_tables:
        cjk_issues.append("no table found outside the zh-cn and ja pages; the width check measured too little")
    if cjk_issues:
        failures += 1
        print("FAIL  tables")
        for issue in cjk_issues[:12]:
            print(f"  {issue}")
    else:
        print(
            f"ok    tables ({fit_tables} tables fit a 390px screen, the API reference excepted; "
            f"the {cjk_tables} on zh-cn and ja pages break between characters)"
        )

    # 页内链接把焦点交给目标(上游 PaperMod 1181196):按过「跳到正文」、引注、目录
    # 小节之后,下一次 Tab 从目标往下走,不回到刚按过的链接,也不跳回页首。边注宽度
    # (≥1280px)下尾注整块 display:none,引注落到页边那条边注上,边注随之指向;从回链
    # 回来,下一次 Tab 回到引注。落点不是控件,不画焦点环。全程用键盘按 Tab 与 Enter。
    kb_now = """() => { const a = document.activeElement;
        if (!a || a === document.body) return 'nothing';
        return a.tagName.toLowerCase() + (a.id ? '#' + a.id : '')
            + (a.classList.length ? '.' + [...a.classList].join('.') : ''); }"""
    kb_landed = """(sel) => { const a = document.activeElement;
        if (!a || !a.matches(sel)) return 'is not focused';
        const r = a.getBoundingClientRect();
        if (!(r.height > 0 && r.bottom > 0 && r.top < innerHeight)) return 'is focused but off screen';
        if (getComputedStyle(a).outlineStyle !== 'none') return 'draws a focus ring';
        return ''; }"""
    kb_after = """(sel) => { const t = document.querySelector(sel), a = document.activeElement;
        return !!t && !!a && a !== t
            && (t.contains(a) || !!(t.compareDocumentPosition(a) & Node.DOCUMENT_POSITION_FOLLOWING)); }"""
    kb_issues = []
    for width in (1440, 390):
        kc = browser.new_context(viewport={"width": width, "height": 900}, reduced_motion="reduce")
        pg = kc.new_page()
        thrown = []
        pg.on("pageerror", lambda exc: thrown.append(str(exc)))
        tag = f"[{width}px]"

        def press(key, at=None):
            if at:
                pg.focus(at)
            pg.keyboard.press(key)
            pg.wait_for_timeout(150)

        def landed(sel, what):
            why = pg.evaluate(kb_landed, sel)
            if why:
                kb_issues.append(f"{tag} {what}: {sel} {why}; focus is on {pg.evaluate(kb_now)}")
            return not why

        def next_after(sel, what):
            press("Tab")
            if not pg.evaluate(kb_after, sel):
                kb_issues.append(f"{tag} {what}: the next Tab lands on {pg.evaluate(kb_now)}, not after {sel}")

        pg.goto(base + "/posts/typography/", wait_until="networkidle")
        pg.wait_for_timeout(300)
        # 跳到正文
        press("Tab")
        if pg.evaluate("document.activeElement.matches('a.skip-link')"):
            press("Enter")
            if landed("#main-content", "skip link"):
                next_after("#main-content", "skip link")
        else:
            kb_issues.append(f"{tag} the first Tab lands on {pg.evaluate(kb_now)}, not the skip link")
        # 引注 → 尾注或边注 → 回链 → 引注
        note = '.sidenote[data-for="fn:1"]' if width >= 1280 else '.footnotes li[id="fn:1"]'
        ref = 'a.footnote-ref[href="#fn:1"]'
        press("Enter", at=ref)
        if landed(note, "footnote 1"):
            if width >= 1280 and not pg.evaluate(f"document.querySelector('{note}').classList.contains('is-pointed')"):
                kb_issues.append(f"{tag} footnote 1: the sidenote it reached is not pointed")
            press("Tab")
            if pg.evaluate(f"document.activeElement.matches('{note} a.footnote-backref')"):
                press("Enter")
                press("Tab")
                if not pg.evaluate(f"document.activeElement.matches('{ref}')"):
                    kb_issues.append(
                        f"{tag} footnote 1: after its back link the next Tab lands on {pg.evaluate(kb_now)}, not the reference"
                    )
                if pg.evaluate("!!document.querySelector('.sidenote.is-pointed')"):
                    kb_issues.append(f"{tag} footnote 1: the sidenote stays pointed after focus left it")
            else:
                kb_issues.append(f"{tag} footnote 1: the next Tab lands on {pg.evaluate(kb_now)}, not the note's back link")
        # 目录小节:宽屏是浮动目录页签,窄屏是正文里的折叠目录
        pg.goto(base + "/posts/typography/", wait_until="networkidle")
        tab = ".sg-toc__toggle:not(.sg-toc__toggle--series)"
        if pg.is_visible(tab):
            pg.click(tab)
            entry = '#sg-toc-panel a[href="#table"]'
        else:
            pg.click(".toc summary")
            entry = '.toc a[href="#table"]'
        press("Enter", at=entry)
        if landed("h2#table", "TOC entry"):
            next_after("h2#table", "TOC entry")
        # 回到顶部
        pg.evaluate("window.scrollTo(0, 3000)")
        pg.wait_for_timeout(300)
        press("Enter", at="#top-link")
        press("Tab")
        if pg.evaluate("window.scrollY") > 0 or not pg.evaluate("document.activeElement.matches('a.skip-link')"):
            kb_issues.append(
                f"{tag} back to top: scrollY is {pg.evaluate('window.scrollY')} and the next Tab lands on {pg.evaluate(kb_now)}"
            )
        for exc in thrown:
            kb_issues.append(f"{tag} uncaught {exc[:100]}")
        kc.close()
    if kb_issues:
        failures += 1
        print("FAIL  in-page links")
        for issue in kb_issues[:12]:
            print(f"  {issue}")
    else:
        print(
            "ok    in-page links (2 widths: the skip link, a footnote and its back link, a TOC entry "
            "and back to top each hand focus to where they lead)"
        )

    # 排版微节奏:三语排版样例页(1440px 与 390px)共同守住四件事:
    # 1) 标题亲疏比(h2/h3 顶距 / 底距 >= 1.8,首元素与开篇题记后首节除外);
    # 2) 上下标(含脚注号)用 line-height: 0 + baseline,不撑开所在行的行距;
    # 3) 只使用随包交付的字重(400 / 700),不再出现悬空 500 / 600;
    # 4) 暗色开启 antialiased 光学校准、亮色保留原生渲染,且元信息旧式数字走标准属性。
    typo_js = r"""() => {
        const issues = [];
        const visible = (el) => {
            if (!el.checkVisibility({ visibilityProperty: true, checkVisibilityCSS: true })) return false;
            const r = el.getBoundingClientRect();
            return r.width > 0 && r.height > 0;
        };
        const label = (e) => e.tagName.toLowerCase()
            + (e.classList.length ? '.' + Array.from(e.classList).slice(0, 2).join('.') : '');

        let headings = 0;
        for (const h of document.querySelectorAll('.post-content h2, .post-content h3')) {
            if (!visible(h)) continue;
            if (h.matches('.post-content > :first-child, .post-content > blockquote:first-child + h2')) continue;
            const cs = getComputedStyle(h);
            const mt = parseFloat(cs.marginTop);
            const mb = parseFloat(cs.marginBottom);
            headings++;
            if (!(mb > 0 && mt / mb >= 1.8)) {
                issues.push(`${label(h)} proximity ratio ${(mb > 0 ? mt / mb : 0).toFixed(2)} < 1.8 (top ${mt}px, bottom ${mb}px)`);
            }
        }

        let sups = 0;
        const checkedBlocks = new Set();
        for (const el of document.querySelectorAll('.post-content sup, .post-content sub')) {
            if (el.closest('.katex, svg')) continue;
            if (!visible(el)) continue;
            sups++;
            const cs = getComputedStyle(el);
            if (cs.lineHeight !== '0px') {
                issues.push(`${label(el)} line-height is ${cs.lineHeight} (expected 0px)`);
            }
            if (cs.verticalAlign !== 'baseline') {
                issues.push(`${label(el)} vertical-align is ${cs.verticalAlign} (expected baseline)`);
            }
            const block = el.closest('p, li');
            if (!block || checkedBlocks.has(block) || block.querySelector('.katex')) continue;
            checkedBlocks.add(block);
            const expectedLH = parseFloat(getComputedStyle(block).lineHeight);
            if (!(expectedLH > 0)) continue;
            const walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT, {
                acceptNode(node) {
                    if (!node.textContent || !node.textContent.trim()) return NodeFilter.FILTER_REJECT;
                    const p = node.parentElement;
                    if (!p || p.closest('p, li') !== block || p.closest('.sidenote, sup, sub')) return NodeFilter.FILTER_REJECT;
                    return NodeFilter.FILTER_ACCEPT;
                },
            });
            const lineTops = [];
            let node;
            while ((node = walker.nextNode())) {
                const range = document.createRange();
                range.selectNodeContents(node);
                for (const rect of range.getClientRects()) {
                    if (rect.width < 1 || rect.height < 1) continue;
                    const prev = lineTops.find((t) => Math.abs(t - rect.top) < expectedLH * 0.45);
                    if (prev === undefined) lineTops.push(rect.top);
                }
            }
            lineTops.sort((a, b) => a - b);
            for (let i = 1; i < lineTops.length; i++) {
                const step = lineTops[i] - lineTops[i - 1];
                if (Math.abs(step - expectedLH) > 2.5) {
                    issues.push(`${label(block)} line step ${step.toFixed(1)}px drifts from ${expectedLH.toFixed(1)}px`);
                    break;
                }
            }
        }

        const skipWeight = 'svg, pre, code, kbd, samp, .katex, .sg-visually-hidden';
        for (const el of document.body.querySelectorAll('*')) {
            if (el.closest(skipWeight) || !visible(el)) continue;
            if (!Array.from(el.childNodes).some((n) => n.nodeType === 3 && n.textContent.trim())) continue;
            const w = getComputedStyle(el).fontWeight;
            if (w === '500' || w === '600') {
                issues.push(`${label(el)} uses unshipped font-weight ${w}`);
            }
        }

        const meta = document.querySelector('.post-meta');
        if (meta) {
            const mcs = getComputedStyle(meta);
            if (mcs.fontFeatureSettings !== 'normal') {
                issues.push(`.post-meta uses raw font-feature-settings: ${mcs.fontFeatureSettings}`);
            }
            if (!mcs.fontVariantNumeric.includes('oldstyle-nums')) {
                issues.push(`.post-meta missing oldstyle-nums (got ${mcs.fontVariantNumeric})`);
            }
        }

        if (getComputedStyle(document.body).fontSynthesisWeight !== 'none') {
            issues.push(`body font-synthesis-weight is ${getComputedStyle(document.body).fontSynthesisWeight} (expected none)`);
        }

        for (const sel of ['.post-content code', '.post-content pre code']) {
            const codeEl = document.querySelector(sel);
            if (!codeEl) {
                issues.push(`${sel} missing from typography page`);
                continue;
            }
            const ccs = getComputedStyle(codeEl);
            if (!ccs.fontFamily.includes('IBM Plex Mono')) {
                issues.push(`${sel} missing IBM Plex Mono stack (got ${ccs.fontFamily})`);
            }
            if (!ccs.fontVariantNumeric.includes('slashed-zero')) {
                issues.push(`${sel} missing slashed-zero (got ${ccs.fontVariantNumeric})`);
            }
        }

        const tbl = document.querySelector('.post-content table');
        if (tbl && !getComputedStyle(tbl).fontVariantNumeric.includes('tabular-nums')) {
            issues.push(`.post-content table missing tabular-nums (got ${getComputedStyle(tbl).fontVariantNumeric})`);
        }

        return { headings, sups, issues };
    }"""
    typo_pages = ("/posts/typography/", "/zh-cn/posts/typography/", "/ja/posts/typography/")
    typo_issues = []
    typo_headings = 0
    typo_sups = 0
    for width in (1440, 390):
        tyc = browser.new_context(viewport={"width": width, "height": 900}, reduced_motion="reduce")
        for path in typo_pages:
            pg = tyc.new_page()
            pg.goto(base + path, wait_until="networkidle")
            pg.wait_for_timeout(300)
            got = pg.evaluate(typo_js)
            typo_headings += got["headings"]
            typo_sups += got["sups"]
            if got["headings"] == 0:
                typo_issues.append(f"[{width}px] {path}: no h2/h3 headings measured")
            if got["sups"] == 0:
                typo_issues.append(f"[{width}px] {path}: no sup/sub markers measured")
            for issue in got["issues"]:
                typo_issues.append(f"[{width}px] {path}: {issue}")
            for theme in THEMES:
                pg.evaluate("(t) => document.documentElement.setAttribute('data-theme', t)", theme)
                sm = pg.evaluate("getComputedStyle(document.body).webkitFontSmoothing")
                if theme == "light" and sm == "antialiased":
                    typo_issues.append(f"[{width}px {theme}] {path}: light mode should keep native smoothing (got {sm})")
                if theme == "dark" and sm != "antialiased":
                    typo_issues.append(f"[{width}px {theme}] {path}: dark mode should use antialiased smoothing (got {sm})")
            pg.close()
        tyc.close()
    if typo_issues:
        failures += 1
        print("FAIL  typography rhythm")
        for issue in sorted(set(typo_issues))[:12]:
            print(f"  {issue}")
    else:
        print(
            f"ok    typography rhythm ({len(typo_pages)} pages × 2 widths: {typo_headings} headings ≥ 1.8× proximity, "
            f"{typo_sups} sup/sub zero line-height jitter, shipped weights only, dark-only antialiased smoothing)"
        )

    # 可选视觉样张采集:设了 SMOKE_SCREENSHOT_DIR 时,在 PR 烟测阶段顺手导出
    # 首页与三语排版页的亮/暗双模 PNG(只进 CI artifact,不提交进 Git 仓库)。
    import json
    import os
    from pathlib import Path

    shot_dir_raw = os.environ.get("SMOKE_SCREENSHOT_DIR", "").strip()
    if shot_dir_raw:
        shot_dir = Path(shot_dir_raw)
        shot_dir.mkdir(parents=True, exist_ok=True)
        shot_specs = [
            ("home", "/", 1440, 900, ("light", "dark"), False),
            ("typography-en", "/posts/typography/", 1440, 900, ("light", "dark"), True),
            ("typography-zh", "/zh-cn/posts/typography/", 1440, 900, ("light", "dark"), True),
            ("typography-ja", "/ja/posts/typography/", 1440, 900, ("light", "dark"), True),
            ("home", "/", 390, 844, ("dark",), False),
            ("typography-en", "/posts/typography/", 390, 844, ("dark",), True),
        ]
        shot_records = []
        for slug, path, width, height, themes, full_page in shot_specs:
            sc_ctx = browser.new_context(
                viewport={"width": width, "height": height},
                device_scale_factor=1,
                reduced_motion="reduce",
            )
            pg = sc_ctx.new_page()
            pg.goto(base + path, wait_until="networkidle")
            pg.add_style_tag(
                content="*, *::before, *::after { transition: none !important; animation: none !important; }"
            )
            pg.wait_for_timeout(300)
            for theme in themes:
                pg.evaluate("(t) => document.documentElement.setAttribute('data-theme', t)", theme)
                pg.wait_for_timeout(150)
                fname = f"sigil-{slug}-{theme}-{width}.png"
                out_path = shot_dir / fname
                pg.screenshot(path=str(out_path), full_page=full_page)
                shot_records.append(
                    {
                        "file": fname,
                        "path": path,
                        "theme": theme,
                        "viewport": f"{width}x{height}",
                        "fullPage": full_page,
                        "bytes": out_path.stat().st_size,
                    }
                )
            pg.close()
            sc_ctx.close()
        (shot_dir / "specimen-summary.json").write_text(
            json.dumps({"shots": shot_records}, indent=2) + "\n", encoding="utf-8"
        )
        total_kb = sum(r["bytes"] for r in shot_records) // 1024
        print(f"ok    visual specimen ({len(shot_records)} PNGs, {total_kb} KB total -> {shot_dir})")

    ctx.close()
    browser.close()

if failures:
    print(f"\nsmoke: FAIL — {failures} page(s) with errors")
    sys.exit(1)
print(
    f"\nsmoke: all {len(PAGES)} pages clean in {len(THEMES)} themes "
    f"({len(PAGES) * len(THEMES)} axe audits, 0 violations, "
    f"axe-core {axe_core_version})"
)
PY
