#!/usr/bin/env node
/**
 * WCAG contrast audit for Sigil's palette.
 *
 * Sigil's colors are literal hex values in two mode blocks (.theme-light /
 * .theme-dark) of sigil.css — no token graph to resolve. The audit reads the
 * two blocks, computes WCAG 2.x ratios for a fixed matrix of role pairs, and
 * fails the run when a pair drops below its locked threshold: the point is to
 * catch regressions (a "slightly softer" gray that quietly breaks a role),
 * not to grade the design. Thresholds below lock the 1.0 palette.
 *
 * Usage: node scripts/audit-contrast.mjs [--verbose]
 * Exits 1 when any pair falls below threshold.
 */

import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";

const verbose = process.argv.includes("--verbose");
const here = fileURLToPath(new URL(".", import.meta.url));
const css = await readFile(here + "../assets/css/extended/sigil.css", "utf8");

function block(selector) {
  const esc = (x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const re = new RegExp(`${esc(selector)}\\s*\\{([^}]*)\\}`);
  const m = css.match(re);
  if (!m) throw new Error(`block not found: ${selector}`);
  const out = {};
  for (const mm of m[1].matchAll(/--([a-z0-9-]+)\s*:\s*(#[0-9a-fA-F]{3,8})\s*;/g)) {
    out[mm[1]] = mm[2];
  }
  return out;
}

const light = block(":root"); // 首个 :root 即亮色基线(调色盘+布局变量)
const dark = block(':root[data-theme="dark"]');

function rgb(hex) {
  let h = hex.replace("#", "");
  if (h.length === 3) h = [...h].map((c) => c + c).join("");
  return [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16) / 255);
}
function lum([r, g, b]) {
  const f = (c) => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
  return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
}
function ratio(fg, bg) {
  const [a, b] = [lum(fg), lum(bg)].sort((x, y) => y - x);
  return (a + 0.05) / (b + 0.05);
}

// APCA-W3 0.0.98G-4g perceptual lightness contrast (Lc). Positive = dark on
// light; negative = light on dark. Informational telemetry alongside WCAG 2.x.
function apcaLc([fr, fg, fb], [br, bg, bb]) {
  const toY = (r, g, b) =>
    0.2126729 * r ** 2.4 + 0.7151522 * g ** 2.4 + 0.072175 * b ** 2.4;
  let yTxt = toY(fr, fg, fb);
  let yBg = toY(br, bg, bb);
  const blkThrs = 0.022;
  const blkClmp = 1.414;
  if (yTxt <= blkThrs) yTxt += (blkThrs - yTxt) ** blkClmp;
  if (yBg <= blkThrs) yBg += (blkThrs - yBg) ** blkClmp;
  if (Math.abs(yBg - yTxt) < 0.0005) return 0;
  if (yBg > yTxt) {
    const sapc = (yBg ** 0.56 - yTxt ** 0.57) * 1.14;
    return sapc < 0.1 ? 0 : (sapc - 0.027) * 100;
  }
  const sapc = (yBg ** 0.65 - yTxt ** 0.62) * 1.14;
  return sapc > -0.1 ? 0 : (sapc + 0.027) * 100;
}

/* role pairs: [mode, fg token, bg token, min ratio, label]
   阈值即契约:调色盘有意变淡时,先改这里再改色值,审过才算数。 */
const PAIRS = [
  ["light", "primary", "theme", 4.5, "正文 / 纸面"],
  ["light", "primary", "entry", 4.5, "正文 / 卡面"],
  ["light", "content", "theme", 4.5, "正文内容 / 纸面"],
  ["light", "sg-note", "theme", 4.5, "旁注 / 纸面"],
  ["light", "secondary", "theme", 4.5, "次级文本 / 纸面"],
  ["light", "sg-red", "theme", 4.0, "链接朱砂"],
  ["light", "sg-green", "theme", 4.0, "类别墨绿"],
  ["dark", "primary", "theme", 4.5, "正文 / 夜幕"],
  ["dark", "primary", "entry", 4.5, "正文 / 卡面"],
  ["dark", "content", "theme", 4.5, "正文内容 / 夜幕"],
  ["dark", "sg-note", "theme", 4.5, "旁注 / 夜幕"],
  ["dark", "secondary", "theme", 4.5, "次级文本 / 夜幕"],
  ["dark", "sg-red", "theme", 4.5, "链接朱砂(暗)"],
  ["dark", "sg-green", "theme", 4.5, "类别墨绿(暗)"],
];

let fail = 0;
const lcByMode = { light: new Map(), dark: new Map() };
for (const [mode, fg, bg, min, label] of PAIRS) {
  const t = mode === "light" ? light : dark;
  if (!t[fg] || !t[bg]) {
    console.log(`UNRESOLVED  ${mode} ${fg} on ${bg} — token missing`);
    fail++;
    continue;
  }
  const fgRgb = rgb(t[fg]);
  const bgRgb = rgb(t[bg]);
  const r = ratio(fgRgb, bgRgb);
  const lc = apcaLc(fgRgb, bgRgb);
  lcByMode[mode].set(`${fg}/${bg}`, lc);
  const lcText = `Lc ${(lc >= 0 ? "+" : "") + lc.toFixed(1)}`.padStart(9);
  const ok = r >= min;
  if (!ok) fail++;
  if (!ok || verbose) {
    console.log(`${ok ? "ok " : "LOW"}  ${mode}  ${fg} on ${bg}: ${r.toFixed(2)}:1  ${lcText} (min ${min}) — ${label}`);
  }
}
const apcaFailures = [];
for (const mode of ["light", "dark"]) {
  const map = lcByMode[mode];
  const fmt = (k) => {
    const v = map.get(k);
    return v === undefined ? null : `${k.split("/")[0]} ${(v >= 0 ? "+" : "") + v.toFixed(1)}`;
  };
  const ladder = ["primary/theme", "content/theme", "sg-note/theme", "secondary/theme"]
    .map(fmt)
    .filter(Boolean)
    .join(" > ");
  const accents = ["sg-red/theme", "sg-green/theme"].map(fmt).filter(Boolean).join(" | ");
  console.log(`APCA[${mode}] ${ladder}${accents ? ` | ${accents}` : ""}`);

  const abs = (k) => (map.has(k) ? Math.abs(map.get(k)) : null);
  const primary = abs("primary/theme");
  const content = abs("content/theme");
  const note = abs("sg-note/theme");
  const secondary = abs("secondary/theme");
  const red = abs("sg-red/theme");
  const green = abs("sg-green/theme");

  if (primary !== null && primary < 75) apcaFailures.push(`${mode} primary/theme |Lc| ${primary.toFixed(1)} < 75`);
  if (content !== null && content < 75) apcaFailures.push(`${mode} content/theme |Lc| ${content.toFixed(1)} < 75`);
  if (mode === "dark" && primary !== null && primary > 95) {
    apcaFailures.push(`dark primary/theme |Lc| ${primary.toFixed(1)} > 95 (nocturnal glare ceiling)`);
  }
  if (note !== null && note < 60) apcaFailures.push(`${mode} sg-note/theme |Lc| ${note.toFixed(1)} < 60`);
  if (secondary !== null && secondary < 50) apcaFailures.push(`${mode} secondary/theme |Lc| ${secondary.toFixed(1)} < 50`);
  if (red !== null && red < 50) apcaFailures.push(`${mode} sg-red/theme |Lc| ${red.toFixed(1)} < 50`);
  if (green !== null && green < 50) apcaFailures.push(`${mode} sg-green/theme |Lc| ${green.toFixed(1)} < 50`);
  if (
    primary !== null &&
    content !== null &&
    note !== null &&
    secondary !== null &&
    !(primary > content && content > note && note > secondary)
  ) {
    apcaFailures.push(
      `${mode} ink ladder not strictly monotonic (${primary.toFixed(1)}, ${content.toFixed(1)}, ${note.toFixed(1)}, ${secondary.toFixed(1)})`,
    );
  }
}
for (const msg of apcaFailures) {
  console.log(`APCA FAIL  ${msg}`);
}
const totalFail = fail + apcaFailures.length;
console.log(
  totalFail
    ? `contrast audit: FAIL (${fail} WCAG, ${apcaFailures.length} APCA)`
    : "contrast audit: all green",
);
process.exit(totalFail ? 1 : 0);
