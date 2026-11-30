/**
 * CourseColorUtil — 课程底色单一事实来源 (三档模式)
 *
 * 移植自 Android `util/CourseColorUtil.kt` (527 行), spec §5 课程配色三档模式。
 *
 * 决策树 (所有入口 100% 同源):
 *   ① 用户自定义颜色 (color 非空且非哨兵值) → 直接返回, colorless 不覆盖手动设色
 *   ② colorless=true → 返回当前主题最浅的 surface container (neutralColor)
 *   ③ 否则 → 三档模式决定 hue:
 *        CLASSIC      → stableHue(groupId) 黄金角 137.508°
 *        FOLLOW_THEME → 持久表值 (course_colors 表), 查无回落到 stableHue
 *        CUSTOM       → 持久表值 (course_colors 表), 查无回落到 stableHue
 *
 * 三层结构 (与 Android 同构):
 *   常量层     — GOLDEN_ANGLE / SENTINEL_COLOR / S_LIGHT / S_DARK / L_LIGHT / L_DARK
 *   纯逻辑层   — stableHue / safeArcHue / resolveHueWithSpacing / hueOf / planHuesForGroups
 *   平台适配层 — pickCourseColorHex / pickCourseColorAutoHex
 *
 * 数值一致性: Kotlin Float 是 32 位单精度, 鸿蒙 number 是 double。
 * 本文件用 Math.fround 在每一步收敛到 float32, 保证与 Android 逐值一致
 * (见 /tmp/course_color_verify.mjs 的对照脚本)。
 *
 * 纯模块约束: 本文件不 import 任何 model/database/theme 模块 ——
 * 实体级封装在 model/ScheduleData.ets, 避免 model ↔ utils 循环依赖。
 */

// ═══════════════════════════════════════════════════════════════
// 第一层 · 常量
// ═══════════════════════════════════════════════════════════════

/** 黄金角 137.508°，相邻 id 色差最大化 (13 门课最少差 ~27°) */
export const GOLDEN_ANGLE: number = Math.fround(137.508);

/** 允许弧参数域总长 = 两段 120° (360° − 主题保护带 60° − 补色带 60°)，1 单位 = 1° */
const ARC_UNITS: number = 240;

/** 避让扫描步长 (度) — 2° 网格兼顾槽位密度与重算耗时 (≤120 次/课) */
const ARC_STEP_DEG: number = 2;

/** 课色最小环距保证 (重算路径) — 肉眼可辨下限 */
export const MIN_SEP_DEG: number = 10;

/** 哨兵色 "#FF6750A4"，标记「未设置颜色」，与主题默认紫完全相同 */
const SENTINEL_COLOR: string = '#FF6750A4';

/** 亮色模式饱和度 (柔和粉彩，不刺眼) */
export const S_LIGHT: number = Math.fround(0.55);

/** 暗色模式饱和度 (沉稳低饱和，可读性好) */
export const S_DARK: number = Math.fround(0.40);

/** 亮色模式亮度 */
export const L_LIGHT: number = Math.fround(0.82);

/** 暗色模式亮度 */
export const L_DARK: number = Math.fround(0.28);

/** 三档模式常量 — 与 Android AppPrefs 一致 */
export const COURSE_COLOR_MODE_CLASSIC: number = 0;
export const COURSE_COLOR_MODE_FOLLOW_THEME: number = 1;
export const COURSE_COLOR_MODE_CUSTOM: number = 2;
export const COURSE_COLOR_SEED_UNSET: number = -1;

/** 课程颜色模式 — 与 Android CourseColorMode 一致 */
export const COURSE_COLOR_MODE_GROUP: number = 0;
export const COURSE_COLOR_MODE_AUTO: number = 1;
export const COURSE_COLOR_MODE_COURSE_CUSTOM: number = 2;

// ═══════════════════════════════════════════════════════════════
// 浮点收敛 — 与 Kotlin Float (32 位单精度) 对齐
// ═══════════════════════════════════════════════════════════════

/** 收敛到 float32 — Kotlin 的每个 Float 运算结果都是 float32 */
function f32(x: number): number {
  return Math.fround(x);
}

