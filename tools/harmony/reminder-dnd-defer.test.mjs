import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import vm from 'node:vm';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const read = (p) => readFileSync(new URL(`../../entry/src/main/ets/${p}`, import.meta.url), 'utf8');

function loadScheduler() {
  const js = ts.transpileModule(read('widgets/ClassDndScheduler.ets'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  vm.runInNewContext(js, { module, exports: module.exports, require: () => ({}), console });
  return module.exports.ClassDndScheduler;
}

const at = (h, m) => new Date(2026, 2, 2, h, m).getTime();
const span = (sh, sm, eh, em) => ({ startMs: at(sh, sm), endMs: at(eh, em) });

test('上一节课里的课前提醒推迟到下课, 不丢弃', () => {
  const s = loadScheduler();
  const day = [span(8, 0, 9, 35), span(9, 45, 11, 20)];
  assert.equal(s.deferredNotifyMs(day, at(9, 30), at(9, 45)), at(9, 35));
});

test('课间为 0 时推迟到本节课开始时刻仍要提醒', () => {
  const s = loadScheduler();
  const day = [span(8, 0, 8, 45), span(8, 45, 9, 30)];
  assert.equal(s.deferredNotifyMs(day, at(8, 30), at(8, 45)), at(8, 45));
});

test('连着的两节课顺延到最后一节下课; 不在课上的提醒时刻不变', () => {
  const s = loadScheduler();
  const day = [span(8, 45, 9, 30), span(8, 0, 8, 45), span(10, 0, 10, 45)];
  assert.equal(s.deferredNotifyMs(day, at(8, 30), at(10, 0)), at(9, 30));
  assert.equal(s.deferredNotifyMs(day, at(9, 45), at(10, 0)), at(9, 45));
});

test('撞课: 下课晚于本节课开始时不排', () => {
  const s = loadScheduler();
  const day = [span(8, 0, 10, 0), span(9, 45, 10, 30)];
  assert.equal(s.deferredNotifyMs(day, at(9, 30), at(9, 45)), -1);
});

test('课前提醒调度使用推迟后的时刻', () => {
  const src = read('widgets/CourseNotificationScheduler.ets');
  assert.match(src, /ClassDndScheduler\.deferredNotifyMs\(\s*intervals, slot\.notifyEpochMs, slot\.classEpochMs\)/);
  assert.match(src, /slot\.notifyEpochMs = fireMs;/);
});

const LANGS = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
const strings = (lang) => new Map(JSON.parse(readFileSync(
  new URL(`../../entry/src/main/resources/${lang}/element/string.json`, import.meta.url), 'utf8'))
  .string.map((s) => [s.name, s.value]));

test('开关文案不再声称自动开启系统勿扰', () => {
  const old = /自动开启勿扰|自動開啟勿擾|enable DND|Activa No molestar|自動で有効/;
  for (const lang of LANGS) {
    assert.doesNotMatch(strings(lang).get('reminder_class_dnd_sub'), old, lang);
  }
});
