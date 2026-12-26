// 课程、课表、作息表编辑与导入链路的真机可用性契约。
// 数据层用例直接执行仓库层 .ets 源码, 数据库换成内存 SQLite 替身, 核对落库后的真实行;
// 界面层用例核对源码结构 (图标坐标系、列表键、参数传递方式、弹窗点击归属)。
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
      preferences: passthrough,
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

test('只改课表名和周数时, 自动作息配置原样保留', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  const next = await env.repo.getTable(id);
  next.name = '新名字';
  next.maxWeek = 20;
  const pid = await env.repo.insertPeriodTable(new env.PeriodTableEntity({ name: 'P', nodesPerDay: 4, timeJson: TIME }));
  await env.repo.updateTableMetadataAndBind(next, pid);
  await env.repo.updateTableMetadataAndBind(next, pid);
  const saved = await env.repo.getTable(id);
  assert.equal(saved.name, '新名字');
  assert.equal(saved.periodTableId, pid);
  assert.equal(saved.smartConfigJson, SMART);
});

test('只改课表名也能撤回到改名之前', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  env.UndoManager.clear();
  const next = await env.repo.getTable(id);
  next.name = '新名字';
  await env.repo.updateTableMetadataAndBind(next, null);
  assert.equal(env.repo.canUndo, true);
  await env.repo.restoreLastSnapshot();
  assert.equal((await env.repo.getTable(id)).name, '课表');
});

test('没有实际改动的课表保存不占用撤回步数', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  env.UndoManager.clear();
  await env.repo.updateTableMetadataAndBind(await env.repo.getTable(id), null);
  assert.equal(env.repo.canUndo, false);
});

test('复制课表、保留分组写入、覆盖导入、新表导入都保留自选周', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  await env.repo.insertCoursesKeepingGroups([course(env, id)]);
  assert.equal((await env.repo.getCourses(id))[0].selectedWeeks, '1,3,9');
  const copyId = await env.repo.duplicateTable(id);
  assert.equal((await env.repo.getCourses(copyId))[0].selectedWeeks, '1,3,9');
  await env.repo.replaceCourses(id, [course(env, id)], true);
  assert.equal((await env.repo.getCourses(id))[0].selectedWeeks, '1,3,9');
  for (const keep of [true, false]) {
    const imported = await env.repo.importNewTable(
      table(env, { name: `导入${keep}` }), [course(env, 0)], null, null, keep);
    assert.equal((await env.repo.getCourses(imported))[0].selectedWeeks, '1,3,9');
  }
});

test('删整门课后回收边缘空节次', async () => {
  const env = await makeRepo();
  const edge = JSON.stringify([{ node: 0, start: '07:00', end: '07:45', edge: 'before' }, ...JSON.parse(TIME)]);
  const id = await env.repo.insertTable(table(env, { timeJson: edge }));
  await env.repo.insertCoursesKeepingGroups([
    course(env, id, { startNode: 0, step: 1, isIrregularNode: true }),
    course(env, id, { groupId: 'g2', courseName: '英语' }),
  ]);
  await env.repo.deleteCourseGroup(id, 'g1');
  assert.deepEqual((await env.repo.getCourses(id)).map((c) => c.courseName), ['英语']);
  assert.equal(JSON.parse((await env.repo.getTable(id)).timeJson).some((r) => r.node === 0), false);
});

test('空分组号不会误删整表未分组课程', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  await env.db.courseDao.insert(course(env, id, { groupId: '' }));
  await env.repo.deleteCourseGroup(id, '');
  assert.equal(await env.repo.countCourses(id), 1);
});

test('导入中途写入失败时不留下半张课表', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  env.db.courseDao.insertAll = async () => { throw new Error('disk full'); };
  await assert.rejects(env.repo.importNewTable(table(env, { name: '导入' }), [course(env, 0)], null, null, true), /disk full/);
  assert.deepEqual((await env.repo.getAllTables()).map((t) => t.id), [id]);
  await assert.rejects(env.repo.appendImportedCourses(id, [course(env, 0)], TIME, 4, true, true, true, '备份'), /disk full/);
  assert.deepEqual((await env.repo.getAllTables()).map((t) => t.id), [id]);
});

test('追加导入: 读目标、挑冲突、查节次与撤销快照都在写入事务里', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  await env.db.courseDao.insert(course(env, id));
  env.UndoManager.clear();
  // 事务外读到的旧数据会让冲突过滤和备份漏掉同时发生的改动
  let inTransaction = false;
  let committed = false;
  const outside = [];
  const rawExec = env.sqlite.exec.bind(env.sqlite);
  const rawPrepare = env.sqlite.prepare.bind(env.sqlite);
  env.sqlite.exec = (sql) => {
    rawExec(sql);
    if (sql === 'BEGIN') inTransaction = true;
    if (sql === 'COMMIT') { inTransaction = false; committed = true; }
  };
  env.sqlite.prepare = (sql) => {
    // 提交之后的查询是通知界面用的, 不算
    if (!inTransaction && !committed) outside.push(sql);
    return rawPrepare(sql);
  };
  const added = await env.repo.appendImportedCourses(
    id, [course(env, 0, { courseName: '英语', day: 2 })], TIME, 4, true, false, true, '备份');
  assert.equal(added, 1);
  assert.deepEqual(outside, []);
});

test('追加导入: 全部冲突时不写库也不记撤销点', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  await env.db.courseDao.insert(course(env, id));
  env.UndoManager.clear();
  assert.equal(await env.repo.appendImportedCourses(id, [course(env, 0)], TIME, 4, true, false, true, '备份'), 0);
  assert.equal(env.UndoManager.hasSnapshot, false);
  assert.deepEqual((await env.repo.getAllTables()).map((t) => t.id), [id]);
});

test('导入更新后课表列表观察者会收到新周数', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env, { maxWeek: 5 }));
  const seen = [];
  env.repo.observeAllTables((ts_) => seen.push(ts_.find((t) => t.id === id)?.maxWeek));
  await env.repo.updateImportedCourses(id, [course(env, id)], TIME);
  await new Promise((r) => setTimeout(r, 20));
  assert.equal(seen.at(-1), 9);
});

test('普通课表写入后重排课程提醒, 连续写入合并为一次', async () => {
  const env = await makeRepo();
  const id = await env.repo.insertTable(table(env));
  await env.repo.insertCoursesKeepingGroups([course(env, id)]);
  await env.repo.deleteCourseGroup(id, 'g1');
  await new Promise((r) => setTimeout(r, 700));
  assert.equal(env.rescheduled.count, 1);
});

// ── 界面层: 节次编辑器 ──
test('作息表选择行按当前选中值刷新, 不接收按值传入的选中态', () => {
  const s = src('components/TimeSlotEditor.ets');
  assert.doesNotMatch(s, /BindChoiceRow\([^)]*selected: boolean/);
  assert.match(body(s, 'BindChoiceRow(id: number | null'), /this\.selectedLocal === id/);
  assert.match(s, /@Prop periodTableOptions: PeriodTableOption\[\]/);
  assert.match(s, /@Prop @Watch\('syncSelected'\) selectedPeriodTableId/);
  assert.match(s, /@Prop @Watch\('syncConfig'\) smartConfig/);
});

test('手动节次行按节次号从最新行数组取值, 改时间后立即显示', () => {
  const s = src('components/TimeSlotEditor.ets');
  const row = body(s, 'ManualRowBuilder(node: number)');
  assert.match(row, /value: this\.rowOf\(node\)\.start/);
  assert.match(row, /value: this\.rowOf\(node\)\.end/);
});

