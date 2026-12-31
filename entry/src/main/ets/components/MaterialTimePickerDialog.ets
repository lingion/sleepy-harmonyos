/**
 * MaterialTimePickerDialog — Material TimePicker 表盘弹窗自绘移植
 * (替换系统 TimePickerDialog.show, 与 MaterialCalendarDialog 同款壳模式)
 *
 * Android 真源 git show github/main (2821323d2):
 *   ui/component/DateTimePickers.kt:522-612 TimePickerField 弹窗:
 *     rememberTimePickerState(initialHour=value.substringBefore(":").toIntOrNull()?:8,
 *       initialMinute=value.substringAfter(":").toIntOrNull()?:0, is24Hour=true);
 *     AlertDialog(title=Text(select_time, color=onSurface),
 *       text=Column(spacedBy(8)){ TimePicker(state); if(!nativeActions){ Spacer(12); actions() } },
 *       confirmButton=if(nativeActions) actions()); actions=DialogActionButtons(ok/cancel);
 *     确认 = pad2(hour)+":"+pad2(minute) → onValueChange;
 *   ReminderScreen.kt:1289-1343 同壳: title=reminder_pick_time,
 *     titleContentColor=onSurface / textContentColor=onSurfaceVariant,
 *     按钮 action_confirm/action_cancel, 初值失败今日7/明日22。
 *
 * M3 rc01 字节码 (javap -p -c /tmp/parity/tpfull, 快照 tpkt.txt/analog-full2.txt/
 * circular.txt/cdn-fresh.txt/dragend.txt/motionscheme-exp.txt, 行号可直接引用):
 *   Tokens: ClockDial 256 / SelectorCenter 8 / Handle 48 / Track 2 / CornerExtraLarge 28 /
 *     TimeSelector 96×80 CornerSmall 8 displayLarge (tpkt:17914/:17933);
 *     shapes=null → orVibrant 恒 normal 档 (tpkt:16312): 竖 Spacer 36 / 表盘底 24 /
 *     横 Spacer 36 (ClockDisplayBottomMargin, tpkt:4487 区 :912)。
 *   布局: defaultTimePickerLayoutType = screenHeightDp<screenWidthDp ? Horizontal : Vertical;
 *     Vertical = Column(Top,CenterHorizontally){ 显示行; Spacer36; 表盘 size256; Spacer24 }
 *       (tpkt:3562-4078); Horizontal = Row(Start,CenterVertically){ 显示行; Spacer36;
 *       size(256).then(ClockFaceSizeModifier) } (tpkt:4078-4560 :985-995);
 *     ClockFaceSizeModifier.measure: maxHeight>=384→256, >=330→238, else 200。
 *   ClockDisplayNumbers (tpkt:8295-8522): Ltr Row{ TimeSelector(hour 96×80);
 *     DisplaySeparator(24×80); TimeSelector(minute 96×80) }, isValid 恒 true;
 *     TimeSelector (tpkt:11995-12333): Surface(CornerSmall8, 选中 primaryContainer/
 *     onPrimaryContainer, 未选 surfaceContainerHighest/onSurface, BorderStroke(2, primary));
 *     isValid=false 分支 errorContainer/onErrorContainer/error 边框 (本仓不可达, 保留)。
 *   DisplaySeparator (tpkt:11315-11692): Text(":", offset y=-4, onSurface,
 *     displayLarge, textAlign Center, LineHeightStyle Center/Trim.Both)。
 *   ClockFace (tpkt:12340-12700): size256.background(clockDialColor=surfaceContainerHighest,
 *     CircleShape).then(ClockDialModifier(DefaultSpatial)).then(drawSelector).focusGroup;
 *     Crossfade(DefaultEffects){ CircularLayout(101/256){外圈12};
 *     if(is24hour && selection==Hour) 内圈 Box(69/256){12} };
 *     ClockText (tpkt:12699-13490): minimumInteractive48 + size48, bodyLarge16/24,
 *     恒 onSurface (ClockFace$lambda$4$1 iconst_0), 点击 onTap(SnapSpec) — 数字点击
 *     也走吸附+弹簧 rotateTo(animate=true)+moveSelector+autoSwitch (onClockTextClick
 *     $1$1$1 :126-148 实证 onTap 同一入口, 非直接 snap)。
 *   CircularLayout (circular.txt): radius=size*ratio; angleStep=2πf/n;
 *     x=round(r·cos(step·i−π/2)+⌊size/2⌋−⌊w/2⌋), y 同 sin。
 *   drawSelector 六步 (tpkt:20598-20880, z 序): ①Clear 圆(handleR,pos) ②drawContent
 *     ③Xor 圆(primary,handleR,pos) ④SrcOver 线(center→pos−handleR·dir, width2)
 *     ⑤SrcOver 圆心圆(primary,4) ⑥DstOver 圆(onPrimary,handleR,pos)。
 *   手势 (cdn-fresh.txt/dragend.txt): tap=onTap(atan, 吸附, moveSelector, rotateTo
 *     animate=true, Hour→delay100→Minute); drag=offset 累积→atan→rotateTo(animate=false)
 *     →moveSelector; dragEnd=if(autoSwitch) setSelection(Minute) 再 onGestureEnd
 *     (=animateToCurrent, 先切档再收尾); selection 变化→animateToCurrent(DefaultSpatial)。
 *   状态机 (analog-full2.txt): 见 TimePickerAnalogState.ets 头注释。
 *   弹簧 (motionscheme-exp.txt:83-110): DefaultSpatial=spring(0.8,380) →
 *     interpolating-spring(0,1,380,0.8·2·√380≈31.19); DefaultEffects=spring(1.0,1600)
 *     → damping 80。
 *   配色 (tpdefaults-full.txt:351-560): clockDial=surfaceContainerHighest,
 *     selector=primary, dialContent=onSurface, selectedContent=onPrimary。
 *   无障碍 (tpkt:15909-15972): Minute→minute_suffix, 24h→hour_24h_suffix
 *     (AAR 原值 6 语言已落库 time_picker_hour_24h_suffix / time_picker_minute_suffix)。
 *   is24Hour 恒 true → PeriodSelector / SupportingText / TimeInput 均不渲染。
 *
 * 平台差异 (如实记录):
 *   - drawSelector 第②步 drawContent = 数字直接画在同一画布上 (vp 坐标), 再做 XOR 合成;
 *     ①③⑥ BlendMode 映射 destination-out/xor/destination-over
 *     (canvas.d.ts globalCompositeOperation)。画布之上另有一层透明 Text,
 *     只承担无障碍朗读与读屏点击, 不参与显示, 触摸全部交给画布。
 *   - Crossfade 换面 (小时↔分钟) 用 opacity+Animator(DefaultEffects) 近似,
 *     内外圈同时渲染按 selection 淡入淡出。
 *   - autoSwitchToMinute: Android=!touchExploration && inputMode!=Keyboard;
 *     鸿蒙无对位 API, 恒 true。
 *   - toLocalString (NumberFormat min2 位) zh/en/es/ja 均 ASCII → pad2 等价。
 *   - Compose Animatable 弹簧 → Animator easing interpolating-spring; 时长由
 *     收敛阈值估算 (ζ=0.8, ωn=√380 → ~300ms; ζ=1, ωn=40 → ~200ms)。
 *   - AlertDialog 壳几何走 GlassDialogShell 既有口径 (Material 分支
 *     TitlePadding bottom16 / TextPadding(0,0,24,0) / DialogPadding24,
 *     alertdefaults.txt/alertdialog.txt 实证), 标题 headlineSmall24/32。
 */
