/**
 * NavIconParts — 部件级动效 (Route A): 图标拆成部件、各自动作
 * 1:1 翻译 ui/component/NavIconParts.kt (278L)
 *
 * 拆分铁律 (不守即破图, NavIconParts.kt:26-30): 洞与承载它的外框必须同部件。
 * 单位: pivot/位移均在矢量视口 24 域; 渲染层按 iconSize/24 换算 (kt:32-34)。
 * pulse 属激活脉冲相位, spinRad 为累计弧度 — 与 NavIconDriver 剧本同步驱动 (kt:33-34)。
 *
 * Android 消费方: PillNavigationBar.kt:474 (DockNavigationBar NavPartIcon);
 * 鸿蒙端消费方: components/PillNavigationBar.ets 底栏图标。
 *
 * 平台差异 (如实记录):
 *   - Android 部件画布消费 Material ImageVector 路径; 鸿蒙 sys.symbol 字形路径不可得,
 *     故 NavPartIcon 直接绘制同一份 Material 路径数据 (Path2D, 非零绕数填充,
 *     与 Android Path 默认填充一致) — 图标美术与 Android dock 同源。
 *   - clipViewport 参数 (kt:50) 在四张部件表中均未使用, 本移植未带裁剪盒。
 *   - Canvas rotate 为弧度制, Kotlin Canvas.rotate 为角度制, 入口处做了换算 (kt:264)。
 */
import { NavIconDriver, NavIconMotionKey, IconMotionTransform, shouldActivate,
  transformFor } from './NavIconMotion';

/** 部件变换 (NavIconParts.kt:36-43) */
export interface PartTransform {
  scaleX: number;
  scaleY: number;
  translationUnitsX: number;
  translationUnitsY: number;
  rotationZ: number;
  alpha: number;
}

function neutralPart(): PartTransform {
  const t: PartTransform = {
    scaleX: 1.0, scaleY: 1.0,
    translationUnitsX: 0.0, translationUnitsY: 0.0,
    rotationZ: 0.0, alpha: 1.0
  };
  return t;
}

function hiddenPart(): PartTransform {
  const t: PartTransform = {
    scaleX: 0.0, scaleY: 0.0,
    translationUnitsX: 0.0, translationUnitsY: 0.0,
    rotationZ: 0.0, alpha: 0.0
  };
  return t;
}

/** 单个图标部件 (NavIconParts.kt:45-52; clipViewport 未用, 不带) */
class NavIconPart {
  readonly pathData: string;
  readonly pivotX: number;
  readonly pivotY: number;
  readonly motion: (pulse: number, spinRad: number) => PartTransform;

  constructor(pathData: string, pivotX: number, pivotY: number,
    motion: (pulse: number, spinRad: number) => PartTransform) {
    this.pathData = pathData;
    this.pivotX = pivotX;
    this.pivotY = pivotY;
    this.motion = motion;
  }
}

// ─── 课表 PageFlip: 框体稳定不动, 中间 6 个日期格子按顺序依次闪出 (kt:54-66) ───

const CAL_FRAME_AND_HOLES: string =
  'M19,4h-1V2h-2v2H8V2H6v2H5C3.89,4 3.01,4.9 3.01,6L3,20c0,1.1 0.89,2 2,2h14c1.1,0 2,-0.9 2,-2V6C21,4.9 20.1,4 19,4z' +
  'M19,20H5V10h14V20zM19,8H5V6h14V8z';

// 0.35 单位圆角让小日期格不像离散像素点 (kt:60)
const CAL_DOT_1: string = 'M7.35,12h1.3c.19,0 .35,.16 .35,.35v1.3c0,.19-.16,.35-.35,.35h-1.3c-.19,0-.35-.16-.35-.35v-1.3c0-.19,.16-.35,.35-.35z';
const CAL_DOT_2: string = 'M11.35,12h1.3c.19,0 .35,.16 .35,.35v1.3c0,.19-.16,.35-.35,.35h-1.3c-.19,0-.35-.16-.35-.35v-1.3c0-.19,.16-.35,.35-.35z';
const CAL_DOT_3: string = 'M15.35,12h1.3c.19,0 .35,.16 .35,.35v1.3c0,.19-.16,.35-.35,.35h-1.3c-.19,0-.35-.16-.35-.35v-1.3c0-.19,.16-.35,.35-.35z';
const CAL_DOT_4: string = 'M7.35,16h1.3c.19,0 .35,.16 .35,.35v1.3c0,.19-.16,.35-.35,.35h-1.3c-.19,0-.35-.16-.35-.35v-1.3c0-.19,.16-.35,.35-.35z';
const CAL_DOT_5: string = 'M11.35,16h1.3c.19,0 .35,.16 .35,.35v1.3c0,.19-.16,.35-.35,.35h-1.3c-.19,0-.35-.16-.35-.35v-1.3c0-.19,.16-.35,.35-.35z';
const CAL_DOT_6: string = 'M15.35,16h1.3c.19,0 .35,.16 .35,.35v1.3c0,.19-.16,.35-.35,.35h-1.3c-.19,0-.35-.16-.35-.35v-1.3c0-.19,.16-.35,.35-.35z';

