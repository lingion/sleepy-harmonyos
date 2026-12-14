/**
 * SleepyDatabase.mock — Previewer 专用内存数据库替身。
 *
 * 通过 entry/src/mock/mock-config.json5 把 database/SleepyDatabase 重定向到这里。
 * ets-loader 仅在 Preview / 测试构建启用 mock; assembleHap / release 构建剥离,
 * 真机与上架包不受影响。
 *
 * 导出面与原文件一致: CourseDao / TimeTableDao / SleepyDatabase。
 * DAO 的 SQL 全部逐字保留(与 Android Room DAO 同源), 由下方 MiniDb
 * 内存 SQL 子集执行 —— 建表/迁移/回填/修复逻辑照常跑真代码路径,
 * Previewer 里可以完整走「建表 → 加课 → 编辑 → 撤回」数据流。
 */

import { relationalStore } from '@kit.ArkData';
import { CourseEntity, TimeTableEntity } from '../main/ets/model/ScheduleData';
import { PeriodTableDao } from '../main/ets/database/PeriodTableDao';
import { ImportDraftDao } from '../main/ets/database/ImportDraftDao';
import { CalendarImportRecordDao } from '../main/ets/database/CalendarImportRecordDao';
import { CourseColorDao } from '../main/ets/database/CourseColorDao';
import { readFirstRow, readAllRows, readFirstLong } from '../main/ets/database/RdbRowHelpers';
import { migrateMockSchema } from './MockSchema';

// ─── 内存 SQL 子集 ───────────────────────────────────────

class MockColumn {
  name: string;
  type: string;
  notNull: boolean;
  hasDefault: boolean;
  def: string;
  constructor(name: string, type: string, notNull: boolean, hasDefault: boolean, def: string) {
    this.name = name;
    this.type = type;
    this.notNull = notNull;
    this.hasDefault = hasDefault;
    this.def = def;
  }
}

class MockTable {
  name: string;
  cols: MockColumn[] = [];
  rows: Record<string, Object>[] = [];
  pk: string[] = [];
  autoInc: boolean = false;
  nextId: number = 1;
  constructor(name: string) { this.name = name; }

  colIndex(name: string): number {
    for (let i = 0; i < this.cols.length; i++) {
      if (this.cols[i].name.toLowerCase() === name.toLowerCase()) return i;
    }
    return -1;
  }

  defaultValue(col: MockColumn): Object | null {
    if (!col.hasDefault) return null;
    const d = col.def.trim();
    if (d.toUpperCase() === 'NULL') return null;
    if (d.startsWith("'") && d.endsWith("'")) return d.substring(1, d.length - 1);
    const n = Number(d);
    return Number.isNaN(n) ? d : n;
  }
}

function sqlValueToJs(v: Object | null | undefined): Object | null {
  if (v === null || v === undefined) return null;
  return v;
}

function compareVals(a: Object | null, b: Object | null): number {
  if (a === null && b === null) return 0;
  if (a === null) return -1;
  if (b === null) return 1;
  if (typeof a === 'number' && typeof b === 'number') return a < b ? -1 : (a > b ? 1 : 0);
  const sa = String(a);
  const sb = String(b);
  return sa < sb ? -1 : (sa > sb ? 1 : 0);
}

function looseEquals(a: Object | null, b: Object | null): boolean {
  if (a === null || b === null) return a === b;
  if (typeof a === typeof b) return a === b;
  return String(a) === String(b);
}

// ─── ResultSet 替身 ──────────────────────────────────────

class MockResultSet {
  columnNames: string[];
  rows: Record<string, Object>[];
  rowIndex: number = -1;
  isClosed: boolean = false;
  constructor(columnNames: string[], rows: Record<string, Object>[]) {
    this.columnNames = columnNames;
    this.rows = rows;
  }
  get rowCount(): number { return this.rows.length; }
  get columnCount(): number { return this.columnNames.length; }
  get isAtFirstRow(): boolean { return this.rowIndex === 0; }
  get isAtLastRow(): boolean { return this.rowIndex === this.rows.length - 1; }
  get isEnded(): boolean { return this.rowIndex >= this.rows.length; }
  get isStarted(): boolean { return this.rowIndex >= 0; }
  goToFirstRow(): boolean {
    if (this.rows.length === 0) return false;
    this.rowIndex = 0;
    return true;
  }
  goToNextRow(): boolean {
    if (this.rowIndex + 1 >= this.rows.length) { this.rowIndex = this.rows.length; return false; }
    this.rowIndex++;
    return true;
  }
  goToRow(pos: number): boolean {
    if (pos < 0 || pos >= this.rows.length) return false;
    this.rowIndex = pos;
    return true;
  }
  getColumnIndex(name: string): number {
    for (let i = 0; i < this.columnNames.length; i++) {
      if (this.columnNames[i].toLowerCase() === name.toLowerCase()) return i;
    }
    return -1;
  }
  getColumnName(index: number): string { return this.columnNames[index] ?? ''; }
  getRow(): Record<string, Object> {
    const src = this.rows[this.rowIndex];
    const out: Record<string, Object> = {};
    if (src) {
      for (const k of Object.keys(src)) out[k] = src[k];
    }
    return out;
  }
  private cell(index: number): Object | null {
    const row = this.rows[this.rowIndex];
    if (!row) return null;
    return sqlValueToJs(row[this.columnNames[index]]);
  }
  getLong(index: number): number {
    const v = this.cell(index);
    return v === null ? 0 : Number(v);
  }
  getDouble(index: number): number {
    const v = this.cell(index);
    return v === null ? 0 : Number(v);
  }
  getString(index: number): string {
    const v = this.cell(index);
    return v === null ? '' : String(v);
  }
  isColumnNull(index: number): boolean { return this.cell(index) === null; }
  close(): void { this.isClosed = true; }
}

