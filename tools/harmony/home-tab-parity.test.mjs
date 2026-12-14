import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../../', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8');

const main = read('entry/src/main/ets/pages/MainPage.ets');
const today = read('entry/src/main/ets/pages/TodayPage.ets');
const management = read('entry/src/main/ets/pages/ManagementPage.ets');
const mine = read('entry/src/main/ets/pages/MinePage.ets');
const nav = read('entry/src/main/ets/components/PillNavigationBar.ets');

test('compact bottom navigation stays out of wide and dock layouts', () => {
  assert.match(main, /const wide: boolean = width >= 600 && width >= height;/);
  assert.match(main, /if \(!this\.isWideScreen && !this\.navDock\)\s*\{\s*PillNavigationBar/);
  assert.match(main, /if \(this\.navDock\)\s*\{\s*PillNavigationBar/);
  assert.match(main, /private navExtra\(\): number[\s\S]*?return this\.navDock \? NavDockSpec\.capsuleHeight \+ NavDockSpec\.bottomFloat \+ this\.bottomInset : 0;/);
});

test('dock capsule 70dp with 56x56 thumb at y=7 (Android fe93a0060 NavDockSpec.kt:108 / kt:437-450)', () => {
  // 真源: git -C ~/sleepy show github/main:app/src/main/java/com/lingion/sleepy/ui/component/PillNavigationBar.kt
  // capsuleHeight 64→70; thumb 56x52@y6 → 56x56@y7 (上下各留 8dp 呼吸, percent50 圆角)。
  assert.match(nav, /static readonly capsuleHeight: number = 70;/);
  const thumb = nav.slice(nav.indexOf('// thumb 色块包住整个座位'));
  const body = thumb.slice(0, thumb.indexOf('// 座位行'));
  assert.match(body, /\.height\(56\)/);
  assert.match(body, /\.borderRadius\(28\)/);
  assert.match(body, /y: 7/);
  assert.doesNotMatch(body, /\.height\(52\)/);
  assert.doesNotMatch(body, /y: 6\b/);
});

test('all scrollable compact tabs reserve the same dock overlap area', () => {
  assert.match(main, /TodayPage\(\{ navExtra: this\.navExtra\(\) \}\)/);
  assert.match(main, /ManagementPage\(\{\s*navExtra: this\.navExtra\(\)/);
  assert.match(main, /MinePage\(\{ navExtra: this\.navExtra\(\) \}\)/);
  assert.match(today, /bottom: this\.compactPane \? 12 : 16 \+ this\.navExtra/);
  assert.match(management, /bottom: SleepySpacing\.md \+ this\.navExtra/);
  assert.match(mine, /bottom: SettingsLayout\.pageInset \+ this\.navExtra/);
});

test('today reattaches observers on reuse and follows the selected table', () => {
  assert.match(today, /aboutToReuse\(params: Record<string, Object>\): void\s*\{[\s\S]*?this\.observeTables\(\);/);
  assert.match(today, /private observeTables\(\): void[\s\S]*?observeAllTables[\s\S]*?this\.observedTableId = newTableId[\s\S]*?observeCourses\(newTableId/);
  assert.match(today, /if \(this\.observedTableId === newTableId\) this\.applyTodayCourses\(allCourses\);/);
  assert.match(today, /aboutToDisappear\(\): void[\s\S]*?this\.unsubscribeTables\(\)[\s\S]*?this\.unsubscribeCourses\(\)/);
});

test('today and mine use Android labels and row geometry', () => {
  assert.match(today, /schedule_current_week'\)\.id, this\.displayWeek/);
  assert.match(today, /SleepyTypography\.labelMedium\.fontSize/);
  assert.match(mine, /\.width\(36\)\s*\.height\(36\)/);
  assert.match(mine, /SettingsLayout\.rowVerticalPadding/);
  assert.match(mine, /settings_group_appearance_display[\s\S]*?settings_group_schedule_reminders[\s\S]*?settings_group_general_data/);
});

test('management entry order and navigation assets match Android', () => {
  assert.match(management, /manage_add_table[\s\S]*?manage_manual_add[\s\S]*?manage_period_tables[\s\S]*?manage_export/);
  assert.match(management, /ic_file_upload/);
  assert.match(management, /ic_add/);
  assert.match(management, /ic_schedule/);
  assert.match(management, /ic_share/);
});

test('material navigation geometry matches the Android NavigationBar branch', () => {
  assert.match(nav, /static readonly barHeight: number = 80/);
  assert.match(nav, /static readonly iconSize: number = 24/);
  assert.match(nav, /static readonly labelFontSize: number = 12/);
  // Material3 1.5.0-rc01 NavigationBarVerticalItemTokens.ActiveIndicatorWidth = 56dp
  // 实测锚点: emulator-5554 (420dpi) 截图指示器 55.2dp 宽 / 顶距栏顶 11.05dp / 中心 27.0dp
  assert.match(nav, /static readonly indicatorWidth: number = 56/);
  assert.match(nav, /static readonly indicatorHeight: number = 32/);
  assert.match(nav, /static readonly indicatorBandTop: number = 11/);
  assert.match(nav, /static readonly labelBoxHeight: number = 16/);
  // 指示器必须锚定实测带顶, 不能用 ripple 层 offset
  assert.doesNotMatch(nav, /y: MaterialNavSpec\.indicatorVerticalOffset/);
  assert.match(nav, /y: this\.materialIndicatorTop\(\)/);
});