// 顺序错峰闪现: progress = 1 - pulse; 每格按索引延迟逐个弹出 (kt:69-85)
function calStaggeredDot(index: number): (pulse: number, spinRad: number) => PartTransform {
  return (pulse: number, _spinRad: number): PartTransform => {
    if (pulse <= 0) {
      return neutralPart();
    }
    const progress: number = Math.min(Math.max(1.0 - pulse, 0.0), 1.0);
    const start: number = index * 0.08;
    if (progress < start) {
      return hiddenPart();
    }
    const u: number = Math.min(Math.max((progress - start) / (1.0 - start), 0.0), 1.0);
    const pop: number = Math.sin(u * Math.PI);
    const scale: number = u + 0.18 * pop;
    const alpha: number = Math.min(Math.max(u * 2.5, 0.0), 1.0);
    const t: PartTransform = {
      scaleX: scale, scaleY: scale,
      translationUnitsX: 0.0, translationUnitsY: 0.0,
      rotationZ: 0.0, alpha: alpha
    };
    return t;
  };
}

// ─── 今日 Hop: 外框稳定, 今日方格从无到有闪出 (kt:87-103) ───

const TODAY_FRAME_AND_HOLES: string =
  'M19,3h-1V1h-2v2H8V1H6v2H5c-1.11,0 -2,0.9 -2,2v14c0,1.1 0.89,2 2,2h14c1.1,0 2,-0.9 2,-2V5c0,-1.1 -0.9,-2 -2,-2z' +
  'M19,19H5V9h14v10z' +
  'M19,7H5V5h14v2z';

const TODAY_CENTER_SQUARE: string = 'M7,11h5v5H7z';

function todayCenterSquareMotion(pulse: number, _spinRad: number): PartTransform {
  if (pulse <= 0) {
    return neutralPart();
  }
  const progress: number = Math.min(Math.max(1.0 - pulse, 0.0), 1.0);
  const pop: number = Math.sin(progress * Math.PI);
  const scale: number = progress + 0.35 * pop;
  const alpha: number = Math.min(Math.max(progress * 2.5, 0.0), 1.0);
  const t: PartTransform = {
    scaleX: scale, scaleY: scale,
    translationUnitsX: 0.0, translationUnitsY: 0.0,
    rotationZ: 0.0, alpha: alpha
  };
  return t;
}

// ─── 我的 Jelly: 固定下半身, 人头左右摇晃 (kt:105-121) ───

const PERSON_HEAD_RING: string =
  'M12,4C9.79,4 8,5.79 8,8s1.79,4 4,4 4,-1.79 4,-4 -1.79,-4 -4,-4z' +
  'M12,6c1.1,0 2,0.9 2,2s-0.9,2 -2,2 -2,-0.9 -2,-2 0.9,-2 2,-2z';

const PERSON_BODY: string =
  'M12,14c-2.67,0 -8,1.34 -8,4v2h16v-2c0,-2.66 -5.33,-4 -8,-4z' +
  'M12,16c2.7,0 5.8,1.29 6,2L6,18c0.23,-0.72 3.31,-2 6,-2z';

function personHeadMotion(pulse: number, _spinRad: number): PartTransform {
  if (pulse <= 0) {
    return neutralPart();
  }
  const progress: number = Math.min(Math.max(1.0 - pulse, 0.0), 1.0);
  const decay: number = pulse; // kt:117
  const rot: number = 18.0 * decay * Math.sin(progress * 4.0 * Math.PI);
  const tx: number = 1.2 * decay * Math.sin(progress * 4.0 * Math.PI);
  const t: PartTransform = {
    scaleX: 1.0, scaleY: 1.0,
    translationUnitsX: tx, translationUnitsY: 0.0,
    rotationZ: rot, alpha: 1.0
  };
  return t;
}