// ─── 谓词替身 (DAO 只用 equalTo) ─────────────────────────

class MockPredicates {
  table: string;
  eq: Map<string, Object> = new Map<string, Object>();
  constructor(table: string) { this.table = table; }
  equalTo(field: string, value: Object): MockPredicates {
    this.eq.set(field, value);
    return this;
  }
  matches(row: Record<string, Object>): boolean {
    for (const k of Array.from(this.eq.keys())) {
      if (!looseEquals(sqlValueToJs(row[k]), this.eq.get(k) ?? null)) return false;
    }
    return true;
  }
}

// ─── SQL 解析辅助 ────────────────────────────────────────

/** 按顶层逗号拆分(忽略括号与引号内) */
function splitTopLevel(s: string, sep: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let quote = '';
  let start = 0;
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (quote !== '') {
      if (ch === quote) quote = '';
      continue;
    }
    if (ch === "'" || ch === '"') { quote = ch; continue; }
    if (ch === '(') depth++;
    else if (ch === ')') depth--;
    else if (depth === 0 && s.startsWith(sep, i)) {
      out.push(s.substring(start, i).trim());
      i += sep.length - 1;
      start = i + 1;
    }
  }
  out.push(s.substring(start).trim());
  return out.filter(x => x.length > 0);
}

/** 找到顶层关键字位置(大小写不敏感, 忽略引号/括号) */
function findTopKeyword(s: string, kw: string, from: number): number {
  let depth = 0;
  let quote = '';
  const upper = s.toUpperCase();
  for (let i = from; i < s.length; i++) {
    const ch = s[i];
    if (quote !== '') { if (ch === quote) quote = ''; continue; }
    if (ch === "'" || ch === '"') { quote = ch; continue; }
    if (ch === '(') { depth++; continue; }
    if (ch === ')') { depth--; continue; }
    if (depth === 0 && upper.startsWith(kw, i)) {
      const before = i === 0 ? ' ' : s[i - 1];
      const after = i + kw.length >= s.length ? ' ' : s[i + kw.length];
      if (!/[A-Za-z0-9_]/.test(before) && !/[A-Za-z0-9_]/.test(after)) return i;
    }
  }
  return -1;
}

class WhereTerm {
  expr: string = '';
  join: string = 'AND';
}

/** 把顶层 WHERE 表达式拆成 AND/OR 连接的项 */
function parseWhereTerms(where: string): WhereTerm[] {
  const terms: WhereTerm[] = [];
  let depth = 0;
  let quote = '';
  let start = 0;
  let join = 'AND';
  const upper = where.toUpperCase();
  for (let i = 0; i < where.length; i++) {
    const ch = where[i];
    if (quote !== '') { if (ch === quote) quote = ''; continue; }
    if (ch === "'" || ch === '"') { quote = ch; continue; }
    if (ch === '(') { depth++; continue; }
    if (ch === ')') { depth--; continue; }
    if (depth === 0 && (upper.startsWith(' AND ', i) || upper.startsWith(' OR ', i))) {
      const t = new WhereTerm();
      t.expr = where.substring(start, i).trim();
      t.join = join;
      terms.push(t);
      join = upper.substring(i + 1, i + 3);
      i += 4;
      start = i + 1;
    }
  }
  const last = new WhereTerm();
  last.expr = where.substring(start).trim();
  last.join = join;
  terms.push(last);
  return terms;
}

// ─── 内存数据库 ──────────────────────────────────────────

class MiniDb {
  tables: Map<string, MockTable> = new Map<string, MockTable>();
  versionValue: number = 0;
  private txSnapshot: string | null = null;

  get version(): number { return this.versionValue; }
  set version(v: number) { this.versionValue = v; }

  // ── 事务(整库 JSON 快照, 单连接语义足够) ──
  beginTransaction(): void {
    this.txSnapshot = this.serialize();
  }
  commit(): void { this.txSnapshot = null; }
  rollBack(): void {
    if (this.txSnapshot !== null) {
      this.restore(this.txSnapshot);
      this.txSnapshot = null;
    }
  }
  private serialize(): string {
    const dump: Record<string, Object> = {};
    for (const t of Array.from(this.tables.values())) {
      dump[t.name] = { rows: t.rows, nextId: t.nextId } as Object;
    }
    return JSON.stringify(dump);
  }
  private restore(s: string): void {
    const dump = JSON.parse(s) as Record<string, Record<string, Object>>;
    for (const name of Object.keys(dump)) {
      const t = this.tables.get(name);
      if (t) {
        t.rows = dump[name]['rows'] as Record<string, Object>[];
        t.nextId = dump[name]['nextId'] as number;
      }
    }
  }

