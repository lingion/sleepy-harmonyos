// 数据安全与错误提示的回归用例。仓库层直接执行 .ets 源码, 数据库换成内存 SQLite 替身。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';
import { DatabaseSync } from 'node:sqlite';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = 'entry/src/main/ets/';
const src = (p) => fs.readFileSync(path.join(ROOT, ETS, p), 'utf8');

/** 截取一个方法或 @Builder 的完整函数体 (按花括号配对)。 */
function body(source, signature) {
  const at = source.indexOf(signature);
  assert.ok(at >= 0, `找不到 ${signature}`);
  let i = source.indexOf('{', source.indexOf(')', at + signature.length - 1));
  const start = i;
  let depth = 0;
  for (; i < source.length; i++) {
    if (source[i] === '{') depth++;
    if (source[i] === '}' && --depth === 0) break;
  }
  return source.slice(start, i + 1);
}

const compiledCache = new Map();
function compile(file) {
  if (!compiledCache.has(file)) {
    compiledCache.set(file, ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
    }).outputText);
  }
  return compiledCache.get(file);
}

// ── 内存 SQLite 版 relationalStore 替身 ──
function makeStore(sqlite) {
  const bind = (v) => (v === undefined ? null : typeof v === 'boolean' ? (v ? 1 : 0) : v);
  const resultSet = (rows) => {
    let at = -1;
    const columns = rows.length > 0 ? Object.keys(rows[0]) : [];
    return {
      get rowCount() { return rows.length; },
      get columnCount() { return columns.length; },
      goToFirstRow() { at = 0; return rows.length > 0; },
      goToNextRow() { at++; return at < rows.length; },
      getRow() { return { ...rows[at] }; },
      getColumnIndex: (name) => columns.indexOf(name),
      getColumnName: (i) => columns[i],
      getLong: (i) => rows[at][columns[i]],
      getDouble: (i) => rows[at][columns[i]],
      getString: (i) => rows[at][columns[i]],
      close() {},
    };
  };
  const insertRow = (table, bucket) => {
    const keys = Object.keys(bucket);
    const r = sqlite.prepare(
      `INSERT OR REPLACE INTO ${table} (${keys.join(',')}) VALUES (${keys.map(() => '?').join(',')})`
    ).run(...keys.map((k) => bind(bucket[k])));
    return Number(r.lastInsertRowid);
  };
  return {
    get version() { return sqlite.prepare('PRAGMA user_version').get().user_version; },
    set version(v) { sqlite.exec(`PRAGMA user_version = ${v}`); },
    async executeSql(sql, args) {
      if (args && args.length) sqlite.prepare(sql).run(...args.map(bind)); else sqlite.exec(sql);
    },
    async querySql(sql, args) { return resultSet(sqlite.prepare(sql).all(...(args ?? []).map(bind))); },
    async insert(table, bucket) { return insertRow(table, bucket); },
    async batchInsert(table, rows) { rows.forEach((r) => insertRow(table, r)); return rows.length; },
    async update(bucket, pred) {
      const keys = Object.keys(bucket);
      const where = pred.terms.map((t) => `${t[0]} = ?`).join(' AND ');
      const r = sqlite.prepare(`UPDATE ${pred.table} SET ${keys.map((k) => `${k} = ?`).join(',')} WHERE ${where}`)
        .run(...keys.map((k) => bind(bucket[k])), ...pred.terms.map((t) => bind(t[1])));
      return Number(r.changes);
    },
    beginTransaction() { sqlite.exec('BEGIN'); },
    commit() { sqlite.exec('COMMIT'); },
    rollBack() { sqlite.exec('ROLLBACK'); },
  };
}

class RdbPredicates {
  constructor(table) { this.table = table; this.terms = []; }
  equalTo(k, v) { this.terms.push([k, v]); return this; }
}

