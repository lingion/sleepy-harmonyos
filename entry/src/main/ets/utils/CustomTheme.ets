/**
 * CustomTheme — 自定义主题模型 / 存储 / 派生引擎
 * 完整翻译 Android 三处:
 *   - data/CustomThemeStore.kt       (CustomTheme + CustomThemeCore + Store 门面)
 *   - ui/theme/CustomSchemeDeriver.kt (色相旋转模板法派生引擎)
 *   - CustomThemeEditorScreen.kt 的取色器辅助 (HSV/hex 互转)
 *
 * 存储(preferences, 与 Android SharedPreferences 对齐):
 *   文件 'custom_themes' / key 'custom_themes' / 值 = JSON 数组
 *   形状: [{"id","name","primary","secondary","tertiary","surfaceHue","surfaceChroma","createdAt"}]
 *
 * 派生模板: 引用 theme/DefaultScheme.ets 的 LightScheme/DarkScheme 原值
 *   (Android Theme.kt 顶部同一份; 该文件是全库唯一真源)。
 */
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { WakeUpColorScheme } from '../theme/ColorScheme';
import { LightScheme, DarkScheme } from '../theme/DefaultScheme';
import { persistPrefs, PrefsMirror } from './PrefsMirror';

// ═══════════════════════════════════════════════════════════════
//  模型
// ═══════════════════════════════════════════════════════════════

/** 用户在编辑器里配出的主题 — 只存 4 个"源角色"种子,整套 scheme 由派生引擎算出 */
export interface CustomTheme {
  /** 唯一键(upsert/delete 都靠它) */
  id: string;
  /** 主题名称 */
  name: string;
  /** 主交互色种子,"#RRGGBB" */
  primary: string;
  /** 次级强调种子,"#RRGGBB" */
  secondary: string;
  /** 第三强调种子,"#RRGGBB" */
  tertiary: string;
  /** 表面中性色色相倾向 0.0-360.0 */
  surfaceHue: number;
  /** 表面中性色饱和度倾向,推荐 4-12 */
  surfaceChroma: number;
  /** 创建时间(epoch 秒) */
  createdAt: number;
}

/** JSON 行形状 — 解析时逐字段容错 */
interface CustomThemeJsonRow {
  id?: string;
  name?: string;
  primary?: string;
  secondary?: string;
  tertiary?: string;
  surfaceHue?: number;
  surfaceChroma?: number;
  createdAt?: number;
}

// ═══════════════════════════════════════════════════════════════
//  常量
// ═══════════════════════════════════════════════════════════════

/** 自定义主题 KEY 前缀 — AppPrefs.KEY_THEME 存 "custom:<uuid>" */
export const CUSTOM_KEY_PREFIX: string = 'custom:';
/** preferences 文件名(Android SharedPreferences 文件名) */
export const CUSTOM_PREFS_FILE: string = 'custom_themes';
/** preferences key(Android CustomThemeCore.KEY_THEMES) */
export const CUSTOM_PREFS_KEY: string = 'custom_themes';
/** 缺省表面色相 — 与默认淡紫模板的紫相一致 */
export const DEFAULT_SURFACE_HUE: number = 265.0;
/** 缺省表面饱和度 — 低 chroma 推荐区间(4-12)中值 */
export const DEFAULT_SURFACE_CHROMA: number = 8.0;
/** 表面 chroma 限幅上限 — 超过后表面不再"中性" */
export const SURFACE_CHROMA_MAX: number = 48.0;

// ═══════════════════════════════════════════════════════════════
//  纯数学 — HSV / hex 互转(与 Android CustomSchemeDeriver 同算法)
// ═══════════════════════════════════════════════════════════════

/** 色相归一化到 [0, 360):负值/超 360 一律收敛 */
export function normalizeHue(h: number): number {
  if (!isFinite(h)) return 0;
  const m: number = h % 360;
  return m < 0 ? m + 360 : m;
}

/** RGB(0-1)→HSV,返回 [h 0-360, s 0-1, v 0-1];无色相(s≈0)时 h=0 */
export function rgbToHsv(r: number, g: number, b: number): number[] {
  const max: number = Math.min(Math.max(r, g, b), 1);
  const min: number = Math.min(Math.max(Math.min(r, g, b), 0), 1);
  const d: number = max - min;
  const s: number = max <= 0 ? 0 : d / max;
  if (d < 1e-6) return [0, s, max];
  let h: number = 0;
  if (max === r) {
    h = 60 * (((g - b) / d) % 6);
  } else if (max === g) {
    h = 60 * ((b - r) / d + 2);
  } else {
    h = 60 * ((r - g) / d + 4);
  }
  if (h < 0) h += 360;
  return [h, Math.min(Math.max(s, 0), 1), Math.min(Math.max(max, 0), 1)];
}