  // ── DDL ──
  private createTable(sql: string): void {
    const m = sql.match(/CREATE\s+TABLE\s+(IF\s+NOT\s+EXISTS\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*\(([\s\S]*)\)\s*$/i);
    if (!m) throw new Error(`MiniDb: bad CREATE TABLE: ${sql}`);
    const name = m[2];
    const exists = this.tables.has(name);
    if (exists) {
      if (m[1]) return;
      throw new Error(`MiniDb: table ${name} exists`);
    }
    const t = new MockTable(name);
    const defs = splitTopLevel(m[3], ',');
    for (const def of defs) {
      const up = def.toUpperCase();
      if (up.startsWith('FOREIGN KEY') || up.startsWith('CHECK') || up.startsWith('UNIQUE(')) continue;
      if (up.startsWith('PRIMARY KEY')) {
        const inner = def.substring(def.indexOf('(') + 1, def.lastIndexOf(')'));
        t.pk = splitTopLevel(inner, ',').map(x => x.trim());
        continue;
      }
      const cm = def.match(/^([A-Za-z_][A-Za-z0-9_]*)\s+(INTEGER|TEXT|REAL|BLOB|NUMERIC)([\s\S]*)$/i);
      if (!cm) continue;
      const rest = cm[3] ?? '';
      const restUp = rest.toUpperCase();
      const notNull = restUp.includes('NOT NULL');
      let hasDefault = false;
      let defVal = '';
      const dm = rest.match(/DEFAULT\s+('(?:[^']|'')*'|[A-Za-z0-9_.+-]+)/i);
      if (dm) { hasDefault = true; defVal = dm[1]; }
      const col = new MockColumn(cm[1], cm[2].toUpperCase(), notNull, hasDefault, defVal);
      t.cols.push(col);
      if (restUp.includes('PRIMARY KEY')) {
        t.pk = [cm[1]];
        if (restUp.includes('AUTOINCREMENT')) t.autoInc = true;
      }
    }
    this.tables.set(name, t);
  }

  private alterAddColumn(sql: string): void {
    const m = sql.match(/ALTER\s+TABLE\s+([A-Za-z_][A-Za-z0-9_]*)\s+ADD\s+COLUMN\s+([\s\S]+)$/i);
    if (!m) throw new Error(`MiniDb: bad ALTER: ${sql}`);
    const t = this.tables.get(m[1]);
    if (!t) throw new Error(`MiniDb: no table ${m[1]}`);
    const cm = m[2].trim().match(/^([A-Za-z_][A-Za-z0-9_]*)\s+(INTEGER|TEXT|REAL|BLOB|NUMERIC)([\s\S]*)$/i);
    if (!cm) throw new Error(`MiniDb: bad column def: ${m[2]}`);
    const rest = cm[3] ?? '';
    let hasDefault = false;
    let defVal = '';
    const dm = rest.match(/DEFAULT\s+('(?:[^']|'')*'|[A-Za-z0-9_.+-]+)/i);
    if (dm) { hasDefault = true; defVal = dm[1]; }
    const col = new MockColumn(cm[1], cm[2].toUpperCase(), rest.toUpperCase().includes('NOT NULL'), hasDefault, defVal);
    t.cols.push(col);
    const dv = t.defaultValue(col);
    for (const row of t.rows) row[col.name] = dv === null ? null : dv;
  }

  // ── 表达式求值(作用域: 当前行 + 外层行栈) ──
  private evalExpr(expr: string, row: Record<string, Object> | null, outer: Record<string, Object>[], args: Object[], argIdx: number[]): Object | null {
    const s = expr.trim();
    // 字面量
    if (s.startsWith("'") && s.endsWith("'")) return s.substring(1, s.length - 1).replace(/''/g, "'");
    if (/^[+-]?\d+(\.\d+)?$/.test(s)) return Number(s);
    if (s.toUpperCase() === 'NULL') return null;
    if (s === '?') {
      const v = args[argIdx[0]];
      argIdx[0]++;
      return sqlValueToJs(v);
    }
    // 括号包裹
    if (s.startsWith('(') && s.endsWith(')')) {
      const inner = s.substring(1, s.length - 1);
      if (findTopKeyword(inner, 'SELECT', 0) === 0) return this.evalScalarSubquery(inner, outer.concat(row ? [row] : []), args, argIdx);
      return this.evalExpr(inner, row, outer, args, argIdx);
    }
    // 函数调用
    const fm = s.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*\(([\s\S]*)\)$/);
    if (fm && findTopKeyword(s, '(', 0) === fm[1].length) {
      const fn = fm[1].toUpperCase();
      const parts = splitTopLevel(fm[2], ',');
      if (fn === 'MAX' || fn === 'MIN') {
        const vals: (Object | null)[] = parts.map(p => this.evalExpr(p, row, outer, args, argIdx));
        let best: Object | null = null;
        for (const v of vals) {
          if (v === null) continue;
          if (best === null) { best = v; continue; }
          const c = compareVals(v, best);
          if ((fn === 'MAX' && c > 0) || (fn === 'MIN' && c < 0)) best = v;
        }
        return best;
      }
      if (fn === 'COALESCE') {
        for (const p of parts) {
          const v = this.evalExpr(p, row, outer, args, argIdx);
          if (v !== null) return v;
        }
        return null;
      }
      if (fn === 'COUNT') return null; // 聚合走单独路径
      throw new Error(`MiniDb: unsupported function ${fn}`);
    }
    // 比较表达式 (= 用于 SET isDefault = (id = ?))
    const eq = findTopKeyword(s, '=', 0);
    if (eq > 0) {
      const l = this.evalExpr(s.substring(0, eq), row, outer, args, argIdx);
      const r = this.evalExpr(s.substring(eq + 1), row, outer, args, argIdx);
      return looseEquals(l, r) ? 1 : 0;
    }
    // 列引用: table.column / column
    const dot = s.lastIndexOf('.');
    if (dot > 0) {
      const tbl = s.substring(0, dot);
      const col = s.substring(dot + 1);
      for (let i = outer.length - 1; i >= 0; i--) {
        const orow = outer[i];
        if (orow['__table__'] === tbl && col in orow) return sqlValueToJs(orow[col]);
      }
      if (row && col in row) return sqlValueToJs(row[col]);
      return null;
    }
    if (/^[A-Za-z_][A-Za-z0-9_]*$/.test(s)) {
      if (row && s in row) return sqlValueToJs(row[s]);
      for (let i = outer.length - 1; i >= 0; i--) {
        if (s in outer[i]) return sqlValueToJs(outer[i][s]);
      }
      return null;
    }
    throw new Error(`MiniDb: unsupported expr: ${expr}`);
  }

