/**
 * GlassDialogShell — 弹窗壳双分支几何 (1:1 GlassAlertDialog / GlassModalBottomSheet)
 * Android 真源 github/main:
 *   GlassOverlays.kt:139 carrierShape = shape ?: FlClashGlassShape(34f)
 *   GlassOverlayContent.kt:168-216 NativeGlassAlertContent:
 *     宽 max 320, 内容 padding start/end 30 top 22 bottom 4;
 *     标题 titleMedium.copy(17/21 SemiBold), 标题→正文 Spacer 7;
 *     正文 bodyMedium.copy(14/20);
 *   GlassOverlays.kt:58-59 NativeLightModalDimAmount 0.2 / NativeDarkModalDimAmount 0.48;
 *   动作组自带 inset16 (NativeGlassAlertActionMetrics), 故壳 bottom 只补 4。
 *
 * Material 分支 = M3 rc01 AlertDialogDefaults 字节码 (dialog-field-parity 已证):
 *   containerColor surfaceContainerHigh / shape 28 / DialogPadding 24 /
 *   标题 headlineSmall 24/32 + TitlePadding bottom16 / scrim 0.6 (#99000000) / 宽 84%。
 *
 * 平台差异 (如实记录): Android glass 载体是实时折射玻璃 (glassControl), 鸿蒙对位
 * PillNavigationBar 既有口径: 透明底 + BlurStyle.COMPONENT_THICK 背景模糊。
 * 按压全盘 scale 1.0125 spring(.565,256) 依赖逐键按压注册总线, 鸿蒙壳不接
 * (点击语义完整, 光学按压反馈列为已知平台差异)。
 */
import { colors, SleepyTypography } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';

/** 弹窗宽度: glass max 320dp (kt widthIn(max=320)); Material 84%, 横屏与平板上最宽 560 */
export function dialogShellWidth(glass: boolean): Length {
  return glass ? '100%' : '84%';
}

/** Material 宽弹窗: 内容确需横向空间的预览/编辑框 */
export function dialogShellWideWidth(): Length {
  return '92%';
}

export function dialogShellMaxWidth(glass: boolean): number {
  return glass ? 320 : 560;
}

/** 载体圆角: glass FlClashGlassShape(34); Material shapes.extraLarge 28 */
export function dialogShellRadius(glass: boolean): number {
  return glass ? 34 : 28;
}

/** 遮罩: glass Black@0.2 亮 / 0.48 暗; Material Dialog scrim 0.6 */
export function dialogShellScrim(glass: boolean, isDark: boolean): string {
  if (glass) {
    return withAlpha('#000000', isDark ? 0.48 : 0.2);
  }
  return '#99000000';
}

/** 对话框标题两种风格一致: titleLarge 22/28 常规 */
export function dialogTitleFontSize(glass: boolean): number {
  return SleepyTypography.titleLarge.fontSize;
}

export function dialogTitleLineHeight(glass: boolean): number {
  return SleepyTypography.titleLarge.lineHeight;
}

export function dialogTitleWeight(glass: boolean): number {
  return 400;
}

/** 标题→正文间距: glass Spacer 7; Material TitlePadding bottom 16 */
export function dialogTitleGap(glass: boolean): number {
  return glass ? 7 : 16;
}

/** 正文字号/行高: 两种风格一致, bodyMedium 14/20 */
export function dialogBodyFontSize(glass: boolean): number {
  return 14;
}

export function dialogBodyLineHeight(glass: boolean): number {
  return 20;
}

/** 内容区 padding: glass h30 top22 bottom4 (动作组自带 inset16); Material 全 24 */
export function dialogContentPadding(glass: boolean): Padding {
  if (glass) {
    return { left: 30, right: 30, top: 22, bottom: 4 };
  }
  return { left: 24, right: 24, top: 24, bottom: 24 };
}

/** 动作组外边距: glass 组自带 inset16; Material 补左右下 24, 与内容区对齐 */
export function dialogActionsPadding(glass: boolean): Padding {
  if (glass) {
    return { left: 0, right: 0, bottom: 0 };
  }
  return { left: 24, right: 24, bottom: 24 };
}

/** 载体底色: glass 透明 (光学玻璃); Material surfaceContainerHigh */
export function dialogShellBackground(glass: boolean, isDark: boolean): ResourceColor {
  return glass ? Color.Transparent : colors(isDark).surfaceContainerHigh;
}

/** 载体模糊: glass COMPONENT_THICK (PillNavigationBar 既有口径); Material NONE */
export function dialogShellBlur(glass: boolean): BlurStyle {
  return glass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE;
}

/**
 * 模糊材质的深浅必须跟随应用主题。不传时按系统深浅取色, 应用单独设为深色时
 * 会得到浅灰底配近白文字, 看不清内容。
 */
export function dialogBlurOptions(isDark: boolean): BackgroundBlurStyleOptions {
  return { colorMode: isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT };
}

/**
 * glass 动作槽位: nativeActions=true 时 DialogActionButtons 放壳底部 confirm 槽
 * (自带 inset16), text 区不再重复渲染; Material 放 text 尾 (Spacer 16/20 由调用方按 kt 传)。
 */
export function dialogActionsInConfirmSlot(glass: boolean): boolean {
  return glass;
}

// ── GlassModalBottomSheet (kt:348-410) ──
// glass: 外 padding start/end/bottom 8, NativeGlassSheetShape 顶角36/底角20,
//        容器透明, scrim 0.2|0.48;
// Material: BottomSheetDefaults 容器 surfaceContainerLow / ExpandedShape 顶角28底0 / scrim 0.32。

export function sheetGlassOuterInset(glass: boolean): number {
  return glass ? 8 : 0;
}

export function sheetTopRadius(glass: boolean): number {
  return glass ? 36 : 28;
}

export function sheetBottomRadius(glass: boolean): number {
  return glass ? 20 : 0;
}

export function sheetScrim(glass: boolean, isDark: boolean): string {
  if (glass) {
    return withAlpha('#000000', isDark ? 0.48 : 0.2);
  }
  return '#52000000';
}

export function sheetBackground(glass: boolean, isDark: boolean): ResourceColor {
  return glass ? Color.Transparent : colors(isDark).surfaceContainerLow;
}
