import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const database = fs.readFileSync('entry/src/main/ets/database/SleepyDatabase.ets', 'utf8');
const repository = fs.readFileSync('entry/src/main/ets/model/ScheduleRepository.ets', 'utf8');
const occurrence = fs.readFileSync('entry/src/main/ets/components/OccurrenceEditorSheet.ets', 'utf8');

function loadClass(source, exportName) {
  const js = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const module = { exports: {} };
  const passthrough = new Proxy(function () {}, {
    get: (target, property) => {
      if (property === Symbol.toPrimitive) return () => '';
      if (property === 'prefsContextOrNull') return () => null;
      return passthrough;
    },
    apply: () => passthrough
  });
  const context = vm.createContext({
    module, exports: module.exports, console, Error,
    require: () => passthrough
  });
  new vm.Script(`(function(require, module, exports) { ${js}\n})(require, module, exports);`).runInContext(context);
  return module.exports[exportName];
}

test('RDB rolls back the same transaction when a later write fails', async () => {
  const SleepyDatabase = loadClass(database, 'SleepyDatabase');
  const calls = [];
  const db = Object.create(SleepyDatabase.prototype);
  db.store = {
    beginTransaction: () => calls.push('begin'),
    commit: () => calls.push('commit'),
    rollBack: () => calls.push('rollback')
  };
  await assert.rejects(db.runInTransaction(async () => {
    calls.push('delete');
    throw new Error('insert failed');
  }), /insert failed/);
  assert.deepEqual(calls, ['begin', 'delete', 'rollback']);
});

test('delete-then-insert group replacement rolls back on insertion failure', async () => {
  const ScheduleRepository = loadClass(repository, 'ScheduleRepository');
  const calls = [];
  const db = {
    courseDao: {
      deleteByGroupId: async () => calls.push('delete'),
      insertAll: async () => { calls.push('insert'); throw new Error('insert failed'); }
    },
    timeTableDao: {}, periodTableDao: {}, importDraftDao: {}, calendarImportRecordDao: {}, courseColorDao: {},
    runInTransaction: async work => { calls.push('begin'); try { await work(); calls.push('commit'); }
      catch (error) { calls.push('rollback'); throw error; } }
  };
  const repo = new ScheduleRepository(db);
  repo.captureForUndo = async () => calls.push('snapshot');
  await assert.rejects(repo.updateCourseGroup(1, 'group', [{}]), error => {
    assert.match(error.message, /insert failed/);
    return true;
  });
  assert.deepEqual(calls, ['snapshot', 'begin', 'delete', 'insert', 'rollback']);
});

test('snapshot restore clears and reinserts all data in one transaction', () => {
  const apply = repository.match(/private async applySnapshot[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(apply, /runInTransaction<void>/);
  const firstWrite = apply.indexOf('await this.courseDao.deleteAll()');
  assert.ok(apply.indexOf('runInTransaction<void>') < firstWrite);
});

test('draft validation, undo capture and all writes share one transaction', () => {
  assert.match(repository, /async updateCourseGroup[\s\S]*?this\.database\.runInTransaction<void>/);
  const save = repository.match(/async saveCourseDraft[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(save.indexOf('runInTransaction<void>') < save.indexOf('this.tableDao.getById(expectedTable.id)'));
  assert.ok(save.indexOf('runInTransaction<void>') < save.indexOf('await this.captureForUndo()'));
  assert.match(save, /const saved: boolean = await this\.database\.runInTransaction<boolean>/);
  assert.ok(save.indexOf('runInTransaction<boolean>') < save.indexOf('this.tableDao.getById(expectedTable.id)'));
});

test('single-occurrence editor wraps split, replacement, and merge writes atomically', () => {
  assert.match(repository, /async saveOccurrence[\s\S]*?const saved: boolean = await this\.database\.runInTransaction<boolean>/);
  const save = repository.match(/async saveOccurrence[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(save, /courseDao\.deleteById\(occurrence\.course\.id\)/);
  assert.match(save, /courseDao\.insertAllKeepingIds\(/);
  assert.match(save, /reclaimUnusedEdgeNodes/);
  assert.doesNotMatch(occurrence, /^\s{8}await repo\.(updateCourse|insertCourse|deleteCourse)\(/m);
  assert.match(occurrence, /repo\.saveOccurrence\(/);
  assert.doesNotMatch(occurrence, /private async mergeGroupRows/);
});

test('pending new table deletion and default restoration are one repository transaction', () => {
  const discard = repository.match(/async discardNewTable[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(discard, /runInTransaction<number \| null>/);
  assert.match(discard, /deleteById\(id\)/);
  assert.match(discard, /setDefault\(fallback\.id\)/);
  assert.match(discard, /table\.id === previousDefaultId/);
});
