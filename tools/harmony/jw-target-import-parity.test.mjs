import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
// 工作树不在主检出旁边时, 用 SLEEPY_ANDROID_ROOT 指定安卓仓 (与 check-*.mjs 同名变量)
const androidRoot = process.env.SLEEPY_ANDROID_ROOT
  ? new URL(`file://${process.env.SLEEPY_ANDROID_ROOT.replace(/\/?$/, '/')}`)
  : new URL('../../../../../sleepy/', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');
const android = (path) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${path}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const addTablePage = harmony('entry/src/main/ets/pages/imports/AddTablePage.ets');
const jwPage = harmony('entry/src/main/ets/pages/imports/JwImportPage.ets');
const importSheet = harmony('entry/src/main/ets/components/ImportSheet.ets');
const repository = harmony('entry/src/main/ets/model/ScheduleRepository.ets');
const androidJwPreview = android('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportPreviewStage.kt');
const androidImportSheet = android('app/src/main/java/com/lingion/sleepy/ui/screen/imports/ImportSheet.kt');
const androidParser = android('app/src/main/java/com/lingion/sleepy/data/parser/ScheduleParser.kt');
const harmonyParser = harmony('entry/src/main/ets/parser/ScheduleParser.ets');

test('Harmony add-course JW route carries the selected timetable into import', () => {
  assert.match(addTablePage, /targetTableId:\s*this\.addingCourses\s*\?\s*this\.targetTableId\s*:\s*0/);
  assert.match(jwPage, /this\.targetTableId\s*>\s*0\s*&&\s*!this\.updateTable/);
  assert.match(jwPage, /this\.jwImportPreview\s*=\s*preview\.parseResult/);
  assert.match(jwPage, /targetTableId:\s*this\.targetTableId/);
  assert.match(jwPage, /addingCourses:\s*true/);
  assert.match(jwPage, /externalResult:\s*this\.jwImportPreview/);
});

test('target add flow selects groups before preview and uses shared append decision', () => {
  assert.match(androidJwPreview, /CourseSelectionSheet\([\s\S]*?buildImportPreview\([\s\S]*?tableId\s*=\s*targetTableId/);
  assert.match(androidJwPreview, /toCourseEntities\(parsedCourses,\s*targetId/);
  assert.match(androidJwPreview, /applySharedImport\(preview,\s*decision\)/);
  assert.match(androidImportSheet, /rememberSaveable\(preview\.targetTableId\)\s*\{\s*mutableStateOf\(true\)\s*\}/);
  assert.match(androidImportSheet, /rememberSaveable\(preview\.targetTableId\)\s*\{\s*mutableStateOf\(false\)\s*\}/);
  assert.match(androidImportSheet, /repo\.appendImportedCourses\(/);
  assert.match(jwPage, /private onCourseSelectionConfirmed\([\s\S]*?if\s*\(this\.targetTableId\s*>\s*0\s*&&\s*!this\.updateTable\)[\s\S]*?this\.jwImportPreview\s*=/);
  assert.match(jwPage, /toCourseEntities\(courses, this\.targetTableId/);
  assert.match(importSheet, /if\s*\(this\.addingToTable\(\)\)\s*\{\s*this\.pendingSelection\s*=\s*result/);
  assert.match(importSheet, /backupOriginalToggle:\s*boolean\s*=\s*true/);
  assert.match(importSheet, /appendConflictsToggle:\s*boolean\s*=\s*false/);
  assert.match(importSheet, /repo\.appendImportedCourses\(/);
  assert.match(importSheet, /repo\.appendImportedCourses\(\s*p\.targetTableId,\s*p\.courses/);
  assert.match(repository, /async appendImportedCourses\(\s*tableId: number,[\s\S]*?return this\.copyCourseForTable\(c, tableId/);
  assert.match(repository, /table\.timeJson = bound !== null \? table\.timeJson : extended/);
  assert.match(repository, /backupOriginal\)[\s\S]*?this\.insertTableForImport\(backup\)/);
});

test('new-table and update-table flows remain distinct from target append', () => {
  assert.match(jwPage, /if\s*\(this\.updateTable\)\s*\{[\s\S]*?this\.prepareUpdatePreview/);
  assert.match(jwPage, /this\.showConfigDialog\(\)/);
  assert.match(jwPage, /applyNewTableImport\(/);
  assert.match(jwPage, /await repo\.updateImportedCourses\(this\.targetTableId,\s*diff\.merged/);
});

test('target append and update previews preserve target calendar, source metadata and selected groups', () => {
  assert.match(androidJwPreview, /val builtPreview = buildImportPreview\([\s\S]*?parseResult = ScheduleParser\.ParseResult\([\s\S]*?maxWeek = maxOf\(configTermWeekCount/);
  assert.match(jwPage, /private async buildJwPreview[\s\S]*?effectivePeriodTable[\s\S]*?target\.startDate/);
  assert.match(jwPage, /this\.prepareTargetPreview\(result\.courses\)/);
  assert.match(jwPage, /this\.prepareUpdatePreview\(courses\)[\s\S]*?buildJwPreview/);
});

test('WakeUp import retains table periods, source provenance and per-course clock fields', () => {
  assert.match(androidParser, /harvestTimeFromTableInfo\(root, name\)/);
  assert.match(androidParser, /originalImportSource\(sourceText\)/);
  assert.match(androidParser, /ownTime = !ownStart\.isNullOrBlank\(\) && !ownEnd\.isNullOrBlank\(\)/);
  assert.match(harmonyParser, /function harvestTimeFromTableInfo/);
  assert.match(harmonyParser, /tableInfo\?\.timeList/);
  assert.match(harmonyParser, /originalImportSource\(sourceText\)/);
  assert.match(harmonyParser, /originalJwSchoolSource\(sourceText\)/);
  assert.match(harmonyParser, /fixedDate:\s*parseFixedDate\(el\.fixedDate\)/);
  assert.match(harmonyParser, /ownTime:\s*ownTime[\s\S]*?startTime:\s*ownTime\s*\?\s*ownStart/);
  assert.match(harmonyParser, /nodesPerDay:\s*Math\.max\(declaredNodes,\s*courseReach\)/);
});
