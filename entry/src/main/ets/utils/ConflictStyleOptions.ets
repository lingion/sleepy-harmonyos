/**
 * ConflictStyleOptions — conflict card pure geometry functions.
 *
 * Source: Android ui/component/ConflictCard.kt pure-geometry truth functions.
 * HarmonyOS conflict rendering is owned by ConflictLayout / ConflictCards;
 * this module only provides rect/offset math, no UI imports.
 * ArkTS rules: no enum (const + union type), no object literals, no regex, no any.
 */

export const CONFLICT_FORM_NONE: string = 'none';
export const CONFLICT_FORM_STACK: string = 'stack';
export const CONFLICT_FORM_FOLD: string = 'fold';
export const CONFLICT_FORM_RAIL: string = 'rail';

/** Cluster form union type. Mirrors Android enum ConflictVariant. */
export type ConflictForm = 'none' | 'stack' | 'fold' | 'rail';

export const CONFLICT_MARK_SQUARE_DP: number = 16;
export const CONFLICT_MARK_HIT_PAD_DP: number = 20;
export const CONFLICT_STACK_OFFSET_DP: number = 8;

/** Placement rect, in vp. Mirrors Android ConflictRect. */
export class ConflictRect {
  x: number = 0;
  y: number = 0;
  width: number = 0;
  height: number = 0;

  constructor(x: number, y: number, width: number, height: number) {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
  }
}

/** Cluster form decision. Mirrors Android clusterForm(). */
export function clusterFormOf(style: string, firstHidden: ConflictForm | null,
  foldEligible: boolean): ConflictForm {
  if (firstHidden !== null) {
    return firstHidden;
  }
  if (style === CONFLICT_FORM_RAIL) {
    return CONFLICT_FORM_RAIL;
  }
  if (style === CONFLICT_FORM_FOLD && foldEligible) {
    return CONFLICT_FORM_FOLD;
  }
  return CONFLICT_FORM_STACK;
}

/** Badge visible when 3+ layers and something is hidden. Mirrors Android conflictShowBadge(). */
export function conflictShowBadge(layerCount: number, hiddenCount: number): boolean {
  return layerCount >= 3 && hiddenCount > 0;
}

/**
 * Vertical offset of cluster origin vs its anchor box. Mirrors Android clusterYOffset():
 * offset = (minStartRow - baseRowFrac) * rowH, must be <= 0 (upward),
 * or spanDpOf(baseRowFrac, minStartRow) when a weighted span function exists.
 */
export function clusterYOffset(rowH: number, baseRowFrac: number, minStartRow: number,
  spanDpOf: ((fromRow: number, toRow: number) => number) | null): number {
  if (spanDpOf !== null) {
    return spanDpOf(baseRowFrac, minStartRow);
  }
  return rowH * (minStartRow - baseRowFrac);
}

/**
 * Card placement rect inside a conflict cluster, fractional-row version.
 * Mirrors Android conflictCardRectFrac(): anchor is the course's own range.
 *   STACK top card shrinks by topInset anchored top-left; other cards shrink and
 *   anchor bottom-right; RAIL top card narrows by topInset on the right edge;
 *   FOLD and NONE are full size at the course's own slot span.
 * spanDpOf / contentSpanDpOf: minute-weighted span functions (null = plain rows).
 * Height uses contentSpanDpOf when present, position always uses spanDpOf.
 */
export function conflictCardRectFrac(startRowFrac: number, ownRowsFrac: number, isTop: boolean,
  form: ConflictForm, colW: number, rowH: number, gapH: number, minStartRow: number,
  topInset: number, spanDpOf: ((fromRow: number, toRow: number) => number) | null,
  contentSpanDpOf: ((fromRow: number, toRow: number) => number) | null): ConflictRect {
  const heightSpan: ((fromRow: number, toRow: number) => number) | null =
    contentSpanDpOf !== null ? contentSpanDpOf : spanDpOf;
  let ownSpan: number = rowH * ownRowsFrac;
  if (heightSpan !== null) {
    ownSpan = heightSpan(startRowFrac, startRowFrac + ownRowsFrac);
  }
  if (ownSpan < rowH * 0.3) {
    ownSpan = rowH * 0.3;
  }
  const ownH: number = ownSpan - gapH;
  let y: number = rowH * (startRowFrac - minStartRow);
  if (spanDpOf !== null) {
    y = spanDpOf(minStartRow, startRowFrac);
  }
  if (isTop && form === CONFLICT_FORM_STACK) {
    return new ConflictRect(0, y, colW - topInset, ownH - topInset);
  }
  if (isTop && form === CONFLICT_FORM_RAIL) {
    return new ConflictRect(0, y, colW - topInset, ownH);
  }
  if (!isTop && form === CONFLICT_FORM_STACK) {
    const h: number = ownH - topInset;
    return new ConflictRect(topInset, y + ownH - h, colW - topInset, h);
  }
  return new ConflictRect(0, y, colW, ownH);
}

/**
 * Hidden-course tap-target rect, fractional-row version.
 * Mirrors Android conflictMarkRectFrac(): visual square + touch pad, anchored to
 * the course's own range bottom-right. FOLD and NONE give a zero rect.
 */
export function conflictMarkRectFrac(startRowFrac: number, ownRowsFrac: number,
  form: ConflictForm, colW: number, rowH: number, gapH: number, minStartRow: number,
  spanDpOf: ((fromRow: number, toRow: number) => number) | null,
  contentSpanDpOf: ((fromRow: number, toRow: number) => number) | null): ConflictRect {
  const heightSpan: ((fromRow: number, toRow: number) => number) | null =
    contentSpanDpOf !== null ? contentSpanDpOf : spanDpOf;
  let ownSpan: number = rowH * ownRowsFrac;
  if (heightSpan !== null) {
    ownSpan = heightSpan(startRowFrac, startRowFrac + ownRowsFrac);
  }
  const minSpan: number = rowH * 0.3 - gapH;
  const ownH: number = Math.max(ownSpan - gapH, minSpan);
  let y: number = rowH * (startRowFrac - minStartRow);
  if (spanDpOf !== null) {
    y = spanDpOf(minStartRow, startRowFrac);
  }
  if (form === CONFLICT_FORM_STACK || form === CONFLICT_FORM_RAIL) {
    const side: number = Math.min(Math.min(CONFLICT_MARK_SQUARE_DP + CONFLICT_MARK_HIT_PAD_DP, colW), ownH);
    return new ConflictRect(colW - side, y + ownH - side, side, side);
  }
  return new ConflictRect(0, 0, 0, 0);
}
