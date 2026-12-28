// 覆盖当前课表: 直接执行 .ets 源码, 数据库用内存替身 (快照回滚, 与 RDB 事务一致)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');

const anything = new Proxy(function () {}, {
  get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : p === 'then' ? undefined : anything),
  apply: () => anything, construct: () => anything
});

globalThis.AppStorage ??= { get: () => undefined, setOrCreate: () => {}, set: () => {} };

const compiled = new Map();
function transpile(filename) {
  if (!compiled.has(filename)) {
    compiled.set(filename, ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
    }).outputText);
  }
  return compiled.get(filename);
}

/** 每次调用一套全新模块; prefs 与闹钟是可观察的替身 */
function app() {
  const state = { current: null, transfers: new Map(), alarms: new Map(), context: null };
  state.context = { resourceManager: { getStringByNameSync: (k, ...a) => [k, ...a].join(':') } };
  const prefs = {
    prefsContextOrNull: () => state.context,
    getCurrentTableId: () => state.current,
    getCurrentTableIdWithoutContext: () => state.current,
    setCurrentTableId: (_c, id) => { state.current = id; },
    getHolidayTransfers: (_c, id) => state.transfers.get(id) ?? [],
    setHolidayTransfers: (_c, id, v) => state.transfers.set(id, v),
    clearHolidayTransfers: (_c, id) => state.transfers.delete(id),
    getCourseColorModeWithoutContext: () => 0
  };
  class CalendarAlarmScheduler {
    async cancelForTables(ids) {
      const out = new Map();
      for (const id of ids) { if (state.alarms.has(id)) { out.set(id, state.alarms.get(id)); state.alarms.delete(id); } }
      return out;
    }
    async republish(id, requests) { state.alarms.set(id, requests); }
  }
  const stubs = [
    [/AppPrefs$/, new Proxy(prefs, { get: (t, p) => (p in t ? t[p] : anything) })],
    [/CalendarAlarmScheduler$/, { CalendarAlarmScheduler }],
    [/(WidgetUpdater|CourseNotificationScheduler|ReminderTableScope|ThemeResolver|PrefsMirror)$/, anything],
    [/database\/(SleepyDatabase|PeriodTableDao|ImportDraftDao|CalendarImportRecordDao|CourseColorDao)$/, anything]
  ];
  const cache = new Map();
  const load = (file) => {
    const filename = file.endsWith('.ets') ? file : `${file}.ets`;
    if (cache.has(filename)) return cache.get(filename).exports;
    const module = { exports: {} };
    cache.set(filename, module);
    const js = transpile(filename);
    const req = (s) => {
      const stub = stubs.find(([re]) => re.test(s));
      if (stub) return stub[1];
      return s.startsWith('.') ? load(path.resolve(path.dirname(filename), s)) : anything;
    };
    vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename })(req, module, module.exports);
    return module.exports;
  };
  const from = (p) => load(path.join(ETS, p));
  return { state, from };
}

const SLOTS = (n, shift = 0) => JSON.stringify(Array.from({ length: n }, (_, i) => ({
  node: i + 1,
  start: `${String(8 + i + shift).padStart(2, '0')}:00`, end: `${String(8 + i + shift).padStart(2, '0')}:45`
})));

