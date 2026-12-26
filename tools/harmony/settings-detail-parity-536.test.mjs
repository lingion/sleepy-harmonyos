// 设置页细节 ↔ Android fe93a0060 (#536) 契约 (2026-12-13, settings_detail_536)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2, 含 fe93a0060)。
//   ReminderScreen.kt:1199 上课自动勿扰行 showTopSeparator = false;
//   ReminderScreen.kt:1384 ReminderToggleRow 参数默认 true; :1405 透传 SettingsListRow。
//   WidgetSettingsScreen.kt colorless 行 showTopSeparator = SettingsLayout.isGlasmioSettings,
//     separator 行默认画线; 刷新按钮后的条件 HorizontalDivider 已删。
//   WebDavBackupControls.kt WebDavRemoteBackupDialog 不传 shape, 圆角取 GlassAlertDialog 默认值。
// 鸿蒙对位: ReminderPage.ets (HEAD 已对齐, 防回归锁定) / WidgetSettingsPage.ets /
//   BackupPage.ets RemoteBackupDialog (弹窗壳令牌: 玻璃 34 / Material 28)。
// 红绿: SETTINGS_536_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
// kt 断言恒从主仓 github/main 抽取, 不依赖 /tmp/parity/android-main 旧基线。
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.SETTINGS_536_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readShared = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');
const ANDROID_REPO = process.env.SETTINGS_536_ANDROID_REPO ?? process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const kt = (p) => execFileSync('git', ['-C', ANDROID_REPO, 'show', `github/main:${p}`], { encoding: 'utf8' });
const KT_DIR = 'app/src/main/java/com/lingion/sleepy/ui';

/** 从 label/title 资源键消费点截到 onCheckedChange 的行参数块 */
function toggleRowBlock(src, key) {
  const i = src.indexOf(key);
  assert.ok(i >= 0, `缺少消费点 ${key}`);
  const tail = src.slice(i);
  const end = tail.indexOf('onCheckedChange');
  assert.ok(end > 0, `${key} 行缺少 onCheckedChange`);
  return tail.slice(0, end);
}

// ── Android 真源契约 (github/main) ──

test('K1 ReminderScreen 上课自动勿扰行 showTopSeparator = false (kt:1199)', () => {
  const src = kt(`${KT_DIR}/screen/mine/ReminderScreen.kt`);
  const block = toggleRowBlock(src, 'R.string.reminder_class_dnd_title');
  assert.match(block, /showTopSeparator = false,/);
});

test('K2 ReminderToggleRow 参数 showTopSeparator 默认 true (kt:1384)', () => {
  const src = kt(`${KT_DIR}/screen/mine/ReminderScreen.kt`);
  const i = src.indexOf('private fun ReminderToggleRow(');
  assert.ok(i >= 0);
  const sig = src.slice(i, src.indexOf(') {', i));
  assert.match(sig, /showTopSeparator: Boolean = true,/);
});

test('K3 ReminderToggleRow 透传 SettingsListRow (kt:1405)', () => {
  const src = kt(`${KT_DIR}/screen/mine/ReminderScreen.kt`);
  const i = src.indexOf('private fun ReminderToggleRow(');
  const body = src.slice(i, src.indexOf('\n@Composable', i + 1) === -1 ? undefined : src.indexOf('\n@Composable', i + 1));
  assert.match(body, /showTopSeparator = showTopSeparator,/);
});

test('K4 WidgetSettingsScreen 分隔线: colorless 行随风格, separator 行默认画线, HorizontalDivider 清零', () => {
  const src = kt(`${KT_DIR}/screen/mine/WidgetSettingsScreen.kt`);
  assert.match(toggleRowBlock(src, 'R.string.settings_widget_colorless),'), /showTopSeparator = SettingsLayout\.isGlasmioSettings,/);
  assert.doesNotMatch(toggleRowBlock(src, 'R.string.settings_widget_separator),'), /showTopSeparator/);
  assert.match(toggleRowBlock(src, 'R.string.settings_widget_vert_punct_experimental)'), /showTopSeparator = false,/);
  assert.doesNotMatch(src, /HorizontalDivider/, '刷新按钮后的条件分隔线与 import 均已删除');
});

