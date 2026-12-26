import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');
// 工作树不在主检出旁边时, 用 SLEEPY_ANDROID_ROOT 指定安卓仓 (与 check-*.mjs 同名变量)
const androidRoot = process.env.SLEEPY_ANDROID_ROOT
  ? new URL(`file://${process.env.SLEEPY_ANDROID_ROOT.replace(/\/?$/, '/')}`)
  : new URL('../../../../../sleepy/', import.meta.url);
const android = (path) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${path}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const harmonyPage = harmony('entry/src/main/ets/pages/imports/JwImportPage.ets');
const harmonyTables = harmony('entry/src/main/ets/pages/AllTablesPage.ets');
const harmonyRepository = harmony('entry/src/main/ets/model/ScheduleRepository.ets');
const androidActivity = android('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportActivity.kt');
const androidPreview = android('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportPreviewStage.kt');
const androidLogin = android('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportLoginStage.kt');
const androidSession = android('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportSession.kt');

test('AllTables update route passes a target timetable in explicit update mode', () => {
  assert.match(harmonyTables, /params\['targetTableId'\]\s*=\s*id/);
  assert.match(harmonyTables, /params\['updateTable'\]\s*=\s*true/);
  assert.match(harmonyPage, /this\.targetTableId\s*=.*params\['targetTableId'\]/);
  assert.match(harmonyPage, /params\['updateTable'\]\s*===\s*true/);
});

test('update target must have a verified, catalog-resolved import source before login', () => {
  assert.match(androidActivity, /target\?\.takeIf\s*\{\s*it\.jwSchoolSourceVerified\s*\}/);
  assert.match(harmonyPage, /table\s*===\s*null\s*\|\|\s*!table\.jwSchoolSourceVerified/);
  assert.match(harmonyPage, /schoolFromSourceJson\(\s*table\.jwSchoolSourceJson,\s*this\.jwViewModel\.schools,\s*true\)/);
  assert.match(harmonyPage, /this\.selectedSchool\s*=\s*school;\s*this\.stage\s*=\s*Stage\.WebViewLogin/);
  assert.match(harmonyPage, /this\.updateSourceError\s*=\s*getContext\(this\).*pg_school_lost/);
});

test('parsed update imports show added/changed/removed confirmation before repository write', () => {
  assert.match(androidPreview, /updateDiff\s*=\s*diffImportedCourses\(/);
  assert.match(androidPreview, /updateImportedCourses\(\s*targetTableId,\s*diff\.merged,\s*preview\.parseResult\.timeJson\s*\)/);
  assert.match(harmonyPage, /if\s*\(this\.updateTable\)\s*await this\.prepareUpdatePreview\(courses\)/);
  assert.match(harmonyPage, /this\.updateDiff\s*=\s*diffImportedCourses\(preview\.existingCourses, preview\.parseResult\.courses\)/);
  assert.match(harmonyPage, /update_from_jw_summary/);
  assert.match(harmonyPage, /update_from_jw_no_changes/);
  assert.match(harmonyPage, /await repo\.updateImportedCourses\(this\.targetTableId, diff\.merged, this\.configTimeJson\)/);
  assert.match(harmonyRepository, /async updateImportedCourses\(tableId: number, courses: CourseEntity\[\],/);
});

test('capture seeds effective protocol, dated lessons, source calendar and complete periods', () => {
  assert.match(androidLogin, /effectiveType = rawType\?\.takeIf \{ it\.isNotBlank\(\) \}/);
  assert.match(androidLogin, /UcasDetailFetch\.enrich\(html\)/);
  assert.match(androidLogin, /JwShsmuCaptureCalendar\.bind\(/);
  assert.match(androidLogin, /\.confirmationRows\(maxNode, sourcePeriods\)/);
  assert.match(harmonyPage, /const effectiveType:[\s\S]*?detectProtocol\(html,/);
  assert.match(harmonyPage, /UcasDetailFetch\.enrich\(html\)/);
  assert.match(harmonyPage, /JwShsmuCaptureCalendar\.bind\(/);
  assert.match(harmonyPage, /JwSourcePeriods\.confirmationRows\(/);
  assert.match(harmonyPage, /JwSourceCalendar\.resolveStartDate\(/);
  assert.match(harmonyPage, /JwSourceCalendar\.resolveWeekCount\(/);
  assert.match(harmonyPage, /JwSourceTableName\.resolve\(/);
  assert.match(harmonyPage, /JwSgSourceMetadata\.capture\(/);
});

test('draft round trip uses phase and retains all editable source fields', () => {
  assert.match(androidSession, /stage = when \(snapshot\.phase\)/);
  assert.match(harmonyPage, /tableName:\s*this\.configTableName/);
  assert.match(harmonyPage, /termWeekCount:\s*this\.configTermWeekCount/);
  assert.match(harmonyPage, /termWeekText:\s*this\.configTermWeekText/);
  assert.match(harmonyPage, /datedCourseOrigin:\s*this\.parsedDatedCourseOrigin/);
  assert.match(harmonyPage, /importSourceJson:\s*this\.importSourceJson/);
  assert.match(harmonyPage, /selectedSgAdapterId:\s*this\.selectedSgAdapterId/);
  assert.match(harmonyPage, /comboScheduleJson:\s*this\.configComboScheduleJson/);
  assert.match(harmonyPage, /snapshot\.phase\s*===\s*DRAFT_PHASE_CONFIGURE_CONFIRM/);
  assert.match(harmonyPage, /requiresSchoolConfirmation\(snapshot\)/);
  assert.match(harmonyPage, /this\.configTimeJson\s*=\s*buildTimeJsonFromRows\(this\.configRows\)/);
});

test('ICS follows Android semester anchoring, occurrence merging and period harvesting', () => {
  const androidParser = android('app/src/main/java/com/lingion/sleepy/data/parser/ScheduleParser.kt');
  const harmonyParser = harmony('entry/src/main/ets/parser/ScheduleParser.ets');
  assert.match(androidParser, /\(declaredStart \?: events\.minOf \{ it\.firstDate \}\)\.with\(java\.time\.DayOfWeek\.MONDAY\)/);
  assert.match(androidParser, /harvestNodeTimes\(/);
  assert.match(harmonyParser, /const anchor:\s*Date\s*=\s*mondayOfDate\(\s*\(declaredStart === null \? null : [^;]*\) \?\? earliest\)/);
  assert.match(harmonyParser, /harvestIcsNodeTimes\(/);
  assert.match(harmonyParser, /interface IcsSlotKey|class IcsSlotKey/);
  assert.match(harmonyParser, /allSingleSameParitySpaced2/);
});