/** 建一套全新的仓库层运行环境; overrides 可替换个别相对模块。 */
async function makeRepo(overrides = {}) {
  const sqlite = new DatabaseSync(':memory:');
  sqlite.exec('PRAGMA foreign_keys = ON');
  const store = makeStore(sqlite);
  const passthrough = new Proxy(function () {}, {
    get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : p === 'then' ? undefined : passthrough),
    apply: () => passthrough,
    construct: () => passthrough,
  });
  const storage = new Map();
  globalThis.AppStorage = {
    setOrCreate: (k, v) => storage.set(k, v), get: (k) => storage.get(k), set: (k, v) => storage.set(k, v),
  };
  const rescheduled = { count: 0 };
  const stubs = {
    '@kit.ArkData': {
      relationalStore: {
        getRdbStore: async () => store, RdbPredicates,
        SecurityLevel: { S1: 1 }, ConflictResolution: { ON_CONFLICT_REPLACE: 5 },
      },
      preferences: overrides.preferences ?? passthrough,
    },
    '@kit.ArkTS': { util: { generateRandomUUID: () => crypto.randomUUID() } },
  };
  const relative = {
    'widgets/WidgetUpdater': { WidgetUpdater: { refreshAll: async () => {} } },
    'widgets/CourseNotificationScheduler': {
      CourseNotificationScheduler: class { async scheduleAll() { rescheduled.count++; } },
    },
    ...overrides,
  };
  const cache = new Map();
  const load = (abs) => {
    const file = abs.endsWith('.ets') ? abs : `${abs}.ets`;
    const key = path.relative(path.join(ROOT, ETS), file).replace(/\.ets$/, '');
    if (Object.hasOwn(relative, key)) return relative[key];
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    const js = compile(file);
    vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })((s) => {
      if (Object.hasOwn(stubs, s)) return stubs[s];
      if (!s.startsWith('.')) return passthrough;
      return load(path.resolve(path.dirname(file), s));
    }, module, module.exports);
    return module.exports;
  };
  const at = (p) => load(path.join(ROOT, ETS, p));
  // 应用启动时 EntryAbility 先落定上下文, 仓库才能重排提醒
  at('utils/AppPrefs').AppPrefs.init({});
  const { SleepyDatabase } = at('database/SleepyDatabase');
  const db = await SleepyDatabase.init({});
  const { ScheduleRepository } = at('model/ScheduleRepository');
  const { CourseEntity, TimeTableEntity } = at('model/ScheduleData');
  const { PeriodTableEntity } = at('model/PeriodTableData');
  const { UndoManager } = at('model/UndoManager');
  UndoManager.clear();
  return {
    repo: new ScheduleRepository(db), db, sqlite, at, rescheduled,
    CourseEntity, TimeTableEntity, PeriodTableEntity, UndoManager,
  };
}

const TIME = JSON.stringify([
  { node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' },
  { node: 3, start: '10:00', end: '10:45' }, { node: 4, start: '10:55', end: '11:40' },
]);
const TIME_B = TIME.replace('08:00', '07:30');
const SMART = '{"schemaVersion":1,"marker":"keep"}';

const table = (env, extra = {}) => new env.TimeTableEntity({
  name: '课表', startDate: '2026-09-07', maxWeek: 18, nodesPerDay: 4, timeJson: TIME,
  smartConfigJson: SMART, isDefault: true, ...extra,
});
const course = (env, tableId, extra = {}) => new env.CourseEntity({
  groupId: 'g1', tableId, courseName: '高等数学', day: 1, startNode: 1, step: 2,
  startWeek: 1, endWeek: 9, type: 3, selectedWeeks: '1,3,9', ...extra,
});

/** 内存版 preferences */
function memoryPreferences() {
  const values = new Map();
  const prefs = {
    getSync: (k, fallback) => (values.has(k) ? values.get(k) : fallback),
    putSync: (k, v) => values.set(k, v),
    deleteSync: (k) => values.delete(k),
    hasSync: (k) => values.has(k),
    getAllSync: () => Object.fromEntries(values),
    flushSync() {},
    flush: async () => {},
  };
  return { getPreferencesSync: () => prefs };
}

test('撤回删表连同调休安排与日历闹钟一起找回, 重做再次清掉', async () => {
  const alarms = new Map();
  const env = await makeRepo({
    preferences: memoryPreferences(),
    'utils/CalendarAlarmScheduler': {
      CalendarAlarmScheduler: class {
        async cancelForTables(ids) {
          const removed = new Map(ids.filter((id) => alarms.has(id)).map((id) => [id, alarms.get(id)]));
          ids.forEach((id) => alarms.delete(id));
          return removed;
        }
        async republish(id, requests) { alarms.set(id, requests); }
      },
    },
  });
  const { getHolidayTransfers, setHolidayTransfers } = env.at('utils/AppPrefs');
  const id = await env.repo.insertTable(table(env));
  setHolidayTransfers({}, id, [{ sourceDate: '2026-10-01', targetDate: '2026-10-10', segmentId: 's' }]);
  alarms.set(id, [{ title: '第一节' }]);
  env.UndoManager.clear();
  await env.repo.deleteTable(id);
  assert.equal(getHolidayTransfers({}, id).length, 0);
  assert.equal(alarms.has(id), false);
  await env.repo.restoreLastSnapshot();
  assert.equal(getHolidayTransfers({}, id).length, 1);
  assert.equal(alarms.get(id)?.length, 1);
  await env.repo.redoLastUndo();
  assert.equal(getHolidayTransfers({}, id).length, 0);
  assert.equal(alarms.has(id), false);
});

test('复制课表中途插课失败时不留下空副本', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  await env.repo.insertCoursesKeepingGroups([course(env, id)]);
  env.repo.insertCoursesKeepingGroups = async () => { throw new Error('disk full'); };
  await assert.rejects(env.repo.duplicateTable(id), /disk full/);
  assert.equal((await env.repo.getAllTables()).length, 1);
});