  private evalScalarSubquery(sql: string, outer: Record<string, Object>[], args: Object[], argIdx: number[]): Object | null {
    const rs = this.runSelect(sql, args, argIdx, outer);
    if (rs.rows.length === 0) return null;
    const first = rs.rows[0];
    const keys = Object.keys(first);
    return keys.length > 0 ? sqlValueToJs(first[keys[0]]) : null;
  }

  // ── WHERE 求值 ──
  private evalWhere(where: string, row: Record<string, Object>, args: Object[], argIdx: number[]): boolean {
    const terms = parseWhereTerms(where);
    let result = true;
    for (const term of terms) {
      const v = this.evalTerm(term.expr, row, args, argIdx);
      result = term.join === 'AND' ? (result && v) : (result || v);
    }
    return result;
  }

  private evalTerm(expr: string, row: Record<string, Object>, args: Object[], argIdx: number[]): boolean {
    const s = expr.trim();
    const eq = findTopKeyword(s, '=', 0);
    if (eq > 0) {
      const l = this.evalExpr(s.substring(0, eq), row, [], args, argIdx);
      const r = this.evalExpr(s.substring(eq + 1), row, [], args, argIdx);
      return looseEquals(l, r);
    }
    throw new Error(`MiniDb: unsupported WHERE term: ${expr}`);
  }