// ─── 管理 GearSpin: 齿环(内齿孔焊死)跟累计弧度转, 核(圆+孔)随脉冲泵 (kt:123-142) ───

const SETTINGS_RING: string =
  'M19.43,12.98c0.04,-0.32 0.07,-0.64 0.07,-0.98 0,-0.34 -0.03,-0.66 -0.07,-0.98l2.11,-1.65c0.19,-0.15 0.24,-0.42 0.12,-0.64' +
  'l-2,-3.46c-0.09,-0.16 -0.26,-0.25 -0.44,-0.25 -0.06,0 -0.12,0.01 -0.17,0.03l-2.49,1c-0.52,-0.4 -1.08,-0.73 -1.69,-0.98l-0.38,-2.65' +
  'C14.46,2.18 14.25,2 14,2h-4c-0.25,0 -0.46,0.18 -0.49,0.42l-0.38,2.65c-0.61,0.25 -1.17,0.59 -1.69,0.98l-2.49,-1c-0.06,-0.02 -0.12,-0.03' +
  ' -0.18,-0.03 -0.17,0 -0.34,0.09 -0.43,0.25l-2,3.46c-0.13,0.22 -0.07,0.49 0.12,0.64l2.11,1.65c-0.04,0.32 -0.07,0.65 -0.07,0.98' +
  ' 0,0.33 0.03,0.66 0.07,0.98l-2.11,1.65c-0.19,0.15 -0.24,0.42 -0.12,0.64l2,3.46c0.09,0.16 0.26,0.25 0.44,0.25 0.06,0 0.12,-0.01' +
  ' 0.17,0.03l2.49,-1c0.52,0.4 1.08,0.73 1.69,0.98l0.38,2.65c0.03,0.24 0.24,0.42 0.49,0.42h4c0.25,0 0.46,-0.18 0.49,-0.42l0.38,-2.65' +
  'c0.61,-0.25 1.17,-0.59 1.69,-0.98l2.49,1c0.06,0.02 0.12,0.03 0.18,0.03 0.17,0 0.34,-0.09 0.43,-0.25l2,-3.46c0.12,-0.22 0.07,-0.49' +
  ' -0.12,-0.64l-2.11,-1.65z' +
  'M17.45,11.27c0.04,0.31 0.05,0.52 0.05,0.73 0,0.21 -0.02,0.43 -0.05,0.73l-0.14,1.13 0.89,0.7 1.08,0.84' +
  ' -0.7,1.21 -1.27,-0.51 -1.04,-0.42 -0.9,0.68c-0.43,0.32 -0.84,0.56 -1.25,0.73l-1.06,0.43 -0.16,1.13 -0.2,1.35h-1.4l-0.19,-1.35' +
  ' -0.16,-1.13 -1.06,-0.43c-0.43,-0.18 -0.83,-0.41 -1.23,-0.71l-0.91,-0.7 -1.06,0.43 -1.27,0.51 -0.7,-1.21 1.08,-0.84 0.89,-0.7' +
  ' -0.14,-1.13c-0.03,-0.31 -0.05,-0.54 -0.05,-0.74s0.02,-0.43 0.05,-0.73l0.14,-1.13 -0.89,-0.7 -1.08,-0.84 0.7,-1.21 1.27,0.51' +
  ' 1.04,0.42 0.9,-0.68c0.43,-0.32 0.84,-0.56 1.25,-0.73l1.06,-0.43 0.16,-1.13 0.2,-1.35h1.39l0.19,1.35 0.16,1.13 1.06,0.43' +
  'c0.43,0.18 0.83,0.41 1.23,0.71l0.91,0.7 1.06,-0.43 1.27,-0.51 0.7,1.21 -1.07,0.85 -0.89,0.7 0.14,1.13z';

const SETTINGS_CORE: string =
  'M12,8c-2.21,0 -4,1.79 -4,4s1.79,4 4,4 4,-1.79 4,-4 -1.79,-4 -4,-4z' +
  'M12,14c-1.1,0 -2,-0.9 -2,-2s0.9,-2 2,-2 2,0.9 2,2 -0.9,2 -2,2z';

// ─── 部件表真源 (kt:148-176); 各键峰值时刻部件变换互不相同 = "各自动作"契约 ───

