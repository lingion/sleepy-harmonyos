import assert from 'node:assert/strict';
import fs from 'node:fs';
import { execFileSync } from 'node:child_process';

const androidRoot = '/Users/lingion_k/sleepy';
const androidRevision = process.env.SLEEPY_ANDROID_REVISION || execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const androidFile = relative => execFileSync('git', ['-C', androidRoot, 'show', `${androidRevision}:${relative}`], { encoding: 'utf8' });

const android = androidFile('app/src/main/java/com/lingion/sleepy/ui/theme/Theme.kt');
const harmony = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/theme/Theme.ets', 'utf8');

const materialStart = android.indexOf('val SleepyTypography = Typography(');
const materialEnd = android.indexOf('\n)', materialStart);
assert.notEqual(materialStart, -1);
assert.notEqual(materialEnd, -1);
const materialBlock = android.slice(materialStart, materialEnd);
const androidStyles = {};
for (const statement of materialBlock.matchAll(/(\w+)\s*=\s*TextStyle\(([\s\S]*?)\n\s*\)/g)) {
  const name = statement[1];
  const fontSize = Number(statement[2].match(/fontSize\s*=\s*(\d+)\.sp/)?.[1]);
  const lineHeight = Number(statement[2].match(/lineHeight\s*=\s*(\d+)\.sp/)?.[1]);
  assert.ok(Number.isFinite(fontSize) && Number.isFinite(lineHeight), name);
  androidStyles[name] = { fontSize, lineHeight };
}

