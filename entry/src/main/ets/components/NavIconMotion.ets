/**
 * NavIconMotion — 底栏图标动效系统 (驱动层)
 * 1:1 翻译 ui/component/NavIconMotion.kt (341L)
 *
 * 结构对应:
 *   NavIconMotionKey 枚举       (NavIconMotion.kt:34-49)
 *   IconMotionTransform         (NavIconMotion.kt:52-57)
 *   transformFor 纯函数         (NavIconMotion.kt:67-99, 动作几何单真源)
 *   NavIconDriver 驱动器        (NavIconMotion.kt:115-209)
 *   shouldActivate 边沿判定     (NavIconMotion.kt:231-233)
 *   按压持续缓转 runPressLoop   (NavIconMotion.kt:186-197)
 *   applyTo 变换灌装            (NavIconMotion.kt:199-208)
 *
 * 平台差异 (如实记录):
 *   Android 用 Animatable + 协程 + keyframes; ArkUI 无 suspend 动画原语,
 *   驱动器内置 16ms 定时器手摆时钟, 用 FastOutSlowInEasing(0.4,0,0.2,1) 的
 *   牛顿迭代数值解逐帧推进 pulse/spin — 时长与关键帧与 Kotlin 逐位一致。
 *   消费方: components/NavIconParts.ets (NavPartIcon) -> components/PillNavigationBar.ets。
 */

/** 单次激活时长 ms (NavIconMotion.kt:29) */
export const NAV_ICON_ACTIVATION_DURATION_MS: number = 150;
/** 按压缓转单段时长 — Compose spring(NoBouncy, StiffnessVeryLow) 的近似段长 (NavIconMotion.kt:190-195) */
const PRESS_LOOP_SEGMENT_MS: number = 300;

/** 按压缓转单段增量 PI/6 (NavIconMotion.kt:190) */
const PRESS_LOOP_STEP_RAD: number = Math.PI / 6;

/** 逐帧推进采样间隔 ms */
const FRAME_INTERVAL_MS: number = 16;

/**
 * Dock tab 图标的专属动效键 — 按语义命名, 不按 ordinal 匹配(增删 tab 不串位)
 * (NavIconMotion.kt:34-49)。
 */
export enum NavIconMotionKey {
  /** 课表: 选中瞬间翻页 (部件级: 日期格子依次闪出, NavIconParts.ets) */
  PAGE_FLIP = 'pageFlip',
  /** 今日: 选中瞬间向上跃起 + 过冲回落 (NavIconMotion.kt:38-39) */
  HOP = 'hop',
  /** 管理: 选中转 90 度; 按住期间持续缓转 (NavIconMotion.kt:41-42) */
  GEAR_SPIN = 'gearSpin',
  /** 我的: 选中果冻式 squash-stretch 弹跳 (NavIconMotion.kt:44-45) */
  JELLY = 'jelly',
  /** 不参与动效(默认, 行为与无动画完全一致) (NavIconMotion.kt:47-48) */
  NONE = 'none'
}

/** 图标动效变换结果(纯数据) (NavIconMotion.kt:52-57) */
export interface IconMotionTransform {
  scaleX: number;
  scaleY: number;
  translationY: number;
  rotationZ: number;
}

function identityTransform(): IconMotionTransform {
  const t: IconMotionTransform = { scaleX: 1.0, scaleY: 1.0, translationY: 0.0, rotationZ: 0.0 };
  return t;
}

/**
 * 图标动作唯一真源: key × (pulse 相位, spin 累计弧度, 图标高 px) -> 变换
 * (NavIconMotion.kt:67-99 逐式移植; pulse 语义随剧本: PageFlip 1->0, Hop/Jelly 0->1->0)。
 */
