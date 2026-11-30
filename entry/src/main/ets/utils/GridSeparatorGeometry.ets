/**
 * GridSeparatorGeometry — 分隔线几何 (纯逻辑, 无 ArkUI 组件)
 *
 * 1:1 移植自 Android app/src/main/java/com/lingion/sleepy/util/GridSeparatorGeometry.kt (24 行)。
 * Kotlin object → ArkTS 顶层导出 (Span 类 + verticalSegments 函数); 函数签名与 Android 对齐。
 * Compose 课表与 Canvas 周视图小组件共用的纯几何 — 鸿蒙端由 CourseTableView 接线消费
 * (合并阶段: 替换 CourseTableView.ets:363 verticalSegs 的内联实现)。
 */

/** Span — Kotlin GridSeparatorGeometry.Span (kotlin:5) */
export class Span {
  start: number;
  end: number;
  constructor(start: number, end: number) {
    this.start = start;
    this.end = end;
  }
}

/**
 * verticalSegments — kotlin:8-23。
 * 返回 [start, end] 排除 supplied vertical gaps 后剩下的段。
 */
export function verticalSegments(start: number, end: number, excluded: Span[]): Span[] {
  if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) {
    return [];
  }

  // Kotlin sortedBy { it.start } (kotlin:13) — Array.sort 为稳定排序, 与 Kotlin sortedBy 一致
  const sorted: Span[] = excluded.slice().sort((a: Span, b: Span): number => a.start - b.start);

  const result: Span[] = [];
  let cursor: number = start;
  for (let i = 0; i < sorted.length; i++) {
    const span: Span = sorted[i];
    if (!Number.isFinite(span.start) || !Number.isFinite(span.end)) {
      continue;
    }
    // Kotlin coerceIn(start, end) (kotlin:15-16)
    const gapStart: number = Math.min(Math.max(span.start, start), end);
    const gapEnd: number = Math.min(Math.max(span.end, start), end);
    if (gapEnd <= gapStart || gapEnd <= cursor) {
      continue;
    }
    if (gapStart > cursor) {
      result.push(new Span(cursor, gapStart));
    }
    cursor = Math.max(cursor, gapEnd);
  }
  if (cursor < end) {
    result.push(new Span(cursor, end));
  }
  return result;
}