  // ── SELECT ──
  private runSelect(sql: string, args: Object[], argIdx: number[], outer: Record<string, Object>[]): MockResultSet {
    const fromPos = findTopKeyword(sql, 'FROM', 0);
    const selectPart = sql.substring(6, fromPos > 0 ? fromPos : sql.length).trim();
    // PRAGMA 在 query() 层拦截; sqlite_master 虚拟表
    let tableName = '';
    let wherePart = '';
    let orderPart = '';
    let limit = -1;
    if (fromPos > 0) {
      let rest = sql.substring(fromPos + 4).trim();
      const tm = rest.match(/^([A-Za-z_][A-Za-z0-9_]*)/);
      if (!tm) throw new Error(`MiniDb: bad FROM: ${rest}`);
      tableName = tm[1];
      rest = rest.substring(tm[1].length);
      const wPos = findTopKeyword(rest, 'WHERE', 0);
      const oPos = findTopKeyword(rest, 'ORDER BY', 0);
      const lPos = findTopKeyword(rest, 'LIMIT', 0);
      let end = rest.length;
      if (lPos >= 0) { limit = Number(rest.substring(lPos + 5).trim()); end = Math.min(end, lPos); }
      if (oPos >= 0) { orderPart = rest.substring(oPos + 8, end).trim(); end = Math.min(end, oPos); }
      if (wPos >= 0) { wherePart = rest.substring(wPos + 5, end).trim(); }
    }
    let source: Record<string, Object>[] = [];
    let colNames: string[] = [];
    if (tableName === 'sqlite_master') {
      for (const t of Array.from(this.tables.values())) {
        source.push({ 'type': 'table', 'name': t.name, 'tbl_name': t.name, 'sql': '' });
      }
      colNames = ['type', 'name', 'tbl_name', 'rootpage', 'sql'];
    } else if (tableName !== '') {
      const t = this.tables.get(tableName);
      if (!t) throw new Error(`MiniDb: no table ${tableName}`);
      source = t.rows.map(r => {
        const copy: Record<string, Object> = { '__table__': tableName };
        for (const k of Object.keys(r)) copy[k] = r[k];
        return copy;
      });
      colNames = t.cols.map(c => c.name);
    }
    // WHERE 过滤(参数按行重放, 保证每行消耗同样的 ? 个数)
    let filtered: Record<string, Object>[] = [];
    if (wherePart !== '') {
      const startIdx = argIdx[0];
      let consumed = 0;
      for (const row of source) {
        argIdx[0] = startIdx;
        if (this.evalWhere(wherePart, row, args, argIdx)) filtered.push(row);
        consumed = argIdx[0] - startIdx;
      }
      argIdx[0] = startIdx + consumed;
    } else {
      filtered = source;
    }
    // 投影
    const items = splitTopLevel(selectPart, ',');
    const outNames: string[] = [];
    const isCount = items.length === 1 && /^COUNT\s*\(/i.test(items[0]);
    if (isCount) {
      const aliasM = items[0].match(/\s+AS\s+([A-Za-z_][A-Za-z0-9_]*)\s*$/i);
      const alias = aliasM ? aliasM[1] : items[0];
      return new MockResultSet([alias], [{ [alias]: filtered.length } as Record<string, Object>]);
    }
    const projected: Record<string, Object>[] = [];
    for (const row of filtered) {
      const out: Record<string, Object> = {};
      const localIdx = [argIdx[0]];
      if (items.length === 1 && items[0] === '*') {
        for (const c of colNames) {
          if (!(c in outNames)) outNames.push(c);
          out[c] = sqlValueToJs(row[c]);
        }
        for (const c of colNames) if (!(c in out)) out[c] = null;
      } else {
        for (const item of items) {
          const aliasM = item.match(/\s+AS\s+([A-Za-z_][A-Za-z0-9_]*)\s*$/i);
          const expr = aliasM ? item.substring(0, aliasM.index).trim() : item;
          const name = aliasM ? aliasM[1] : expr;
          const v = this.evalExpr(expr, row, outer, args, localIdx);
          out[name] = v;
          if (!outNames.includes(name)) outNames.push(name);
        }
      }
      projected.push(out);
    }
    if (wherePart === '') {
      // SELECT 列表里的 ? (无 WHERE 时) 已按首行消耗
    }
    // ORDER BY
    if (orderPart !== '') {
      const orders = splitTopLevel(orderPart, ',').map(o => {
        const parts = o.trim().split(/\s+/);
        return { col: parts[0], desc: (parts[1] ?? '').toUpperCase() === 'DESC' };
      });
      projected.sort((a: Record<string, Object>, b: Record<string, Object>): number => {
        for (const o of orders) {
          const c = compareVals(sqlValueToJs(a[o.col]), sqlValueToJs(b[o.col]));
          if (c !== 0) return o.desc ? -c : c;
        }
        return 0;
      });
    }
    const limited = limit >= 0 ? projected.slice(0, limit) : projected;
    return new MockResultSet(outNames, limited);
  }

  // ── 写入 ──
  insertRow(tableName: string, bucket: Record<string, Object>, replace: boolean): number {
    const t = this.tables.get(tableName);
    if (!t) throw new Error(`MiniDb: no table ${tableName}`);
    const row: Record<string, Object> = {};
    for (const c of t.cols) {
      if (c.name in bucket && bucket[c.name] !== undefined) {
        row[c.name] = sqlValueToJs(bucket[c.name]);
      } else {
        row[c.name] = t.defaultValue(c);
      }
    }
    const singlePk = t.pk.length === 1 ? t.pk[0] : '';
    const pkCol = singlePk !== '' ? t.cols[t.colIndex(singlePk)] : null;
    const isRowidPk = pkCol !== null && pkCol.type === 'INTEGER';
    if (isRowidPk) {
      const v = row[singlePk];
      if (v === null || v === undefined || Number(v) === 0) {
        row[singlePk] = t.nextId++;
      } else if (Number(v) >= t.nextId) {
        t.nextId = Number(v) + 1;
      }
    }
    // 主键冲突
    const conflictIdx = t.rows.findIndex(r => this.pkEquals(t, r, row));
    if (conflictIdx >= 0) {
      if (replace) {
        t.rows[conflictIdx] = row;
        return isRowidPk ? Number(row[singlePk]) : conflictIdx;
      }
      throw new Error(`MiniDb: UNIQUE constraint failed: ${tableName}`);
    }
    t.rows.push(row);
    return isRowidPk ? Number(row[singlePk]) : t.rows.length - 1;
  }

  private pkEquals(t: MockTable, a: Record<string, Object>, b: Record<string, Object>): boolean {
    if (t.pk.length === 0) return false;
    for (const k of t.pk) {
      if (!looseEquals(sqlValueToJs(a[k]), sqlValueToJs(b[k]))) return false;
    }
    return true;
  }

  updateRows(tableName: string, bucket: Record<string, Object>, pred: MockPredicates): number {
    const t = this.tables.get(tableName);
    if (!t) throw new Error(`MiniDb: no table ${tableName}`);
    let n = 0;
    for (const row of t.rows) {
      if (!pred.matches(row)) continue;
      for (const k of Object.keys(bucket)) {
        if (t.colIndex(k) >= 0) row[k] = sqlValueToJs(bucket[k]);
      }
      n++;
    }
    return n;
  }

  // ── SQL 入口 ──
  executeSql(sql: string, args: Object[]): void {
    const s = sql.trim().replace(/\s+/g, ' ');
    const up = s.toUpperCase();
    if (up.startsWith('CREATE TABLE')) { this.createTable(s); return; }
    if (up.startsWith('CREATE INDEX') || up.startsWith('CREATE UNIQUE INDEX')) return;
    if (up.startsWith('ALTER TABLE')) { this.alterAddColumn(s); return; }
    if (up.startsWith('DELETE FROM')) {
      const m = s.match(/^DELETE\s+FROM\s+([A-Za-z_][A-Za-z0-9_]*)(\s+WHERE\s+([\s\S]+))?$/i);
      if (!m) throw new Error(`MiniDb: bad DELETE: ${sql}`);
      const t = this.tables.get(m[1]);
      if (!t) throw new Error(`MiniDb: no table ${m[1]}`);
      if (m[3]) {
        const idx = [0];
        t.rows = t.rows.filter(r => !this.evalWhere(m[3], r, args, idx));
      } else {
        t.rows = [];
      }
      return;
    }
    if (up.startsWith('UPDATE')) {
      const m = s.match(/^UPDATE\s+([A-Za-z_][A-Za-z0-9_]*)\s+SET\s+([\s\S]+)$/i);
      if (!m) throw new Error(`MiniDb: bad UPDATE: ${sql}`);
      const t = this.tables.get(m[1]);
      if (!t) throw new Error(`MiniDb: no table ${m[1]}`);
      let setPart = m[2];
      let wherePart = '';
      const wPos = findTopKeyword(setPart, 'WHERE', 0);
      if (wPos >= 0) { wherePart = setPart.substring(wPos + 5).trim(); setPart = setPart.substring(0, wPos); }
      const assigns = splitTopLevel(setPart, ',');
      for (const row of t.rows) {
        const idx = [0];
        if (wherePart !== '' && !this.evalWhere(wherePart, row, args, idx)) continue;
        for (const a of assigns) {
          const eq = findTopKeyword(a, '=', 0);
          const col = a.substring(0, eq).trim();
          const val = this.evalExpr(a.substring(eq + 1), row, [], args, idx);
          row[col] = val;
        }
      }
      return;
    }
    if (up.startsWith('INSERT INTO')) {
      const m = s.match(/^INSERT\s+INTO\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)\s*VALUES\s*\(([\s\S]*)\)$/i);
      if (!m) throw new Error(`MiniDb: bad INSERT: ${sql}`);
      const cols = splitTopLevel(m[2], ',').map(x => x.trim());
      const vals = splitTopLevel(m[3], ',');
      const idx = [0];
      const bucket: Record<string, Object> = {};
      for (let i = 0; i < cols.length; i++) {
        bucket[cols[i]] = this.evalExpr(vals[i], null, [], args, idx);
      }
      this.insertRow(m[1], bucket, false);
      return;
    }
    throw new Error(`MiniDb: unsupported executeSql: ${sql}`);
  }

