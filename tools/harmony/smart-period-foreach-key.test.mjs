// SmartPeriodEditor 课间分组 ForEach key ↔ AGC 审核 1.1.0 问题5(2)
// 「课表管理-添加课表-新建空白课表-作息表-自动模式：小课间的关按钮，点击后，应用闪退」。
// 根因: key 函数声明了第二个参数却没用它 → ArkUI 认定 key 已含索引, 不再自动加 `${index}_` 前缀;
//   删掉一组后, 保留下来的子项仍持有删除前的 groupIdx, 组头回查 this.config.breaks[groupIdx]
//   得到 undefined → `opt.isLong` 抛 TypeError, 框架 UpdateElement 原样重抛 → 闪退。
// 红绿: SMART_PERIOD_KEY_ROOT 指向 git show HEAD 导出树时 K1/K2/K3 红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.SMART_PERIOD_KEY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const editor = read('entry/src/main/ets/components/SmartPeriodEditor.ets');

test('K1 课间分组 ForEach key 必须带上索引 (与课时分组 dur-${idx} 同口径)', () => {
  assert.match(editor, /\(br: BreakOption, idx: number\) => `brk-\$\{idx\}-/);
  assert.doesNotMatch(editor, /\(br: BreakOption, _idx: number\) =>/);
});

test('K2 全仓 ForEach key 函数: 声明了索引参数就必须在 key 模板里用到它', () => {
  const keyFn = /\(\s*\w+\s*:\s*[\w.<>\[\]| ]+,\s*(\w+)\s*:\s*number\s*\)\s*=>\s*`([^`]*)`/g;
  const violations = [];
  const walk = (dir) => {
    for (const ent of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
      const rel = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        walk(rel);
        continue;
      }
      if (!ent.name.endsWith('.ets')) {
        continue;
      }
      const src = read(rel);
      for (const m of src.matchAll(keyFn)) {
        const exprs = [...m[2].matchAll(/\$\{([^}]*)\}/g)].map((e) => e[1]);
        const used = exprs.some((e) => new RegExp(`\\b${m[1]}\\b`).test(e));
        if (!used) {
          violations.push(`${rel}:${src.slice(0, m.index).split('\n').length}`);
        }
      }
    }
  };
  walk('entry/src/main/ets');
  assert.deepEqual(violations, []);
});

test('K3 组头三个取值函数对越界索引兜底, 不得直接解引用', () => {
  for (const fn of ['groupColorAt', 'headerTextAt', 'groupMinutesAt']) {
    const start = editor.indexOf(`private ${fn}(`);
    assert.ok(start > 0, `${fn} 必须存在`);
    const body = editor.slice(start, editor.indexOf('\n  }\n', start));
    assert.match(body, /\| undefined = isBreak/, `${fn} 取值须声明可能为 undefined`);
    assert.match(body, /opt !== undefined/, `${fn} 须判空后再取字段`);
  }
});