/**
 * Java String.hashCode() — 32 位有符号环绕。
 * Math.imul 做精确的 32 位乘法 (JS 的 * 会溢出到 double 精度, 不能用)。
 */
export function javaHashCode(s: string): number {
  let hash: number = 0;
  for (let i = 0; i < s.length; i++) {
    hash = (Math.imul(hash, 31) + s.charCodeAt(i)) | 0;
  }
  return hash;
}

/** Kotlin Float `%` — fmod, 结果与左操作数同号 (JS 的 % 同为保号取余) */
function fmod(a: number, b: number): number {
  return f32(a % b);
}

/** Kotlin Float `+` */
function fadd(a: number, b: number): number {
  return f32(a + b);
}

/** Kotlin Float `*` */
function fmul(a: number, b: number): number {
  return f32(a * b);
}

/** 归一化到 [0,360) — Android 的 `((x % 360f) + 360f) % 360f` 三段式 */
function norm360(x: number): number {
  return f32(fadd(fmod(x, 360), 360) % 360);
}

// ═══════════════════════════════════════════════════════════════
// 第二层 · 纯逻辑 (无平台依赖)
// ═══════════════════════════════════════════════════════════════

/**
 * 基于课程组 ID 计算稳定色相 (0°~360°)。
 * hue 种子必须是 groupId (课程身份标识)，不能用 course.id (数据库自增主键，随导入顺序漂移)。
 *
 * Android: ((groupId.hashCode().toLong() * GOLDEN_ANGLE) % 360f + 360f) % 360f
 */
export function stableHue(groupId: string): number {
  const hash: number = javaHashCode(groupId);
  // Kotlin: hashCode().toLong() * GOLDEN_ANGLE — Long→Float 转换后再做 Float 乘法
  const product: number = fmul(f32(hash), GOLDEN_ANGLE);
  return norm360(product);
}

/** safeArcHue 的 t 种子: hashCode → [0,240) 均匀映射 (两段 120° 允许弧的参数域)。 */
function seedT(groupId: string): number {
  return (javaHashCode(groupId) & 0x7FFFFFFF) % ARC_UNITS;
}

/** t ∈ [0,240) → hue: [0,120) 落允许弧A (anchor+30..150)，[120,240) 落允许弧B (anchor+210..330)。 */
function hueFromT(anchor: number, t: number): number {
  const offset: number = t < ARC_UNITS / 2 ? f32(30 + t) : f32(210 + (t - ARC_UNITS / 2));
  return norm360(fadd(anchor, offset));
}

/**
 * 主题和谐化色相 — 安全弧公式 (spec §2.2)。
 *
 * 以 anchor (主题 primary / 用户种子色的色相) 为原点，色环挖掉两段禁区，
 * 把 [0,240) 均匀映射进剩余两允许弧：
 *   禁区1 [anchor-30°, anchor+30°]   主题保护带 — 课色不与 UI 主色混淆
 *   禁区2 [anchor+150°, anchor+210°] 补色带     — 杜绝「紫配黄」扎眼 (M3 同源规则)
 */
export function safeArcHue(anchor: number, groupId: string): number {
  return hueFromT(anchor, seedT(groupId));
}

/** 环上最短角距 (0..180)。 */
function ringDelta(a: number, b: number): number {
  const d: number = norm360(f32(a - b));
  return d > 180 ? f32(360 - d) : d;
}

/**
 * 增量避让取色 — 重算/写表路径专用 (spec §2.3 触发 1/2/3/6, §2.4 新课补色)。
 *
 * ① 以 safeArcHue 产出为起点 t0，沿弧参数 t 每次 +2 扫描整圈；
 * ② 首个与所有 taken 环距 ≥ minSep 的槽位即返回 → 已放置课永不受影响 (钉死性)；
 * ③ 弧饱和 (>~24 门) 时无解不抛异常，退化为「与 taken 最小环距最大」的槽位。
 */
