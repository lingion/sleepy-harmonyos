// 设置页细节 ↔ Android fe93a0060 (#536) 契约 (2026-12-13, settings_detail_536)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2, 含 fe93a0060)。
//   ReminderScreen.kt:1199 上课自动勿扰行 showTopSeparator = false;
//   ReminderScreen.kt:1384 ReminderToggleRow 参数默认 true; :1405 透传 SettingsListRow。
//   WidgetSettingsScreen.kt:175 settings_widget_separator 行 showTopSeparator = false,
//     刷新按钮后的条件 HorizontalDivider 已删 (import 一并删除)。
//   WebDavBackupControls.kt:378 AlertDialog shape = webDavDialogShape();
//     :422-424 LiquidGlass → FlClashGlassShape(26f), 否则 SleepyTheme.shapes.extraLarge(28)。
// 鸿蒙对位: ReminderPage.ets (HEAD 已对齐, 防回归锁定) / WidgetSettingsPage.ets /
//   BackupPage.ets RemoteBackupDialog (dockTheme 分支 26/28, 其余弹窗保持 28)。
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

test('K4 WidgetSettingsScreen separator 行 false (kt:175) 且 HorizontalDivider 清零', () => {
  const src = kt(`${KT_DIR}/screen/mine/WidgetSettingsScreen.kt`);
  const block = toggleRowBlock(src, 'R.string.settings_widget_separator)');
  assert.match(block, /showTopSeparator = false,/);
  assert.doesNotMatch(src, /HorizontalDivider/, '刷新按钮后的条件分隔线与 import 均已删除');
});

test('K5 WebDavRemoteBackupDialog shape = webDavDialogShape (kt:378) + 26/28 分支 (kt:422-424)', () => {
  const src = kt(`${KT_DIR}/screen/mine/WebDavBackupControls.kt`);
  const dlg = src.slice(src.indexOf('internal fun WebDavRemoteBackupDialog('), src.indexOf('private fun webDavDialogShape'));
  assert.match(dlg, /shape = webDavDialogShape\(\),/);
  const helper = src.slice(src.indexOf('private fun webDavDialogShape'));
  const body = helper.slice(0, helper.indexOf('\n\n'));
  assert.match(body, /LocalUiStyle\.current == UiStyle\.LiquidGlass/);
  assert.match(body, /FlClashGlassShape\(26f\)/);
  assert.match(body, /else SleepyTheme\.shapes\.extraLarge/);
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
  assert.match(block, /ClassDndScheduler\.setEnabled\(getContext\(this\), on\);\s*\}, showTopSeparator: false \}\)/);
});

test('S2 WidgetSettingsPage separator 行 showTopSeparator: false, 页内无独立分隔线', () => {
  const src = read('entry/src/main/ets/pages/WidgetSettingsPage.ets');
  const block = toggleRowBlock(src, 'app.string.settings_widget_separator\'');
  assert.match(block, /showTopSeparator: false,/);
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

test('S5 RemoteBackupDialog 圆角 = dockTheme 分支 liquid_glass→26 否则 extraLarge(28)', () => {
  const src = read('entry/src/main/ets/pages/BackupPage.ets');
  const i = src.indexOf('private remoteBackupDialogRadius(): number');
  assert.ok(i >= 0, '缺少 webDavDialogShape 对位 helper');
  const body = src.slice(i, src.indexOf('\n  }', i));
  assert.match(body, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : SleepyShapes\.extraLarge/);
  const dlg = src.slice(src.indexOf('@Builder RemoteBackupDialog()'), src.indexOf('@Builder ActionRow('));
  assert.match(dlg, /\.borderRadius\(this\.remoteBackupDialogRadius\(\)\)/);
});

test('S6 BackupPage 其余四个弹窗保持固定 28 (只动远端备份弹窗)', () => {
  const src = read('entry/src/main/ets/pages/BackupPage.ets');
  const hits = src.match(/\.borderRadius\(28\)/g) ?? [];
  assert.equal(hits.length, 4, '导入确认/WebDAV 设置/上传确认/忘记配置四弹窗不动');
});

test('S7 鸿蒙 SleepyShapes.extraLarge = 28 (Theme.kt extraLarge 对位)', () => {
  const src = readShared('entry/src/main/ets/theme/Theme.ets');
  assert.match(src, /extraLarge: 28,/);
});

test('S8 DOCK_THEME_LIQUID_GLASS 常量 = liquid_glass', () => {
  const src = readShared('entry/src/main/ets/components/DockThemeSelector.ets');
  assert.match(src, /export const DOCK_THEME_LIQUID_GLASS: string = 'liquid_glass';/);
});