export function transformFor(key: NavIconMotionKey, pulse: number, spinRad: number,
  heightPx: number): IconMotionTransform {
  if (key === NavIconMotionKey.PAGE_FLIP) {
    // 翻页压扁: 竖向压、横向补(面积守恒感), p=1 最扁 scaleY=0.78 (kt:73-77)
    const t: IconMotionTransform = {
      scaleX: 1.0 + 0.08 * pulse,
      scaleY: 1.0 - 0.22 * pulse,
      translationY: 0.0,
      rotationZ: 0.0
    };
    return t;
  }
  if (key === NavIconMotionKey.HOP) {
    // 向上跃起: 位移随图标高缩放(28dp 基准), p=1 最高 -9/28·h (kt:79-82)
    const t: IconMotionTransform = {
      scaleX: 1.0,
      scaleY: 1.0,
      translationY: -9.0 * (heightPx / 28.0) * pulse,
      rotationZ: 0.0
    };
    return t;
  }
  if (key === NavIconMotionKey.GEAR_SPIN) {
    // 齿轮转: 累计弧度->角度, 不取模(保留圈数) (kt:84-87)
    const t: IconMotionTransform = {
      scaleX: 1.0,
      scaleY: 1.0,
      translationY: 0.0,
      rotationZ: spinRad * (180.0 / Math.PI)
    };
    return t;
  }
  if (key === NavIconMotionKey.JELLY) {
    // 果冻弹: sin 包络 p -> 0->1->0 单峰, 横向鼓、纵向瘪再回正 (kt:89-96)
    const s: number = Math.sin(pulse * Math.PI);
    const t: IconMotionTransform = {
      scaleX: 1.0 + 0.16 * s,
      scaleY: 1.0 - 0.14 * s,
      translationY: 0.0,
      rotationZ: 0.0
    };
    return t;
  }
  return identityTransform();
}

/** 选中边沿判定唯一真源: 仅"本次选中 且 上次未选中"放一次脉冲 (NavIconMotion.kt:231-233) */
export function shouldActivate(selectedNow: boolean, wasSelected: boolean): boolean {
  return selectedNow && !wasSelected;
}

// ── FastOutSlowInEasing 数值解 (Compose androidx = 三次贝塞尔 (0.4, 0, 0.2, 1)) ──

const EASE_X1: number = 0.4;
const EASE_Y1: number = 0.0;
const EASE_X2: number = 0.2;
const EASE_Y2: number = 1.0;

/** 三次贝塞尔标量分量 */
function bezierScalar(t: number, p1: number, p2: number): number {
  const u: number = 1.0 - t;
  return 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t;
}

/** 贝塞尔标量分量的一阶导 */
function bezierScalarDerivative(t: number, p1: number, p2: number): number {
  const u: number = 1.0 - t;
  return 3.0 * ((u * u - 2.0 * u * t) * p1 + (2.0 * u * t - t * t) * p2 + t * t);
}

/** FastOutSlowIn 缓动: x -> y (牛顿迭代反演横坐标, 误差过大退二分兜底) */
function fastOutSlowIn(x: number): number {
  const clamped: number = x <= 0.0 ? 0.0 : (x >= 1.0 ? 1.0 : x);
  if (clamped === 0.0 || clamped === 1.0) {
    return clamped;
  }
  let t: number = clamped;
  for (let i = 0; i < 8; i++) {
    const err: number = bezierScalar(t, EASE_X1, EASE_X2) - clamped;
    if (Math.abs(err) < 0.0005) {
      break;
    }
    const d: number = bezierScalarDerivative(t, EASE_X1, EASE_X2);
    if (Math.abs(d) < 0.000001) {
      break;
    }
    t = t - err / d;
    if (t < 0.0) {
      t = 0.0;
    }
    if (t > 1.0) {
      t = 1.0;
    }
  }
  if (Math.abs(bezierScalar(t, EASE_X1, EASE_X2) - clamped) > 0.0001) {
    // 二分兜底
    let lo: number = 0.0;
    let hi: number = 1.0;
    t = clamped;
    for (let i = 0; i < 24; i++) {
      t = (lo + hi) / 2.0;
      if (bezierScalar(t, EASE_X1, EASE_X2) < clamped) {
        lo = t;
      } else {
        hi = t;
      }
    }
  }
  return bezierScalar(t, EASE_Y1, EASE_Y2);
}

/**
 * 单项图标动效驱动 (每底栏项一个实例, NavIconMotion.kt:115-209)。
 * 状态语义与 Kotlin 一致: wasSelected 边沿检测 / pulse 一次性脉冲 / spin 累计弧度 /
 * pulseActive 在飞合并(重触发并入在飞脉冲, 不跳回起点, kt:146-151)。
 */
