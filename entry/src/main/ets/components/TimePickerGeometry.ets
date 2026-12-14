/**
 * TimePickerGeometry — Material TimePicker 表盘纯数学 (无 UI, 可被契约测试真跑)
 *
 * 真源 = material3 1.5.0-rc01 字节码 (javap -p -c /tmp/parity/tpfull,
 * 快照 /tmp/parity/tpkt.txt / analog-full2.txt / rotateto2.txt / circular.txt /
 * cdn-fresh.txt / motionscheme-exp.txt), 逐条行号见各函数注释。
 * 角度单位弧度; 坐标单位 vp (对应 Android dp); 表盘 12 点方向 = -π/2。
 *
 * 浮点常量按字节码 float 字面量原样保留 (0.5235988f / 0.10471976f /
 * 1.5707964f / 6.2831855f), toHour/toMinute 的半档偏移用 double π/2
 * (1.5707963267948966d, analog-full2.txt:783/:804), 与 Kotlin 完全一致。
 */

// ── Tokens (TimePickerTokens, tpkt.txt:16085-16290 / :17914 / :17933) ──
export const TP_CLOCK_DIAL_SIZE: number = 256;
export const TP_SELECTOR_CENTER: number = 8;
export const TP_SELECTOR_HANDLE: number = 48;
export const TP_TRACK_WIDTH: number = 2;
export const TP_TIME_SELECTOR_W: number = 96;
export const TP_TIME_SELECTOR_H: number = 80;
export const TP_TIME_SELECTOR_CORNER: number = 8;
export const TP_SEPARATOR_W: number = 24;
/** shapes=null 恒取 normal 档 (orVibrant, tpkt:16312); vertical Spacer 36 / face 底 24 */
export const TP_DISPLAY_FACE_SPACER: number = 36;
export const TP_FACE_BOTTOM_SPACER: number = 24;
export const TP_OUTER_RATIO: number = 101 / 256;
export const TP_INNER_RATIO: number = 69 / 256;
export const TP_MAX_DISTANCE: number = 74;
/** ClockFaceSizeModifier 三档 (javap ClockFaceSizeModifier.measure) */
export const TP_MAX_HEIGHT: number = 384;
export const TP_MID_HEIGHT: number = 330;
export const TP_MID_SIZE: number = 238;
export const TP_MIN_SIZE: number = 200;

// ── 角度常量 (float 字面量原值) ──
export const TP_HOUR_STEP: number = 0.5235988;
export const TP_MINUTE_STEP: number = 0.10471976;
export const TP_HALF_PI_F: number = 1.5707964;
export const TP_TWO_PI_F: number = 6.2831855;
const TWO_PI_D: number = 6.283185307179586;
const PI_F: number = 3.1415927;
const HALF_PI_D: number = 1.5707963267948966;

// ── 弹簧真值 (motionscheme-exp.txt:83-110 static{}) ──
// defaultSpatialSpec = spring(dampingRatio 0.8, stiffness 380)
// defaultEffectsSpec = spring(dampingRatio 1.0, stiffness 1600)
// ArkUI interpolating-spring(velocity, mass, stiffness, damping):
// damping = dampingRatio × 2 × sqrt(stiffness × mass), mass=1。
export const TP_SPATIAL_STIFFNESS: number = 380;
export const TP_SPATIAL_DAMPING: number = 0.8 * 2 * Math.sqrt(380);
export const TP_EFFECTS_STIFFNESS: number = 1600;
export const TP_EFFECTS_DAMPING: number = 1.0 * 2 * Math.sqrt(1600);

/** 选择档: 0=Hour, 1=Minute (TimePickerSelectionMode) */
export const TP_SELECTION_HOUR: number = 0;
export const TP_SELECTION_MINUTE: number = 1;

/** Hours = [12,1,2..11] (tpkt static{} :21233-21396) */
export function tpHours(): number[] {
  const out: number[] = [12];
  for (let i = 1; i < 12; i++) {
    out.push(i);
  }
  return out;
}

/** Minutes = [0,5,10..55] */
export function tpMinutes(): number[] {
  const out: number[] = [];
  for (let i = 0; i < 12; i++) {
    out.push(i * 5);
  }
  return out;
}

/** ExtraHours = Hours.map { it % 12 + 12 } = [12,13..23] (tpkt:21380 irem 12; iadd 12) */
export function tpExtraHours(): number[] {
  const hours = tpHours();
  const out: number[] = [];
  for (let i = 0; i < hours.length; i++) {
    out.push(hours[i] % 12 + 12);
  }
  return out;
}