export function resolveHueWithSpacing(
  anchor: number,
  groupId: string,
  taken: number[],
  minSep: number = MIN_SEP_DEG
): number {
  const t0: number = seedT(groupId);
  if (taken.length === 0) return hueFromT(anchor, t0);
  let t: number = t0;
  let bestT: number = t0;
  let bestGap: number = -1;
  for (let i = 0; i < ARC_UNITS / ARC_STEP_DEG; i++) {
    const hue: number = hueFromT(anchor, t);
    let gap: number = Number.MAX_VALUE;
    for (let k = 0; k < taken.length; k++) {
      const g: number = ringDelta(hue, taken[k]);
      if (g < gap) gap = g;
    }
    if (gap >= minSep) return hue;
    if (gap > bestGap) { bestGap = gap; bestT = t; }
    t = (t + ARC_STEP_DEG) % ARC_UNITS;
  }
  return hueFromT(anchor, bestT);
}

/**
 * ARGB Int → HSL 色相 (0..360)。无彩度 (黑白灰) 回 0 — 灰阶的 hue 是未定义噪声，
 * 归零避免 anchor 抖动。供三路径统一解析主题 primary 色相。
 *
 * Android: hueOf(argb: Int)
 */
export function hueOfArgb(argb: number): number {
  const r: number = f32((argb >> 16 & 0xFF) / 255);
  const g: number = f32((argb >> 8 & 0xFF) / 255);
  const b: number = f32((argb & 0xFF) / 255);
  const max: number = Math.max(r, g, b);
  const delta: number = f32(max - Math.min(r, g, b));
  if (delta < f32(0.0001)) return 0;
  let h: number;
  if (max === r) {
    h = fmul(60, fmod(f32(f32(g - b) / delta), 6));
  } else if (max === g) {
    h = fmul(60, fadd(f32(f32(b - r) / delta), 2));
  } else {
    h = fmul(60, fadd(f32(f32(r - g) / delta), 4));
  }
  return norm360(h);
}

/** 十六进制字符 → 数值; 非十六进制返回 -1 */
function hexDigit(c: string): number {
  const code: number = c.charCodeAt(0);
  if (code >= 48 && code <= 57) return code - 48;        // 0-9
  if (code >= 65 && code <= 70) return code - 55;        // A-F
  if (code >= 97 && code <= 102) return code - 87;       // a-f
  return -1;
}

/**
 * 十六进制颜色 (含/不含 alpha 前缀) → ARGB Int。无法解析返回 null。
 * Android: android.graphics.Color.parseColor
 */
export function parseColorInt(hex: string): number | null {
  if (!hex) return null;
  let s: string = hex.trim();
  if (s.length === 0 || s.charAt(0) !== '#') return null;
  s = s.substring(1);
  if (s.length === 6) {
    s = 'FF' + s;
  } else if (s.length !== 8) {
    return null;
  }
  let v: number = 0;
  for (let i = 0; i < s.length; i++) {
    const d: number = hexDigit(s.charAt(i));
    if (d < 0) return null;
    v = v * 16 + d;
  }
  return v | 0;   // 转有符号 32 位 (与 Kotlin Int 一致)
}

/**
 * 十六进制颜色 → HSL 色相。无法解析回 0。
 * Android: GoldenAngleColor.parseHexHue
 */
export function hueOfHex(hex: string): number {
  if (!hex) return 0;
  const argb: number | null = parseColorInt(hex);
  if (argb === null) return 0;
  return hueOfArgb(argb);
}

/**
 * 三档模式 anchor 决策 (spec §2.1) — 单一事实来源:
 *   CLASSIC      → null (不派生, 渲染走 stableHue 老路径)
 *   FOLLOW_THEME → 主题 primary 的 hue
 *   CUSTOM       → 用户种子色 hue；种子未初始化(-1) 回落主题 hue
 *
 * @param mode 三档模式值 (0/1/2)
 * @param themePrimaryArgb 主题 primary 的 ARGB Int
 * @param seedHue 用户种子色相 (-1 = 未初始化)
 * @return anchor 色相; null = CLASSIC (不派生)
 */
export function resolveAnchor(mode: number, themePrimaryArgb: number, seedHue: number): number | null {
  if (mode === COURSE_COLOR_MODE_FOLLOW_THEME) {
    return hueOfArgb(themePrimaryArgb);
  }
  if (mode === COURSE_COLOR_MODE_CUSTOM) {
    if (seedHue >= 0) return norm360(seedHue);
    return hueOfArgb(themePrimaryArgb);
  }
  return null;
}

