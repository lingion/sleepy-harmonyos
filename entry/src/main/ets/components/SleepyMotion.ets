/**
 * SleepyMotion — 动效地基 (动效时长/曲线/规格常量与工厂)
 * 1:1 翻译 ui/component/SleepyMotion.kt (115L)
 *
 * 平台映射说明 (数值全部有出处, 不虚构):
 * - SleepyThumbSpring = spring(dampingRatio = DampingRatioNoBouncy(=1.0),
 *   stiffness = StiffnessHigh(=10000), mass 1) (SleepyMotion.kt:24-27)
 *   -> ArkUI curves.springCurve(0, 1, 10000, 200);
 *   阻尼 = dampingRatio * 2 * sqrt(stiffness * mass) = 2 * sqrt(10000) * 1.0 = 200。
 * - sleepyPopupEnter/Exit (SleepyMotion.kt:50-62, scaleIn 0.8->1 + fadeIn) ->
 *   ArkUI TransitionEffect.OPACITY + TransitionEffect.scale(0.8) 组合过渡;
 *   Compose motionScheme.fastSpatial/fastEffects 由 material3 库内部定义,
 *   本仓源码无展开数值, 故动画曲线复用在仓的 SleepyThumbSpring 弹簧, 不另造数值。
 * - SleepyPopupScaleStart / SleepyContentScaleStart / SleepyPressScale 常量逐位一致
 *   (SleepyMotion.kt:34/40/43)。
 * 消费方: TabPage(内容缩放) / PillNavigationBar(弹簧曲线 + 按压回缩 + 徽标过渡)。
 */
import { curves } from '@kit.ArkUI';

/** Compose Spring.StiffnessHigh (SleepyMotion.kt:26) */
export const SLEEPY_SPRING_STIFFNESS_HIGH: number = 10000;
/** Compose Spring.DampingRatioNoBouncy (SleepyMotion.kt:25) */
export const SLEEPY_SPRING_DAMPING_NO_BOUNCY: number = 1.0;

/** popup 家族起始缩放 (SleepyMotion.kt:34) */
export const SLEEPY_POPUP_SCALE_START: number = 0.8;

/** content 家族起始缩放 (SleepyMotion.kt:40) */
export const SLEEPY_CONTENT_SCALE_START: number = 0.97;

/** 按压回缩目标 (SleepyMotion.kt:43) */
export const SLEEPY_PRESS_SCALE: number = 0.98;

/**
 * SleepyThumbSpring 的 ArkUI 曲线 — 跟手不弹 (高硬度 + 无回弹, SleepyMotion.kt:24-27)。
 * 消费处与 Kotlin 同语义: PillNavigationBar 选中高亮/文字/按压回缩。
 */
export function sleepyThumbSpring(): ICurve {
  return curves.springCurve(0, 1, SLEEPY_SPRING_STIFFNESS_HIGH, 200);
}

/** 底栏色块滑移进度: 先快后慢, 始终单调且终点正好为 1, 不会冲过目标再弹回 */
export function sweepEase(u: number): number {
  const rest: number = 1 - Math.min(Math.max(u, 0), 1);
  return 1 - rest * rest * rest;
}

/** 区间覆盖率 0..1 (PillNavigationBar.kt:342-347 同式移植) */
export function intervalCoverage(aStart: number, aEnd: number,
  bStart: number, bEnd: number): number {
  const width: number = bEnd - bStart;
  if (width <= 0) {
    return 0;
  }
  return Math.min(Math.max(Math.min(aEnd, bEnd) - Math.max(aStart, bStart), 0), width) / width;
}

/** Android Compose lerp 的 ArkUI hex 映射; 输入为 '#RRGGBB' 或 '#AARRGGBB' */
export function sleepyColorLerp(fromColor: string, toColor: string, progressRaw: number): string {
  const progress: number = Math.min(Math.max(progressRaw, 0), 1);
  const normalize = (value: string): number[] => {
    const body: string = value.startsWith('#') ? value.substring(1) : value;
    if (body.length === 6) {
      return [255,
        parseInt(body.substring(0, 2), 16),
        parseInt(body.substring(2, 4), 16),
        parseInt(body.substring(4, 6), 16)];
    }
    if (body.length === 8) {
      return [parseInt(body.substring(0, 2), 16),
        parseInt(body.substring(2, 4), 16),
        parseInt(body.substring(4, 6), 16),
        parseInt(body.substring(6, 8), 16)];
    }
    throw new Error('Sleepy color must use #RRGGBB or #AARRGGBB');
  };
  const from: number[] = normalize(fromColor);
  const to: number[] = normalize(toColor);
  const channel = (index: number): string => {
    const value: number = Math.round(from[index] + (to[index] - from[index]) * progress);
    return value.toString(16).padStart(2, '0');
  };
  return `#${channel(0)}${channel(1)}${channel(2)}${channel(3)}`;
}

/**
 * popup 家族进出场过渡 — sleepyPopupEnter/sleepyPopupExit 的 ArkUI 映射
 * (SleepyMotion.kt:50-62): 透明度 + 从 0.8 起缩放, 进出成对 (transition 进出自动互逆)。
 */
export function sleepyPopupTransition(): TransitionEffect {
  return TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: SLEEPY_POPUP_SCALE_START, y: SLEEPY_POPUP_SCALE_START }))
    .animation({ curve: sleepyThumbSpring() });
}

/**
 * glassMenuEnter (GlassPopupMenu.kt:61-63):
 * scaleIn spring(dampingRatio .75, stiffness 323) initialScale 0.1 origin(.5,1) + fadeIn 同弹簧。
 * 阻尼 = .75 × 2 × sqrt(323) ≈ 26.96 → curves.springCurve(0, 1, 323, 26.96)。
 */
export function glassMenuEnterTransition(): TransitionEffect {
  return TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.1, y: 0.1, centerX: '50%', centerY: '100%' }))
    .animation({ curve: curves.springCurve(0, 1, 323, 26.96) });
}

/**
 * glassMenuExit (GlassPopupMenu.kt:65-67):
 * scaleOut spring(.8, 164) targetScale 0.1 同 origin + fadeOut。
 * 阻尼 = .8 × 2 × sqrt(164) ≈ 20.49。
 */
export function glassMenuExitTransition(): TransitionEffect {
  return TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: 0.1, y: 0.1, centerX: '50%', centerY: '100%' }))
    .animation({ curve: curves.springCurve(0, 1, 164, 20.49) });
}

/**
 * 课程浮层菜单过渡 (CourseTableView.kt:1493-1496):
 * glass = glassMenuEnter/Exit 成对; classic = sleepyPopupEnter + ExitTransition.None (无退场)。
 * ArkUI 不对称过渡: 出现用 glass enter / classic popup, 消失 glass exit / classic IDENTITY。
 */
export function courseMenuTransition(glass: boolean): TransitionEffect {
  if (glass) {
    return TransitionEffect.asymmetric(glassMenuEnterTransition(), glassMenuExitTransition());
  }
  return TransitionEffect.asymmetric(sleepyPopupTransition(), TransitionEffect.IDENTITY);
}