/** 外圈显示值: (is24hour || selection!=Hour) ? list[i] : list[i]%12 (tpkt:20136-20155) */
export function tpOuterLabel(value: number, is24Hour: boolean, selection: number): number {
  return (is24Hour || selection !== TP_SELECTION_HOUR) ? value : value % 12;
}

/** normalize (analog-full2.txt:764-786): double 取模, 负数加 2π */
export function tpNormalize(a: number): number {
  let d = a % TWO_PI_D;
  if (d < 0) {
    d += TWO_PI_D;
  }
  return d;
}

/** hourAngle = 0.5235988f*(hour%12) - π/2 (analog onRemembered/setHourInput) */
export function tpHourAngle(hour: number): number {
  return TP_HOUR_STEP * (hour % 12) - TP_HALF_PI_F;
}

/** minuteAngle = 0.10471976f*minute - π/2 */
export function tpMinuteAngle(minute: number): number {
  return TP_MINUTE_STEP * minute - TP_HALF_PI_F;
}

/** toHour (analog-full2.txt:783): ((a + (0.2617994f + π/2d)) / 0.5235988f).toInt() % 12 */
export function tpToHour(a: number): number {
  return Math.trunc((a + (0.2617994 + HALF_PI_D)) / TP_HOUR_STEP) % 12;
}

/** toMinute (analog-full2.txt:804): ((a + (0.05235988f + π/2d)) / 0.10471976f).toInt() % 60 */
export function tpToMinute(a: number): number {
  return Math.trunc((a + (0.05235988 + HALF_PI_D)) / TP_MINUTE_STEP) % 60;
}

/** offsetAngle (analog-full2.txt:825): a + π/2f, 负数加 2πf */
export function tpOffsetAngle(a: number): number {
  const v = a + TP_HALF_PI_F;
  return v < 0 ? v + TP_TWO_PI_F : v;
}

/**
 * endValueForAnimation (analog-full2.txt:431-465 逐条):
 * d = anim.value - target; while(d>π) d-=2π; while(d<=-π) d+=2π;
 * return anim.value - d  (最短路径展开, 保持连续角不跳变)。
 */
export function tpEndValueForAnimation(current: number, target: number): number {
  let d = current - target;
  while (d > PI_F) {
    d -= TP_TWO_PI_F;
  }
  while (d <= -PI_F) {
    d += TP_TWO_PI_F;
  }
  return current - d;
}

/** atan (tpkt:15972-16010): atan2(dy,dx) - π/2f, 负数加 2πf */
export function tpAtan(dy: number, dx: number): number {
  const a = Math.atan2(dy, dx) - TP_HALF_PI_F;
  return a < 0 ? a + TP_TWO_PI_F : a;
}

/** dist (tpkt:15972 区): hypot(cx-x, cy-y) */
export function tpDist(x: number, y: number, cx: number, cy: number): number {
  return Math.hypot(cx - x, cy - y);
}

/** Math.rint 等价 (四舍六入五取偶), Kotlin 侧走 java.lang.Math.rint */
function rint(v: number): number {
  const floor = Math.floor(v);
  const diff = v - floor;
  if (diff > 0.5) {
    return floor + 1;
  }
  if (diff < 0.5) {
    return floor;
  }
  return floor % 2 === 0 ? floor : floor + 1;
}

/** onTap 吸附 (tpkt:3140-3320): Minute 5 分钟档 / Hour 30° 档 */
export function tpSnapAngle(a: number, selection: number): number {
  if (selection === TP_SELECTION_MINUTE) {
    return rint(a / TP_MINUTE_STEP / 5) * 5 * TP_MINUTE_STEP;
  }
  return rint(a / TP_HOUR_STEP) * TP_HOUR_STEP;
}

/**
 * moveSelector 的 ±12 判定 (tpkt:3040-3140, 仅 Hour && is24hour):
 * isPm → hour - (d>=maxDist ? 12 : 0); !isPm → hour + (d<maxDist ? 12 : 0)
 */
export function tpMoveSelectorHour(hour: number, d: number, maxDist: number): number {
  const isPm = hour >= 12;
  if (isPm) {
    return hour - (d >= maxDist ? 12 : 0);
  }
  return hour + (d < maxDist ? 12 : 0);
}