/** 内存数据库: 读写都复制, 事务失败时整体回滚 */
function setup({ failCourseInsertFor = null, courseInsertReturns = null, dropLastId = false } = {}) {
  const a = app();
  const { ScheduleRepository } = a.from('model/ScheduleRepository');
  const { CourseEntity, TimeTableEntity } = a.from('model/ScheduleData');
  const { PeriodTableEntity } = a.from('model/PeriodTableData');
  const { UndoManager } = a.from('model/UndoManager');
  let db = { tables: [], courses: [], periods: [], next: 100 };
  const copy = (Type, row, patch = {}) => Object.assign(new Type(row), row, patch);
  const insert = (list, Type) => async (row) => {
    const id = row.id > 0 ? row.id : db.next++;
    db[list].push(copy(Type, row, { id }));
    return id;
  };
  const dao = (list, Type) => ({
    getAll: async () => db[list].map((r) => copy(Type, r)),
    getById: async (id) => { const r = db[list].find((x) => x.id === id); return r ? copy(Type, r) : null; },
    insert: insert(list, Type),
    update: async (row) => { db[list] = db[list].map((r) => (r.id === row.id ? copy(Type, row) : r)); },
    deleteAll: async () => { db[list] = []; }
  });
  const insertCourses = async (rows) => {
    const ids = [];
    for (const r of rows) {
      if (failCourseInsertFor === r.courseName) throw new Error('insert failed');
      if (courseInsertReturns !== null && r.courseName === '新课') { ids.push(courseInsertReturns); continue; }
      ids.push(await insert('courses', CourseEntity)(r));
    }
    return ids;
  };
  const courseDao = {
    ...dao('courses', CourseEntity),
    getByTable: async (id) => db.courses.filter((c) => c.tableId === id).map((c) => copy(CourseEntity, c)),
    deleteByTableId: async (id) => { db.courses = db.courses.filter((c) => c.tableId !== id); },
    insertAll: async (rows) => { const ids = await insertCourses(rows); return dropLastId ? ids.slice(0, -1) : ids; }, insertAllKeepingIds: insertCourses
  };
  const timeTableDao = {
    ...dao('tables', TimeTableEntity),
    getDefault: async () => { const r = db.tables.find((t) => t.isDefault); return r ? copy(TimeTableEntity, r) : null; },
    setDefault: async (id) => { for (const t of db.tables) t.isDefault = t.id === id; },
    insertAll: async (rows) => { for (const r of rows) await insert('tables', TimeTableEntity)(r); }
  };
  const periodTableDao = {
    ...dao('periods', PeriodTableEntity),
    insertAll: async (rows) => { for (const r of rows) await insert('periods', PeriodTableEntity)(r); }
  };
  const clone = () => ({
    tables: db.tables.map((r) => copy(TimeTableEntity, r)), courses: db.courses.map((r) => copy(CourseEntity, r)),
    periods: db.periods.map((r) => copy(PeriodTableEntity, r)), next: db.next
  });
  const repo = new ScheduleRepository({
    courseDao, timeTableDao, periodTableDao, importDraftDao: anything, calendarImportRecordDao: anything,
    courseColorDao: anything,
    runInTransaction: async (work) => { const before = clone(); try { return await work(); } catch (e) { db = before; throw e; } }
  });
  const table = (o) => new TimeTableEntity({ maxWeek: 18, nodesPerDay: 4, timeJson: SLOTS(4), startDate: '2026-09-07', ...o });
  const course = (o) => new CourseEntity({ day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16, type: 0, ...o });
  db.periods.push(new PeriodTableEntity({ id: 7, name: '共享作息', nodesPerDay: 4, timeJson: SLOTS(4) }));
  db.tables.push(
    table({ id: 1, name: '大三上', color: '#FF123456', isDefault: false, periodTableId: 7, reminderEnabled: true, createdAt: 5 }),
    table({ id: 2, name: '别的课表', isDefault: true })
  );
  db.courses.push(
    course({ id: 11, tableId: 1, courseName: '旧课', groupId: 'g-old', color: '#FFAA0000' }),
    course({ id: 12, tableId: 1, courseName: '同名课', groupId: 'g-same', color: '#FF00AA00' }),
    course({ id: 21, tableId: 2, courseName: '别的课', groupId: 'g-other' })
  );
  a.state.current = 2;
  const imported = (o = {}) => table({ id: 0, name: '导入课表', startDate: '2027-03-01', maxWeek: 20, nodesPerDay: 5, timeJson: SLOTS(5, 1), ...o });
  const rows = [course({ id: 0, courseName: '新课', groupId: 'n1' }), course({ id: 0, courseName: '同名课', groupId: 'n2', day: 3 })];
  const period = () => new PeriodTableEntity({ name: '导入作息', nodesPerDay: 5, timeJson: SLOTS(5, 1) });
  return { ...a, repo, UndoManager, get db() { return db; }, imported, rows, period, course, snapshot: () => JSON.stringify([db.tables, db.courses, db.periods]) };
}
const names = (w, id) => w.db.courses.filter((c) => c.tableId === id).map((c) => c.courseName);