import { display, Animator, AnimatorOptions, AnimatorResult } from '@kit.ArkUI';
import { colors, SleepyTypography, SleepyShapes } from '../theme/Theme';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import { DialogActionButtons } from './DialogActionButtons';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogShellBackground, dialogShellBlur, dialogContentPadding,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBlurOptions
} from './GlassDialogShell';
import { TimePickerAnalogState, TpAnimDriver } from './TimePickerAnalogState';
import {
  TP_CLOCK_DIAL_SIZE, TP_SELECTION_HOUR, TP_SELECTION_MINUTE,
  TP_TIME_SELECTOR_W, TP_TIME_SELECTOR_H, TP_TIME_SELECTOR_CORNER, TP_SEPARATOR_W,
  TP_DISPLAY_FACE_SPACER, TP_FACE_BOTTOM_SPACER, TP_OUTER_RATIO, TP_INNER_RATIO,
  TP_SELECTOR_CENTER, TP_TRACK_WIDTH, TP_SPATIAL_STIFFNESS, TP_SPATIAL_DAMPING,
  TP_EFFECTS_STIFFNESS, TP_EFFECTS_DAMPING,
  tpHours, tpMinutes, tpExtraHours, tpOuterLabel, tpAtan, tpDist, tpSnapAngle,
  tpMoveSelectorHour, tpCircularLayoutPos, tpSelectorPos, tpSelectorHandleRadius,
  tpMaxDistOf, tpFaceSizeForHeight, tpHourForDisplay, tpPad2, tpHourAngle, tpMinuteAngle
} from './TimePickerGeometry';