  querySql(sql: string, args: Object[]): MockResultSet {
    const s = sql.trim().replace(/\s+/g, ' ');
    const up = s.toUpperCase();
    if (up.startsWith('PRAGMA TABLE_INFO')) {
      const m = s.match(/PRAGMA\s+table_info\(([A-Za-z_][A-Za-z0-9_]*)\)/i);
      const t = m ? this.tables.get(m[1]) : undefined;
      const rows: Record<string, Object>[] = [];
      if (t) {
        for (let i = 0; i < t.cols.length; i++) {
          const c = t.cols[i];
          rows.push({
            'cid': i, 'name': c.name, 'type': c.type,
            'notnull': c.notNull ? 1 : 0,
            'dflt_value': c.hasDefault ? c.def : null,
            'pk': t.pk.includes(c.name) ? 1 : 0,
          });
        }
      }
      return new MockResultSet(['cid', 'name', 'type', 'notnull', 'dflt_value', 'pk'], rows);
    }
    if (up.startsWith('SELECT')) {
      const idx = [0];
      return this.runSelect(s, args, idx, []);
    }
    throw new Error(`MiniDb: unsupported querySql: ${sql}`);
  }
}

// ─── RdbStore 替身 ───────────────────────────────────────

class MockRdbStore {
  private db: MiniDb = new MiniDb();

  get version(): number { return this.db.version; }
  set version(v: number) { this.db.version = v; }

  async insert(table: string, bucket: relationalStore.ValuesBucket,
    conflict?: relationalStore.ConflictResolution): Promise<number> {
    const replace = conflict === undefined ||
      conflict === relationalStore.ConflictResolution.ON_CONFLICT_REPLACE;
    return this.db.insertRow(table, bucket as Record<string, Object>, replace);
  }

  async batchInsert(table: string, buckets: relationalStore.ValuesBucket[]): Promise<number> {
    for (const b of buckets) {
      this.db.insertRow(table, b as Record<string, Object>, true);
    }
    return buckets.length;
  }

  async update(bucket: relationalStore.ValuesBucket,
    predicates: relationalStore.RdbPredicates): Promise<number> {
    const pred = predicates as Object as MockPredicates;
    return this.db.updateRows(pred.table, bucket as Record<string, Object>, pred);
  }

  async querySql(sql: string, args?: relationalStore.ValueType[]): Promise<relationalStore.ResultSet> {
    return this.db.querySql(sql, (args ?? []) as Object[]) as Object as relationalStore.ResultSet;
  }

  async executeSql(sql: string, args?: relationalStore.ValueType[]): Promise<void> {
    this.db.executeSql(sql, (args ?? []) as Object[]);
  }

  beginTransaction(): void { this.db.beginTransaction(); }
  commit(): void { this.db.commit(); }
  rollBack(): void { this.db.rollBack(); }
}

// ─── RdbPredicates 替身(运行时替换用) ────────────────────

export function installMockPredicates(): void {
  const rs = relationalStore as Object as Record<string, Object>;
  rs['RdbPredicates'] = MockPredicates as Object;
}

// ─── DAO(SQL 与真源逐字一致) ────────────────────────────

export class CourseDao {
  private store: relationalStore.RdbStore;
  constructor(store: relationalStore.RdbStore) { this.store = store; }