/**
 * 增量补色规划 (spec §2.4「新课只增不改」) — 纯函数, 无 DB 依赖:
 *   gids = 待补色的**新**组 (既有组由调用方过滤, 钉死性: existing 永不移动);
 *   起点 = safeArcHue, 沿 [resolveHueWithSpacing] 避让既有 hue + 本批已产色滑位。
 * anchor=null (CLASSIC) → 空规划, 调用方零写入 — 升级默认档 course_colors 保持空表。
 * 键序 = gids 序 (调用方保证确定性, 同输入同输出)。
 */
export function planHuesForGroups(
  anchor: number | null,
  existingHues: number[],
  gids: string[]
): Map<string, number> {
  const plan: Map<string, number> = new Map<string, number>();
  if (anchor === null) return plan;
  const taken: number[] = existingHues.slice();
  for (let i = 0; i < gids.length; i++) {
    const gid: string = gids[i];
    if (plan.has(gid)) continue; // 同批同名(重复 gid) 只产一次, 防双写互撞
    const hue: number = resolveHueWithSpacing(anchor, gid, taken);
    plan.set(gid, hue);
    taken.push(hue);
  }
  return plan;
}

/**
 * 判定课程是否有用户自定义颜色: color 非空且非哨兵值。
 * Android: hasCustomColorHex(hex)
 */
export function hasCustomColorHex(hex: string): boolean {
  if (!hex) return false;
  return hex.toUpperCase() !== SENTINEL_COLOR.toUpperCase();
}

/**
 * BT.601 加权亮度 (0~1) — 纯函数，权重与人眼感光曲线一致 (绿最敏感)。
 * Android: luminance(color: Int)
 */
export function luminanceArgb(color: number): number {
  const r: number = f32((color >> 16 & 0xFF) / 255);
  const g: number = f32((color >> 8 & 0xFF) / 255);
  const b: number = f32((color & 0xFF) / 255);
  return f32(f32(fmul(W_BT601_R, r)) + fmul(W_BT601_G, g)) + fmul(W_BT601_B, b);
}

/**
 * 十六进制背景色 → BT.601 亮度 (0~1)。无法解析回 0。
 * 用于文字色亮度自适应决策 (Android: luminance + textColorOn)。
 */
export function luminanceHex(hex: string): number {
  const argb: number | null = parseColorInt(hex);
  if (argb === null) return 0;
  return luminanceArgb(argb);
}

/**
 * 按背景亮度自适应选文字色 (决策 D5-13):
 *   深色底 (luminance<0.5) → 白字
 *   浅色底 + 暗色主题        → 黑字
 *   浅色底 + 浅色主题        → onSurface
 *
 * @param bg 背景色 (ARGB Int)
 * @param isDark 当前主题是否深色
 * @param onSurface 当前主题的 onSurface (ARGB Int)
 */
export function textColorOnArgb(bg: number, isDark: boolean, onSurface: number): number {
  if (luminanceArgb(bg) < 0.5) return 0xFFFFFFFF; // Color.WHITE
  if (isDark) return 0xFF000000;                  // Color.BLACK
  return onSurface;
}

/**
 * 按背景亮度自适应选文字色 (hex 版) — Android textColorOn 的十六进制对应。
 * @param bgHex 背景色 (#RRGGBB 或 #AARRGGBB)
 * @param isDark 当前主题是否深色
 * @param onSurfaceHex 当前主题 onSurface
 */
export function textColorOnHex(bgHex: string, isDark: boolean, onSurfaceHex: string): string {
  if (luminanceHex(bgHex) < 0.5) return '#FFFFFF';
  if (isDark) return '#000000';
  return onSurfaceHex;
}

/** BT.601 权重 — Kotlin 的 0.299f / 0.587f / 0.114f 是 float32 字面量, 需显式 fround */
const W_BT601_R: number = Math.fround(0.299);
const W_BT601_G: number = Math.fround(0.587);
const W_BT601_B: number = Math.fround(0.114);

