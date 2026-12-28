// Stud.IP 导航提示文案跨语言核对（对齐安卓 be71f0305 / PR #580 新增的 jw_nav_hint_studip，
// 以及 github/main 当前 captureNavigationHint 的 TYPE_STUDIP 分支）。
// 核对点：6 个本地化目录都补齐了该键；繁体中文条目不残留简体专用字形；
// 分发函数真的会走到这个键，不是加了字符串却没接上入口。
// 运行：node --test tools/harmony/jw-studip-nav-hint-i18n.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const root = new URL('../../', import.meta.url).pathname;
const locales = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];

function readStrings(locale) {
  const file = path.resolve(root, 'entry/src/main/resources', locale, 'element/string.json');
  return JSON.parse(fs.readFileSync(file, 'utf8')).string;
}

for (const locale of locales) {
  test(`${locale} 补齐 jw_nav_hint_studip`, () => {
    const entries = readStrings(locale);
    const entry = entries.find((e) => e.name === 'jw_nav_hint_studip');
    assert.ok(entry, `${locale}/element/string.json 缺少 jw_nav_hint_studip`);
    assert.ok(entry.value.length > 0, `${locale} 的 jw_nav_hint_studip 不能为空`);
  });
}

test('繁体中文条目不残留简体专用字形 (课/择/学/间/选 等)', () => {
  const zhTw = readStrings('zh_TW').find((e) => e.name === 'jw_nav_hint_studip').value;
  // 只列简体专用、繁体绝不会出现的字形（不含"周"这类两岸通用字）。
  const simplifiedOnly = ['课', '择', '学', '间', '选', '个', '汇', '导'];
  for (const char of simplifiedOnly) {
    assert.ok(!zhTw.includes(char), `繁体中文 jw_nav_hint_studip 残留简体字「${char}」: ${zhTw}`);
  }
});

test('captureNavigationHint 真的接了 TYPE_STUDIP 分支', () => {
  const source = fs.readFileSync(
    path.resolve(root, 'entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets'), 'utf8');
  const fnStart = source.indexOf('private captureNavigationHint(): string {');
  assert.ok(fnStart >= 0, 'captureNavigationHint 函数未找到');
  const fnBody = source.slice(fnStart, source.indexOf('\n  }\n', fnStart));
  assert.match(fnBody, /JwProtocol\.TYPE_STUDIP/, 'captureNavigationHint 必须覆盖 TYPE_STUDIP');
  assert.match(fnBody, /jw_nav_hint_studip/, 'TYPE_STUDIP 分支必须读取 jw_nav_hint_studip 资源');
});