/**
 * CircularLayout 摆放 (circular.txt lambda$4 :73-170):
 * radius = size*ratio; angleStep = 2πf/n;
 * x = round(radius*cos(step*i - π/2) + floor(size/2) - floor(w/2))
 * y = round(radius*sin(step*i - π/2) + floor(size/2) - floor(h/2))
 * (maxWidth/2 与 placeable.width/2 均为 int 除法 → floor)
 * 返回左上角坐标。
 */
export function tpCircularLayoutPos(i: number, n: number, size: number, ratio: number,
  childW: number, childH: number): number[] {
  const radius = size * ratio;
  const step = TP_TWO_PI_F / n;
  const half = Math.floor(size / 2);
  const x = Math.round(radius * Math.cos(step * i - HALF_PI_D) + half - Math.floor(childW / 2));
  const y = Math.round(radius * Math.sin(step * i - HALF_PI_D) + half - Math.floor(childH / 2));
  return [x, y];
}

/** selectorHandleRadius = toPx(48)/2 × roundToPx(d)/roundToPx(256) → vp: 24×d/256 */
export function tpSelectorHandleRadius(diameter: number): number {
  return (TP_SELECTOR_HANDLE / 2) * (diameter / TP_CLOCK_DIAL_SIZE);
}

/** getMaxDist (cdn-fresh.txt:112-149) = toPx(74) × roundToPx(d)/roundToPx(256) */
export function tpMaxDistOf(diameter: number): number {
  return TP_MAX_DISTANCE * (diameter / TP_CLOCK_DIAL_SIZE);
}

/**
 * getSelectorPos (tpkt:3333-3560):
 * radius = (is24hour && isPm && selection==Hour ? 69/256 : 101/256) × d;
 * r = max(radius - handleRadius, 0) + handleRadius;
 * pos = (r·cos(angle) + d/2, r·sin(angle) + d/2)
 */
export function tpSelectorPos(angle: number, diameter: number, is24Hour: boolean,
  hour: number, selection: number): number[] {
  const handleRadius = tpSelectorHandleRadius(diameter);
  const isPm = hour >= 12;
  const ratio = (is24Hour && isPm && selection === TP_SELECTION_HOUR) ? TP_INNER_RATIO : TP_OUTER_RATIO;
  const radius = ratio * diameter;
  const r = Math.max(radius - handleRadius, 0) + handleRadius;
  return [r * Math.cos(angle) + diameter / 2, r * Math.sin(angle) + diameter / 2];
}

/** ClockFaceSizeModifier.measure: maxHeight>=384→256; >=330→238; else 200 */
export function tpFaceSizeForHeight(maxHeightDp: number): number {
  if (maxHeightDp >= TP_MAX_HEIGHT) {
    return TP_CLOCK_DIAL_SIZE;
  }
  if (maxHeightDp >= TP_MID_HEIGHT) {
    return TP_MID_SIZE;
  }
  return TP_MIN_SIZE;
}

/** getHourForDisplay (tpkt:3009-3040): 24h→hour%24; 12h→0点显12, pm减12 */
export function tpHourForDisplay(hour: number, is24Hour: boolean): number {
  if (is24Hour) {
    return hour % 24;
  }
  if (hour % 12 === 0) {
    return 12;
  }
  return hour >= 12 ? hour - 12 : hour;
}

/** toLocalString (callocale.txt:5-23): NumberFormat min 2 位整数; zh/en/es/ja 均 ASCII → pad2 等价 */
export function tpPad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** Kotlin String.toIntOrNull(): 仅可选符号+十进制数字, 超 Int32 范围返回 null */
export function kotlinToIntOrNull(s: string): number | null {
  if (!/^[+-]?\d+$/.test(s)) {
    return null;
  }
  const v = Number(s);
  if (!Number.isFinite(v) || v > 2147483647 || v < -2147483648) {
    return null;
  }
  return v;
}

/**
 * TimePickerField 初值 (DateTimePickers.kt:536-538):
 * initialHour = value.substringBefore(":").toIntOrNull() ?: 8
 */
export function tpFieldInitialHour(value: string): number {
  const idx = value.indexOf(':');
  const head = idx >= 0 ? value.substring(0, idx) : value;
  const v = kotlinToIntOrNull(head);
  return v === null ? 8 : v;
}

/**
 * initialMinute = value.substringAfter(":").toIntOrNull() ?: 0
 * Kotlin substringAfter 无分隔符时返回原串 (不是空串)。
 */
export function tpFieldInitialMinute(value: string): number {
  const idx = value.indexOf(':');
  const tail = idx >= 0 ? value.substring(idx + 1) : value;
  const v = kotlinToIntOrNull(tail);
  return v === null ? 0 : v;
}