/** HSV→RGB(0-1),返回 [r, g, b];越界输入收敛后计算 */
export function hsvToRgb(h: number, s: number, v: number): number[] {
  const hh: number = normalizeHue(h);
  const ss: number = Math.min(Math.max(s, 0), 1);
  const vv: number = Math.min(Math.max(v, 0), 1);
  const c: number = vv * ss;
  const x: number = c * (1 - Math.abs((hh / 60) % 2 - 1));
  const m: number = vv - c;
  let r1: number = 0;
  let g1: number = 0;
  let b1: number = 0;
  if (hh < 60) {
    r1 = c; g1 = x;
  } else if (hh < 120) {
    r1 = x; g1 = c;
  } else if (hh < 180) {
    g1 = c; b1 = x;
  } else if (hh < 240) {
    g1 = x; b1 = c;
  } else if (hh < 300) {
    r1 = x; b1 = c;
  } else {
    r1 = c; b1 = x;
  }
  return [r1 + m, g1 + m, b1 + m];
}

/** HSV → "#RRGGBB"(6 位,大写) */
export function hsvToHex(h: number, s: number, v: number): string {
  const rgb: number[] = hsvToRgb(h, s, v);
  return `#${channelToHex(rgb[0])}${channelToHex(rgb[1])}${channelToHex(rgb[2])}`;
}

/** HSV → "#AARRGGBB"(8 位,大写)— 取色器预览文案用 */
export function hsvToArgbHex(h: number, s: number, v: number): string {
  return `#FF${hsvToHex(h, s, v).substring(1)}`;
}

function channelToHex(channel: number): string {
  const v: number = Math.round(Math.min(Math.max(channel, 0), 1) * 255);
  return v.toString(16).padStart(2, '0').toUpperCase();
}

/** "#RRGGBB" / "#AARRGGBB" → [r, g, b](0-1);解析失败返回 null */
export function parseHexColor(hex: string): number[] | null {
  const s: string = hex.trim();
  if (s.length !== 7 && s.length !== 9) return null;
  if (!s.startsWith('#')) return null;
  const body: string = s.substring(1);
  const offset: number = body.length === 6 ? 0 : 2;
  const r: number = hexChannel(body, offset);
  const g: number = hexChannel(body, offset + 2);
  const b: number = hexChannel(body, offset + 4);
  return [r / 255, g / 255, b / 255];
}

/** hex 字符串第 i 个字节(0-255);非法回退 0 */
function hexChannel(body: string, index: number): number {
  if (body.length < index + 2) return 0;
  const value: number = parseInt(body.substring(index, index + 2), 16);
  return isNaN(value) ? 0 : value;
}

/** hex → HSV;解析失败回退默认淡紫主色(与 Android ColorPickerDialog 一致) */
export function hexToHsv(hex: string): number[] {
  const rgb: number[] | null = parseHexColor(hex);
  if (!rgb) return rgbToHsv(0x67 / 255, 0x50 / 255, 0xA4 / 255);
  return rgbToHsv(rgb[0], rgb[1], rgb[2]);
}

/** hex 是否是合法颜色串(7 位 "#RRGGBB" 或 9 位 "#AARRGGBB") */
export function isValidHex(hex: string): boolean {
  const s: string = hex.trim();
  if (s.length !== 7 && s.length !== 9) return false;
  if (!s.startsWith('#')) return false;
  const body: string = s.substring(1);
  for (let i = 0; i < body.length; i++) {
    const c: string = body.charAt(i);
    const digit: boolean = c >= '0' && c <= '9';
    const lower: boolean = c >= 'a' && c <= 'f';
    const upper: boolean = c >= 'A' && c <= 'F';
    if (!digit && !lower && !upper) return false;
  }
  return true;
}

/** 色块用色:非法 hex 回退到 fallback(Android RoleRow 的 runCatching 同语义) */
export function safeColor(hex: string, fallback: string): string {
  return isValidHex(hex) ? hex.trim().toUpperCase() : fallback;
}