test('覆盖只删目标课表的课程, 保留颜色与提醒, 并设为默认和当前课表', async () => {
  const w = setup();
  await w.repo.replaceTableWithImport(1, w.imported(), w.rows, w.period(), null, false, null);
  const t = w.db.tables.find((x) => x.id === 1);
  assert.deepEqual(names(w, 1), ['新课', '同名课']);
  assert.deepEqual(names(w, 2), ['别的课']);
  assert.deepEqual([t.name, t.startDate, t.maxWeek, t.nodesPerDay], ['导入课表', '2027-03-01', 20, 5]);
  assert.deepEqual([t.color, t.reminderEnabled, t.createdAt, t.isDefault], ['#FF123456', true, 5, true]);
  assert.equal(w.db.tables.find((x) => x.id === 2).isDefault, false);
  assert.equal(w.state.current, 1);
  assert.equal(w.db.tables.length, 2, '没要求备份就不多出课表');
});

test('同名课程沿用原来的分组, 颜色不变', async () => {
  const w = setup();
  await w.repo.replaceTableWithImport(1, w.imported(), w.rows, w.period(), null, false, null);
  assert.equal(w.db.courses.find((c) => c.tableId === 1 && c.courseName === '同名课').groupId, 'g-same');
});

test('共享作息表不被改写: 不同作息另建一张, 相同则继续绑定', async () => {
  const w = setup();
  const shared = JSON.stringify(w.db.periods[0]);
  await w.repo.replaceTableWithImport(1, w.imported(), w.rows, w.period(), null, false, null);
  assert.equal(JSON.stringify(w.db.periods[0]), shared);
  assert.equal(w.db.periods.length, 2);
  assert.equal(w.db.tables.find((x) => x.id === 1).periodTableId, w.db.periods[1].id);
  const k = setup();
  await k.repo.replaceTableWithImport(1, k.imported({ timeJson: SLOTS(4), nodesPerDay: 4 }), k.rows, null, 7, false, null);
  assert.equal(k.db.periods.length, 1);
  assert.equal(k.db.tables.find((x) => x.id === 1).periodTableId, 7);
});

test('备份冻结原课表的作息和课程, 不成为默认, 不带提醒', async () => {
  const w = setup();
  await w.repo.replaceTableWithImport(1, w.imported(), w.rows, w.period(), null, false, '大三上-备份');
  const b = w.db.tables.find((t) => t.name === '大三上-备份');
  assert.deepEqual(names(w, b.id), ['旧课', '同名课']);
  assert.deepEqual([b.periodTableId, b.isDefault, b.reminderEnabled, b.timeJson], [null, false, false, SLOTS(4)]);
});

test('任何一步失败都整体回滚, 原课程还在', async () => {
  for (const opts of [{ failCourseInsertFor: '同名课' }, { courseInsertReturns: -1 }, { dropLastId: true }]) {
    const w = setup(opts);
    const before = w.snapshot();
    const backup = opts.courseInsertReturns ? '备份' : null;
    await assert.rejects(w.repo.replaceTableWithImport(1, w.imported(), w.rows, w.period(), null, false, backup));
    assert.equal(w.snapshot(), before);
    assert.equal(w.state.current, 2);
  }
});

test('没有课程或作息缺节次时拒绝, 也不留下撤回步', async () => {
  const w = setup();
  const before = w.snapshot();
  await assert.rejects(w.repo.replaceTableWithImport(1, w.imported(), [], w.period(), null, false, '备份'), /at least one course/);
  const late = [w.course({ courseName: '晚课', startNode: 9, step: 1 })];
  await assert.rejects(w.repo.replaceTableWithImport(1, w.imported(), late, w.period(), null, false, '备份'), /slot_time_required/);
  assert.equal(w.snapshot(), before);
  assert.equal(w.UndoManager.hasSnapshot, false);
});

