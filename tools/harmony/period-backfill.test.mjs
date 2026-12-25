// 节次表回填迁移: 失败或中途被杀后下次启动要重做, 且整批成败一致。
// 直接执行 SleepyDatabase.ets, 数据库换成内存 SQLite 替身。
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

/** 按应用冷启动的方式打开同一个库, 返回初始化后的实例 */
async function open(store) {
  const passthrough = new Proxy(function () {}, {
    get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : p === 'then' ? undefined : passthrough),
    apply: () => passthrough,
    construct: () => passthrough,
  });
  const cache = new Map();
  const load = (abs) => {
    const file = abs.endsWith('.ets') ? abs : `${abs}.ets`;
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    vm.runInThisContext(`(function(require,module,exports){${compile(file)}\n})`, { filename: file })((s) => {
      if (s === '@kit.ArkData') {
        return { relationalStore: { getRdbStore: async () => store, SecurityLevel: { S1: 1 } }, preferences: passthrough };
      }
      return s.startsWith('.') ? load(path.resolve(path.dirname(file), s)) : passthrough;
    }, module, module.exports);
    return module.exports;
  };
  return load(path.join(ROOT, ETS, 'database/SleepyDatabase')).SleepyDatabase.init({});
}

/** 造一个回填之前的旧库: 有两张课表, 没有节次表 */
async function legacy() {
  const sqlite = new DatabaseSync(':memory:');
  const store = makeStore(sqlite);
  await open(store);
  sqlite.exec('DROP TABLE period_tables');
  sqlite.exec(`INSERT INTO time_tables (id, name, startDate, timeJson) VALUES (1, 'A', '2026-09-07', '[1]'), (2, 'B', '2026-09-07', '[2]')`);
  sqlite.exec('UPDATE time_tables SET periodTableId = NULL');
  store.version = 3;
  return { sqlite, store };
}

const bound = (sqlite) => sqlite.prepare(
  'SELECT t.name AS name, p.name AS period FROM time_tables t LEFT JOIN period_tables p ON p.id = t.periodTableId ORDER BY t.id'
).all().map((r) => [r.name, r.period]);

/** 让第 n 次写节次表时抛错 */
function failOn(store, n) {
  let seen = 0;
  return Object.create(store, {
    version: { get: () => store.version, set: (v) => { store.version = v; } },
    executeSql: {
      value: async (sql, args) => {
        if (sql.includes('INSERT INTO period_tables') && ++seen === n) throw new Error('disk full');
        return store.executeSql(sql, args);
      },
    },
  });
}

test('回填中途失败整批撤销, 下次启动重做', async () => {
  const { sqlite, store } = await legacy();
  await open(failOn(store, 2));
  assert.deepEqual(bound(sqlite), [['A', null], ['B', null]]);
  assert.equal(sqlite.prepare('SELECT COUNT(*) AS n FROM period_tables').get().n, 0);
  assert.equal(store.version, 7);
  await open(store);
  assert.deepEqual(bound(sqlite), [['A', 'A'], ['B', 'B']]);
  assert.notEqual(store.version, 7);
});

test('重做时节次表 id 已被占用则顺延', async () => {
  const { sqlite, store } = await legacy();
  await open(failOn(store, 1));
  sqlite.exec("INSERT INTO period_tables (id, name, timeJson) VALUES (1, '手建', '[]')");
  await open(store);
  assert.deepEqual(bound(sqlite), [['A', 'A'], ['B', 'B']]);
});

test('回填完成后再启动不会给解绑的课表重新生成节次表', async () => {
  const { sqlite, store } = await legacy();
  await open(store);
  sqlite.exec('UPDATE time_tables SET periodTableId = NULL WHERE id = 1');
  await open(store);
  assert.deepEqual(bound(sqlite), [['A', null], ['B', 'B']]);
});