/** 表面倾向的预览 hex(编辑器里展示用)— 用当前页面浅色端 V 反推 */
export function surfacePreviewHex(hue: number, chroma: number): string {
  const c: number = Math.min(Math.max(chroma, 0), SURFACE_CHROMA_MAX) / 100;
  return hsvToHex(hue, c, 0.92);
}

// ═══════════════════════════════════════════════════════════════
//  派生引擎 — 种子色 → 整套 WakeUpColorScheme
// ═══════════════════════════════════════════════════════════════

/**
 * 自定义主题派生引擎 — 色相旋转模板法(与 Android CustomSchemeDeriver 同算法)。
 *  1. 有色相角色:保留模板角色的 S/V 结构,替换色相(模板决定"多深多灰",种子决定"往哪走")
 *  2. 表面族:用 surfaceHue + surfaceChroma(低 chroma 中性色),明度 V 照抄模板
 *  3. error 族 / scrim 是语义色,照抄模板不派生
 *  4. on* 文字色按底色亮度自适应(暗底白字,亮底黑字)
 */
export function deriveCustomScheme(theme: CustomTheme, isDark: boolean): WakeUpColorScheme {
  const template: WakeUpColorScheme = isDark ? DarkScheme : LightScheme;
  const primaryHue: number = hueOfSeed(theme.primary, template.primary);
  const secondaryHue: number = hueOfSeed(theme.secondary, template.secondary);
  const tertiaryHue: number = hueOfSeed(theme.tertiary, template.tertiary);
  const surfaceHue: number = normalizeHue(theme.surfaceHue);
  const surfaceChroma: number = Math.min(Math.max(theme.surfaceChroma, 0), SURFACE_CHROMA_MAX) / 100;

  // 主色系会直接当文字用; 弹层底色是其中对比最弱的一档, 按它校正即可覆盖页面底色
  const textBase: string = deriveSurface(template.surfaceContainerHigh, surfaceHue, surfaceChroma);
  const derivedPrimary: string = ensureContrast(deriveChromatic(template.primary, primaryHue), textBase, isDark);
  const derivedSecondary: string = ensureContrast(deriveChromatic(template.secondary, secondaryHue), textBase, isDark);
  const derivedTertiary: string = ensureContrast(deriveChromatic(template.tertiary, tertiaryHue), textBase, isDark);

  return {
    primary: derivedPrimary,
    onPrimary: adaptOn(derivedPrimary),
    primaryContainer: deriveChromatic(template.primaryContainer, primaryHue),
    onPrimaryContainer: deriveChromatic(template.onPrimaryContainer, primaryHue),

    secondary: derivedSecondary,
    onSecondary: adaptOn(derivedSecondary),
    secondaryContainer: deriveChromatic(template.secondaryContainer, secondaryHue),
    onSecondaryContainer: deriveChromatic(template.onSecondaryContainer, secondaryHue),

    tertiary: derivedTertiary,
    onTertiary: adaptOn(derivedTertiary),
    tertiaryContainer: deriveChromatic(template.tertiaryContainer, tertiaryHue),
    onTertiaryContainer: deriveChromatic(template.onTertiaryContainer, tertiaryHue),

    background: deriveSurface(template.background, surfaceHue, surfaceChroma),
    onBackground: deriveSurface(template.onBackground, surfaceHue, surfaceChroma),
    surface: deriveSurface(template.surface, surfaceHue, surfaceChroma),
    onSurface: deriveSurface(template.onSurface, surfaceHue, surfaceChroma),
    surfaceVariant: deriveSurface(template.surfaceVariant, surfaceHue, surfaceChroma),
    onSurfaceVariant: deriveSurface(template.onSurfaceVariant, surfaceHue, surfaceChroma),
    surfaceContainerLowest: deriveSurface(template.surfaceContainerLowest, surfaceHue, surfaceChroma),
    surfaceContainerLow: deriveSurface(template.surfaceContainerLow, surfaceHue, surfaceChroma),
    surfaceContainer: deriveSurface(template.surfaceContainer, surfaceHue, surfaceChroma),
    surfaceContainerHigh: deriveSurface(template.surfaceContainerHigh, surfaceHue, surfaceChroma),
    surfaceContainerHighest: deriveSurface(template.surfaceContainerHighest, surfaceHue, surfaceChroma),

    outline: deriveSurface(template.outline, surfaceHue, surfaceChroma),
    outlineVariant: deriveSurface(template.outlineVariant, surfaceHue, surfaceChroma),
    scrim: template.scrim,

    error: template.error,
    onError: template.onError,
    errorContainer: template.errorContainer,
    onErrorContainer: template.onErrorContainer,
  };
}