  async insert(course: CourseEntity): Promise<number> {
    return await this.store.insert('courses', this.toRow(course),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async insertAll(courses: CourseEntity[]): Promise<number[]> {
    const ids: number[] = [];
    for (const c of courses) ids.push(await this.insert(c));
    return ids;
  }

  async insertAllKeepingIds(courses: CourseEntity[]): Promise<number[]> {
    const ids: number[] = [];
    for (const c of courses) {
      const row: relationalStore.ValuesBucket = this.toRow(c);
      if (c.id > 0) row['id'] = c.id;
      ids.push(await this.store.insert('courses', row,
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE));
    }
    return ids;
  }

  async update(course: CourseEntity): Promise<void> {
    const pred = new relationalStore.RdbPredicates('courses');
    pred.equalTo('id', course.id);
    await this.store.update(this.toRow(course), pred);
  }

  async deleteAll(): Promise<void> { await this.store.executeSql('DELETE FROM courses'); }
  async deleteById(id: number): Promise<void> {
    await this.store.executeSql('DELETE FROM courses WHERE id = ?', [id]);
  }
  async deleteByTableId(tableId: number): Promise<void> {
    await this.store.executeSql('DELETE FROM courses WHERE tableId = ?', [tableId]);
  }
  async getById(id: number): Promise<CourseEntity | null> {
    const rs = await this.store.querySql('SELECT * FROM courses WHERE id = ? LIMIT 1', [id]);
    return readFirstRow(rs, CourseEntity.fromRow);
  }
  async getByTable(tableId: number): Promise<CourseEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE tableId = ? ORDER BY day, startNode, startWeek', [tableId]);
    return readAllRows(rs, CourseEntity.fromRow);
  }
  async getByTableAndDayOnce(tableId: number, day: number): Promise<CourseEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE tableId = ? AND day = ? ORDER BY startNode', [tableId, day]);
    return readAllRows(rs, CourseEntity.fromRow);
  }
  async getByGroupId(tableId: number, groupId: string): Promise<CourseEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM courses WHERE tableId = ? AND groupId = ?', [tableId, groupId]);
    return readAllRows(rs, CourseEntity.fromRow);
  }
  async deleteByGroupId(tableId: number, groupId: string): Promise<void> {
    await this.store.executeSql(
      'DELETE FROM courses WHERE tableId = ? AND groupId = ?', [tableId, groupId]);
  }
  async countByTable(tableId: number): Promise<number> {
    const rs = await this.store.querySql(
      'SELECT COUNT(*) AS c FROM courses WHERE tableId = ?', [tableId]);
    return readFirstLong(rs, 'c');
  }
  async totalCount(): Promise<number> {
    const rs = await this.store.querySql('SELECT COUNT(*) AS c FROM courses');
    return readFirstLong(rs, 'c');
  }
  async getAll(): Promise<CourseEntity[]> {
    const rs = await this.store.querySql('SELECT * FROM courses ORDER BY id');
    return readAllRows(rs, CourseEntity.fromRow);
  }
  async replaceAll(tableId: number, courses: CourseEntity[]): Promise<void> {
    await this.deleteByTableId(tableId);
    if (courses.length > 0) {
      const rows = courses.map(c => this.toRow(c));
      await this.store.batchInsert('courses', rows);
    }
  }

  private toRow(c: CourseEntity): relationalStore.ValuesBucket {
    return {
      groupId: c.groupId, tableId: c.tableId, courseName: c.courseName,
      teacher: c.teacher, room: c.room, note: c.note, alias: c.alias,
      day: c.day, startNode: c.startNode, step: c.step,
      startWeek: c.startWeek, endWeek: c.endWeek, type: c.type,
      selectedWeeks: c.selectedWeeks, color: c.color, colorMode: c.colorMode,
      ownTime: c.ownTime ? 1 : 0,
      isIrregularNode: c.isIrregularNode ? 1 : 0,
      isIrregularTime: c.isIrregularTime ? 1 : 0,
      startTime: c.startTime, endTime: c.endTime,
      credit: c.credit, level: c.level, fixedDate: c.fixedDate,
    };
  }
}

export class TimeTableDao {
  private store: relationalStore.RdbStore;
  constructor(store: relationalStore.RdbStore) { this.store = store; }