test('K5 WebDavRemoteBackupDialog 走 GlassAlertDialog 默认圆角 (玻璃 34 / Material extraLarge)', () => {
  const src = kt(`${KT_DIR}/screen/mine/WebDavBackupControls.kt`);
  const from = src.indexOf('internal fun WebDavRemoteBackupDialog(');
  assert.ok(from >= 0);
  const dlg = src.slice(from);
  assert.match(src, /import com\.lingion\.sleepy\.ui\.component\.liquidglass\.GlassAlertDialog as AlertDialog/);
  assert.match(dlg, /AlertDialog\(\s*onDismissRequest = \{ if \(!busy\) onDismiss\(\) \},/);
  assert.doesNotMatch(dlg, /shape = webDavDialogShape|FlClashGlassShape/);
  const overlays = kt(`${KT_DIR}/component/liquidglass/GlassOverlays.kt`);
  assert.match(overlays, /shape = shape \?: AlertDialogDefaults\.shape,/);
  assert.match(overlays, /val carrierShape = shape \?: FlClashGlassShape\(34f\)/);
  const page = read('entry/src/main/ets/pages/BackupPage.ets');
  const remote = page.slice(page.indexOf('@Builder RemoteBackupDialog()'), page.indexOf('@Builder WebDavGlassBusySpinner()'));
  assert.ok(remote.length > 0);
  assert.match(remote, /\.borderRadius\(dialogShellRadius\(this\.isGlass\(\)\)\)/);
  assert.match(readShared('entry/src/main/ets/components/GlassDialogShell.ets'), /return glass \? 34 : 28;/);
});

test('K6 Android SleepyTheme.shapes.extraLarge = 28 (Theme.kt:345)', () => {
  const src = kt(`${KT_DIR}/theme/Theme.kt`);
  assert.match(src, /extraLarge = RoundedCornerShape\(28\.dp\)/);
});

// ── 鸿蒙对位 ──

test('S1 ReminderPage 上课自动勿扰行 showTopSeparator=false (2026-12-13 改 ReminderToggleRow 尾参)', () => {
  const src = read('entry/src/main/ets/pages/ReminderPage.ets');
  const i = src.indexOf('app.string.reminder_class_dnd_title');
  assert.ok(i >= 0);
  // ReminderToggleRow(title, subtitle, checked, onCheckedChange, showTopSeparator) 位置参数尾 false
  const block = src.slice(src.lastIndexOf('this.ReminderToggleRow(', i), src.indexOf('\n            }', i));
  assert.match(block, /this\.ReminderToggleRow\(/);
  assert.match(block, /ClassDndScheduler\.setEnabled\(getContext\(this\), on\);\s*this\.applyNotifications\(\);\s*\}, showTopSeparator: false \}\)/);
});

test('S2 WidgetSettingsPage 分隔线: colorless 行随风格, separator 行默认画线, 页内无独立分隔线', () => {
  const src = read('entry/src/main/ets/pages/WidgetSettingsPage.ets');
  assert.match(toggleRowBlock(src, "app.string.settings_widget_colorless'"), /showTopSeparator: this\.dockTheme === DOCK_THEME_LIQUID_GLASS,/);
  assert.doesNotMatch(toggleRowBlock(src, "app.string.settings_widget_separator'"), /showTopSeparator/);
  assert.match(toggleRowBlock(src, "app.string.settings_widget_vert_punct_experimental'"), /showTopSeparator: false,/);
  assert.match(src, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  assert.doesNotMatch(src, /Divider/, '对齐 kt 删除条件 HorizontalDivider 后的形态');
});

test('S3 SettingToggleRow 组件契约: 默认 true + if 门控画线 (kt SettingsCards.kt:384)', () => {
  const src = readShared('entry/src/main/ets/components/SettingsCards.ets');
  const i = src.indexOf('export struct SettingToggleRow');
  assert.ok(i >= 0);
  const body = src.slice(i);
  assert.match(body, /showTopSeparator: boolean = true;/);
  assert.match(body, /if \(this\.showTopSeparator\) \{/);
});

test('S4 BackupPage dockTheme 走 @StorageProp + DockThemeSelector 常量 (同仓组件写法)', () => {
  const src = read('entry/src/main/ets/pages/BackupPage.ets');
  assert.match(src, /import \{\s*DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME(?:, \w+)*\s*\} from '\.\.\/components\/DockThemeSelector';/);
  assert.match(src, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
});

test('S5 BackupPage 五个弹窗圆角统一走弹窗壳令牌', () => {
  const src = read('entry/src/main/ets/pages/BackupPage.ets');
  const hits = src.match(/\.borderRadius\(dialogShellRadius\(this\.isGlass\(\)\)\)/g) ?? [];
  assert.equal(hits.length, 5);
  assert.doesNotMatch(src, /\.borderRadius\(28\)/);
  assert.doesNotMatch(src, /#20000000/);
});

test('S7 鸿蒙 SleepyShapes.extraLarge = 28 (Theme.kt extraLarge 对位)', () => {
  const src = readShared('entry/src/main/ets/theme/Theme.ets');
  assert.match(src, /extraLarge: 28,/);
});

test('S8 DOCK_THEME_LIQUID_GLASS 常量 = liquid_glass', () => {
  const src = readShared('entry/src/main/ets/components/DockThemeSelector.ets');
  assert.match(src, /export const DOCK_THEME_LIQUID_GLASS: string = 'liquid_glass';/);
});