const customBlock = android.slice(android.indexOf('object SleepyTextStyle'));
const customStyles = {};
for (const statement of customBlock.matchAll(/fun (\w+)\(\)\s*=\s*TextStyle\(fontSize\s*=\s*(\d+)\.sp,\s*lineHeight\s*=\s*(\d+)\.sp/g)) {
  customStyles[statement[1]] = { fontSize: Number(statement[2]), lineHeight: Number(statement[3]) };
}

const harmonyData = harmony.match(/export const SleepyTypography:\s*SleepyTypographyData\s*=\s*\{([\s\S]*?)\n\};/);
assert.ok(harmonyData, 'SleepyTypography block missing');
const harmonyStyles = {};
for (const statement of harmonyData[1].matchAll(/(\w+):\s*\{\s*fontSize:\s*(\d+),\s*lineHeight:\s*(\d+)/g)) {
  harmonyStyles[statement[1]] = { fontSize: Number(statement[2]), lineHeight: Number(statement[3]) };
}

const expected = { ...androidStyles, ...customStyles };
assert.equal(Object.keys(androidStyles).length, 15);
assert.equal(Object.keys(expected).length, 19);
assert.deepEqual(harmonyStyles, expected);

const today = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/TodayPage.ets', 'utf8');
for (const token of ['headlineMedium', 'titleMedium', 'labelMedium', 'labelSmall', 'bodySmall', 'bodyMedium', 'sectionHead', 'smallMeta']) {
  assert.ok(today.includes(`SleepyTypography.${token}`), `TodayPage misses Android-aligned ${token}`);
}
const androidToday = androidFile('app/src/main/java/com/lingion/sleepy/ui/screen/today/TodayScreen.kt');
assert.match(androidToday, /verticalArrangement = Arrangement\.spacedBy\(16\.dp\)/, 'Android TodayScreen 16dp spacing baseline changed');
assert.match(androidToday, /verticalArrangement = Arrangement\.spacedBy\(12\.dp\)/, 'Android CompactTodayPane 12dp spacing baseline changed');
assert.match(today, /Column\(\{ space: this\.compactPane \? 12 : 16 \}\)/, 'TodayPage must match 16dp normal and 12dp compact spacing');
assert.match(today, /left: 16,[\s\S]*right: 16,[\s\S]*top: this\.compactPane \? 12 : 16,[\s\S]*bottom: this\.compactPane \? 12 : 16 \+ this\.navExtra/, 'TodayPage must preserve Android-aligned normal and compact insets');

const management = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/ManagementPage.ets', 'utf8');
const pairs = [
  ['manage_current_table', 'lineHeight(20)'],
  ['manage_no_table', 'lineHeight(SleepyTypography.titleLarge.lineHeight)'],
];
for (const [needle, lineHeight] of pairs) {
  const at = management.indexOf(needle);
  assert.notEqual(at, -1, `missing ${needle}`);
  const nearby = management.slice(at, at + 180);
  assert.ok(nearby.includes(lineHeight), `${needle} missing ${lineHeight}`);
}
assert.ok(/Text\(title\)\s*\n\s*\.fontSize\(14\)\s*\n\s*\.lineHeight\(20\)/.test(management));
assert.ok(/Text\(subtitle\)\s*\n\s*\.fontSize\(12\)\s*\n\s*\.lineHeight\(16\)/.test(management));

const scheduleDisplay = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/ScheduleDisplayPage.ets', 'utf8');
// itemStyle token = bodyMedium 14/20 (SettingsLayout.ets), 字面 14 与 token 引用同义
assert.match(scheduleDisplay, /Text\(\$r\('app\.string\.settings_nearest_busy_day_trigger'\)\)\s*\n?\s*\.fontSize\((14|SettingsLayout\.itemStyle\.fontSize)\)/, 'nearest-busy-day trigger title must match Android bodyMedium 14sp');
assert.match(scheduleDisplay, /Text\(\$r\('app\.string\.settings_holiday_style'\)\)\.fontSize\(14\)/, 'holiday style title must match Android bodyMedium 14sp');

const reminder = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/ReminderPage.ets', 'utf8');
assert.match(reminder, /Text\(this\.tableReminderSubtitle\(\)\)\s*\n\s*\.width\('100%'\)\.fontSize\(14\)\.lineHeight\(20\)/, 'table reminder subtitle must match Android bodyMedium 14sp');
assert.match(reminder, /Text\(table\.name\)\s*\n\s*\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/, 'table reminder row must match Android headingStyle 14sp SemiBold');

const holiday = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/HolidaySettingsPage.ets', 'utf8');
// headingStyle token = titleSmall 14/20 + 600 (SettingsLayout.ets), 页面经 token 引用
assert.match(holiday, /Text\(\$r\('app\.string\.holiday_data_source'\)\)\s*\n\s*\.fontSize\(SettingsLayout\.headingStyle\.fontSize\)\s*\n\s*\.lineHeight\(SettingsLayout\.headingStyle\.lineHeight\)\s*\n\s*\.fontWeight\(SettingsLayout\.headingStyle\.fontWeight\)/, 'holiday data source title must match Android headingStyle 14sp SemiBold');
// 灰显样式标题已迁至 ScheduleDisplayPage (Android HolidayDisplaySettings 属课表显示设置)
assert.ok(!holiday.includes('settings_holiday_style'), 'holiday style toggle belongs to ScheduleDisplayPage');
assert.match(holiday, /Text\(g\.name\.length > 0 \? g\.name : this\.slash\(g\.dates\[0\]\)\)\s*\n\s*\.fontSize\(SettingsLayout\.headingStyle\.fontSize\)/, 'holiday transfer group header must match Android headingStyle 14sp SemiBold');
assert.match(holiday, /Text\(title\)\s*\n\s*\.fontSize\(SettingsLayout\.headingStyle\.fontSize\)\s*\n\s*\.lineHeight\(SettingsLayout\.headingStyle\.lineHeight\)\s*\n\s*\.fontWeight\(SettingsLayout\.headingStyle\.fontWeight\)/, 'holiday group header must match Android headingStyle 14sp SemiBold');
const holidayStyleDisplay = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/ScheduleDisplayPage.ets', 'utf8');
assert.match(holidayStyleDisplay, /Text\(\$r\('app\.string\.settings_holiday_style'\)\)\.fontSize\(14\)/, 'holiday style title (ScheduleDisplayPage) must match Android itemStyle 14sp');

const customTheme = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/CustomThemeEditorPage.ets', 'utf8');
assert.equal((customTheme.match(/Text\(title\)\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/g) ?? []).length, 2, 'custom theme action/role titles must match Android headingStyle 14sp SemiBold');

console.log(`PASS: 19 typography tokens, management metrics, and TodayPage text/layout tokens match Android`);
