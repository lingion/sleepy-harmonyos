/**
 * RdbRowHelpers — relationalStore 结果集读取与表变更广播
 *
 * 原来这三个辅助函数内嵌在 SleepyDatabase.ets 里。新增四个 DAO 后它们需要被
 * 多个 database/ 文件共用, 抽到独立文件, 避免 database/ 内部出现循环 import
 * (SleepyDatabase 依赖 DAO, DAO 再依赖 SleepyDatabase 会成环)。
 */

import { relationalStore } from '@kit.ArkData';

/** Safely close a ResultSet — no-op if null or already closed */
export function closeRs(rs: relationalStore.ResultSet | null): void {
  try {
    rs?.close();
  } catch (e) {
    console.error(`[RdbRowHelpers] closeRs failed: ${e instanceof Error ? e.message : String(e)}`);
  }
}

/** Iterate all rows and map to entity list; always closes the ResultSet */
export function readAllRows<T>(
  rs: relationalStore.ResultSet,
  mapper: (row: Record<string, Object>) => T
): T[] {
  const list: T[] = [];
  try {
    if (rs.rowCount > 0) {
      rs.goToFirstRow();
      do {
        list.push(mapper(rs.getRow() as Record<string, Object>));
      } while (rs.goToNextRow());
    }
  } finally {
    closeRs(rs);
  }
  return list;
}

/** Read a single row; returns null if empty. Always closes the ResultSet. */
export function readFirstRow<T>(
  rs: relationalStore.ResultSet,
  mapper: (row: Record<string, Object>) => T
): T | null {
  try {
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      return mapper(rs.getRow() as Record<string, Object>);
    }
    return null;
  } finally {
    closeRs(rs);
  }
}

/** Read a single LONG column from first row; returns 0 if empty. Always closes the ResultSet. */
export function readFirstLong(rs: relationalStore.ResultSet, column: string): number {
  try {
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      return rs.getLong(rs.getColumnIndex(column));
    }
    return 0;
  } finally {
    closeRs(rs);
  }
}

/** Read a single REAL column from first row; returns 0 if empty. Always closes the ResultSet. */
export function readFirstDouble(rs: relationalStore.ResultSet, column: string): number {
  try {
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      return rs.getDouble(rs.getColumnIndex(column));
    }
    return 0;
  } finally {
    closeRs(rs);
  }
}

/** Read a single TEXT column from first row; returns null if empty. Always closes the ResultSet. */
export function readFirstString(rs: relationalStore.ResultSet, column: string): string | null {
  try {
    if (rs.rowCount > 0 && rs.goToFirstRow()) {
      return rs.getString(rs.getColumnIndex(column));
    }
    return null;
  } finally {
    closeRs(rs);
  }
}

/**
 * 表变更广播 — Android Room Flow 的 ArkTS 替身。
 *
 * DAO 写库后调 notify(channel), 订阅者回调重新查库。观察方法在订阅时先立即
 * 推一次当前值, 语义对齐 Room Flow 的"订阅即拿到最新值"。
 */
export type RowChangeCallback = () => void;

export class TableObserver {
  private static channels: Map<string, RowChangeCallback[]> = new Map();

  /** 订阅一个表的变更; 返回取消订阅函数 */
  static subscribe(channel: string, callback: RowChangeCallback): () => void {
    let list: RowChangeCallback[] | undefined = TableObserver.channels.get(channel);
    if (list === undefined) {
      list = [];
      TableObserver.channels.set(channel, list);
    }
    list.push(callback);
    return (): void => {
      const current: RowChangeCallback[] | undefined = TableObserver.channels.get(channel);
      if (current === undefined) return;
      const index: number = current.indexOf(callback);
      if (index >= 0) current.splice(index, 1);
    };
  }

  /** 通知某个表的所有订阅者 */
  static notify(channel: string): void {
    const list: RowChangeCallback[] | undefined = TableObserver.channels.get(channel);
    if (list === undefined || list.length === 0) return;
    const snapshot: RowChangeCallback[] = list.slice();
    for (const callback of snapshot) {
      try {
        callback();
      } catch (e) {
        console.error(`[RdbRowHelpers] observer callback failed: ${e instanceof Error ? e.message : String(e)}`);
      }
    }
  }
}
