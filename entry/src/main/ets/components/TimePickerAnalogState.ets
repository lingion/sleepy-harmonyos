/**
 * TimePickerAnalogState — AnalogTimePickerState 纯逻辑移植 (无 UI)
 *
 * 真源 = material3 1.5.0-rc01 javap (快照 /tmp/parity/analog-full2.txt /
 * rotateto2.txt / tpkt.txt), 语义逐条对应:
 *   - onRemembered :842-885 anim 初值按 selection 取 hourAngle/minuteAngle;
 *   - setHourInput :732-762 / setMinuteInput :695-727 (仅当前档重置 anim);
 *   - setSelection :946-951 只委托, 不重置 anim;
 *   - rotateTo$2 (rotateto2.txt:36-320) Hour: toHour→%12→角度→setHourInput(±isPm12);
 *     Minute: toMinute→角度→setMinuteInput; animate=false snapTo(offsetAngle),
 *     animate=true animateTo(endValueForAnimation(offsetAngle));
 *   - animateToCurrent :255-360 isUpdated() 相等即提前 return;
 *   - isUpdated :363-418 normalize(target)==normalize(当前档角度);
 *   - onGestureEnd :468 = animateToCurrent;
 *   - TimePickerImpl$1$1 LaunchedEffect (tpkt:2385): userOverride!=true 时
 *     setHour/setMinute 同步外部 state, 然后 userOverride=true。
 *
 * 动画执行器由 UI 层注入 (AnimatorDriver): Compose Animatable.animateTo 的
 * 对位是 ArkUI Animator + interpolating-spring; 本类只管角度状态机,
 * snap/animate 的目标角计算全部在这里, 可被契约测试真跑。
 */
import {
  tpHourAngle, tpMinuteAngle, tpNormalize, tpOffsetAngle, tpEndValueForAnimation,
  tpToHour, tpToMinute, TP_HOUR_STEP, TP_MINUTE_STEP,
  TP_SELECTION_HOUR, TP_SELECTION_MINUTE
} from './TimePickerGeometry';

/** 动画执行器: UI 层用 Animator 实现; snap = 立即置角 */
export interface TpAnimDriver {
  snap(angle: number): void;
  animate(from: number, to: number): void;
}

export class TimePickerAnalogState {
  hour: number = 8;
  minute: number = 0;
  selection: number = TP_SELECTION_HOUR;
  readonly is24Hour: boolean = true;
  /** anim.value — 当前连续角 (可超 2π, 不取模) */
  animValue: number = 0;
  /** anim.targetValue */
  animTarget: number = 0;
  private hourAngle: number = 0;
  private minuteAngle: number = 0;
  private userOverride: boolean = false;
  private driver: TpAnimDriver | null = null;

  constructor(initialHour: number, initialMinute: number, driver: TpAnimDriver | null) {
    this.hour = initialHour;
    this.minute = initialMinute;
    this.driver = driver;
    this.hourAngle = tpHourAngle(initialHour);
    this.minuteAngle = tpMinuteAngle(initialMinute);
    const init = this.selection === TP_SELECTION_HOUR ? this.hourAngle : this.minuteAngle;
    this.animValue = init;
    this.animTarget = init;
  }

  setDriver(driver: TpAnimDriver): void {
    this.driver = driver;
  }

  isPm(): boolean {
    return this.hour >= 12;
  }

  getCurrentAngle(): number {
    return this.animValue;
  }

  /** 外部 state 同步 (TimePickerImpl$1$1 LaunchedEffect, tpkt:2385) */
  syncExternal(hour: number, minute: number): void {
    if (!this.userOverride) {
      this.setHour(hour);
      this.setMinute(minute);
    }
    this.userOverride = true;
  }

  /** setHourInput (:732-762): 更新角度+state, 仅 Hour 档重置 anim (Animatable 重建) */
  setHour(v: number): void {
    this.hourAngle = TP_HOUR_STEP * (v % 12) - 1.5707964;
    this.hour = v;
    if (this.selection === TP_SELECTION_HOUR) {
      this.animValue = this.hourAngle;
      this.animTarget = this.hourAngle;
    }
  }

  /** setMinuteInput (:695-727) */
  setMinute(v: number): void {
    this.minuteAngle = TP_MINUTE_STEP * v - 1.5707964;
    this.minute = v;
    if (this.selection === TP_SELECTION_MINUTE) {
      this.animValue = this.minuteAngle;
      this.animTarget = this.minuteAngle;
    }
  }

  /** setSelection (:946-951): 只切档, 不重置 anim */
  setSelection(s: number): void {
    this.selection = s;
  }

  /** isUpdated (:363-418) */
  isUpdated(): boolean {
    const target = this.selection === TP_SELECTION_HOUR ? this.hourAngle : this.minuteAngle;
    return tpNormalize(this.animTarget) === tpNormalize(target);
  }

  /** animateToCurrent (:255-360): isUpdated 相等提前 return */
  animateToCurrent(): void {
    if (this.isUpdated()) {
      return;
    }
    const target = this.selection === TP_SELECTION_HOUR ? this.hourAngle : this.minuteAngle;
    this.animateInternal(tpEndValueForAnimation(this.animValue, target));
  }

  /** onGestureEnd (:468) = animateToCurrent */
  onGestureEnd(): void {
    this.animateToCurrent();
  }

  /**
   * rotateTo (外层 :569-680 先 userOverride=false 再 mutate;
   * rotateTo$2 rotateto2.txt:36-320)
   */
  rotateTo(angle: number, animate: boolean): void {
    this.userOverride = false;
    if (this.selection === TP_SELECTION_HOUR) {
      this.hourAngle = (tpToHour(angle) % 12) * TP_HOUR_STEP;
      this.setHour(tpToHour(this.hourAngle) % 12 + (this.isPm() ? 12 : 0));
    } else {
      this.minuteAngle = tpToMinute(angle) * TP_MINUTE_STEP;
      this.setMinute(tpToMinute(this.minuteAngle));
    }
    const offset = tpOffsetAngle(angle);
    if (!animate) {
      this.snapInternal(offset);
    } else {
      this.animateInternal(tpEndValueForAnimation(this.animValue, offset));
    }
  }

  /** UI 动画逐帧回填 (Animator onFrame) */
  onAnimFrame(value: number): void {
    this.animValue = value;
  }

  /** UI 动画结束回填 */
  onAnimFinish(): void {
    this.animValue = this.animTarget;
  }

  private snapInternal(angle: number): void {
    this.animValue = angle;
    this.animTarget = angle;
    if (this.driver !== null) {
      this.driver.snap(angle);
    }
  }

  private animateInternal(end: number): void {
    const from = this.animValue;
    this.animTarget = end;
    if (this.driver !== null) {
      this.driver.animate(from, end);
    } else {
      this.animValue = end;
    }
  }
}