/** 单通道 0..1 → 8 位十六进制 (Android `(v*255f).toInt()` 截断) */
function channelHex(v: number): string {
  const clamped: number = v < 0 ? 0 : (v > 1 ? 1 : v);
  const n: number = Math.trunc(f32(clamped * 255));
  return n.toString(16).padStart(2, '0');
}

/**
 * HSL → 十六进制 (#RRGGBB)。
 * Android: hslToColorInt(h, s, l) 的 8 位通道部分
 * (Compose 路径 hslToColor 产出的是同样的 r/g/b 浮点值)。
 */
export function hslToHex(h: number, s: number, l: number): string {
  const c: number = fmul(f32(1 - Math.abs(f32(2 * l - 1))), s);
  const x: number = fmul(c, f32(1 - Math.abs(f32(fmod(f32(h / 60), 2)) - 1)));
  const m: number = f32(l - f32(c / 2));
  let r: number = 0;
  let g: number = 0;
  let b: number = 0;
  if (h < 60) { r = c; g = x; }
  else if (h < 120) { r = x; g = c; }
  else if (h < 180) { g = c; b = x; }
  else if (h < 240) { g = x; b = c; }
  else if (h < 300) { r = x; b = c; }
  else { r = c; b = x; }
  return `#${channelHex(fadd(r, m))}${channelHex(fadd(g, m))}${channelHex(fadd(b, m))}`;
}

/**
 * 黄金角推进色相 (issue#22 AUTO 模式) — 在色环上按 row 序号推进。
 * Android: GoldenAngleColor.forRow
 *
 * @param rowIndex 目标行在同 groupId 排序后的下标 (按 id 升序; 找不到取 0)
 * @param groupSourceColorHex 组色源行的 color 字段值
 * @param persistedBaseHue 派生档持久 hue; null = CLASSIC 老路径
 */
export function goldenAngleForRow(
  rowIndex: number,
  groupSourceColorHex: string,
  persistedBaseHue: number | null = null
): number {
  const baseHue: number = persistedBaseHue !== null
    ? persistedBaseHue
    : hueOfHex(groupSourceColorHex);
  const safeIdx: number = rowIndex < 0 ? 0 : rowIndex;
  return norm360(fadd(baseHue, fmul(safeIdx, GOLDEN_ANGLE)));
}

// ═══════════════════════════════════════════════════════════════
// 第三层 · 平台适配入口 (纯参数, 实体级封装在 model/ScheduleData.ets)
// ═══════════════════════════════════════════════════════════════

/**
 * 渲染取色入口 (整门课一色语义) — 对齐 Android pickCourseColorCompose。
 *
 * 优先级红线 (不变): 单课自定义色 > colorless > persistedHue/stableHue。
 *
 * @param groupId 课程组 ID (色相种子)
 * @param color 课程 color 字段 (ARGB Hex)
 * @param colorMode 颜色模式 (0=GROUP / 1=AUTO / 2=CUSTOM)
 * @param isDark 当前主题是否深色
 * @param neutralColor colorless 统一底色 (主题 secondaryContainer)
 * @param colorless 是否统一底色
 * @param persistedHue 派生档持久 hue (null = CLASSIC/查无 → 走 stableHue)
 */
export function pickCourseColorHex(
  groupId: string,
  color: string,
  colorMode: number,
  isDark: boolean,
  neutralColor: string,
  colorless: boolean = false,
  persistedHue: number | null = null
): string {
  if (colorMode === COURSE_COLOR_MODE_COURSE_CUSTOM) {
    const parsed: number | null = parseColorInt(color);
    return parsed !== null ? argbToRgbHex(parsed) : neutralColor;
  }
  if (hasCustomColorHex(color)) {
    const parsed: number | null = parseColorInt(color);
    if (parsed !== null) return argbToRgbHex(parsed);
  }
  if (colorless) return neutralColor;
  const hue: number = persistedHue !== null ? persistedHue : stableHue(groupId);
  return hslToHex(hue, isDark ? S_DARK : S_LIGHT, isDark ? L_DARK : L_LIGHT);
}