test('自动作息分组输入分钟数时不重建输入框, 位置卡片数随总节数变化', () => {
  const s = src('components/SmartPeriodEditor.ets');
  assert.doesNotMatch(s, /`(dur|brk)-\$\{idx\}-[^`]*minutes/);
  assert.doesNotMatch(s, /AssignmentGridBuilder\([^)]*slotCount: number/);
  assert.match(body(s, 'AssignmentGridBuilder(isBreak: boolean, groupIdx: number)'), /this\.slotIndexes\(this\.slotCountFor\(isBreak\)\)/);
  assert.match(s, /\(slot: TimeSlotRow\) => `\$\{slot\.node\}-\$\{slot\.start\}-\$\{slot\.end\}`/);
  assert.doesNotMatch(s, /`repeat\(/);
});

test('数字输入框: 清空可继续输入, 被拒绝的文本恢复, 程序改值不回调', () => {
  const s = src('components/SmartPeriodEditor.ets');
  const accept = body(s, 'private accept(newText: string)').slice(1, -1);
  const run = new Function('ctx', 'newText', `return (function(){${ts.transpileModule(accept, {
    compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText}}).call(ctx);`);
  const calls = [];
  const ctx = {
    text: '45', value: 45, restored: 0,
    onValueChange(n) { calls.push(n); return n < 200; },
    restoreLater() { this.restored++; },
  };
  run(ctx, '45');
  assert.deepEqual(calls, []);
  run(ctx, '');
  assert.equal(ctx.restored, 0);
  assert.equal(ctx.text, '');
  run(ctx, '50');
  assert.deepEqual(calls, [50]);
  run(ctx, '999');
  assert.equal(ctx.text, '999', '先同步输入框真实文本, 恢复时状态才会变化');
  assert.equal(ctx.restored, 1);
});

test('负责文件里不再用 Blank 加固定尺寸当间距', () => {
  const files = ['components/TimeSlotEditor.ets', 'components/SmartPeriodEditor.ets', 'components/OccurrenceEditorSheet.ets',
    'components/MaterialTimePickerDialog.ets', 'components/ImportSheet.ets', 'pages/AddCoursePage.ets', 'pages/PeriodTableEditPage.ets'];
  for (const f of files) assert.doesNotMatch(src(f), /Blank\(\)\.(height|width)\(/, f);
});

// ── EditTablePage ──
const editTable = () => src('pages/EditTablePage.ets');

test('编辑课表: 主操作图标用 SVG 并按主题上色', () => {
  const s = editTable();
  assert.equal(s.match(/Image\(\$r\('app\.media\.ic_(check|delete)_rounded'\)\)\s*\.fillColor\(/g)?.length, 2);
});

test('编辑课表: 选作息表立即载入它的节次并重设基线, 过期结果丢弃', () => {
  const s = editTable();
  assert.match(body(s, 'private onPeriodTableSelect('), /this\.loadSelectedSchedule\(id\)/);
  const load = body(s, 'private async loadSelectedSchedule(');
  assert.match(load, /if \(this\.pendingBind !== id\) return;/);
  assert.match(load, /this\.showScheduleOf\(period\)/);
  const show = body(s, 'private showScheduleOf(');
  assert.match(show, /this\.originalSmartConfigJson = this\.encodeMatchingSmartPeriodConfig/);
  assert.match(show, /this\.pendingPolicy = SchedulePolicy\.NONE/);
});

test('编辑课表: 解绑直接保存, 换绑确认沿用目标作息表的组合作息与创建时间', () => {
  const s = editTable();
  assert.match(body(s, 'async save('), /if \(bindChanged && this\.pendingBind === null\) \{[\s\S]*?updateTableMetadataAndBind\(updated, null\)/);
  const confirm = body(s, 'private async confirmRebind(');
  assert.match(confirm, /comboScheduleJson: stored\.comboScheduleJson/);
  assert.match(confirm, /createdAt: stored\.createdAt/);
});

test('编辑课表: 没有课表 id 时先建临时课表, 换绑和节假日设置都有真实 id', () => {
  const s = editTable();
  assert.match(body(s, 'async aboutToAppear('), /if \(this\.tableId <= 0\) \{\s*await this\.createProvisionalTable\(\)/);
  assert.match(body(s, 'private async createProvisionalTable('), /this\.pendingNewTable = true/);
});

test('编辑课表: 返回键先关弹窗, 弹窗卡片认领点击, 删除防连点', () => {
  const s = editTable();
  const back = body(s, 'onBackPress(');
  for (const k of ['showConflictSheet', 'showRebindConfirm', 'showDeleteConfirm']) assert.match(back, new RegExp(k));
  assert.equal(s.match(/\.onClick\(\(\): void => \{\}\)/g)?.length, 4);
  assert.match(body(s, 'async deleteTable('), /if \(this\.deleting\) return;/);
  assert.match(body(s, 'private cancelPolicy('), /this\.smartConfig = /);
});

test('编辑课表: 名称和总周数输入框带标签', () => {
  const s = editTable();
  assert.doesNotMatch(s, /TextInput\(/);
  assert.match(s, /label: \$r\('app\.string\.edit_table_max_week'\)/);
});

// ── 课表列表、作息表列表、管理页、课程列表、作息表编辑页 ──
test('课表列表: 行键带可见内容, 改名改日期返回后文字更新', () => {
  const s = src('pages/AllTablesPage.ets');
  assert.match(s, /`at-\$\{table\.id\}-\$\{table\.name\}-\$\{table\.startDate\}/);
  assert.match(src('pages/PeriodTablesPage.ets'), /`pt-\$\{periodTable\.id\}-\$\{periodTable\.name\}-\$\{this\.boundCount\(periodTable\.id\)\}`/);
});

test('课表列表: 切换当前课表先写持久选择再改默认, 观察者读到新值', () => {
  const fn = body(src('pages/AllTablesPage.ets'), 'async selectTable(');
  assert.ok(fn.indexOf('setCurrentTableId(getContext(this), id)') < fn.indexOf('await this.repo.setDefault(id)'));
  assert.match(fn, /setCurrentTableId\(getContext\(this\), previousId\)/);
});

test('课表列表: 学校清单读取失败不影响列表, 新建防连点, 返回键先关命名框', () => {
  const s = src('pages/AllTablesPage.ets');
  assert.match(body(s, 'private async loadCatalog('), /catch \(e\)/);
  assert.match(body(s, 'async createAndEdit('), /if \(this\.creating\) return;/);
  assert.match(body(s, 'onBackPress('), /this\.copyTarget = null/);
  assert.match(body(src('pages/PeriodTablesPage.ets'), 'onBackPress('), /this\.copyTargetId = 0/);
  assert.match(body(src('pages/PeriodTablesPage.ets'), 'private async confirmCopy('), /if \(this\.copying\) return;/);
});

test('管理页: 课程数订阅当前课表, 组件复用时重新计算周次', () => {
  const s = src('pages/ManagementPage.ets');
  assert.match(s, /observeCourses\(/);
  assert.match(body(s, 'aboutToReuse('), /reloadCurrent\(\)/);
  assert.match(body(s, 'aboutToDisappear('), /this\.unsubscribeCourses/);
});

test('课程列表: 载入失败显示错误, 长教室名在行内折行, 不覆写深色状态', () => {
  const s = src('pages/CourseListPage.ets');
  assert.doesNotMatch(s, /this\.isDark = /);
  assert.match(body(s, '@Builder PageBody('), /if \(!this\.loaded\) \{[\s\S]*?this\.errorMessage\.length > 0/);
  for (const b of ['@Builder MetaRow(', '@Builder ArrangementRow(']) assert.match(body(s, b), /\.layoutWeight\(1\)/);
});

test('作息表编辑: 图标坐标系、返回键、卡片空白点击、预览键', () => {
  const s = src('pages/PeriodTableEditPage.ets');
  assert.equal(s.match(/Image\(\$r\('app\.media\.ic_(check|delete)_rounded'\)\)\s*\.fillColor\(/g)?.length, 2);
  const back = body(s, 'onBackPress(');
  for (const k of ['showShareSheet', 'showCopyDialog', 'showDeleteConfirm', 'pendingPreview']) {
    assert.ok(back.indexOf(k) >= 0 && back.indexOf(k) < back.indexOf('unsavedNew'), k);
  }
  assert.equal(s.match(/\.onClick\(\(\): void => \{\}\)/g)?.length, 4);
  assert.equal(s.match(/\(change: PeriodCourseChange, index: number\) => `\$\{index\}-/g)?.length, 2);
});

test('作息表编辑: 数据未载入不假装保存成功, 删除与复制失败有提示', () => {
  const s = src('pages/PeriodTableEditPage.ets');
  assert.match(body(s, 'private async prepareSave('), /!this\.repo \|\| this\.periodTable === null/);
  const del = body(s, 'private async deletePeriodTable(');
  assert.match(del, /if \(this\.saving\) return;/);
  assert.match(del, /const deleted = await/);
  assert.match(body(s, 'private async confirmCopy('), /showToast/);
});

test('复制命名框: 点卡片空白不关闭', () => {
  assert.equal(src('components/CopyNameDialog.ets').match(/\.onClick\(\(\): void => \{\}\)/g)?.length, 2);
  // 卡片自己吃掉点击, 且不声明 Transparent: 那会让下层遮罩也收到这次点击
  assert.match(src('components/PeriodTableShareSheet.ets'), /\.onClick\(\(\): void => \{\}\);\s*\n/);
});

// ── 教务导入页 ──
test('导入报告复制: 写入成功才提示已复制, 异步失败与同步异常都提示复制失败', async () => {
  const code = body(src('pages/imports/JwImportPage.ets'), 'private copyReportText(');
  const js = ts.transpileModule(`function copyReportText() ${code}`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  const run = async (setData, school = {}) => {
    const toasts = [];
    const sandbox = {
      console: { error() {} },
      $r: (k) => ({ id: k }),
      getContext: () => ({ resourceManager: { getStringSync: (r) => r.id } }),
      promptAction: { showToast: (o) => toasts.push(o.message.id ?? o.message) },
      pasteboard: { createPlainTextData: (t) => t, getSystemPasteboard: () => ({ setData }) },
    };
    vm.runInNewContext(`${js}; globalThis.fn = copyReportText;`, sandbox);
    sandbox.fn.call({ reportDialogSchool: school, reportText: () => '报告' });
    await new Promise((r) => setImmediate(r));
    return toasts;
  };
  assert.deepEqual(await run(() => Promise.resolve()), ['app.string.copied']);
  assert.deepEqual(await run(() => Promise.reject(new Error('x'))), ['app.string.pg_copy_failed']);
  assert.deepEqual(await run(() => { throw new Error('x'); }), ['app.string.pg_copy_failed']);
  assert.deepEqual(await run(() => Promise.resolve(), null), []);
});

// ── 教务登录抓课页 ──
/** 把 ArkTS 方法体转成可执行函数, 自由变量由 sandbox 提供。 */
function runnable(code, params, sandbox) {
  const js = ts.transpileModule(`function fn(${params}) ${code}`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  vm.runInNewContext(`${js}; globalThis.fn = fn;`, sandbox);
  return sandbox.fn;
}
const LOGIN = 'pages/imports/JwWebViewLoginScreen.ets';

test('抓课页: JS 桥与浏览器标识在控制器绑定后设置, 不在 aboutToAppear 里', () => {
  const s = src(LOGIN);
  assert.doesNotMatch(body(s, '  aboutToAppear('), /registerJavaScriptProxy/);
  const attached = body(s, 'private onWebAttached(');
  assert.equal(attached.match(/webController\.registerJavaScriptProxy\(/g)?.length, 3);
  assert.match(attached, /setCustomUserAgent\(DESKTOP_USER_AGENT\)/);
  assert.match(s, /\.onControllerAttached\(\(\): void => \{\s*this\.onWebAttached\(\);/);
  // 不再伪造缺少内核版本号的手机标识, 用系统默认值
  assert.doesNotMatch(s, /'Mozilla\/5\.0 \(Phone\) OpenHarmony'/);
  assert.match(body(s, '  aboutToDisappear('), /deleteJavaScriptRegister\('__sleepyNetworkBridge'\)/);
});

test('抓课页: 切换电脑版标识后重新加载当前地址', () => {
  const calls = [];
  const fn = runnable(body(src(LOGIN), 'private toggleDesktopUa('), '', { console, DESKTOP_USER_AGENT: 'desk' });
  const self = { desktopUa: false, defaultUserAgent: 'phone', currentUrl: 'https://a/b', school: { url: 'https://a' },
    cancelCapture() {}, webController: { setCustomUserAgent: (u) => calls.push(u), loadUrl: (u) => calls.push(u) } };
  fn.call(self);
  fn.call(self);
  assert.deepEqual(calls, ['desk', 'https://a/b', 'phone', 'https://a/b']);
  assert.equal(self.desktopUa, false);
});

test('抓课页: 适配器单选回传选项序号而不是 true', () => {
  const fn = runnable(body(src(LOGIN), 'private submitSgDialog('), '', { SG_KIND_SELECTION: 'selection', SG_KIND_PROMPT: 'prompt' });
  const got = [];
  const run = (dialog) => fn.call({ sgDialog: dialog, sgInputText: '输入', sgInteraction: { submit: (v) => got.push(v) } });
  run({ kind: 'selection', selectedIndex: 2, submitting: false });
  run({ kind: 'prompt', selectedIndex: -1, submitting: false });
  run({ kind: 'alert', selectedIndex: -1, submitting: false });
  run({ kind: 'selection', selectedIndex: -1, submitting: false });
  assert.deepEqual(got, [2, '输入', true]);
});

test('抓课页: 返回键先关弹窗与地址编辑, 再退网页历史, 最后交给父页面', () => {
  const fn = runnable(body(src(LOGIN), '  handleBack('), '', { console });
  const log = [];
  const self = { sgDialog: {}, sgChooserVisible: true, editingUrl: true, can: true,
    sgInteraction: { cancelFromDialog() { self.sgDialog = null; log.push('dialog'); } },
    cancelCapture() { log.push('cancel'); },
    webController: { accessBackward: () => self.can, backward: () => log.push('web') } };
  assert.equal(fn.call(self), true);
  assert.equal(fn.call(self), true);
  assert.equal(self.sgChooserVisible, false);
  assert.equal(fn.call(self), true);
  assert.equal(self.editingUrl, false);
  assert.equal(fn.call(self), true);
  self.can = false;
  assert.equal(fn.call(self), false);
  assert.deepEqual(log, ['dialog', 'cancel', 'web', 'cancel']);
});

test('抓课页: 脚本返回值带外层引号时解开, 普通 JSON 原样保留', () => {
  const fn = runnable(body(src(LOGIN), 'export function unwrapJsString('), 'raw', {});
  assert.equal(fn('{"a":1}'), '{"a":1}');
  assert.equal(fn(JSON.stringify('{"a":"<b>"}')), '{"a":"<b>"}');
  assert.equal(fn('null'), 'null');
  assert.equal(fn('"坏'), '"坏');
});

test('抓课页: 工具条贴顶、抓取条贴底, 长按拖动用顺序手势组, 取消后旧重试作废', () => {
  const s = src(LOGIN);
  assert.match(s, /\.position\(\{ top: 0, left: 0 \}\)\s*\n\s*\.translate\(\{ x: 0, y: this\.toolbarDy \}\)/);
  assert.match(s, /\.position\(\{ bottom: 0, left: 0 \}\)\s*\n\s*\.translate\(\{ x: 0, y: this\.captureDy \}\)/);
  assert.match(s, /GestureGroup\(GestureMode\.Sequence,\s*LongPressGesture/);
  assert.match(body(s, '  cancelCapture('), /this\.captureSeq \+= 1;/);
  assert.equal(body(s, 'private captureWithRetry(').match(/seq !== this\.captureSeq/g)?.length, 2);
  assert.match(body(s, 'private onBudgetTimeout('), /this\.onCaptureFailed\(timeoutMessage/);
});

// ── 教务导入页: 弹窗关闭后不留空白页 ──
const JWP = 'pages/imports/JwImportPage.ets';
const jwStage = { SelectSchool: 0, WebViewLogin: 1, ConfigureConfirm: 2 };

test('教务导入: 确认阶段的提示关掉后重新打开对应弹窗, 完成或离开后不再打开', () => {
  const fn = runnable(body(src(JWP), 'private resumePendingStage('), '', { Stage: jwStage });
  const run = (patch) => {
    const log = [];
    fn.call({ leaving: false, importFinished: false, isApplying: false, reportDialogSchool: null, errorMsg: '',
      showExitConfirm: false, showCourseSelection: false, jwImportPreview: null, updateTable: false, updateDiff: null,
      stage: 2, selectedCourses: [{}], targetTableId: 0,
      showConfigDialog: () => log.push('config'), openCourseSelection: () => log.push('select'),
      showUpdateConfirmation: () => log.push('update'), ...patch });
    return log.join();
  };
  assert.equal(run({}), 'config');
  assert.equal(run({ selectedCourses: [] }), 'select');
  assert.equal(run({ targetTableId: 3 }), 'select');
  assert.equal(run({ targetTableId: 3, updateTable: true, updateDiff: {}, stage: 1 }), 'update');
  assert.equal(run({ stage: 1 }), '');
  for (const p of [{ leaving: true }, { importFinished: true }, { isApplying: true }, { reportDialogSchool: {} },
    { errorMsg: 'x' }, { showExitConfirm: true }, { showCourseSelection: true }, { jwImportPreview: {} }]) {
    assert.equal(run(p), '', JSON.stringify(p));
  }
});

test('教务导入: 配置弹窗点外或返回键关闭走退出流程, 错误框与退出确认关闭后恢复原弹窗', () => {
  const s = src(JWP);
  assert.match(body(s, 'private showConfigDialog('), /cancel: \(\): void => \{\s*this\.requestExit\(\);\s*\}/);
  assert.match(body(s, 'private dismissError('), /this\.errorMsg = '';\s*this\.resumePendingStage\(\);/);
  assert.match(body(s, 'private continueImport('), /this\.showExitConfirm = false;\s*this\.resumePendingStage\(\);/);
  assert.doesNotMatch(s, /=> \{ this\.errorMsg = ''; \}/);
  assert.doesNotMatch(s, /=> \{ this\.showExitConfirm = false; \}/);
});

test('教务导入: 勾选后只导入勾选到的课程, 未勾选的不落库', () => {
  const s = src(JWP);
  const fn = runnable(body(s, 'private onCourseSelectionConfirmed('), 'result', { importCourseGroupKey: (c) => c.groupId });
  const a = { groupId: 'a' }, b = { groupId: 'b' }, c = { groupId: 'a' };
  const self = { selectionCourses: [a, b, c], parsedCourses: ['A', 'B', 'C'], targetTableId: 0, updateTable: false,
    shown: 0, showConfigDialog() { self.shown++; } };
  fn.call(self, { selectedKeys: ['a'], courses: [a, c] });
  assert.deepEqual([...self.parsedCourses], ['A', 'C']);
  assert.equal(self.shown, 1);
  // 目标课表追加流的勾选已在本页完成, 预览页不再要求勾选第二遍
  const sheet = src('components/ImportSheet.ets');
  assert.match(body(sheet, 'private async onExternalResultChanged('), /await this\.commitPreview\(this\.externalResult\)/);
});

test('教务导入: 系统返回键逐层处理弹窗、网页与选校', () => {
  const fn = runnable(body(src(JWP), '  onBackPress('), '', { Stage: jwStage });
  const run = (patch) => {
    const log = [];
    const self = { leaving: false, isApplying: false, importFinished: false, errorMsg: '', reportDialogSchool: null,
      catalogNoticeSchool: null, shsmuStartDialog: false, showExitConfirm: false, showCourseSelection: false,
      jwImportPreview: null, showUpdateConfirm: false, stage: 0, webBackHandler: null, sheetBackHandler: null, diagnosticCapture: null };
    for (const m of ['leaveWebView', 'dismissError', 'closeReportDialog', 'replyShsmuStart', 'continueImport', 'onCourseSelectionDismissed',
      'requestExit', 'dismissUpdateConfirm', 'leavePage']) self[m] = () => log.push(m);
    Object.assign(self, patch);
    const handled = fn.call(self);
    return [handled, log.join(), self.stage];
  };
  assert.deepEqual(run({}), [true, 'requestExit', 0]);
  assert.deepEqual(run({ isApplying: true }), [true, '', 0]);
  assert.deepEqual(run({ errorMsg: 'x', stage: 2 }), [true, 'dismissError', 2]);
  assert.deepEqual(run({ reportDialogSchool: {} }), [true, 'closeReportDialog', 0]);
  assert.deepEqual(run({ shsmuStartDialog: true, stage: 1 }), [true, 'replyShsmuStart', 1]);
  assert.deepEqual(run({ showExitConfirm: true }), [true, 'continueImport', 0]);
  assert.deepEqual(run({ showCourseSelection: true, stage: 2 }), [true, 'onCourseSelectionDismissed', 2]);
  assert.deepEqual(run({ jwImportPreview: {}, stage: 2 }), [true, 'requestExit', 2]);
  assert.deepEqual(run({ showUpdateConfirm: true, stage: 1 }), [true, 'dismissUpdateConfirm', 1]);
  assert.deepEqual(run({ importFinished: true }), [true, 'leavePage', 0]);
  assert.deepEqual(run({ stage: 1, webBackHandler: () => true }), [true, '', 1]);
  assert.deepEqual(run({ stage: 1, webBackHandler: () => false }), [true, 'leaveWebView', 1]);
  assert.deepEqual(run({ stage: 1, diagnosticCapture: {}, webBackHandler: () => false }), [true, '', 1], '先关排错结果, 停在网页');
  assert.match(src(JWP), /registerBackHandler: \(handler: \(\) => boolean\): void => \{ this\.webBackHandler = handler; \}/);
});

test('教务导入: 保留草稿保存失败时提示并留在页面, 成功才返回', async () => {
  const code = body(src(JWP), 'private async persistSnapshot(');
  const run = async (snapshot, save) => {
    const log = [];
    const sandbox = { console: { error() {} }, $r: (k) => ({ id: k }), Date,
      getContext: () => ({ resourceManager: { getStringSync: (r) => r.id } }),
      JwImportDraftCodec: { toJson: () => '{}' }, ImportDraftEntity: class {},
      ScheduleRepository: class { async getImportDraft() { return null; } async saveImportDraft() { return save(); } } };
    const js = ts.transpileModule(`async function fn(id, keep) ${code}`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
    vm.runInNewContext(`${js}; globalThis.fn = fn;`, sandbox);
    const self = { db: {}, showExitConfirm: true, errorMsg: '', buildSnapshot: () => snapshot, leavePage: () => log.push('leave') };
    await sandbox.fn.call(self, 'id', true);
    return [log.join(), self.errorMsg !== ''];
  };
  assert.deepEqual(await run({ school: { url: '' } }, async () => {}), ['leave', false]);
  assert.deepEqual(await run(null, async () => {}), ['leave', false]);
  assert.deepEqual(await run({ school: { url: '' } }, async () => { throw new Error('x'); }), ['', true]);
});

test('教务导入: 草稿快照阶段按是否已解析出课程判断, 周数越界存零', () => {
  const fn = runnable(body(src(JWP), 'private buildSnapshot('), '', { DRAFT_PHASE_CONFIGURE_CONFIRM: 'c', DRAFT_PHASE_WEBVIEW_LOGIN: 'w' });
  const base = { configRows: [], parsedSchool: { name: '旧' }, selectedSchool: { name: '新' }, parsedCourses: [{}], configTermWeekCount: 999, configSmartConfig: {} };
  const snap = fn.call(base);
  assert.equal(snap.school.name, '新');
  assert.equal(snap.phase, 'c');
  assert.equal(snap.termWeekCount, 0);
  assert.equal(fn.call({ ...base, parsedCourses: [] }).phase, 'w');
});

test('教务导入: 离开页面只执行一次并清掉延时, 弹窗层级高于预览页', () => {
  const s = src(JWP);
  assert.match(body(s, 'private leavePage('), /if \(this\.leaving\)/);
  assert.match(body(s, '  aboutToDisappear('), /clearTimeout\(this\.leaveTimer\)/);
  assert.match(body(s, '  aboutToDisappear('), /this\.replyShsmuStart\(false\)/);
  assert.equal(s.match(/router\.back\(\)/g)?.length, 1);
  // 错误框、排错结果、状态条、导入报告、退出确认
  assert.equal(s.match(/\.zIndex\(/g)?.length, 5);
  assert.match(body(s, 'private finishTargetTableImport('), /this\.jwImportPreview = null;/);
  assert.match(body(s, 'private async saveAndShareDump('), /finally \{\s*fileIo\.closeSync\(file\.fd\);/);
});

// ── 导入弹窗 (粘贴、文件、现有课表) ──
const ISP = 'components/ImportSheet.ets';
function asyncRunnable(code, params, sandbox) {
  const js = ts.transpileModule(`async function fn(${params}) ${code}`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  vm.runInNewContext(`${js}; globalThis.fn = fn;`, sandbox);
  return sandbox.fn;
}

test('导入弹窗: 新建课表落库成功后关闭确认框并通知外层, 失败保留确认框', async () => {
  const run = async (apply) => {
    const log = [];
    const fn = asyncRunnable(body(src(ISP), 'private async confirmOnConfirm('), '', {
      console: { error() {} }, $r: (k) => ({ id: k }), getContext: () => ({ resourceManager: { getStringSync: (r) => r.id } }),
      firstMissingCourseNode: () => null, validatePeriodRows: () => ({ kind: 'valid' }), buildTimeJsonFromRows: () => '[]',
      parseTimeSlotRows: () => [], applyNewTableImport: apply });
    const self = { loading: false, preview: { courses: [] }, replaceDecision: null, confirmedStartDate: '2026-09-07', confirmRows: [], errorMsg: '',
      confirmedBindPeriodTableId: null, onImported: () => log.push('imported'), showToast: () => log.push('toast') };
    await fn.call(self);
    return [self.preview === null, log.join(), self.errorMsg !== '', self.loading];
  };
  assert.deepEqual(await run(async () => 5), [true, 'imported,toast', false, false]);
  assert.deepEqual(await run(async () => { throw new Error('x'); }), [false, '', true, false]);
});

test('导入弹窗: 选择器返回的是文件地址, 必须经支持地址的读取函数打开', () => {
  const s = src(ISP);
  assert.doesNotMatch(s, /readTextSync/);
  assert.match(body(s, 'async importFile('), /readBytesFromUri\(uris\[0\], MAX_IMPORT_FILE_BYTES\)/);
});

test('导入弹窗: 错误框在最上层, 打开源课表失败有提示, 复制提示词都有反馈', () => {
  const s = src(ISP);
  assert.ok(s.indexOf('this.ErrorDialog()') > s.indexOf('CourseSelectionSheet({'));
  assert.match(body(s, 'private async openExistingTables('), /catch \(e\) \{[\s\S]*this\.errorMsg = /);
  assert.equal(s.match(/this\.copyAiPrompt\(\)/g)?.length, 1);
  assert.match(body(s, 'private async onAiRowTap('), /cmp_copy_failed/);
});

test('导入弹窗: 卡片空白不关闭弹窗, 预览内容可滚动且卡片不超宽', () => {
  const s = src(ISP);
  assert.doesNotMatch(body(s, '  PreviewTextContent()'), /\.width\('100%'\)(?:\s*\.padding\(\d+\))?\s*\.margin\(\{ left: 16/);
  const dlg = body(s, '  PreviewDialog()');
  assert.equal(dlg.match(/Scroll\(\) \{/g)?.length, 2);
});

// ── 单次课编辑与日期、时间选择器 ──
const OEP = 'components/OccurrenceEditorSheet.ets';
const MCP = 'components/MaterialCalendarDialog.ets';
const MTP = 'components/MaterialTimePickerDialog.ets';

test('单次课: 时间必须两位小时, 否则后续按固定位置截取会得到非数字', () => {
  const fn = runnable(body(src(OEP), 'function isValidHm('), 'value', {});
  assert.equal(fn.call({}, '08:00'), true);
  assert.equal(fn.call({}, '23:59'), true);
  for (const bad of ['8:00', '24:00', '08:60', '', '08:0', '0a:00', '1.:00']) assert.equal(fn.call({}, bad), false, bad);
});

test('单次课: 日期走应用内日历且越界日期不可选, 表单左对齐, 开关不因回写重算', () => {
  const s = src(OEP);
  assert.doesNotMatch(s, /DatePickerDialog\.show/);
  const open = body(s, 'private openDatePicker(');
  assert.match(open, /builder: MaterialCalendarDialog\(\{/);
  assert.match(open, /isSelectable:/);
  assert.match(open, /this\.error = ''/);
  assert.match(s, /\.onChange\(\(on: boolean\) => \{\s*if \(on === this\.custom\) \{\s*return;/);
  assert.match(s, /Row\(\)\.height\(16\);\s*\}\s*\.width\('100%'\)\s*\.alignItems\(HorizontalAlign\.Start\)/);
});

test('日历: 语言标签自带地区时不再重复拼接, 格式化失败有兜底', () => {
  const s = src(MCP);
  const tag = (lang, region) => runnable(body(s, 'private localeTag('), '', { i18n: { System: {
    getAppPreferredLanguage: () => lang, getSystemRegion: () => region } } }).call({});
  assert.equal(tag('zh-Hans', 'CN'), 'zh-Hans-CN');
  assert.equal(tag('zh-Hans-CN', 'CN'), 'zh-Hans-CN');
  assert.equal(tag('en-Latn-US', 'CN'), 'en-Latn-US');
  assert.equal(tag('ja', ''), 'ja');
  const fmt = runnable(body(s, 'private formatDate('), 'options, date, fallback', { intl: { DateTimeFormat: class { constructor() { throw new RangeError('bad'); } } } });
  assert.equal(fmt.call({ localeTag: () => 'x' }, {}, new Date(), '2026-09'), '2026-09');
  assert.equal(s.match(/new intl\.DateTimeFormat\(/g).length, 1);
});

test('日历: 年份网格出现后才定位, 内容可滚动不挤出按钮, 不可选日期点了不生效', () => {
  const s = src(MCP);
  assert.doesNotMatch(body(s, 'private toggleYears('), /scrollToIndex/);
  assert.match(body(s, '  YearGrid()'), /\.onAppear\(\(\): void => \{ this\.scrollToViewYear\(\); \}\)/);
  assert.equal(s.match(/maxHeight: this\.contentMaxHeight\(\)/g)?.length, 1);
  const pick = runnable(body(s, 'private pickDay('), 'd', {});
  const self = { viewY: 2026, viewM: 8, selY: 1, selM: 1, selD: 1, selectable: (y, m, d) => d < 10 };
  pick.call(self, 20); assert.equal(self.selD, 1);
  pick.call(self, 5); assert.deepEqual([self.selY, self.selM, self.selD], [2026, 8, 5]);
});

test('表盘: 拖动不当成点击, 轻微抖动仍算点击', () => {
  const s = src(MTP);
  const run = (events) => {
    const log = [];
    const st = { hour: 8, rotateTo: () => log.push('rotate'), onGestureEnd: () => log.push('end') };
    const fn = runnable(body(s, 'private handleTouch('), 'event', { TouchType: { Down: 0, Up: 1, Move: 2, Cancel: 3 },
      TP_SELECTION_HOUR: 0, TP_SELECTION_MINUTE: 1, TP_TOUCH_SLOP: 8, tpAtan: () => 0, tpDist: () => 0,
      tpMoveSelectorHour: (h) => h, tpMaxDistOf: () => 1, Math });
    const self = { faceSize: 256, selection: 0, dragging: false, dragMoved: false, dragX: 0, dragY: 0, state: () => st,
      syncMirror() {}, draw() {}, onTapAt: () => log.push('tap'), setSelection: () => log.push('minute') };
    for (const [type, x, y] of events) fn.call(self, { type, touches: type === 1 ? [] : [{ x, y }], changedTouches: [{ x, y }] });
    return log.join();
  };
  assert.equal(run([[0, 10, 10], [2, 60, 10], [2, 90, 10], [1, 90, 10]]), 'rotate,rotate,minute,end');
  assert.equal(run([[0, 10, 10], [2, 12, 11], [1, 12, 11]]), 'tap');
});

test('表盘: 数字只由画布绘制一遍, 触摸由画布统一处理, 透明度读实时状态', () => {
  const s = src(MTP);
  assert.doesNotMatch(s, /OffscreenCanvas\(/);
  assert.match(body(s, 'private drawFaceDigits('), /vp2px\(16\)/);
  const num = body(s, '  ClockNumber(');
  assert.match(num, /\.fontColor\(Color\.Transparent\)/);
  assert.equal(num.match(/hitTestBehavior\(HitTestMode\.None\)/g)?.length, 2);
  assert.match(num, /hourFaceAlpha/);
  assert.match(num, /minuteFaceAlpha/);
});

test('编辑弹窗: 点卡片空白不关闭', () => {
  // 对遮罩透明的卡片会把点击漏给遮罩; 卡片要自己接住点击
  const cards = { 'pages/AddCoursePage.ets': 14, 'pages/EditTablePage.ets': 2, 'pages/PeriodTableEditPage.ets': 2,
    'pages/imports/JwImportPage.ets': 9, [OEP]: 5, [MCP]: 2, [MTP]: 2, [ISP]: 12,
    'components/CopyNameDialog.ets': 1, 'components/PeriodTableShareSheet.ets': 1, 'components/ImportDraftSheet.ets': 1 };
  for (const [p, count] of Object.entries(cards)) {
    const s = src(p);
    assert.doesNotMatch(s, /HitTestMode\.Transparent/, p);
    assert.ok((s.match(/\.onClick\(\(\): void => \{\}\)/g)?.length ?? 0) >= count, p);
  }
});

// ── 选学校页 ──
const SSP = 'pages/imports/SchoolSelectScreen.ets';

test('SC1 选校页拿到的是同一个 ViewModel, 且带上下文与城市数据', () => {
  const s = src(SSP);
  assert.doesNotMatch(s, /@Prop viewModel/);
  const page = src(JWP);
  assert.match(page, /this\.jwViewModel = new JwImportViewModel\(getContext\(this\)\);[\s\S]*?this\.initDatabaseAndSchools\(\);/);
  assert.match(page, /getRawFileContent\('school_cities\.json'\)/);
  assert.match(page, /loadSchoolsFromJson\(jsonText, cityText\)/);
  assert.match(body(s, '  aboutToDisappear('), /offSchoolsChanged[\s\S]*offSchoolLocationChanged/);
});

test('SC2 搜索后列表行按新结果重建, 行号与列表项一一对应', () => {
  const s = src(SSP);
  assert.doesNotMatch(s, /ForEach\(this\.sections\(\)/, '按字母作键的外层 ForEach 会留住旧结果');
  assert.match(s, /LazyForEach\(this\.rowsSource, \(row: SchoolListRow\)/);
  const from = s.indexOf('class SchoolListRow');
  const js = ts.transpileModule(s.slice(from, s.indexOf('// ─── 主组件', from)), {
    compilerOptions: { target: ts.ScriptTarget.ES2021 },
  }).outputText;
  const { flatten, source } = vm.runInNewContext(
    `const schoolStableKey = (x) => x.name; ${js}; ({ flatten: flattenSections, source: new SchoolRowsDataSource() })`);
  let reloads = 0;
  source.registerDataChangeListener({ onDataReloaded: () => { reloads++; } });
  source.setRows(flatten([{ letter: 'A', schools: [{ name: 'a1' }, { name: 'a2' }] }, { letter: 'B', schools: [{ name: 'b1' }] }]));
  assert.equal(source.totalCount(), 5);
  assert.equal(source.getData(3).key, 'header_B');
  source.setRows(flatten([{ letter: 'A', schools: [{ name: 'a2' }] }]));
  assert.equal(source.totalCount(), 2);
  assert.equal(source.getData(1).school.name, 'a2');
  assert.equal(reloads, 2);
  assert.match(body(s, '  private onQueryChange(value: string)'), /this\.query = value;[\s\S]*this\.syncRows\(\);/);
});

test('SC3 网址行与空态直接读状态, 不靠按值传参', () => {
  const s = src(SSP);
  for (const name of ['UrlDirectRowBuilder', 'EmptyStateBuilder', 'AlphabetIndexBarBuilder']) {
    assert.match(s, new RegExp(`\\n  ${name}\\(\\) \\{`), name);
  }
});

test('SC4 定位开关与权限走系统面板接口, 失败有提示, 缓存位置按时间戳算龄期', () => {
  const s = src(SSP);
  assert.match(s, /requestGlobalSwitch\(/);
  assert.match(s, /requestPermissionOnSetting\(/);
  assert.doesNotMatch(s, /action\.locationSetting|action\.appdetails/);
  assert.match(s, /pg_open_settings_failed/);
  const toFix = runnable(body(src('jw/SchoolCityLocator.ets'), '  private static toFix(location'), 'location', {});
  const fix = toFix.call(null, { latitude: 1, longitude: 2, accuracy: 10, timeStamp: Date.now() - 86400000 });
  assert.ok(fix.ageNanos > 30e9, '一天前的位置不能当作新鲜样本');
});

test('SC5 学校名、网址与入口说明靠左, 长校名不把行撑出屏幕', () => {
  const s = src(SSP);
  const texts = s.match(/\.alignItems\(HorizontalAlign\.Start\)\n      \.layoutWeight\(1\)\n      \.margin\(\{ left: 12 \}\)/g) ?? [];
  assert.equal(texts.length, 3);
});

test('IN1 窗口不是全屏布局, 编辑页面不再给手势条重复留白', () => {
  for (const p of ['pages/AddCoursePage.ets', 'pages/PeriodTablesPage.ets']) {
    assert.doesNotMatch(src(p), /bottomInset|getWindowAvoidArea/, p);
  }
});

/** 编辑分工负责的全部界面文件 */
const EDIT_UI = ['pages/AddCoursePage.ets', 'pages/EditTablePage.ets', 'pages/PeriodTableEditPage.ets', 'pages/AllTablesPage.ets',
  'pages/ManagementPage.ets', 'pages/PeriodTablesPage.ets', 'pages/CourseListPage.ets', ISP, OEP, MCP, MTP, SSP, JWP,
  'pages/imports/AddTablePage.ets', 'pages/imports/ExternalImportPage.ets', 'pages/imports/JwWebViewLoginScreen.ets',
  'components/CopyNameDialog.ets', 'components/PeriodTableShareSheet.ets', 'components/CourseSelectionSheet.ets',
  'components/ImportDraftSheet.ets', 'components/ScheduleConflictBottomSheet.ets', 'components/DateTimePickers.ets',
  'components/TimeSlotEditor.ets', 'components/SmartPeriodEditor.ets', 'components/DialogActionButtons.ets'];

test('SH1 阴影颜色串是透明度在前, 不能写成全透明', () => {
  for (const p of EDIT_UI) assert.doesNotMatch(src(p), /'#00[0-9A-Fa-f]{6}'/, p);
});

// ── 返回键与自绘弹层 ──
const ACP = 'pages/AddCoursePage.ets';

test('BK1 加课页按返回键先关最上层弹窗, 保存中不退页', () => {
  const back = runnable(body(src(ACP), '  onBackPress()'), '', {});
  const self = { saving: true, leaving: false, saveErrorMessage: 'x', showDeleteDialog: true, slotEditNode: 0,
    newSlotBlockId: 1, edgePickTargetBlockId: 1, pendingGroupColorHex: '', showColorPicker: true };
  assert.equal(back.call(self), true);
  assert.equal(self.saveErrorMessage, 'x', '保存中只吞掉返回键');
  self.saving = false;
  const closed = [['saveErrorMessage', ''], ['showDeleteDialog', false], ['slotEditNode', -1], ['newSlotBlockId', -1],
    ['edgePickTargetBlockId', -1], ['pendingGroupColorHex', null], ['showColorPicker', false]];
  for (const [field, value] of closed) {
    assert.equal(back.call(self), true, field);
    assert.equal(self[field], value, field);
  }
  assert.equal(back.call(self), false);
});

test('BK2 加课页顶栏返回与保存成功共用一次性离开, 删除期间置忙', () => {
  const s = src(ACP);
  let backs = 0;
  const leave = runnable(body(s, '  private leavePage()'), '', { router: { back: () => { backs++; } } });
  const self = { leaving: false };
  leave.call(self);
  leave.call(self);
  assert.equal(backs, 1);
  assert.equal(s.match(/router\.back\(\)/g).length, 1);
  assert.match(body(s, '  async deleteCourse()'), /if \(this\.saving \|\| this\.leaving\)[\s\S]*this\.saving = true;[\s\S]*finally \{\s*this\.saving = false;/);
});

test('BK3 导入面板按返回键逐层关闭, 三个宿主页都接上', () => {
  const back = runnable(body(src(ISP), '  private handleBack()'), '', { ImportFormat: {} });
  const calls = [];
  const self = { visible: true, errorMsg: 'e', loading: false, showCourseSelection: true, detailFormat: 1, showExistingTables: true, preview: {},
    replaceDecision: {}, dismissConfirm() { calls.push('rep'); this.replaceDecision = null; },
    externalTarget: {}, dismissExternalTarget() { calls.push('ext'); this.externalTarget = null; },
    onCourseSelectionDismissed() { calls.push('sel'); this.showCourseSelection = false; },
    dismissPreview() { calls.push('pre'); this.preview = null; } };
  for (let i = 0; i < 7; i++) assert.equal(back.call(self), true, String(i));
  assert.deepEqual(calls, ['ext', 'sel', 'rep', 'pre'], '核对覆盖内容时按返回键先退回预览');
  assert.equal(self.errorMsg, '');
  assert.equal(self.detailFormat, null);
  assert.equal(self.showExistingTables, false);
  assert.equal(back.call(self), false);
  for (const p of ['pages/imports/AddTablePage.ets', 'pages/imports/ExternalImportPage.ets', JWP]) {
    assert.match(src(p), /registerBackHandler: \(handler: \(\) => boolean\): void => \{ this\.sheetBackHandler = handler; \}/, p);
    assert.match(body(src(p), '  onBackPress()'), /this\.sheetBackHandler/, p);
  }
});

// ── 加课页保存链路 ──
function saveHarness(patch = {}, deps = {}) {
  const strings = { getStringSync: (r) => r.id ?? String(r), getStringByNameSync: (n) => n };
  const box = { validateCourseDraft: () => deps.issues ?? [], getContext: () => ({ resourceManager: strings }), $r: (n) => ({ id: n }),
    buildCourseEntity: (tableId, groupId, courseName, day) => ({ tableId, groupId, courseName, day }), DateUtils: {},
    applyGroupColorDraft() {}, applySavedGroupColorToUncoloredRows() {}, hasCustomColorHex: () => false, getHolidayTransfers: () => [],
    OccurrenceSaveDialogs: { destinations: async (_c, d) => d, ask: async (...a) => { log.push(['ask', a[3].length]); return deps.answer ?? null; } },
    CourseOccurrences: { conflictDetails: () => deps.conflicts ?? [] },
    promptAction: { showDialog: async () => { throw new Error('cancel'); } }, colors: () => ({}), console: { error() {} } };
  const log = [];
  const self = { saving: false, leaving: false, saveErrorMessage: '', courseName: '高数', courseAlias: '', startWeek: 1, endWeek: 16,
    meetingBlocks: [{ id: 1, days: [1], fixedDate: null }], initialSlotTableId: 0, tableId: 3, editingCourse: null, showFullEditor: true,
    table: { id: 3 }, draftGroupColorHex: null, savedGroupColorHex: '', expectedPeriod: null,
    listScroller: { scrollToIndex: (i) => log.push(['scroll', i]) },
    effectiveTimeJson: () => '[]', tableCopyWithTimeJson() { return this.table; }, async loadTable() {}, leavePage() { log.push(['leave']); },
    async createFirstTable() { this.tableId = 9; this.table = { id: 9 }; },
    repo: { getCourses: async () => [], saveCourseDraft: async (rows) => { log.push(['save', rows[0].tableId]); return true; } }, ...patch };
  const run = asyncRunnable(body(src(ACP), '  async save()'), '', box);
  return { self, log, run: () => run.call(self) };
}

test('SV1 冲突框按返回键等于返回修改, 不报保存失败; 选仍然保存才写库', async () => {
  const cancel = saveHarness({}, { conflicts: ['撞课'] });
  await cancel.run();
  assert.deepEqual(cancel.log, [['ask', 2]]);
  assert.equal(cancel.self.saveErrorMessage, '');
  const go = saveHarness({}, { conflicts: ['撞课'], answer: 1 });
  await go.run();
  assert.deepEqual(go.log, [['ask', 2], ['save', 3], ['leave']]);
});

test('SV2 校验不过时滚回顶部提示卡', async () => {
  const h = saveHarness({}, { issues: [{ blockId: null, message: 'x' }] });
  await h.run();
  assert.deepEqual(h.log, [['scroll', 0]]);
});

test('SV3 没有课表时先建课表再存课; 课表已不在时有提示', async () => {
  const fresh = saveHarness({ tableId: 0, table: null });
  await fresh.run();
  assert.deepEqual(fresh.log, [['save', 9], ['leave']]);
  const gone = saveHarness({ table: null });
  await gone.run();
  assert.equal(gone.self.saveErrorMessage, 'app.string.edit_table_not_found');
});

test('SV4 六位色值按不透明颜色解析', () => {
  const s = src(ACP);
  const at = s.indexOf('function hexToHsv(');
  const js = ts.transpileModule(s.slice(at, s.indexOf('\n}\n', at) + 3), { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  const hsv = vm.runInNewContext(`${js}; hexToHsv`);
  assert.deepEqual([...hsv('#FF0000')], [...hsv('#FFFF0000')]);
});

// ── 时段卡刷新 ──
test('MB1 时段卡只传编号并从状态现取, 打字和拖滑杆不重建整卡', () => {
  const s = src(ACP);
  assert.doesNotMatch(s, /contentKey/);
  assert.match(s, /\(block: MeetingBlockDraft\) => `block-\$\{block\.id\}`/);
  for (const n of ['MeetingBlockEditor', 'IrregularOptionsSection', 'MultiDayPicker', 'MultiWeekPicker', 'ColorRow']) {
    assert.match(s, new RegExp(`${n}\\(\\$\\$: MeetingBlockParams\\)`), n);
  }
  assert.match(s, /@State pendingEdgeInserts[\s\S]*@State pendingEdgeEdits/);
  assert.doesNotMatch(s, /GroupColorSwatch\(this\.|ValidationCard\(this\./);
});

test('MB2 开关回调在状态没变时不改数据', () => {
  const s = src(ACP);
  let writes = 0;
  const self = { updateMeetingBlock: () => { writes++; }, pendingEdgeInserts: [], meetingBlocks: [] };
  for (const [name, field] of [['onIrregularNodeToggle', 'isIrregularNode'], ['onIrregularTimeToggle', 'isIrregularTime']]) {
    const fn = runnable(body(s, `  private ${name}(`), 'block, on', {});
    fn.call(self, { id: 1, [field]: true }, true);
    assert.equal(writes, 0, name);
    fn.call(self, { id: 1, [field]: true }, false);
    assert.equal(writes, 1, name);
    writes = 0;
  }
});

test('MB3 转为编辑同名课时占位卡不与带过来的卡重号', () => {
  assert.match(body(src(ACP), 'function initialMeetingBlock('), /id: id,[\s\S]*id: id,/);
});

// ── 字段、滑杆与窄屏布局 ──
test('FL1 备注是真正的多行输入, 且不用已废弃的编辑态回调', () => {
  const s = src('components/SleepyFilledTextField.ets');
  assert.match(s, /if \(this\.multiline\) \{\s*TextArea\(/);
  assert.doesNotMatch(s, /onEditChanged/);
});

test('FL2 两个拇指重叠时向右按抓右端、向左按抓左端, 单节课可以拉长', () => {
  const s = src('components/IntRangeSlider.ets');
  const fn = runnable(body(s, '  private handleTouch('), 'event', {
    TouchType: { Down: 0, Move: 1, Up: 2, Cancel: 3 },
    pickRangeThumb: runnable(body(s, 'export function pickRangeThumb('), 'startOffset, endOffset, x', {}),
  });
  const press = (x) => {
    const self = { internalStart: 3, internalEnd: 3, valueToOffset: () => 50, applyDrag() {}, draw() {} };
    fn.call(self, { type: 0, touches: [{ x, y: 0 }], changedTouches: [] });
    return self.activeThumb;
  };
  assert.equal(press(60), 2);
  assert.equal(press(40), 1);
});

test('FL3 滑杆画布跟随深浅色重画, 没有标签时读数靠左', () => {
  const s = src('components/IntRangeSlider.ets');
  assert.match(s, /@Prop @Watch\('redrawAll'\) isDark/);
  assert.match(body(s, '  private redrawAll()'), /this\.draw\(\);[\s\S]*this\.drawGhost\(\);/);
  assert.match(s, /this\.label\.length > 0[\s\S]{0,400}Blank\(\);\s*\}\s*Text\(this\.summary\)/);
});

test('FL4 同名提示与组色按钮放不下时换行, 不挤出屏幕', () => {
  const s = src(ACP);
  for (const n of ['SameNameCoursePrompt()', 'GroupColorSection()']) {
    assert.match(body(s, `  ${n}`), /Flex\(\{[\s\S]*?wrap: FlexWrap\.Wrap/, n);
  }
});

test('FL5 作息冲突弹层: 玻璃外边距不溢出, 点卡片不取消, 矮屏可滚动, 选项文字跟随状态', () => {
  const s = src('components/ScheduleConflictBottomSheet.ets');
  assert.doesNotMatch(s, /\.margin\(\{\s*left: sheetGlassOuterInset/);
  assert.match(s, /\.padding\(\{\s*left: sheetGlassOuterInset/);
  assert.match(s, /Scroll\(\)/);
  assert.match(s, /\.onClick\(\(\): void => \{\}\)/);
  assert.match(s, /ConflictOptionBuilder\(\$\$: ConflictOptionParams\)/);
});

test('FL6 导入页: 跳转失败有记录, 外部导入直接替换成教务页', () => {
  for (const p of ['pages/imports/AddTablePage.ets', 'pages/imports/ExternalImportPage.ets']) {
    const s = src(p);
    assert.equal((s.match(/router\.(pushUrl|replaceUrl)\(/g) ?? []).length, (s.match(/open [a-z ]+ page failed/g) ?? []).length, p);
  }
  const s = src('pages/imports/ExternalImportPage.ets');
  assert.match(body(s, '  private onJwImport()'), /router\.replaceUrl\(/);
  assert.doesNotMatch(s, /setTimeout/);
});

test('SW1 起止周不变只改中间的自选周, 保存后要真正写进数据库', async () => {
  const env = await makeRepo();
  const { diff, courseEquals } = env.at('model/RowKeyDiffer');
  const stored = course(env, 1, { id: 5, selectedWeeks: '1,3,9' });
  const result = diff([course(env, 1, { selectedWeeks: '1,4,9' })], [stored]);
  assert.equal(result.toUpdate.length, 1, '改自选周必须产生一条更新');
  assert.equal(result.toUpdate[0].id, 5);
  assert.equal(result.toUpdate[0].selectedWeeks, '1,4,9');
  assert.equal(result.toInsert.length + result.toDelete.length, 0);
  assert.equal(diff([course(env, 1)], [stored]).toUpdate.length, 0, '没有改动时不写库');
  for (const flag of ['isIrregularNode', 'isIrregularTime']) {
    assert.equal(diff([course(env, 1, { [flag]: true })], [stored]).toUpdate.length, 1, flag);
  }
  assert.equal(courseEquals(stored, course(env, 1, { id: 5, selectedWeeks: '1,4,9' })), false,
    '保存前的并发校验要能看出自选周被别处改过');
});

test('SW2 自选周不同的两行不合并, 免得留下对不上的自选周', async () => {
  const env = await makeRepo();
  const { CourseOccurrences } = env.at('model/CourseOccurrence');
  const rows = CourseOccurrences.mergeMatchingRows([
    course(env, 1, { id: 1, startWeek: 1, endWeek: 3, selectedWeeks: '1,3' }),
    course(env, 1, { id: 2, startWeek: 2, endWeek: 4, selectedWeeks: '2,4' }),
  ]);
  assert.deepEqual(rows.map((r) => r.selectedWeeks), ['1,3', '2,4']);
});
