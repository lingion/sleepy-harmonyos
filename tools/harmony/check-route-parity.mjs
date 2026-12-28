import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const androidRoot = process.env.SLEEPY_ANDROID_ROOT || '/Users/lingion_k/sleepy';
const androidRevision = process.env.SLEEPY_ANDROID_REVISION || execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const androidNavHost = execFileSync('git', ['-C', androidRoot, 'show', `${androidRevision}:app/src/main/java/com/lingion/sleepy/ui/nav/SleepyNavHost.kt`], { encoding: 'utf8' });
const manifest = JSON.parse(fs.readFileSync('entry/src/main/resources/base/profile/main_pages.json', 'utf8'));

const routeFiles = new Map([
  ['Main', 'pages/MainPage.ets'],
  ['AddTable', 'pages/imports/AddTablePage.ets'],
  ['AddCourseEntry', 'pages/imports/AddTablePage.ets'],
  ['AddCourse', 'pages/AddCoursePage.ets'],
  ['AllTables', 'pages/AllTablesPage.ets'],
  ['CourseList', 'pages/CourseListPage.ets'],
  ['CreateTable', 'pages/EditTablePage.ets'],
  ['EditTable', 'pages/EditTablePage.ets'],
  ['Appearance', 'pages/AppearancePage.ets'],
  ['CustomThemeEditor', 'pages/CustomThemeEditorPage.ets'],
  ['PeriodHeaderSettings', 'pages/PeriodHeaderSettingsPage.ets'],
  ['General', 'pages/GeneralSettingsPage.ets'],
  ['ScheduleDisplay', 'pages/ScheduleDisplayPage.ets'],
  ['Backup', 'pages/BackupPage.ets'],
  ['TableHoliday', 'pages/HolidaySettingsPage.ets'],
  ['Holiday', 'pages/HolidaySettingsPage.ets'],
  ['Export', 'pages/ExportPage.ets'],
  // 鸿蒙没有独立页: 每表提醒开关内嵌在提醒页
  ['TableReminder', 'pages/ReminderPage.ets'],
  ['Reminder', 'pages/ReminderPage.ets'],
  ['About', 'pages/AboutPage.ets'],
  ['License', 'pages/AboutPage.ets'],
  ['WidgetManagement', 'pages/WidgetManagementPage.ets'],
  ['WidgetSettings', 'pages/WidgetSettingsPage.ets'],
  ['WidgetGallery', 'pages/WidgetGalleryPage.ets'],
  ['WidgetEdit', 'pages/WidgetEditPage.ets'],
  ['PeriodTables', 'pages/PeriodTablesPage.ets'],
  ['CreatePeriodTable', 'pages/PeriodTableEditPage.ets'],
  ['PeriodEdit', 'pages/PeriodTableEditPage.ets'],
]);

const androidRouteNames = [...androidNavHost.matchAll(/entry<SleepyRoute\.([A-Za-z]+)>/g)].map(match => match[1]);
assert.deepEqual([...new Set(androidRouteNames)].sort(), [...routeFiles.keys()].sort());
assert.equal(androidRouteNames.length, 28);
assert.equal(manifest.src.length, 25);

assert.equal(new Set(manifest.src).size, manifest.src.length);
const manifestPages = new Set(manifest.src);
assert.equal(manifest.src.length, 25);
for (const [route, file] of routeFiles) {
  assert.ok(fs.existsSync(path.join('entry/src/main/ets', file)), `${route}: missing ${file}`);
  const page = `pages/${file.replace(/^pages\//, '').replace(/\.ets$/, '')}`;
  assert.ok(manifestPages.has(page), `${route}: ${page} missing from main_pages.json`);
}
const appRoot = 'entry/src/main/ets';
const allEntries = [];
const sourceFiles = [];
function walk(dir) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(file);
    else if (entry.name.endsWith('.ets')) sourceFiles.push(file);
    if (entry.name.endsWith('.ets') && /(^|\n)\s*@Entry(?:\s*\([^)]*\))?\s*(?:\r?\n|$)/m.test(fs.readFileSync(file, 'utf8'))) allEntries.push(file);
  }
}
walk(appRoot);
const forms = JSON.parse(fs.readFileSync('entry/src/main/resources/base/profile/form_config.json', 'utf8')).forms;
const formPages = new Set(forms.map(form => form.src.replace(/^\.\/ets\//, '').replace(/\.ets$/, '')));
for (const entry of allEntries) {
  const page = path.relative(appRoot, entry).replace(/\.ets$/, '');
  assert.ok(manifestPages.has(page) || formPages.has(page), `@Entry component is neither a route nor a form: ${page}`);
}

// Ensure literal router destinations resolve to registered pages, not merely existing files.
const routerTargets = new Set();
for (const file of sourceFiles) {
  const source = fs.readFileSync(file, 'utf8');
  for (const match of source.matchAll(/(?:pushUrl|replaceUrl)\s*\(\s*\{\s*url\s*:\s*['\"]([^'\"]+)/g)) routerTargets.add(match[1]);
}
for (const target of routerTargets) assert.ok(manifestPages.has(target), `router target is not registered: ${target}`);



for (const file of new Set(routeFiles.values())) {
  assert.ok(fs.existsSync(path.join('entry/src/main/ets', file)), file);
  const manifestEntry = `pages/${file.replace(/^pages\//, '').replace(/\.ets$/, '')}`;
  assert.ok(manifest.src.includes(manifestEntry), `${file} missing from main_pages.json`);
}

console.log(`PASS: Android ${androidRevision.slice(0, 9)} routes map to ${manifest.src.length} registered pages; ${manifest.src.length} route pages and ${formPages.size} form pages cover all ${allEntries.length} @Entry components`);