/**
 * 渲染取色入口 (AUTO 模式 — 同名课程多地点按行号散色)。
 * 对齐 Android pickCourseColorComposeWithGroupRows 的 AUTO 分支。
 *
 * @param rowIndex 目标行在同 groupId 排序后的下标
 * @param groupSourceColorHex 组色源行的 color 字段值
 * @param isDark 当前主题是否深色
 * @param neutralColor colorless 统一底色
 * @param colorless 是否统一底色
 * @param persistedHue 派生档持久 hue (组级基色 = 持久表值, 行偏移语义不变)
 */
export function pickCourseColorAutoHex(
  rowIndex: number,
  groupSourceColorHex: string,
  isDark: boolean,
  neutralColor: string,
  colorless: boolean = false,
  persistedHue: number | null = null
): string {
  if (colorless) return neutralColor;
  const hue: number = goldenAngleForRow(rowIndex, groupSourceColorHex, persistedHue);
  return hslToHex(hue, isDark ? S_DARK : S_LIGHT, isDark ? L_DARK : L_LIGHT);
}

/** ARGB Int → #RRGGBB (丢弃 alpha) */
export function argbToRgbHex(argb: number): string {
  const r: number = (argb >> 16) & 0xFF;
  const g: number = (argb >> 8) & 0xFF;
  const b: number = argb & 0xFF;
  return `#${r.toString(16).padStart(2, '0')}${g.toString(16).padStart(2, '0')}${b.toString(16).padStart(2, '0')}`;
}

// ═══════════════════════════════════════════════════════════════
// 持久色相快照 — Android CourseHueStore 的 ArkTS 对应
// ═══════════════════════════════════════════════════════════════

/**
 * AppStorage 键 — 持久色相快照版本号。
 * 渲染叶子用 @StorageProp 订阅它: 快照变更即重渲染 (对齐 Android 的 StateFlow 订阅)。
 */
export const STORAGE_KEY_COURSE_HUE_VERSION: string = 'sleepy_course_hue_version';

export class CourseHueStore {
  /** 进程级快照: groupId → hue */
  private static hueMap: Map<string, number> = new Map<string, number>();
  /** 快照版本号 — 每次 setHueMap/clear 自增 */
  private static version: number = 0;

  /**
   * 同步取持久 hue (CLASSIC/查无 → null)。
   * 对齐 Android CourseHueStore.hueFor(groupId)
   */
  static hueFor(groupId: string): number | null {
    const v: number | undefined = CourseHueStore.hueMap.get(groupId);
    return v === undefined ? null : v;
  }

  /** 当前快照副本 — 外观页预览用 */
  static snapshot(): Map<string, number> {
    return new Map<string, number>(CourseHueStore.hueMap);
  }

  /** 替换整份快照并广播变更 (Android CourseHueStore.refresh 的写侧入口) */
  static setHueMap(map: Map<string, number>): void {
    CourseHueStore.hueMap = new Map<string, number>(map);
    CourseHueStore.bump();
  }

  /** 清空快照 (CLASSIC 档) 并广播变更 */
  static clear(): void {
    CourseHueStore.hueMap = new Map<string, number>();
    CourseHueStore.bump();
  }

  /** 版本自增 + AppStorage 广播 — 订阅方据此重渲染 */
  private static bump(): void {
    CourseHueStore.version++;
    AppStorage.setOrCreate<number>(STORAGE_KEY_COURSE_HUE_VERSION, CourseHueStore.version);
  }
}

/**
 * 主题 primary → anchor 色相 — 写侧胶水的 anchor 解析。
 *
 * 对齐 Android `CourseColorWriteGlue.themePrimaryArgb` + `resolveAnchor`:
 *   - themeKey='custom:<id>' → CustomSchemeDeriver 派生 (走 resolveThemeScheme, 同源);
 *   - 其它 → 预设主题当前深浅的 primary。
 *
 * @param themePrimaryHex 主题 primary (hex)
 * @param mode 三档模式
 * @param seedHue 用户种子色相 (-1 = 未初始化)
 * @return anchor 色相; null = CLASSIC (不派生)
 */
export function resolveAnchorFromTheme(
  themePrimaryHex: string,
  mode: number,
  seedHue: number
): number | null {
  const argb: number | null = parseColorInt(themePrimaryHex);
  if (argb === null) return null;
  return resolveAnchor(mode, argb, seedHue);
}