/** '#AARRGGBB'/'#RRGGBB' → 'rgba(r,g,b,a)' (Canvas 统一口径, IntRangeSlider 注释) */
function rgbaOf(hex: string): string {
  let body = hex.startsWith('#') ? hex.substring(1) : hex;
  let a = 255;
  if (body.length === 8) {
    a = parseInt(body.substring(0, 2), 16);
    body = body.substring(2);
  }
  const r = parseInt(body.substring(0, 2), 16);
  const g = parseInt(body.substring(2, 4), 16);
  const b = parseInt(body.substring(4, 6), 16);
  return `rgba(${r},${g},${b},${(a / 255).toFixed(4)})`;
}

/** 位移在此范围内 (vp) 视为点击而非拖动, 对齐 Compose touchSlop */
const TP_TOUCH_SLOP: number = 8;

/** Animator 弹簧执行器: Compose Animatable.animateTo/snapTo 对位 */
class AnimatorDriver implements TpAnimDriver {
  private owner: MaterialTimePickerDialog;

  constructor(owner: MaterialTimePickerDialog) {
    this.owner = owner;
  }

  snap(angle: number): void {
    this.owner.applyAngle(angle);
  }

  animate(from: number, to: number): void {
    this.owner.startAngleAnimation(from, to);
  }
}

@CustomDialog
export struct MaterialTimePickerDialog {
  /** CustomDialogController 注入位 — ets-loader 要求 @CustomDialog 声明该成员; 关闭由调用方持有的控制器完成 */
  controller?: CustomDialogController;
  /** 初值小时 (调用方已按 kt toIntOrNull?:fallback 解析) */
  @Prop initialHour: number = 8;
  @Prop initialMinute: number = 0;
  /** 标题资源键名: select_time (TimePickerField) / reminder_pick_time (ReminderScreen) */
  @Prop titleKey: string = 'select_time';
  /** 按钮文案键名对: ok/cancel 或 action_confirm/action_cancel */
  @Prop confirmKey: string = 'ok';
  @Prop dismissKey: string = 'cancel';
  @Prop isDark: boolean = false;
  onConfirm?: (hour: number, minute: number) => void;
  onDismiss?: () => void;

  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** 状态机镜像 (驱动重绘); 真值在 analog */
  @State private hour: number = 8;
  @State private minute: number = 0;
  @State private selection: number = TP_SELECTION_HOUR;
  @State private angle: number = 0;
  /** 换面透明度: 1=小时面, 0=分钟面 (Crossfade DefaultEffects) */
  @State private hourFaceAlpha: number = 1;
  @State private minuteFaceAlpha: number = 0;
  /** 表盘直径 (ClockFaceSizeModifier 三档; 竖排恒 256) */
  @State private faceSize: number = TP_CLOCK_DIAL_SIZE;
  @State private horizontal: boolean = false;
  /** 内容区实测高 (横排自适应输入) */
  @State private bodyHeight: number = 0;

  private analog: TimePickerAnalogState | null = null;
  private angleAnimator: AnimatorResult | null = null;
  private faceAnimator: AnimatorResult | null = null;
  private switchTimer: number = -1;
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private canvasReady: boolean = false;
  /** 按下位置, 用于区分点击与拖动 */
  private dragX: number = 0;
  private dragY: number = 0;
  private dragging: boolean = false;
  private dragMoved: boolean = false;

  aboutToAppear(): void {
    this.hour = this.initialHour;
    this.minute = this.initialMinute;
    this.analog = new TimePickerAnalogState(this.initialHour, this.initialMinute,
      new AnimatorDriver(this));
    this.angle = this.analog.getCurrentAngle();
    // defaultTimePickerLayoutType: screenHeightDp < screenWidthDp → Horizontal
    try {
      const d = display.getDefaultDisplaySync();
      const wDp = d.width / d.densityPixels;
      const hDp = d.height / d.densityPixels;
      this.horizontal = hDp < wDp;
    } catch (e) {
      this.horizontal = false;
    }
    if (!this.horizontal) {
      this.faceSize = TP_CLOCK_DIAL_SIZE;
    }
  }

