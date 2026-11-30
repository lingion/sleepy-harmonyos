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

/**
 * popup 家族进出场过渡 — sleepyPopupEnter/sleepyPopupExit 的 ArkUI 映射
 * (SleepyMotion.kt:50-62): 透明度 + 从 0.8 起缩放, 进出成对 (transition 进出自动互逆)。
 */
export function sleepyPopupTransition(): TransitionEffect {
  return TransitionEffect.OPACITY
    .combine(TransitionEffect.scale({ x: SLEEPY_POPUP_SCALE_START, y: SLEEPY_POPUP_SCALE_START }))
    .animation({ curve: sleepyThumbSpring() });
}
