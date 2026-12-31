// 应用市场审核反馈的回归测试: 每条对应一个用户能看到的现象
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = new URL('../../', import.meta.url).pathname;
const ETS = path.join(ROOT, 'entry/src/main/ets');
const walk = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (
  e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith('.ets') ? [path.join(d, e.name)] : []));
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:'"])\/\/.*$/gm, '$1');
const read = (p) => strip(fs.readFileSync(path.join(ETS, p), 'utf8'));

test('模糊材质都带应用的深浅色: 漏传时深色模式下弹窗和底栏是浅灰底', () => {
  let count = 0;
  const bad = [];
  for (const f of walk(ETS)) {
    for (const line of strip(fs.readFileSync(f, 'utf8')).split('\n')) {
      if (!line.includes('.backgroundBlurStyle(')) continue;
      count += 1;
      if (!/dialogBlurOptions\(/.test(line)) bad.push(`${path.relative(ETS, f)}: ${line.trim()}`);
    }
  }
  assert.ok(count > 0);
  assert.deepEqual(bad, []);
  assert.match(read('components/GlassDialogShell.ets'),
    /colorMode: isDark \? ThemeColorMode\.DARK : ThemeColorMode\.LIGHT/);
});

test('卡片文字设置改完, 课表网格和冲突卡都会刷新', () => {
  for (const p of ['components/CourseTableView.ets', 'components/ConflictCards.ets']) {
    const body = /private gridCardTextSpec\(\)[^{]*\{([\s\S]*?)\n  \}/.exec(read(p));
    assert.ok(body, p);
    assert.match(body[1], /this\.gridCardTextVersion/, `${p}: 取设置时没有读版本号, 界面不会刷新`);
  }
});

test('从现有课表加课: 只有当前一张课表时说明原因, 不说成没有课表', () => {
  const sheet = read('components/ImportSheet.ets');
  assert.match(sheet, /this\.onlyCurrentTable = tables\.length > 0 && this\.existingSources\.length === 0;/);
  const uses = sheet.match(/this\.onlyCurrentTable \? \$r\('app\.string\.add_course_only_current'\) : \$r\('app\.string\.add_course_no_source'\)/g);
  assert.equal(uses?.length, 2, '玻璃与 Material 两套弹窗都要区分');
});