  aboutToDisappear(): void {
    this.cancelAnimators();
    if (this.switchTimer >= 0) {
      clearTimeout(this.switchTimer);
      this.switchTimer = -1;
    }
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private state(): TimePickerAnalogState {
    if (this.analog === null) {
      this.analog = new TimePickerAnalogState(this.hour, this.minute, new AnimatorDriver(this));
    }
    return this.analog;
  }

  private cancelAnimators(): void {
    if (this.angleAnimator !== null) {
      this.angleAnimator.cancel();
      this.angleAnimator = null;
    }
    if (this.faceAnimator !== null) {
      this.faceAnimator.cancel();
      this.faceAnimator = null;
    }
  }

  /** AnimatorDriver.snap / 逐帧统一入口: 回填状态机 + 重绘 */
  applyAngle(value: number): void {
    this.angle = value;
    this.draw();
  }

  /** DefaultSpatial 弹簧 (0.8/380 → damping≈31.19), 收敛时长 ~300ms */
  startAngleAnimation(from: number, to: number): void {
    if (this.angleAnimator !== null) {
      this.angleAnimator.cancel();
    }
    const opts: AnimatorOptions = {
      duration: 300,
      easing: `interpolating-spring(0, 1, ${TP_SPATIAL_STIFFNESS}, ${TP_SPATIAL_DAMPING.toFixed(4)})`,
      delay: 0,
      fill: 'forwards',
      direction: 'normal',
      iterations: 1,
      begin: from,
      end: to
    };
    const anim: AnimatorResult = this.getUIContext().createAnimator(opts);
    anim.onFrame = (value: number): void => {
      this.state().onAnimFrame(value);
      this.applyAngle(value);
    };
    anim.onFinish = (): void => {
      this.state().onAnimFinish();
      this.applyAngle(this.state().getCurrentAngle());
    };
    this.angleAnimator = anim;
    anim.play();
  }

  /** Crossfade 换面 (DefaultEffects 1.0/1600 → damping 80), 收敛 ~200ms */
  private crossfadeToMinute(): void {
    this.crossfade(1, 0);
  }

  private crossfadeToHour(): void {
    this.crossfade(0, 1);
  }

  private crossfade(from: number, to: number): void {
    if (this.faceAnimator !== null) {
      this.faceAnimator.cancel();
    }
    const opts: AnimatorOptions = {
      duration: 200,
      easing: `interpolating-spring(0, 1, ${TP_EFFECTS_STIFFNESS}, ${TP_EFFECTS_DAMPING.toFixed(4)})`,
      delay: 0,
      fill: 'forwards',
      direction: 'normal',
      iterations: 1,
      begin: from,
      end: to
    };
    const anim: AnimatorResult = this.getUIContext().createAnimator(opts);
    anim.onFrame = (value: number): void => {
      this.hourFaceAlpha = value;
      this.minuteFaceAlpha = 1 - value;
      this.draw();
    };
    anim.onFinish = (): void => {
      this.hourFaceAlpha = to;
      this.minuteFaceAlpha = 1 - to;
      this.draw();
    };
    this.faceAnimator = anim;
    anim.play();
  }

  /** 档位切换 (ClockDialNode.updateNode: selection 变化 → animateToCurrent) */
  private setSelection(s: number): void {
    if (this.selection === s) {
      return;
    }
    this.state().setSelection(s);
    this.selection = s;
    if (s === TP_SELECTION_MINUTE) {
      this.crossfadeToMinute();
    } else {
      this.crossfadeToHour();
    }
    this.state().animateToCurrent();
    this.syncMirror();
    this.draw();
  }

  /** 状态机 → UI 镜像 */
  private syncMirror(): void {
    const st = this.state();
    this.hour = st.hour;
    this.minute = st.minute;
    this.angle = st.getCurrentAngle();
  }

  /**
   * onTap (tpkt:3140-3333): atan → 吸附 → moveSelector → rotateTo(animate=true)
   * → Hour&&autoSwitch delay(100) → setSelection(Minute)。
   * autoSwitch 恒 true (平台差异见头注释)。
   */
  private onTapAt(x: number, y: number): void {
    const st = this.state();
    const d = this.faceSize;
    const cx = d / 2;
    const cy = d / 2;
    let a = tpAtan(y - cy, x - cx);
    a = tpSnapAngle(a, this.selection);
    // moveSelector 先于 rotateTo (tpkt:192 先于 :264)
    if (this.selection === TP_SELECTION_HOUR) {
      const dist = tpDist(x, y, cx, cy);
      const moved = tpMoveSelectorHour(st.hour, dist, tpMaxDistOf(d));
      st.hour = moved;
      this.hour = moved;
    }
    const wasHour = this.selection === TP_SELECTION_HOUR;
    st.rotateTo(a, true);
    this.syncMirror();
    this.draw();
    if (wasHour) {
      if (this.switchTimer >= 0) {
        clearTimeout(this.switchTimer);
      }
      this.switchTimer = setTimeout((): void => {
        this.switchTimer = -1;
        this.setSelection(TP_SELECTION_MINUTE);
      }, 100);
    }
  }

  /**
   * ClockDialNode 手势 (cdn-fresh/dragend): Down 记 offset; Move offset+=delta →
   * atan → rotateTo(animate=false) → moveSelector; Up/Cancel = dragEnd:
   * if(autoSwitch) setSelection(Minute) 再 onGestureEnd。
   */
  private handleTouch(event: TouchEvent): void {
    const touch: TouchObject | undefined = event.touches.length > 0
      ? event.touches[0]
      : (event.changedTouches.length > 0 ? event.changedTouches[0] : undefined);
    if (touch === undefined) {
      return;
    }
    const st = this.state();
    const d = this.faceSize;
    const cx = d / 2;
    const cy = d / 2;
    if (event.type === TouchType.Down) {
      this.dragging = true;
      this.dragMoved = false;
      this.dragX = touch.x;
      this.dragY = touch.y;
      // tap 语义: Down 即 onTap (pointerInputTapNode, 与 drag 并存 —
      // Compose awaitEachGesture tap 在 up 无位移时触发; 鸿蒙以 Up 位移阈值区分)
    } else if (event.type === TouchType.Move) {
      if (!this.dragging) {
        return;
      }
      if (!this.dragMoved
        && Math.hypot(touch.x - this.dragX, touch.y - this.dragY) < TP_TOUCH_SLOP) {
        return;
      }
      this.dragMoved = true;
      const a = tpAtan(touch.y - cy, touch.x - cx);
      st.rotateTo(a, false);
      if (this.selection === TP_SELECTION_HOUR) {
        const dist = tpDist(touch.x, touch.y, cx, cy);
        const moved = tpMoveSelectorHour(st.hour, dist, tpMaxDistOf(d));
        st.hour = moved;
        this.hour = moved;
      }
      this.syncMirror();
      this.draw();
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (!this.dragging) {
        return;
      }
      this.dragging = false;
      if (!this.dragMoved) {
        if (event.type === TouchType.Cancel) {
          return;
        }
        // 无位移 = tap (ClockText/表盘点击同入口)
        this.onTapAt(touch.x, touch.y);
        return;
      }
      // dragEnd: 先切档再收尾 (pointerInputDragNode$1$1$1 :40-85)
      if (this.selection === TP_SELECTION_HOUR) {
        this.setSelection(TP_SELECTION_MINUTE);
      }
      st.onGestureEnd();
      this.syncMirror();
      this.draw();
    }
  }

  /** 外圈数字点击 (ClockText.onClockTextClick → onTap(SnapSpec), 位置=数字中心) */
  private onNumberTap(index: number, inner: boolean): void {
    const d = this.faceSize;
    const ratio = inner ? TP_INNER_RATIO : TP_OUTER_RATIO;
    const pos = tpCircularLayoutPos(index, 12, d, ratio, 48, 48);
    this.onTapAt(pos[0] + 24, pos[1] + 24);
  }

  /** TimeSelector 点击 (tpkt:12140 区: setSelection) */
  private onSelectorTap(s: number): void {
    this.setSelection(s);
  }

  // ── Canvas: 底圆 + drawSelector 六步 ──

  private draw(): void {
    if (!this.canvasReady) {
      return;
    }
    const ctx = this.canvasCtx;
    const d = this.faceSize;
    if (ctx.width <= 0 || ctx.height <= 0 || d <= 0) {
      return;
    }
    const c = colors(this.isDark);
    const cx = d / 2;
    const cy = d / 2;
    const st = this.state();
    const handleR = tpSelectorHandleRadius(d);
    const pos = tpSelectorPos(this.angle, d, true, st.hour, this.selection);
    const px = pos[0];
    const py = pos[1];
    const primary = rgbaOf(c.primary);
    const onPrimary = rgbaOf(c.onPrimary);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    ctx.globalCompositeOperation = 'source-over';
    // ① Clear 圆 — 表盘底尚未画, 先画底再 Clear (等效 z 序: 底属于 content)
    // 表盘底 (clockDialColor = surfaceContainerHighest, CircleShape)
    ctx.fillStyle = rgbaOf(c.surfaceContainerHighest);
    ctx.beginPath();
    ctx.arc(cx, cy, d / 2, 0, Math.PI * 2);
    ctx.fill();
    // ① drawCircle(Black, handleR, pos, Clear) → destination-out 挖洞
    ctx.globalCompositeOperation = 'destination-out';
    ctx.fillStyle = 'rgba(0,0,0,1)';
    ctx.beginPath();
    ctx.arc(px, py, handleR, 0, Math.PI * 2);
    ctx.fill();
    // ② drawContent — 数字直接画在主画布上, 随后参与 XOR 合成得到选中数字的反色
    ctx.globalCompositeOperation = 'source-over';
    this.drawFaceDigits(ctx, d);
    // ③ drawCircle(primary, handleR, pos, Xor)
    ctx.globalCompositeOperation = 'xor';
    ctx.fillStyle = primary;
    ctx.beginPath();
    ctx.arc(px, py, handleR, 0, Math.PI * 2);
    ctx.fill();
    // ④ drawLine(primary, center → pos−handleR·dir, width 2, SrcOver)
    ctx.globalCompositeOperation = 'source-over';
    const ang = this.angle;
    const ex = px - handleR * Math.cos(ang);
    const ey = py - handleR * Math.sin(ang);
    ctx.strokeStyle = primary;
    ctx.lineWidth = TP_TRACK_WIDTH;
    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(ex, ey);
    ctx.stroke();
    // ⑤ drawCircle(primary, 8/2, center, SrcOver)
    ctx.fillStyle = primary;
    ctx.beginPath();
    ctx.arc(cx, cy, TP_SELECTOR_CENTER / 2, 0, Math.PI * 2);
    ctx.fill();
    // ⑥ drawCircle(onPrimary, handleR, pos, DstOver)
    ctx.globalCompositeOperation = 'destination-over';
    ctx.fillStyle = onPrimary;
    ctx.beginPath();
    ctx.arc(px, py, handleR, 0, Math.PI * 2);
    ctx.fill();
    ctx.globalCompositeOperation = 'source-over';
  }

  /**
   * 数字层 (drawContent): 外圈 12 + 内圈 12 (Hour 档), 恒 onSurface, 按 Crossfade alpha 叠两档。
   * 画布坐标单位是 vp, 字号字符串按 px 给出, 因此换算后写入。
   */
  private drawFaceDigits(ctx: CanvasRenderingContext2D, d: number): void {
    ctx.font = `${Math.round(vp2px(16))}px sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = rgbaOf(colors(this.isDark).onSurface);
    const hours = tpHours();
    const minutes = tpMinutes();
    const extra = tpExtraHours();
    for (let i = 0; i < 12; i++) {
      const outer = tpCircularLayoutPos(i, 12, d, TP_OUTER_RATIO, 48, 48);
      if (this.hourFaceAlpha > 0.004) {
        const inner = tpCircularLayoutPos(i, 12, d, TP_INNER_RATIO, 48, 48);
        const label = tpOuterLabel(hours[i], true, TP_SELECTION_HOUR);
        ctx.globalAlpha = Math.min(this.hourFaceAlpha, 1);
        ctx.fillText(`${label === 0 ? 12 : label}`, outer[0] + 24, outer[1] + 24);
        ctx.fillText(`${extra[i]}`, inner[0] + 24, inner[1] + 24);
      }
      if (this.minuteFaceAlpha > 0.004) {
        ctx.globalAlpha = Math.min(this.minuteFaceAlpha, 1);
        ctx.fillText(`${minutes[i]}`, outer[0] + 24, outer[1] + 24);
      }
    }
    ctx.globalAlpha = 1;
  }

  // ── 无障碍文案 (tpkt:15909-15972) ──
  private numberDescription(n: number, isMinute: boolean): string {
    const rm = getContext(this).resourceManager;
    if (isMinute) {
      return rm.getStringSync($r('app.string.time_picker_minute_suffix').id, n);
    }
    return rm.getStringSync($r('app.string.time_picker_hour_24h_suffix').id, n);
  }

  private titleText(): string {
    return getContext(this).resourceManager.getStringByNameSync(this.titleKey);
  }

  private confirmText(): string {
    return getContext(this).resourceManager.getStringByNameSync(this.confirmKey);
  }

  private dismissText(): string {
    return getContext(this).resourceManager.getStringByNameSync(this.dismissKey);
  }

  private confirmPick(): void {
    const st = this.state();
    if (this.onConfirm) {
      this.onConfirm(st.hour, st.minute);
    }
  }

  private dismiss(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  /** 横排自适应: ClockFaceSizeModifier.measure 三档 */
  private syncFaceSize(): void {
    if (!this.horizontal) {
      this.faceSize = TP_CLOCK_DIAL_SIZE;
      return;
    }
    const next = tpFaceSizeForHeight(this.bodyHeight);
    if (next !== this.faceSize) {
      this.faceSize = next;
      this.draw();
    }
  }

  /** 屏幕放不下时标题与表盘在卡片内滚动, 动作按钮始终可见 */
  private contentMaxHeight(reserved: number): number {
    let limit: number = 568;
    try {
      const d = display.getDefaultDisplaySync();
      limit = d.height / d.densityPixels - reserved;
    } catch (e) {
      limit = 568;
    }
    return Math.max(limit, 160);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 点击空白 = 取消 (autoCancel 语义)
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
        .onClick((): void => { this.dismiss(); });

      if (this.glass()) {
        // glass 壳: 透明+COMPONENT_THICK, actions 在 confirm 槽 (kt nativeActions)
        Column() {
          Scroll() {
            Column() {
              Text(this.titleText())
                .fontSize(dialogTitleFontSize(true))
                .lineHeight(dialogTitleLineHeight(true))
                .fontWeight(dialogTitleWeight(true))
                .fontColor(colors(this.isDark).onSurface)
                .width('100%');
              Column() {
                this.PickerBody();
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .margin({ top: dialogTitleGap(true) });
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(dialogContentPadding(true));
          }
          .constraintSize({ maxHeight: this.contentMaxHeight(128) })
          .scrollBar(BarState.Off);
          DialogActionButtons({
            confirmText: this.confirmText(),
            onConfirm: (): void => { this.confirmPick(); },
            dismissText: this.dismissText(),
            onDismiss: (): void => { this.dismiss(); },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .borderRadius(dialogShellRadius(true))
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        // Material 壳: surfaceContainerHigh / 28 / DialogPadding24 /
        // TitlePadding bottom16 / TextPadding(0,0,24,0); actions 在 text 尾 Spacer12
        Column() {
          Scroll() {
            Column() {
              Text(this.titleText())
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .padding({ left: 24, right: 24, top: 24, bottom: 16 });
              Column({ space: 8 }) {
                this.PickerBody();
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 24, right: 24 });
            }
            .width('100%');
          }
          .constraintSize({ maxHeight: this.contentMaxHeight(200) })
          .scrollBar(BarState.Off);
          // kt: Spacer(12) + actions() (text 尾)
          Column() {
            DialogActionButtons({
              confirmText: this.confirmText(),
              onConfirm: (): void => { this.confirmPick(); },
              dismissText: this.dismissText(),
              onDismiss: (): void => { this.dismiss(); },
              isDark: this.isDark
            })
              .width('100%');
          }
          .width('100%')
          .margin({ top: 12 })
          .padding({ left: 24, right: 24, bottom: 24 });
        }
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .borderRadius(dialogShellRadius(false))
        .backgroundColor(dialogShellBackground(false, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(false), dialogBlurOptions(this.isDark))
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%');
  }

  /**
   * TimePickerImpl: 竖排 Column(Top,CenterHorizontally){显示行; Spacer36; 表盘; Spacer24}
   * 横排 Row(Start,CenterVertically){显示行; Spacer36; 表盘(自适应)}
   */
  @Builder
  PickerBody() {
    if (this.horizontal) {
      Row() {
        this.ClockDisplayNumbers();
        Row().width(TP_DISPLAY_FACE_SPACER);
        this.ClockFace();
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .onAreaChange((_o: Area, n: Area): void => {
        this.bodyHeight = Number(n.height);
        this.syncFaceSize();
      });
    } else {
      Column() {
        this.ClockDisplayNumbers();
        Row().height(TP_DISPLAY_FACE_SPACER);
        this.ClockFace();
        Row().height(TP_FACE_BOTTOM_SPACER);
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center);
    }
  }

  /** ClockDisplayNumbers: Ltr Row{ hour 96×80; ':' 24×80; minute 96×80 } */
  @Builder
  ClockDisplayNumbers() {
    Row() {
      this.TimeSelector(true);
      // DisplaySeparator: ':' offset y −4, onSurface, displayLarge, Center
      Stack({ alignContent: Alignment.Center }) {
        Text(':')
          .fontSize(SleepyTypography.displayLarge.fontSize)
          .lineHeight(SleepyTypography.displayLarge.lineHeight)
          .fontColor(colors(this.isDark).onSurface)
          .textAlign(TextAlign.Center)
          .offset({ x: 0, y: -4 });
      }
      .width(TP_SEPARATOR_W)
      .height(TP_TIME_SELECTOR_H);
      this.TimeSelector(false);
    }
    .alignItems(VerticalAlign.Top);
  }

  /** TimeSelector 96×80: CornerSmall8 / border 2 primary / 选中 primaryContainer */
  @Builder
  TimeSelector(isHour: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Text(tpPad2(isHour ? tpHourForDisplay(this.hour, true) : this.minute))
        .fontSize(SleepyTypography.displayLarge.fontSize)
        .lineHeight(SleepyTypography.displayLarge.lineHeight)
        .fontColor(this.selectorContentColor(isHour));
    }
    .width(TP_TIME_SELECTOR_W)
    .height(TP_TIME_SELECTOR_H)
    .borderRadius(TP_TIME_SELECTOR_CORNER)
    .backgroundColor(this.selectorContainerColor(isHour))
    .border({ width: 2, color: colors(this.isDark).primary })
    .onClick((): void => {
      this.onSelectorTap(isHour ? TP_SELECTION_HOUR : TP_SELECTION_MINUTE);
    });
  }

  private selectorSelected(isHour: boolean): boolean {
    return isHour ? this.selection === TP_SELECTION_HOUR : this.selection === TP_SELECTION_MINUTE;
  }

  private selectorContainerColor(isHour: boolean): ResourceColor {
    // isValid 恒 true; false 分支 errorContainer (tpkt:11995-12050, 本仓不可达)
    return this.selectorSelected(isHour)
      ? colors(this.isDark).primaryContainer
      : colors(this.isDark).surfaceContainerHighest;
  }

  private selectorContentColor(isHour: boolean): ResourceColor {
    return this.selectorSelected(isHour)
      ? colors(this.isDark).onPrimaryContainer
      : colors(this.isDark).onSurface;
  }

  /**
   * ClockFace: 底圆+selector 走 Canvas (drawSelector 六步),
   * 数字随画布绘制 (CircularLayout 公式, 恒 onSurface, Crossfade alpha 双档叠加);
   * 上层透明 Text 只供读屏; 手势 onTouch (IntRangeSlider 同款)。
   */
  @Builder
  ClockFace() {
    Stack({ alignContent: Alignment.TopStart }) {
      Canvas(this.canvasCtx)
        .width(this.faceSize)
        .height(this.faceSize)
        .onReady((): void => {
          this.canvasReady = true;
          this.draw();
        })
        .gesture(PanGesture({ distance: 1 }))
        .onTouch((event: TouchEvent): void => {
          this.handleTouch(event);
        });
      // 小时面 (外圈 Hours%12 显示 + 内圈 ExtraHours; is24Hour=true 外圈显示原值)
      ForEach(tpHours(), (h: number, i: number) => {
        this.ClockNumber(`${tpOuterLabel(h, true, TP_SELECTION_HOUR) === 0 ? 12 : tpOuterLabel(h, true, TP_SELECTION_HOUR)}`,
          i, false, h, false);
      }, (h: number, i: number) => `h${i}`);
      ForEach(tpExtraHours(), (h: number, i: number) => {
        this.ClockNumber(`${h}`, i, true, h, false);
      }, (h: number, i: number) => `x${i}`);
      // 分钟面
      ForEach(tpMinutes(), (m: number, i: number) => {
        this.ClockNumber(`${m}`, i, false, m, true);
      }, (m: number, i: number) => `m${i}`);
    }
    .width(this.faceSize)
    .height(this.faceSize);
  }

  /** ClockText: 48 盒 bodyLarge16/24; 显示由画布完成, 此层透明, 只供读屏聚焦与点击 */
  @Builder
  ClockNumber(label: string, index: number, inner: boolean, value: number, minuteFace: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Text(label)
        .fontSize(SleepyTypography.bodyLarge.fontSize)
        .lineHeight(SleepyTypography.bodyLarge.lineHeight)
        .fontColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.None);
    }
    .width(48)
    .height(48)
    .position(this.numberPos(index, inner))
    .hitTestBehavior(HitTestMode.None)
    .accessibilityGroup(true)
    .accessibilityText(this.numberDescription(value, minuteFace))
    .accessibilityLevel(minuteFace === (this.minuteFaceAlpha > this.hourFaceAlpha) ? 'yes' : 'no-hide-descendants')
    .onClick((): void => {
      this.onNumberTap(index, inner);
    });
  }

  private numberPos(index: number, inner: boolean): Position {
    const pos = tpCircularLayoutPos(index, 12, this.faceSize,
      inner ? TP_INNER_RATIO : TP_OUTER_RATIO, 48, 48);
    return { x: pos[0], y: pos[1] };
  }
}