function ringSpinMotion(_pulse: number, spinRad: number): PartTransform {
  const t: PartTransform = {
    scaleX: 1.0, scaleY: 1.0,
    translationUnitsX: 0.0, translationUnitsY: 0.0,
    rotationZ: spinRad * (180.0 / Math.PI), alpha: 1.0
  };
  return t;
}

function corePumpMotion(pulse: number, _spinRad: number): PartTransform {
  const k: number = Math.sin(pulse * Math.PI);
  const s: number = 1.0 + 0.12 * k;
  const t: PartTransform = {
    scaleX: s, scaleY: s,
    translationUnitsX: 0.0, translationUnitsY: 0.0,
    rotationZ: 0.0, alpha: 1.0
  };
  return t;
}

const PAGE_FLIP_PARTS: NavIconPart[] = [
  new NavIconPart(CAL_FRAME_AND_HOLES, 12.0, 12.0,
    (_p: number, _s: number): PartTransform => { return neutralPart(); }),
  new NavIconPart(CAL_DOT_1, 8.0, 13.0, calStaggeredDot(0)),
  new NavIconPart(CAL_DOT_2, 12.0, 13.0, calStaggeredDot(1)),
  new NavIconPart(CAL_DOT_3, 16.0, 13.0, calStaggeredDot(2)),
  new NavIconPart(CAL_DOT_4, 8.0, 17.0, calStaggeredDot(3)),
  new NavIconPart(CAL_DOT_5, 12.0, 17.0, calStaggeredDot(4)),
  new NavIconPart(CAL_DOT_6, 16.0, 17.0, calStaggeredDot(5))
];

const HOP_PARTS: NavIconPart[] = [
  new NavIconPart(TODAY_FRAME_AND_HOLES, 12.0, 12.0,
    (_p: number, _s: number): PartTransform => { return neutralPart(); }),
  new NavIconPart(TODAY_CENTER_SQUARE, 9.5, 13.5, todayCenterSquareMotion)
];

const GEAR_PARTS: NavIconPart[] = [
  new NavIconPart(SETTINGS_RING, 12.0, 12.0, ringSpinMotion),
  new NavIconPart(SETTINGS_CORE, 12.0, 12.0, corePumpMotion)
];

const JELLY_PARTS: NavIconPart[] = [
  new NavIconPart(PERSON_HEAD_RING, 12.0, 10.0, personHeadMotion),
  new NavIconPart(PERSON_BODY, 12.0, 20.0,
    (_p: number, _s: number): PartTransform => { return neutralPart(); })
];

/** 部件表真源 (kt:178-184): null = 无部件拆分(None 键, 行为与改造前一致) */
export function navIconPartsFor(key: NavIconMotionKey): NavIconPart[] | null {
  if (key === NavIconMotionKey.PAGE_FLIP) {
    return PAGE_FLIP_PARTS;
  }
  if (key === NavIconMotionKey.HOP) {
    return HOP_PARTS;
  }
  if (key === NavIconMotionKey.GEAR_SPIN) {
    return GEAR_PARTS;
  }
  if (key === NavIconMotionKey.JELLY) {
    return JELLY_PARTS;
  }
  return null;
}

/**
 * 部件级图标(替代静态图标) (kt:217-238 NavPartIcon)。
 * 分支规则与 Kotlin 一致: 部件表存在 -> 逐件 Canvas 绘制(动效来自部件 motion,
 * 整层变换不再叠加, 防双重变换, kt:204-206); 否则回退原图标 (None 键, 恒等变换)。
 */
@Component
export struct NavPartIcon {
  /** 动效键 — None = 无动效, 行为与无动画一致 (kt:145) */
  @Prop motionKey: NavIconMotionKey = NavIconMotionKey.NONE;
  /** 选中态 — 边沿检测放脉冲 (NavIconMotion.kt:231) */
  @Prop @Watch('onSelectionChanged') selected: boolean = false;
  /** 连续按压 — 仅 GearSpin 消费 (NavIconMotion.kt:244 press 参数) */
  @Prop @Watch('onPressedChanged') pressed: boolean = false;
  /** 部件表缺失时的回退图标 (kt:220 fallback) */
  @Prop fallback: ResourceStr = '';
  /** 渲染盒边长 vp — 回退/Canvas 两分支同尺寸 (kt:210) */
  @Prop iconSize: number = 24;
  /** 着色 (kt:223 tint) */
  @Prop @Watch('onTintChanged') tint: string = '#FF000000';

