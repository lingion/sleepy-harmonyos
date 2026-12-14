/**
 * SliderGestureOwnership — 滑杆手势归属与受控回声判定 (纯数学/纯状态, 无 UI)
 * 1:1 对齐 Android v1.1.0 增量的可判定逻辑:
 *   - ui/component/liquidglass/GlassGestureOwnership.kt:44-49 tickOf (按下 + 每跨一档一次微振)
 *   - ui/component/liquidglass/GlassGestureOwnership.kt:65-71 downValue / mapping (24dp 把手判定)
 *   - ui/component/liquidglass/GlassGestureOwnership.kt:92-99 亚步位移按原始位置累积, 发布吸附值
 *   - ui/component/liquidglass/GlassSlider.kt:48-71 GlassSliderDragMapping (slop 0 锚定)
 *   - ui/component/liquidglass/GlassSlider.kt:228-229 pointerEchoTolerance 公式
 *   - libraries/liquid-glass/runtime/.../GlassControlMotion.kt:296-313 synchronize
 *     (preserveActivePointer + pointerEchoTolerance 提前返回分支)
 *
 * 平台差异 (如实): 鸿蒙无 Glasmio 光学运行时 (TimedGlassControlMotion 的透镜/时钟帧管线),
 * 本模块只移植手势判定/数值累积/回声容差的纯逻辑; selectionClick 触觉与光学渲染
 * 属平台差异, 消费端 (AddCoursePage.IntRangeSlider) 用画布重绘替代透镜动画。
 */

/**
 * 档位序号 — GlassGestureOwnership.kt:44-49 tickOf 1:1:
 * fraction = (value - start) / span 夹 [0,1]; steps>0 档数 = steps+1, 否则 40。
 * 按下取一次 tick, 拖动中每跨一档再取一次 (GlassSliderInteractionTest
 * classicSliderTicksOnPressAndStepCrossings 语义: 按下 + 跨三档 ≥ 4 次)。
 */
export function sliderTickOf(value: number, start: number, end: number, steps: number): number {
  const span: number = Math.max(end - start, 0.0001);
  const fraction: number = Math.min(Math.max((value - start) / span, 0), 1);
  const buckets: number = steps > 0 ? steps + 1 : 40;
  return Math.round(fraction * buckets);
}

/**
 * 受控回声容差 — GlassSlider.kt:228-229 pointerEchoTolerance 1:1:
 * steps>0 → 0.5/(steps+1); 否则 span>2 → 0.5/span; 其余 0。
 * fraction 空间 (0..1) 的量, 不是值域空间。
 */
export function sliderPointerEchoTolerance(steps: number, span: number): number {
  if (steps > 0) {
    return 0.5 / (steps + 1);
  }
  if (span > 2) {
    return 0.5 / span;
  }
  return 0;
}

/**
 * 按下处滑杆值 — GlassGestureOwnership.kt:65-67 downValue 1:1:
 * start + (rtl ? 1-f : f) * range, f = (downX - inset) / trackWidth 夹 [0,1]。
 */
export function sliderDownValue(downX: number, inset: number, trackWidth: number,
  start: number, end: number, rtl: boolean): number {
  const width: number = Math.max(trackWidth, 1);
  const raw: number = (downX - inset) / width;
  const fraction: number = Math.min(Math.max(raw, 0), 1);
  const range: number = end - start;
  return start + (rtl ? 1 - fraction : fraction) * range;
}

/**
 * 把手抓取判定 — GlassGestureOwnership.kt:68-71 mapping 判据 1:1:
 * |downValue - value| / range * trackWidth ≤ 24dp → 视为按在把手上 (相对拖动),
 * 否则按在轨道空处 (绝对跳位)。range≤0 时判为轨道按下 (不抓取)。
 */
export function sliderGrabbedHandle(downValue: number, value: number,
  trackWidth: number, range: number, grabRadiusVp: number = 24): boolean {
  if (range <= 0) {
    return false;
  }
  return Math.abs(downValue - value) / range * trackWidth <= grabRadiusVp;
}

/**
 * 把手相对拖动映射 — GlassSlider.kt:48-71 GlassSliderDragMapping 1:1。
 * 经典路径实例化 slop=0 (GlassGestureOwnership.kt:69), 首次水平移动即锚定 downX;
 * valueAt(x) = downValue + (rtl ? -1 : 1) * (x - anchor) / controlWidth * valueSpan,
 * 结果不夹值域 (夹取由消费端 coerce 口径负责, 与 kt 相同)。
 */