  async insert(table: TimeTableEntity): Promise<number> {
    return await this.store.insert('time_tables', this.toRow(table),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async update(table: TimeTableEntity): Promise<void> {
    const original = await this.getById(table.id);
    const createdAt = original ? original.createdAt : (table.createdAt || Date.now());
    const pred = new relationalStore.RdbPredicates('time_tables');
    pred.equalTo('id', table.id);
    await this.store.update(this.toRow(table, createdAt), pred);
  }

  async insertAll(tables: TimeTableEntity[]): Promise<void> {
    for (const table of tables) {
      await this.store.insert('time_tables', this.toRow(table, undefined, true),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    }
  }

  async deleteAll(): Promise<void> { await this.store.executeSql('DELETE FROM time_tables'); }
  async deleteById(id: number): Promise<void> {
    await this.store.executeSql('DELETE FROM time_tables WHERE id = ?', [id]);
  }
  async getById(id: number): Promise<TimeTableEntity | null> {
    const rs = await this.store.querySql('SELECT * FROM time_tables WHERE id = ? LIMIT 1', [id]);
    return readFirstRow(rs, TimeTableEntity.fromRow);
  }
  async getAll(): Promise<TimeTableEntity[]> {
    const rs = await this.store.querySql('SELECT * FROM time_tables ORDER BY createdAt DESC');
    return readAllRows(rs, TimeTableEntity.fromRow);
  }
  async count(): Promise<number> {
    const rs = await this.store.querySql('SELECT COUNT(*) AS c FROM time_tables');
    return readFirstLong(rs, 'c');
  }
  async setDefault(id: number): Promise<void> {
    await this.store.executeSql('UPDATE time_tables SET isDefault = (id = ?)', [id]);
  }
  async getDefault(): Promise<TimeTableEntity | null> {
    const rs = await this.store.querySql('SELECT * FROM time_tables WHERE isDefault = 1 LIMIT 1');
    return readFirstRow(rs, TimeTableEntity.fromRow);
  }
  async getAllBoundTo(periodTableId: number): Promise<TimeTableEntity[]> {
    const rs = await this.store.querySql(
      'SELECT * FROM time_tables WHERE periodTableId = ? ORDER BY createdAt DESC', [periodTableId]);
    return readAllRows(rs, TimeTableEntity.fromRow);
  }
  async setReminderEnabled(id: number, enabled: boolean): Promise<number> {
    const pred = new relationalStore.RdbPredicates('time_tables');
    pred.equalTo('id', id);
    return await this.store.update({
      reminderEnabled: enabled ? 1 : 0,
      reminderOverride: enabled ? 1 : 0,
    }, pred);
  }

  private toRow(table: TimeTableEntity, createdAt?: number, keepId?: boolean): relationalStore.ValuesBucket {
    const bucket: relationalStore.ValuesBucket = {
      name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
      nodesPerDay: table.nodesPerDay, timeJson: table.timeJson, color: table.color,
      isDefault: table.isDefault ? 1 : 0, smartConfigJson: table.smartConfigJson,
      createdAt: createdAt !== undefined ? createdAt : (table.createdAt || Date.now()),
      periodTableId: table.periodTableId, preBindSnapshotJson: table.preBindSnapshotJson,
      reminderEnabled: table.reminderEnabled ? 1 : 0,
      reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson,
      jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified ? 1 : 0,
    };
    if (keepId === true || table.id > 0) bucket['id'] = table.id;
    return bucket;
  }
}

// ─── 数据库主体(迁移逻辑与真源一致) ─────────────────────

const DB_VERSION = 19;

export class SleepyDatabase {
  private static instance: SleepyDatabase | null = null;
  private static initPromise: Promise<SleepyDatabase> | null = null;
  private store: relationalStore.RdbStore | null = null;
  private courseDaoValue: CourseDao | null = null;
  private timeTableDaoValue: TimeTableDao | null = null;
  private periodTableDaoValue: PeriodTableDao | null = null;
  private importDraftDaoValue: ImportDraftDao | null = null;
  private calendarImportRecordDaoValue: CalendarImportRecordDao | null = null;
  private courseColorDaoValue: CourseColorDao | null = null;

  get courseDao(): CourseDao {
    if (this.courseDaoValue === null) throw new Error('Database not initialized');
    return this.courseDaoValue;
  }
  get timeTableDao(): TimeTableDao {
    if (this.timeTableDaoValue === null) throw new Error('Database not initialized');
    return this.timeTableDaoValue;
  }
  get periodTableDao(): PeriodTableDao {
    if (this.periodTableDaoValue === null) throw new Error('Database not initialized');
    return this.periodTableDaoValue;
  }
  get importDraftDao(): ImportDraftDao {
    if (this.importDraftDaoValue === null) throw new Error('Database not initialized');
    return this.importDraftDaoValue;
  }
  get calendarImportRecordDao(): CalendarImportRecordDao {
    if (this.calendarImportRecordDaoValue === null) throw new Error('Database not initialized');
    return this.calendarImportRecordDaoValue;
  }
  get courseColorDao(): CourseColorDao {
    if (this.courseColorDaoValue === null) throw new Error('Database not initialized');
    return this.courseColorDaoValue;
  }

  static getInstance(): SleepyDatabase | null { return SleepyDatabase.instance; }

  static async init(context: Context): Promise<SleepyDatabase> {
    if (SleepyDatabase.instance?.store) return SleepyDatabase.instance;
    if (SleepyDatabase.initPromise) return SleepyDatabase.initPromise;
    SleepyDatabase.initPromise = (async (): Promise<SleepyDatabase> => {
      try {
        if (SleepyDatabase.instance?.store) return SleepyDatabase.instance;
        installMockPredicates();
        const db = new SleepyDatabase();
        const mock = new MockRdbStore();
        db.store = mock as Object as relationalStore.RdbStore;
        // 真源 DDL/迁移: 直接执行六张表的 CREATE(与 SleepyDatabase.ets 同文)
        await migrateMockSchema(mock as Object as relationalStore.RdbStore);
        db.courseDaoValue = new CourseDao(db.store);
        db.timeTableDaoValue = new TimeTableDao(db.store);
        db.periodTableDaoValue = new PeriodTableDao(db.store);
        db.importDraftDaoValue = new ImportDraftDao(db.store);
        db.calendarImportRecordDaoValue = new CalendarImportRecordDao(db.store);
        db.courseColorDaoValue = new CourseColorDao(db.store);
        SleepyDatabase.instance = db;
        console.info('[SleepyDatabase.mock] in-memory store ready');
        return db;
      } finally {
        SleepyDatabase.initPromise = null;
      }
    })();
    return SleepyDatabase.initPromise;
  }

  async runInTransaction<T>(work: () => Promise<T>): Promise<T> {
    const store = this.store;
    if (store === null) throw new Error('Database not initialized');
    store.beginTransaction();
    try {
      const result: T = await work();
      store.commit();
      return result;
    } catch (e) {
      try { store.rollBack(); } catch (rb) {
        console.error(`[SleepyDatabase.mock] rollback failed: ${rb instanceof Error ? rb.message : String(rb)}`);
      }
      throw new Error(e instanceof Error ? e.message : String(e));
    }
  }

  async close(): Promise<void> {
    if (SleepyDatabase.initPromise) await SleepyDatabase.initPromise;
    this.store = null;
    this.courseDaoValue = null;
    this.timeTableDaoValue = null;
    this.periodTableDaoValue = null;
    this.importDraftDaoValue = null;
    this.calendarImportRecordDaoValue = null;
    this.courseColorDaoValue = null;
    SleepyDatabase.instance = null;
  }
}