export class NavIconDriver {
  readonly key: NavIconMotionKey;
  /** 上一次生效时本项是否选中 — 边沿检测用 (kt:117) */
  wasSelected: boolean = false;
  /** 一次性脉冲相位: PageFlip 1->0; Hop/Jelly 0->1->0 (kt:121) */
  pulse: number = 0;
  /** GearSpin 专用: 累计弧度(跨 360 不跳变) (kt:126) */
  spin: number = 0;
  private pulseActive: boolean = false;
  private pressLooping: boolean = false;
  private timerId: number = -1;
  /** 宿主注入的逐帧回调 — 每 tick 通知宿主重绘 (ArkUI 侧渲染管线由宿主决定) */
  onFrame: (() => void) | null = null;

  constructor(key: NavIconMotionKey) {
    this.key = key;
  }

  markSelected(selected: boolean): void {
    this.wasSelected = selected;
  }

  private clearTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private notifyFrame(): void {
    if (this.onFrame !== null) {
      this.onFrame();
    }
  }

  /** 推进一段 [from -> to] 缓动, 结束回调 onDone (ArkUI 手摆时钟, 见头注释平台差异) */
  private runSegment(durationMs: number, fromV: number, toV: number,
    apply: (v: number) => void, onDone: () => void): void {
    this.clearTimer();
    const startAt: number = Date.now();
    const tick = (): void => {
      const raw: number = (Date.now() - startAt) / durationMs;
      const clamped: number = raw >= 1.0 ? 1.0 : raw;
      apply(fromV + (toV - fromV) * fastOutSlowIn(clamped));
      this.notifyFrame();
      if (raw >= 1.0) {
        this.clearTimer();
        onDone();
      }
    };
    this.timerId = setInterval(tick, FRAME_INTERVAL_MS);
  }

  /** 选中激活 — 逐 key 剧本, 与 NavIconMotion.kt:137-184 一致 */
  activate(): void {
    if (this.key === NavIconMotionKey.GEAR_SPIN) {
      // 齿轮: 选中转 90 度, FastOutSlowIn 150ms (kt:138-143)
      const from: number = this.spin;
      const to: number = this.spin + Math.PI / 2.0;
      const noop = (): void => {};
      this.runSegment(NAV_ICON_ACTIVATION_DURATION_MS, from, to,
        (v: number): void => { this.spin = v; }, noop);
      return;
    }
    if (this.key === NavIconMotionKey.NONE || this.pulseActive) {
      // 在飞脉冲合并: 不跳回起点, 自然复位 (kt:145-151)
      return;
    }
    this.pulseActive = true;
    const release = (): void => {
      this.pulseActive = false;
    };
    if (this.key === NavIconMotionKey.PAGE_FLIP) {
      // 关键帧 (kt:153-160): 50ms 到峰值 1, 再 100ms 回 0, 两段均 FastOutSlowIn
      const from: number = this.pulse;
      this.runSegment(50, from, 1.0, (v: number): void => { this.pulse = v; },
        (): void => {
          this.runSegment(NAV_ICON_ACTIVATION_DURATION_MS - 50, 1.0, 0.0,
            (v2: number): void => { this.pulse = v2; }, release);
        });
      return;
    }
    if (this.key === NavIconMotionKey.HOP || this.key === NavIconMotionKey.JELLY) {
      // snapTo(1) 后 150ms 回 0 (kt:162-176)
      this.pulse = 1.0;
      this.notifyFrame();
      this.runSegment(NAV_ICON_ACTIVATION_DURATION_MS, 1.0, 0.0,
        (v: number): void => { this.pulse = v; }, release);
    }
  }

  /** pressed 期间持续缓转(齿轮): 每段 +PI/6, 松开即停在当前值 (kt:186-197) */
  runPressLoop(): void {
    if (this.key !== NavIconMotionKey.GEAR_SPIN || this.pressLooping) {
      return;
    }
    this.pressLooping = true;
    const step = (): void => {
      if (!this.pressLooping) {
        return;
      }
      const from: number = this.spin;
      const to: number = from + PRESS_LOOP_STEP_RAD;
      this.runSegment(PRESS_LOOP_SEGMENT_MS, from, to,
        (v: number): void => { this.spin = v; }, step);
    };
    step();
  }

  stopPressLoop(): void {
    this.pressLooping = false;
  }

  /** 变换灌装 (kt:199-208): 几何单真源 = transformFor, 宿主把结果写进节点属性 */
  applyTo(heightPx: number): IconMotionTransform {
    return transformFor(this.key, this.pulse, this.spin, heightPx);
  }

  dispose(): void {
    this.pressLooping = false;
    this.clearTimer();
    this.onFrame = null;
  }
}