test('一次撤回恢复原样, 闹钟跟着恢复, 调休安排始终不动', async () => {
  const w = setup();
  const before = { t: names(w, 1), n: w.db.tables.length };
  w.state.alarms.set(1, ['旧闹钟']);
  w.state.alarms.set(2, ['别的闹钟']);
  w.state.transfers.set(1, ['调休']);
  await w.repo.replaceTableWithImport(1, w.imported(), w.rows, w.period(), null, false, '备份');
  assert.equal(w.state.alarms.has(1), false);
  assert.deepEqual(w.state.alarms.get(2), ['别的闹钟']);
  assert.deepEqual(w.state.transfers.get(1), ['调休']);
  w.state.transfers.set(1, ['覆盖后改的调休']);
  assert.equal(await w.repo.restoreLastSnapshot(), true);
  assert.deepEqual(names(w, 1), before.t);
  assert.equal(w.db.tables.length, before.n);
  assert.equal(w.db.tables.find((t) => t.id === 1).name, '大三上');
  assert.deepEqual(w.state.alarms.get(1), ['旧闹钟']);
  assert.deepEqual(w.state.transfers.get(1), ['覆盖后改的调休']);
  assert.equal(await w.repo.redoLastUndo(), true);
  assert.deepEqual(names(w, 1), ['新课', '同名课']);
  assert.equal(w.state.alarms.has(1), false);
  assert.deepEqual(w.state.transfers.get(1), ['覆盖后改的调休']);
});

// ── 预填与解析标记 ──
const rules = () => {
  const a = app();
  const { TimeTableEntity, CourseEntity } = a.from('model/ScheduleData');
  const { PeriodTableEntity } = a.from('model/PeriodTableData');
  const table = new TimeTableEntity({ id: 1, name: '大三上', startDate: '2026-09-07', maxWeek: 18, nodesPerDay: 4, timeJson: SLOTS(4) });
  const source = (o = {}) => ({
    tableName: '导入', startDate: '2027-03-01', timeJson: SLOTS(5, 1), nodesPerDay: 5, maxWeek: 16,
    courses: [new CourseEntity({ startNode: 1, step: 2, endWeek: 12 })], undeclared: [], ...o
  });
  return { ...a.from('utils/ImportReplace'), table, source, period: (o) => new PeriodTableEntity({ id: 7, timeJson: SLOTS(4), nodesPerDay: 4, ...o }) };
};

test('导入写明的值优先, 没写明的沿用原课表', () => {
  const r = rules();
  const stated = r.replacePrefill(r.source(), r.table, null);
  assert.deepEqual([stated.tableName, stated.startDate, stated.bindPeriodTableId], ['导入', '2027-03-01', null]);
  assert.match(stated.timeJson, /09:00/);
  const silent = r.replacePrefill(r.source({ undeclared: ['NAME', 'START_DATE'], timeJson: '' }), r.table, null);
  assert.deepEqual([silent.tableName, silent.startDate], ['大三上', '2026-09-07']);
  assert.match(silent.timeJson, /08:00/);
});

test('作息相同或没写明时继续绑定共享作息, 不同才解绑', () => {
  const r = rules();
  assert.equal(r.replacePrefill(r.source({ timeJson: '' }), r.table, r.period()).bindPeriodTableId, 7);
  assert.equal(r.replacePrefill(r.source({ timeJson: SLOTS(4) }), r.table, r.period()).bindPeriodTableId, 7);
  assert.equal(r.replacePrefill(r.source(), r.table, r.period()).bindPeriodTableId, null);
});

test('没写明总周数时只加长不缩短', () => {
  const r = rules();
  assert.equal(r.replacedMaxWeek(r.source({ maxWeek: 16 }), 18), 16);
  assert.equal(r.replacedMaxWeek(r.source({ maxWeek: 0 }), 18), 18);
  assert.equal(r.replacedMaxWeek(r.source({ maxWeek: 20, undeclared: ['MAX_WEEK'] }), 18), 18);
  assert.equal(r.replacedMaxWeek(r.source({ maxWeek: 0, courses: [{ endWeek: 22 }] }), 18), 22);
});