/** 有色相角色派生:保留模板角色的 S/V 结构,替换色相;模板近中性时照抄模板 */
function deriveChromatic(templateColor: string, seedHue: number): string {
  const rgb: number[] | null = parseHexColor(templateColor);
  if (!rgb) return templateColor;
  const hsv: number[] = rgbToHsv(rgb[0], rgb[1], rgb[2]);
  if (hsv[1] < 0.02) return templateColor;
  return hsvToArgbHex(seedHue, hsv[1], hsv[2]);
}

/** 表面族派生:模板明度 V + surfaceHue/surfaceChroma 低饱和中性 */
function deriveSurface(templateColor: string, surfaceHue: number, surfaceChroma: number): string {
  const rgb: number[] | null = parseHexColor(templateColor);
  if (!rgb) return templateColor;
  const hsv: number[] = rgbToHsv(rgb[0], rgb[1], rgb[2]);
  return hsvToArgbHex(surfaceHue, surfaceChroma, hsv[2]);
}

/** 正文文字要求的最低对比度 */
const TEXT_CONTRAST_MIN: number = 4.5;

/** 对比度不足时保持色相, 浅色下压暗, 深色下提亮 (明度到顶后再降饱和度) */
function ensureContrast(color: string, base: string, isDark: boolean): string {
  const rgb: number[] | null = parseHexColor(color);
  if (!rgb) return color;
  const hsv: number[] = rgbToHsv(rgb[0], rgb[1], rgb[2]);
  let s: number = hsv[1];
  let v: number = hsv[2];
  let result: string = color;
  while (contrastRatio(result, base) < TEXT_CONTRAST_MIN) {
    if (!isDark && v > 0) {
      v = Math.max(v - 0.01, 0);
    } else if (isDark && v < 1) {
      v = Math.min(v + 0.01, 1);
    } else if (isDark && s > 0) {
      s = Math.max(s - 0.01, 0);
    } else {
      break;
    }
    result = hsvToArgbHex(hsv[0], s, v);
  }
  return result;
}

/** WCAG 相对亮度 */
function relativeLuminance(color: string): number {
  const rgb: number[] | null = parseHexColor(color);
  if (!rgb) return 0;
  return 0.2126 * linearChannel(rgb[0]) + 0.7152 * linearChannel(rgb[1]) + 0.0722 * linearChannel(rgb[2]);
}

function linearChannel(c: number): number {
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function contrastRatio(a: string, b: string): number {
  const la: number = relativeLuminance(a);
  const lb: number = relativeLuminance(b);
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

/** on* 文字色在黑白中取对比度高的一个 */
function adaptOn(derivedBase: string): string {
  return contrastRatio(derivedBase, '#FFFFFFFF') >= contrastRatio(derivedBase, '#FF000000')
    ? '#FFFFFFFF' : '#FF000000';
}

/** 解析种子 hex 的色相;解析失败/无色相 → 模板同角色色相兜底 */
function hueOfSeed(hex: string, fallback: string): number {
  const rgb: number[] | null = parseHexColor(hex);
  if (!rgb) return hueOrFallback(fallback);
  const hsv: number[] = rgbToHsv(rgb[0], rgb[1], rgb[2]);
  if (hsv[1] < 1e-4) return hueOrFallback(fallback);
  return hsv[0];
}

function hueOrFallback(color: string): number {
  const rgb: number[] | null = parseHexColor(color);
  if (!rgb) return 0;
  const hsv: number[] = rgbToHsv(rgb[0], rgb[1], rgb[2]);
  return hsv[1] < 0.02 ? 0 : hsv[0];
}

// ═══════════════════════════════════════════════════════════════
//  存储 — preferences JSON 数组(与 Android CustomThemeStore 对齐)
// ═══════════════════════════════════════════════════════════════

function getCustomPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: CUSTOM_PREFS_FILE });
  } catch (e) {
    console.error('CustomTheme: getPreferencesSync failed', e);
    return undefined;
  }
}

