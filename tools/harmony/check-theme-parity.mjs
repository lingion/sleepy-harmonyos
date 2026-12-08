import assert from 'node:assert/strict';
import fs from 'node:fs';

const android = fs.readFileSync('/Users/lingion_k/sleepy/app/src/main/java/com/lingion/sleepy/ui/theme/Theme.kt', 'utf8');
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
assert.match(today, /Column\(\{ space: 16 \}\)/, 'TodayPage vertical item spacing diverges from Android 16dp');
assert.match(today, /left: 16,[\s\S]*right: 16,[\s\S]*top: 16,[\s\S]*bottom: 16/, 'TodayPage content padding diverges from Android 16dp');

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
assert.match(scheduleDisplay, /Text\(\$r\('app\.string\.settings_nearest_busy_day_trigger'\)\)\.fontSize\(14\)/, 'nearest-busy-day trigger title must match Android bodyMedium 14sp');
assert.match(scheduleDisplay, /Text\(\$r\('app\.string\.settings_holiday_style'\)\)\.fontSize\(14\)/, 'holiday style title must match Android bodyMedium 14sp');

const reminder = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/ReminderPage.ets', 'utf8');
assert.match(reminder, /Text\(this\.tableReminderSubtitle\(\)\)\s*\n\s*\.width\('100%'\)\.fontSize\(14\)\.lineHeight\(20\)/, 'table reminder subtitle must match Android bodyMedium 14sp');
assert.match(reminder, /Text\(table\.name\)\s*\n\s*\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/, 'table reminder row must match Android headingStyle 14sp SemiBold');

const holiday = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/HolidaySettingsPage.ets', 'utf8');
assert.match(holiday, /Text\(\$r\('app\.string\.holiday_data_source'\)\)\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/, 'holiday data source title must match Android headingStyle 14sp SemiBold');
assert.match(holiday, /Text\(\$r\('app\.string\.settings_holiday_style'\)\)\.fontSize\(14\)/, 'holiday style title must match Android itemStyle 14sp');
assert.match(holiday, /Text\(g\.name\.length > 0 \? g\.name : g\.key\)\s*\n\s*\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/, 'holiday transfer group header must match Android headingStyle 14sp SemiBold');
assert.match(holiday, /Text\(title\)\s*\n\s*\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/, 'holiday group header must match Android headingStyle 14sp SemiBold');

const customTheme = fs.readFileSync('/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/pages/CustomThemeEditorPage.ets', 'utf8');
assert.equal((customTheme.match(/Text\(title\)\.fontSize\(14\)\.lineHeight\(20\)\.fontWeight\(600\)/g) ?? []).length, 2, 'custom theme action/role titles must match Android headingStyle 14sp SemiBold');

console.log(`PASS: 19 typography tokens, management metrics, and TodayPage text/layout tokens match Android`);