test('解析器标出来源没写明的字段', () => {
  const { parseSchedule } = app().from('parser/ScheduleParser');
  const marks = (text) => [...(parseSchedule(text, 1, '#FF0000').undeclared ?? [])].sort();
  const event = ['BEGIN:VEVENT', 'SUMMARY:数学', 'DTSTART:20260302T080000', 'DTEND:20260302T094000', 'END:VEVENT'];
  assert.deepEqual(marks(['BEGIN:VCALENDAR', ...event, 'END:VCALENDAR'].join('\r\n')), ['NAME']);
  assert.deepEqual(marks(['BEGIN:VCALENDAR', 'X-WR-CALNAME:春季', ...event, 'END:VCALENDAR'].join('\r\n')), []);
  assert.deepEqual(marks('课程名称,星期,开始节数,结束节数,老师,地点,周数\n数学,1,1,2,张,A101,1-16'), ['NAME', 'START_DATE']);
});

test('预览开关默认关闭, 教务导入不提供, 取消核对只退回预览', () => {
  const sheet = fs.readFileSync(path.join(ETS, 'components/ImportSheet.ets'), 'utf8');
  assert.match(sheet, /@State replaceCurrentToggle: boolean = false;/);
  assert.match(sheet, /if \(this\.externalResult === null\) \{\s*Row\(\{ space: 10 \}\) \{\s*Column\(\) \{\s*Text\(\$r\('app\.string\.import_replace_current'\)\)/);
  const start = sheet.match(/private async startReplace[\s\S]*?\n  \}/)[0];
  assert.doesNotMatch(start, /applyTableReplace|replaceTableWithImport/);
  const cancel = sheet.match(/private dismissConfirm[\s\S]*?\n  \}/)[0];
  assert.match(cancel, /if \(this\.replaceDecision !== null\) \{\s*this\.replaceDecision = null;\s*\} else/);
  assert.ok(sheet.indexOf('if (this.replaceDecision !== null) {\n      this.dismissConfirm()') < sheet.indexOf('if (this.preview !== null) {\n      this.dismissPreview()'));
  assert.equal(sheet.match(/scrollMax\(420, this\.previewReserve\(\)\)/g).length, 2, '两种外观都给第三行开关留出高度');
  assert.equal(sheet.match(/destructive: this\.replaceDecision !== null/g).length, 2);
});

test('CSV 的时间列成为作息, 自定义时间的行只归课程自己', () => {
  const { parseSchedule } = app().from('parser/ScheduleParser');
  const csv = (...rows) => parseSchedule(['课程名,教师,教室,星期,开始节数,结束节数,周次,开始时间,结束时间,自定义时间', ...rows].join('\n'), 1, '#FF0000');
  const slots = (result) => JSON.parse(result.timeJson).map((s) => `${s.node} ${s.start}-${s.end}`);

  const single = csv('数学,张三,A101,1,1,1,1-16,8:30,09:15,', '英语,张三,A101,1,2,2,1-16,09:20,10:05,');
  assert.deepEqual(slots(single), ['1 08:30-09:15', '2 09:20-10:05']);
  assert.equal(single.nodesPerDay, 2);

  // 跨节的行只给出首末节的外边界, 单节的行再补准
  const mixed = csv('数学,张三,A101,1,1,2,1-16,08:30,10:05,', '英语,张三,A101,2,1,1,1-16,08:30,09:15,');
  assert.deepEqual(slots(mixed), ['1 08:30-09:15', '2 08:30-10:05']);

  const own = csv('讲座,张三,A101,3,5,6,1-16,18:10,19:40,是');
  assert.equal(own.timeJson, '');
  assert.deepEqual([own.courses[0].ownTime, own.courses[0].startTime, own.courses[0].endTime], [true, '18:10', '19:40']);
  assert.equal(own.nodesPerDay, 6);

  const bad = csv('数学,张三,A101,1,1,1,1-16,10:00,09:00,', '英语,张三,A101,1,2,2,1-16,25:00,26:00,');
  assert.equal(bad.timeJson, '');
  assert.equal(bad.courses.length, 2);
});