/** 读全部自定义主题;整文档损坏 → 空列表 */
export function loadCustomThemes(context: Context): CustomTheme[] {
  try {
    const prefs: preferences.Preferences | undefined = getCustomPrefs(context);
    let raw: string = '[]';
    if (prefs) {
      raw = (prefs.getSync(CUSTOM_PREFS_KEY, '[]') as string) || '[]';
    }
    raw = PrefsMirror.resolve<string>(CUSTOM_PREFS_FILE, CUSTOM_PREFS_KEY, raw, '[]');
    return parseCustomThemes(raw);
  } catch (e) {
    console.error('CustomTheme: load failed', e);
    const mirrored: preferences.ValueType | undefined = PrefsMirror.get(CUSTOM_PREFS_FILE, CUSTOM_PREFS_KEY);
    return typeof mirrored === 'string' ? parseCustomThemes(mirrored) : [];
  }
}

/** 按 id 取一个主题;读不到返回 null */
export function getCustomThemeById(context: Context, id: string): CustomTheme | null {
  const themes: CustomTheme[] = loadCustomThemes(context);
  for (const theme of themes) {
    if (theme.id === id) return theme;
  }
  return null;
}

/** upsert by id — 编辑既有主题复用同入口 */
export function saveCustomTheme(context: Context, theme: CustomTheme): void {
  try {
    const themes: CustomTheme[] = loadCustomThemes(context);
    const index: number = themes.findIndex((t: CustomTheme): boolean => t.id === theme.id);
    if (index >= 0) {
      themes[index] = theme;
    } else {
      themes.push(theme);
    }
    writeCustomThemes(context, themes);
  } catch (e) {
    console.error('CustomTheme: save failed', e);
  }
}

/** 删除指定 id;返回是否真的删了 */
export function deleteCustomTheme(context: Context, id: string): boolean {
  try {
    const themes: CustomTheme[] = loadCustomThemes(context);
    const kept: CustomTheme[] = themes.filter((t: CustomTheme): boolean => t.id !== id);
    if (kept.length === themes.length) return false;
    writeCustomThemes(context, kept);
    return true;
  } catch (e) {
    console.error('CustomTheme: delete failed', e);
    return false;
  }
}

function writeCustomThemes(context: Context, themes: CustomTheme[]): void {
  PrefsMirror.set(CUSTOM_PREFS_FILE, CUSTOM_PREFS_KEY, serializeCustomThemes(themes));
  const prefs: preferences.Preferences | undefined = getCustomPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(CUSTOM_PREFS_KEY, serializeCustomThemes(themes));
    persistPrefs(prefs, 'CustomTheme');
  } catch (e) {
    console.error('CustomTheme: native write failed (mirror kept)', e);
  }
}

/** 序列化成 JSON 数组(字段名与 Android 完全一致) */
export function serializeCustomThemes(themes: CustomTheme[]): string {
  const rows: CustomThemeJsonRow[] = [];
  for (const theme of themes) {
    rows.push({
      id: theme.id,
      name: theme.name,
      primary: theme.primary,
      secondary: theme.secondary,
      tertiary: theme.tertiary,
      surfaceHue: theme.surfaceHue,
      surfaceChroma: theme.surfaceChroma,
      createdAt: theme.createdAt
    });
  }
  return JSON.stringify(rows);
}

/**
 * 解析 JSON 数组 — 容错语义对齐 Android CustomThemeCore.parse:
 * 整文档损坏 → 空列表;坏行(缺 id)跳过、好行保留;缺可选数值字段落默认值。
 */
export function parseCustomThemes(json: string): CustomTheme[] {
  const out: CustomTheme[] = [];
  try {
    const parsed: CustomThemeJsonRow[] = JSON.parse(json) as CustomThemeJsonRow[];
    if (!Array.isArray(parsed)) return out;
    for (const row of parsed) {
      if (!row) continue;
      const id: string = typeof row.id === 'string' ? row.id : '';
      if (id.trim().length === 0) continue;
      out.push({
        id: id,
        name: typeof row.name === 'string' ? row.name : '',
        primary: typeof row.primary === 'string' ? row.primary : '#6750A4',
        secondary: typeof row.secondary === 'string' ? row.secondary : '#625B71',
        tertiary: typeof row.tertiary === 'string' ? row.tertiary : '#7D5260',
        surfaceHue: typeof row.surfaceHue === 'number' ? row.surfaceHue : DEFAULT_SURFACE_HUE,
        surfaceChroma: typeof row.surfaceChroma === 'number' ? row.surfaceChroma : DEFAULT_SURFACE_CHROMA,
        createdAt: typeof row.createdAt === 'number' ? row.createdAt : 0
      });
    }
  } catch (e) {
    console.error('CustomTheme: parse failed', e);
    return [];
  }
  return out;
}