  private driver: NavIconDriver = new NavIconDriver(NavIconMotionKey.NONE);
  private ctx: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private paths: Path2D[] = [];
  private pathsReady: boolean = false;
  /** 首组合按当前选中初始化 — 防冷启动/pop 重建误放脉冲 (NavIconMotion.kt:310-313) */
  private initialized: boolean = false;

  aboutToAppear(): void {
    this.driver = new NavIconDriver(this.motionKey);
    this.driver.onFrame = (): void => {
      this.renderCanvas();
    };
    this.driver.markSelected(this.selected);
    this.initialized = true;
  }

  aboutToDisappear(): void {
    this.driver.dispose();
  }

  private onSelectionChanged(): void {
    if (!this.initialized) {
      return;
    }
    if (shouldActivate(this.selected, this.driver.wasSelected)) {
      this.driver.activate();
    }
    this.driver.markSelected(this.selected);
  }

  private onPressedChanged(): void {
    if (this.pressed) {
      this.driver.runPressLoop();
    } else {
      this.driver.stopPressLoop();
    }
  }

  private onTintChanged(): void {
    this.renderCanvas();
  }

  /** 回退分支整层变换 (NavIconMotion.kt:277-279 navIconMotion 口径); None 键恒等 */
  private fallbackTransform(): IconMotionTransform {
    return transformFor(this.motionKey, this.driver.pulse, this.driver.spin, this.iconSize);
  }

  private preparePaths(): void {
    if (this.pathsReady) {
      return;
    }
    const parts: NavIconPart[] | null = navIconPartsFor(this.motionKey);
    if (parts === null) {
      return;
    }
    this.paths = [];
    for (let i = 0; i < parts.length; i++) {
      this.paths.push(new Path2D(parts[i].pathData));
    }
    this.pathsReady = true;
  }

  /** 逐件变换绘制 (kt:247-276): 每件 CTM(外->内) = k 缩放 -> 平移 -> 旋转(pivot) -> 缩放(pivot) */
  private renderCanvas(): void {
    if (!this.pathsReady) {
      return;
    }
    const parts: NavIconPart[] | null = navIconPartsFor(this.motionKey);
    if (parts === null) {
      return;
    }
    const w: number = this.iconSize;
    const k: number = w / 24.0;
    const pulse: number = this.driver.pulse;
    const spin: number = this.driver.spin;
    this.ctx.clearRect(0, 0, w, w);
    for (let i = 0; i < parts.length; i++) {
      const part: NavIconPart = parts[i];
      const t: PartTransform = part.motion(pulse, spin);
      if (t.alpha <= 0) {
        continue;
      }
      this.ctx.save();
      this.ctx.scale(k, k);
      if (t.translationUnitsX !== 0 || t.translationUnitsY !== 0) {
        this.ctx.translate(t.translationUnitsX, t.translationUnitsY);
      }
      if (t.rotationZ !== 0) {
        this.ctx.translate(part.pivotX, part.pivotY);
        // ArkUI Canvas rotate 弧度制; Kotlin Canvas.rotate 角度制, 此处换算 (kt:264)
        this.ctx.rotate(t.rotationZ * Math.PI / 180.0);
        this.ctx.translate(-part.pivotX, -part.pivotY);
      }
      if (t.scaleX !== 1 || t.scaleY !== 1) {
        this.ctx.translate(part.pivotX, part.pivotY);
        this.ctx.scale(t.scaleX, t.scaleY);
        this.ctx.translate(-part.pivotX, -part.pivotY);
      }
      this.ctx.fillStyle = this.tint;
      this.ctx.globalAlpha = t.alpha;
      this.ctx.fill(this.paths[i]);
      this.ctx.restore();
    }
    this.ctx.globalAlpha = 1.0;
  }

  build() {
    if (navIconPartsFor(this.motionKey) !== null) {
      Canvas(this.ctx)
        .width(this.iconSize)
        .height(this.iconSize)
        .onReady((): void => {
          this.preparePaths();
          this.renderCanvas();
        })
    } else {
      // 回退: 部件表为空 (None 键) -> 原图标 + 恒等变换, 行为与无动画一致 (kt:227-236)
      Image(this.fallback)
        .width(this.iconSize)
        .height(this.iconSize)
        .fillColor(this.tint)
        .scale({ x: this.fallbackTransform().scaleX, y: this.fallbackTransform().scaleY })
        .translate({ y: this.fallbackTransform().translationY })
        .rotate({ z: 1, angle: this.fallbackTransform().rotationZ })
    }
  }
}