test('改节次表中途失败时节次表与课程一起回滚', async () => {
  const env = await makeRepo();
  const pid = await env.repo.insertPeriodTable(new env.PeriodTableEntity({ name: 'P', nodesPerDay: 4, timeJson: TIME }));
  const original = env.repo.updateSharedPeriodPreservingEdgeCourses;
  env.repo.updateSharedPeriodPreservingEdgeCourses = async function (next) {
    await original.call(this, next);
    throw new Error('disk full');
  };
  const next = await env.repo.getPeriodTable(pid);
  next.timeJson = TIME_B;
  await assert.rejects(env.repo.updatePeriodTable(next), /disk full/);
  assert.equal((await env.repo.getPeriodTable(pid)).timeJson, TIME);
});

test('撤回写库失败时快照留在撤回栈里', async () => {
  const env = await makeRepo();
  await env.repo.insertTable(table(env));
  env.repo.applySnapshot = async () => { throw new Error('disk full'); };
  await assert.rejects(env.repo.restoreLastSnapshot(), /disk full/);
  assert.equal(env.repo.canUndo, true);
});

test('撤回与重做失败时课表页给出提示', () => {
  const page = src('pages/SchedulePage.ets');
  for (const signature of ['async handleUndoTap(', 'async handleRedoTap(']) {
    assert.match(body(page, signature), /catch \(e\)[\s\S]*app\.string\.pg_op_failed/);
  }
});

test('删除带季节节次的作息表前, 两种确认框都说明季节切换会失效', () => {
  const page = src('pages/PeriodTableEditPage.ets');
  assert.equal(page.match(/app\.string\.period_table_delete_seasonal_hint/g)?.length, 2);
});

test('异常原文只进日志, 不直接显示给用户', () => {
  for (const name of ['AllTablesPage', 'CourseListPage', 'PeriodTablesPage', 'PeriodTableEditPage',
    'PeriodHeaderSettingsPage']) {
    assert.doesNotMatch(src(`pages/${name}.ets`), /(message:|this\.error =|this\.errorMessage =) e instanceof Error/, name);
  }
});

// ───────────── 删默认课表的继任与当前课表交接 ─────────────

async function threeTables() {
  const env = await makeRepo({
    preferences: memoryPreferences(),
    'utils/CalendarAlarmScheduler': {
      CalendarAlarmScheduler: class { async cancelForTables() { return new Map(); } async republish() {} },
    },
  });
  const ids = [];
  for (const createdAt of [1, 2, 3]) {
    ids.push(await env.repo.insertTable(table(env, { name: `表${createdAt}`, createdAt, isDefault: createdAt === 1 })));
  }
  const prefs = env.at('utils/AppPrefs');
  env.UndoManager.clear();
  return {
    env, ids,
    current: () => prefs.getCurrentTableId({}),
    select: (id) => prefs.setCurrentTableId({}, id),
    defaultId: async () => (await env.db.timeTableDao.getDefault())?.id ?? null,
  };
}

test('删掉默认且当前的课表, 默认和当前交给最新创建的那张', async () => {
  const { env, ids, current, select, defaultId } = await threeTables();
  select(ids[0]);
  await env.repo.deleteTable(ids[0]);
  assert.equal(await defaultId(), ids[2]);
  assert.equal(current(), ids[2]);
});

test('删的不是默认课表时默认不动; 最后一张删掉后清掉当前选中', async () => {
  const { env, ids, current, select, defaultId } = await threeTables();
  select(ids[1]);
  await env.repo.deleteTable(ids[1]);
  assert.equal(await defaultId(), ids[0]);
  assert.equal(current(), ids[0]);
  await env.repo.deleteTable(ids[2]);
  await env.repo.deleteTable(ids[0]);
  assert.equal(current(), null);
});

test('撤回删掉当前课表会重新选中它, 重做再次交接', async () => {
  const { env, ids, current, select, defaultId } = await threeTables();
  select(ids[0]);
  await env.repo.deleteTable(ids[0]);
  await env.repo.restoreLastSnapshot();
  assert.equal(current(), ids[0]);
  assert.equal(await defaultId(), ids[0]);
  await env.repo.redoLastUndo();
  assert.equal(current(), ids[2]);
});

test('撤回时两边课表都在, 保留撤回点之后的切表', async () => {
  const { env, ids, current, select } = await threeTables();
  select(ids[0]);
  await env.repo.insertTable(table(env, { name: '表4', createdAt: 4, isDefault: false }));
  select(ids[1]);
  await env.repo.restoreLastSnapshot();
  assert.equal(current(), ids[1]);
});

test('覆盖恢复清旧课表时不另指继任者, 也不改当前选中', async () => {
  const { env, ids, current, select, defaultId } = await threeTables();
  select(ids[0]);
  await env.db.runInTransaction(() => env.repo.deleteTable(ids[0], false));
  assert.equal(await defaultId(), null);
  assert.equal(current(), ids[0]);
});