export class SliderDragMapping {
  private readonly downX: number;
  private readonly downValue: number;
  private readonly controlWidth: number;
  private readonly valueSpan: number;
  private readonly slop: number;
  private readonly rtl: boolean;
  private anchorX: number | null = null;

  constructor(downX: number, downValue: number, controlWidth: number,
    valueSpan: number, slop: number, rtl: boolean) {
    this.downX = downX;
    this.downValue = downValue;
    this.controlWidth = controlWidth;
    this.valueSpan = valueSpan;
    this.slop = slop;
    this.rtl = rtl;
  }

  valueAt(x: number): number {
    let anchor: number = this.downX;
    if (this.anchorX !== null) {
      anchor = this.anchorX;
    } else {
      const delta: number = x - this.downX;
      if (Math.abs(delta) <= this.slop) {
        return this.downValue;
      }
      anchor = this.downX + (delta > 0 ? this.slop : -this.slop);
      this.anchorX = anchor;
    }
    const delta: number = (x - anchor) / Math.max(this.controlWidth, 1) * this.valueSpan;
    return this.downValue + (this.rtl ? -delta : delta);
  }
}

/**
 * 亚步位移累积 — GlassGestureOwnership.kt:92-99 口径:
 * 原始 (未吸附) 位置按 dx 累积并夹值域; 对外发布吸附后的值。
 * 50 次亚步小位移必须累计成 1/4 值域 (GlassGestureOwnershipTest
 * classicSliderSubStepDeltasAccumulate 语义), 不允许每次吸附吞掉小位移。
 */
export class SliderDragAccumulator {
  private rawValue: number;
  private readonly start: number;
  private readonly end: number;
  private readonly trackWidth: number;
  private readonly rtl: boolean;

  constructor(initial: number, start: number, end: number, trackWidth: number, rtl: boolean) {
    this.rawValue = initial;
    this.start = start;
    this.end = end;
    this.trackWidth = Math.max(trackWidth, 1);
    this.rtl = rtl;
  }

  /** 一次水平位移 → 吸附后的发布值; 原始位置留在累积器里供下一帧续算 */
  moveBy(dx: number, snap: (v: number) => number): number {
    const range: number = this.end - this.start;
    const next: number = this.rawValue + (this.rtl ? -1 : 1) * dx / this.trackWidth * range;
    this.rawValue = Math.min(Math.max(next, this.start), this.end);
    return snap(this.rawValue);
  }

  raw(): number {
    return this.rawValue;
  }
}

/**
 * 受控值同步判定 — GlassControlMotion.kt:296-313 synchronize 的判定部分 1:1。
 * 输入: 外部受控 target/enabled、观测 revision、驱动当前状态。
 * 输出: ignore (revision 过期或匹配回声, 不动指针) / preserve (容差内回声,
 *       保住活动指针 epoch) / accept (真实受控更新, 取消活动 epoch 并收编新值)。
 */
export class MotionSyncInput {
  target: number = 0;
  enabled: boolean = true;
  observedRevision: number = 0;
  requestRevision: number = 0;
  requestedPosition: number = 0;
  inputEnabled: boolean = true;
  hasActiveEpoch: boolean = false;
  preserveActivePointer: boolean = false;
  pointerEchoTolerance: number = 0;
}

export function motionSyncDecision(input: MotionSyncInput): string {
  if (input.observedRevision !== input.requestRevision) {
    return 'ignore';
  }
  // Accept only an echo compatible with rounding this pointer's request.
  // A parent retaining its old value still cancels the active epoch.
  if (input.preserveActivePointer && input.hasActiveEpoch && input.enabled === input.inputEnabled
    && Math.abs(input.target - input.requestedPosition) <= input.pointerEchoTolerance) {
    return 'preserve';
  }
  if (input.target === input.requestedPosition && input.enabled === input.inputEnabled) {
    return 'ignore';
  }
  return 'accept';
}

/**
 * 区间双把手外部变更判定 — GlassSlider.kt:238-247 口径:
 * 只有超出回声容差的真实受控更新 (含另一枚把手的更新) 才能作废活动指针;
 * 匹配回声不作废。fraction 空间比较, 容差取 sliderPointerEchoTolerance。
 */
export function sliderExternalChange(fractionNow: number, requestedFraction: number,
  tolerance: number): boolean {
  return Math.abs(fractionNow - requestedFraction) > tolerance;
}
