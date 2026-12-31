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

test('底栏色块滑移单调到位: 不冲过目标, 终点不偏', () => {
  const body = /export function sweepEase\(u: number\): number \{([\s\S]*?)\n\}/.exec(read('components/SleepyMotion.ets'));
  const ease = new Function('u', body[1].replace(/: number/g, ''));
  let last = 0;
  for (let i = 0; i <= 100; i += 1) {
    const v = ease(i / 100);
    assert.ok(v >= last && v <= 1, `u=${i / 100} v=${v}`);
    last = v;
  }
  assert.equal(ease(0), 0);
  assert.equal(ease(1), 1);
  const nav = read('components/PillNavigationBar.ets');
  assert.match(nav, /this\.sweepProgress = fromProgress \+ displacement \* sweepEase\(capped\);/);
  // 色块自身再挂 animation 会与逐帧位移叠加
  const thumbs = nav.match(/\.offset\(\{\s*x: this\.currentSweepCenter\(\)[^}]*\}\)\s*\.?\w*/g);
  assert.equal(thumbs.length, 2);
  for (const t of thumbs) assert.doesNotMatch(t, /\.animation$/);
});

test('悬浮底栏玻璃主题用系统原生控件, 低版本不触碰新接口', () => {
  const nav = read('components/PillNavigationBar.ets');
  assert.match(nav, /this\.dock && this\.dockTheme === DOCK_THEME_LIQUID_GLASS && this\.nativeGlass\) \{\s*NativeGlassTabBar\(/);
  const native = read('components/NativeGlassTabBar.ets');
  assert.match(native, /import lazy \{ hdsMaterial \} from '@kit\.UIDesignKit';/);
  assert.match(native, /WithTheme\(\{ colorMode: this\.isDark \? ThemeColorMode\.DARK : ThemeColorMode\.LIGHT \}\)/);
  for (const need of ['.vertical(false)', '.barOverlap(true)', 'barPosition: BarPosition.End']) assert.ok(native.includes(need), need);
  for (const fn of ['export function nativeGlassDockAvailable()', 'applyNormalAttribute(']) {
    const rest = native.slice(native.indexOf(fn));
    const guard = rest.indexOf('deviceInfo.sdkApiVersion < NATIVE_GLASS_MIN_API');
    const use = Math.min(...['hdsMaterial.', 'instance.'].map((k) => rest.indexOf(k)).filter((i) => i >= 0));
    assert.ok(guard > 0 && guard < use, `${fn}: 必须先判断版本`);
  }
  // 局部深浅色要有 dark 资源目录才会生效
  assert.ok(fs.existsSync(path.join(ROOT, 'entry/src/main/resources/dark/element/color.json')));
});
