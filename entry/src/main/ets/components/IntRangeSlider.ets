/**
 * IntRangeSlider — MD3 双头整数区间滑杆 (共享组件)
 * 1:1 对齐 Android ui/component/IntRangeSlider.kt + GlassSlider.kt 非玻璃分支
 * (material3 1.5.0-rc01 RangeSlider, 几何/颜色全部 javap 字节码实证):
 *   - 结构: Column spacedBy4 { Row SpaceBetween(可选 label + summary labelLarge14
 *     SemiBold onSurface) + hasTwoStops 才渲染滑杆 } — 无两端数字读数 (Android 无)
 *   - 轨道: h16 全圆角; inactive=secondaryContainer, active=primary;
 *     thumb 4×44 CornerFull primary, 按压/拖动期宽减半 2×44 (ThumbContent
 *     interactions.isNotEmpty → width/2); thumbTrackGap=6, 内侧角 2
 *   - 端点: stop indicator 4dp 圆 secondaryContainer, 圆心 = 轨道端 ±6
 *   - 档位: steps=max-min-1; 中间 tick 4dp 圆, 选中区间内 primary 否则
 *     secondaryContainer (与 inactive 轨同色, 视觉不可见 — 与 M3 一致)
 *   - 手势: 按下吸附最近拇指 (compareOffsets, 平局取手指所在一侧能移动的端);
 *     拖动为相对位移 (rawOffset+dx, captureThumb), 非绝对跳变; 纯竖向拖不改值
 *     (sliderFrameDecision |dy|>|dx| 拦); 轻点 (无横向拖) 不吸附 (detectTapGestures
 *     只 onPress, 无 onTap)
 *   - 双拇指不交叉/不越界 (snapRangeToInt: start coerceIn(min,max), end coerceIn(start,max))
 *   - 原值幽灵 (MaterialSliderGhost): 轨道段 h16 全圆角 primary@0.25 +
 *     两端 4×44 全圆角细条 primary@0.40; x 用 materialSliderGhostX
 *     (thumb 4 / track 16, steps 中间档 corner 偏移); 拖回初值即消, 0=无基线
 *   - 只有一个可选档位 (max<=min) 退化成静态读数 (hasTwoStops=false)
 * 消费点: AddCoursePage (周次/节次), OccurrenceEditorSheet (单次课节次)。
 */
import { WakeUpColorScheme, SleepyTypography, colors } from '../theme/Theme';
import { sleepyPopupTransition } from './SleepyMotion';

/** M3 MaterialSliderGhost alpha 叠色: primary@alpha → #AARRGGBB */
function ghostColor(color: string, alpha: string): string {
  const normalized: string = color.toUpperCase();
  if (normalized.length === 9 && normalized.startsWith('#')) {
    return '#' + alpha + normalized.slice(3);
  }
  if (normalized.length === 7 && normalized.startsWith('#')) {
    return '#' + alpha + normalized.slice(1);
  }
  return color;
}

/**
 * materialSliderGhostX (IntRangeSlider.kt:127-141) 1:1:
 * trackWidth = nodeWidth - thumbWidth; corner = trackHeight/2;
 * steps>0 且非端点 → round((trackWidth-2*corner)*f)+corner, 否则 round(trackWidth*f);
 * 返回 thumbWidth/2 + offset。
 */
export function materialSliderGhostX(nodeWidth: number, frac: number, steps: number,
  thumbWidth: number, trackHeight: number): number {
  const f: number = Math.max(0, Math.min(1, frac));
  const trackWidth: number = nodeWidth - thumbWidth;
  const corner: number = trackHeight / 2;
  const offset: number = steps > 0 && f !== 0 && f !== 1
    ? Math.round((trackWidth - 2 * corner) * f) + corner
    : Math.round(trackWidth * f);
  return thumbWidth / 2 + offset;
}

/**
 * 按下时抓哪个拇指 (1=起点 2=终点) — 抓近的; 两拇指等距 (含重叠) 时,
 * 手指在起点左侧抓起点, 否则抓终点。反过来取会抓到不能朝手指方向移动的那一个,
 * 两拇指重叠后就再也拖不开。
 */
export function pickRangeThumb(startOffset: number, endOffset: number, x: number): number {
  const ds: number = Math.abs(startOffset - x);
  const de: number = Math.abs(endOffset - x);
  if (ds !== de) {
    return ds < de ? 1 : 2;
  }
  return x < startOffset ? 1 : 2;
}

/** sliderFrameDecision (IntRangeSlider.kt:158-160): 纵向占优帧拦, 其余放行 */
export function sliderFrameVeto(deltaX: number, deltaY: number): boolean {
  return Math.abs(deltaY) > Math.abs(deltaX);
}

@Component
export struct IntRangeSlider {
  @Prop summary: string = '';
  /** Android label: String? = null — 非空时 Row 左侧 labelLarge onSurfaceVariant */
  @Prop label: string = '';
  @Prop @Watch('syncValues') minValue: number = 1;
  @Prop @Watch('syncValues') maxValue: number = 30;
  @Prop @Watch('syncValues') startValue: number = 1;
  @Prop @Watch('syncValues') endValue: number = 1;
  /** Android initialStart/initialEnd; zero means a new card with no baseline. */
  @Prop @Watch('syncValues') initialStart: number = 0;
  @Prop @Watch('syncValues') initialEnd: number = 0;
  /** 画布内容不参与状态重绘, 深浅色切换后要主动重画 */
  @Prop @Watch('redrawAll') isDark: boolean = false;
  @State internalStart: number = 1;
  @State internalEnd: number = 1;
  @State trackWidth: number = 0;
  /** 1=start 2=end; 0=未按压。按压期该拇指宽减半 (M3 ThumbContent interactions) */
  @State private activeThumb: number = 0;
  @State private ghostVisible: boolean = false;
  private canvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();
  /** 相对拖动锚 (captureThumb): 按下时 rawOffset 与手指 x, Move 用 dx 增量 */
  private dragAnchorX: number = 0;
  private dragAnchorOffset: number = 0;
  private lastTouchX: number = 0;
  private lastTouchY: number = 0;
  private dragMoved: boolean = false;
  onValueChange?: (start: number, end: number) => void;

  aboutToAppear(): void {
    this.syncValues();
  }

  private syncValues(): void {
    const min: number = Math.min(this.minValue, this.maxValue);
    const max: number = Math.max(this.minValue, this.maxValue);
    const shownStart: number = Math.max(min, Math.min(this.startValue, max));
    const shownEnd: number = Math.max(shownStart, Math.min(this.endValue, max));
    this.internalStart = shownStart;
    this.internalEnd = shownEnd;
    this.syncGhostVisibility();
    this.draw();
  }

  private redrawAll(): void {
    this.draw();
    this.drawGhost();
  }

  private steps(): number {
    return Math.max(0, this.maxValue - this.minValue - 1);
  }

  private fractionOf(value: number): number {
    const span: number = this.maxValue - this.minValue;
    if (span <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, (value - this.minValue) / span));
  }

  /**
   * 拇指中心 x — RangeSliderImpl measure (字节码):
   * trackWidth = W - 4; corner = 8; steps>0 且非端点 →
   * round((trackWidth-16)*f)+8, 否则 round(trackWidth*f); x = 2 + offset。
   * 与 materialSliderGhostX(thumb 4, track 16) 同式。
   */
  private thumbCenterX(value: number): number {
    return materialSliderGhostX(this.trackWidth, this.fractionOf(value), this.steps(), 4, 16);
  }

  /** rawOffset ↔ 值: offset 域 [2, W-2] 线性映射 min..max (scaleToUserValue) */
  private offsetToValue(offset: number): number {
    const width: number = Math.max(this.trackWidth, 4);
    const minPx: number = 2;
    const maxPx: number = width - 2;
    const clamped: number = Math.max(minPx, Math.min(offset, maxPx));
    const frac: number = (clamped - minPx) / Math.max(maxPx - minPx, 1);
    return this.minValue + frac * (this.maxValue - this.minValue);
  }

  private valueToOffset(value: number): number {
    const width: number = Math.max(this.trackWidth, 4);
    return 2 + this.fractionOf(value) * (width - 4);
  }

  /** snapValueToTick: 吸附最近整数档 (steps 档把轨道均分), 再夹域 */
  private snapValue(value: number): number {
    const rounded: number = Math.round(value);
    return Math.max(this.minValue, Math.min(rounded, this.maxValue));
  }

  private emitValues(startRaw: number, endRaw: number): void {
    const boundedStart: number = this.snapValue(startRaw);
    const boundedEnd: number = Math.max(boundedStart, this.snapValue(endRaw));
    if (boundedStart === this.internalStart && boundedEnd === this.internalEnd) {
      return;
    }
    this.internalStart = boundedStart;
    this.internalEnd = boundedEnd;
    this.syncGhostVisibility();
    if (this.onValueChange !== undefined) {
      this.onValueChange(boundedStart, boundedEnd);
    }
    this.draw();
  }

  private syncGhostVisibility(): void {
    if (this.initialStart <= 0 || this.initialEnd <= 0) {
      this.ghostVisible = false;
      return;
    }
    const min: number = Math.min(this.minValue, this.maxValue);
    const max: number = Math.max(this.minValue, this.maxValue);
    const gs: number = Math.max(min, Math.min(this.initialStart, max));
    const ge: number = Math.max(gs, Math.min(this.initialEnd, max));
    this.ghostVisible = gs !== this.internalStart || ge !== this.internalEnd;
  }

  private handleTouch(event: TouchEvent): void {
    const touch: TouchObject | undefined = event.touches.length > 0
      ? event.touches[0]
      : (event.changedTouches.length > 0 ? event.changedTouches[0] : undefined);
    if (touch === undefined) {
      return;
    }
    if (event.type === TouchType.Down) {
      // compareOffsets: 距哪个 rawOffset 近抓哪个; 平局见 pickRangeThumb
      const startOffset: number = this.valueToOffset(this.internalStart);
      const endOffset: number = this.valueToOffset(this.internalEnd);
      this.activeThumb = pickRangeThumb(startOffset, endOffset, touch.x);
      this.dragAnchorX = touch.x;
      this.dragAnchorOffset = this.activeThumb === 1 ? startOffset : endOffset;
      this.lastTouchX = touch.x;
      this.lastTouchY = touch.y;
      this.dragMoved = false;
      // captureThumb: 按下即 onDrag(rawOffset - 手指x) → 吸附到手指处档位
      this.applyDrag(touch.x);
      this.draw();
    } else if (event.type === TouchType.Move) {
      const dx: number = touch.x - this.lastTouchX;
      const dy: number = touch.y - this.lastTouchY;
      this.lastTouchX = touch.x;
      this.lastTouchY = touch.y;
      // sliderFreezePageScroll Initial pass: 纵向占优帧位移读 0 (拇指 Y 免疫)
      if (sliderFrameVeto(dx, dy)) {
        return;
      }
      this.dragMoved = true;
      this.applyDrag(touch.x);
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.activeThumb = 0;
      this.draw();
    }
  }

  /** 相对拖动: rawOffset = 锚 offset + (x - 锚 x), 换算值后吸附; 另端夹住不交叉 */
  private applyDrag(x: number): void {
    const offset: number = this.dragAnchorOffset + (x - this.dragAnchorX);
    const value: number = this.offsetToValue(offset);
    if (this.activeThumb === 1) {
      this.emitValues(Math.min(value, this.internalEnd), this.internalEnd);
    } else if (this.activeThumb === 2) {
      this.emitValues(this.internalStart, Math.max(value, this.internalStart));
    }
  }

  private draw(): void {
    const width: number = this.canvasContext.width;
    const height: number = this.canvasContext.height;
    if (width <= 0 || height <= 0) {
      return;
    }
    const y: number = height / 2;
    const palette: WakeUpColorScheme = colors(this.isDark);
    this.canvasContext.clearRect(0, 0, width, height);
    const startX: number = this.thumbCenterX(this.internalStart);
    const endX: number = this.thumbCenterX(this.internalEnd);
    const trackH: number = 16;
    const gap: number = 6;
    const insideCorner: number = 2;

    // ── 轨道 (SliderDefaults.Track, h16): inactive 左段 [0, startX-2-gap]
    // 右段 [endX+2+gap, W]; active [startX+2+gap, endX-2-gap]。
    // 外端全圆角 8, 拇指侧内角 2 (trackInsideCornerSize)。
    const leftEnd: number = startX - 2 - gap;
    const rightStart: number = endX + 2 + gap;
    const activeStart: number = startX + 2 + gap;
    const activeEnd: number = endX - 2 - gap;
    this.canvasContext.fillStyle = palette.secondaryContainer;
    if (leftEnd > 0) {
      this.roundRectPath(0, y - trackH / 2, leftEnd, trackH, 8, insideCorner);
      this.canvasContext.fill();
    }
    if (rightStart < width) {
      this.roundRectPath(rightStart, y - trackH / 2, width - rightStart, trackH, insideCorner, 8);
      this.canvasContext.fill();
    }
    if (activeEnd > activeStart) {
      this.canvasContext.fillStyle = palette.primary;
      this.roundRectPath(activeStart, y - trackH / 2, activeEnd - activeStart, trackH,
        insideCorner, insideCorner);
      this.canvasContext.fill();
    }

    // ── 档位 tick (steps 中间档): 4dp 圆, 选中区间内 primary 否则 secondaryContainer
    // (与 inactive 轨同色 — M3 默认视觉即如此, 不另造对比色)
    const steps: number = this.steps();
    if (steps > 0) {
      for (let i = 1; i <= steps; i++) {
        const f: number = i / (steps + 1);
        const tx: number = materialSliderGhostX(width, f, steps, 4, trackH);
        const tickValue: number = this.minValue + f * (this.maxValue - this.minValue);
        const inRange: boolean = tickValue >= this.internalStart && tickValue <= this.internalEnd;
        this.canvasContext.fillStyle = inRange ? palette.primary : palette.secondaryContainer;
        this.canvasContext.beginPath();
        this.canvasContext.arc(tx, y, 2, 0, Math.PI * 2);
        this.canvasContext.fill();
      }
    }

    // ── 端点 stop indicator: 4dp 圆 secondaryContainer, 圆心 = 轨道端 ±6
    this.canvasContext.fillStyle = palette.secondaryContainer;
    this.canvasContext.beginPath();
    this.canvasContext.arc(gap, y, 2, 0, Math.PI * 2);
    this.canvasContext.fill();
    this.canvasContext.beginPath();
    this.canvasContext.arc(width - gap, y, 2, 0, Math.PI * 2);
    this.canvasContext.fill();

    // ── 拇指: 4×44 CornerFull primary; 按压/拖动期宽减半 2×44 (ThumbContent)
    const startW: number = this.activeThumb === 1 ? 2 : 4;
    const endW: number = this.activeThumb === 2 ? 2 : 4;
    this.canvasContext.fillStyle = palette.primary;
    this.roundRectPath(startX - startW / 2, y - 22, startW, 44, startW / 2, startW / 2);
    this.canvasContext.fill();
    this.roundRectPath(endX - endW / 2, y - 22, endW, 44, endW / 2, endW / 2);
    this.canvasContext.fill();
  }

  /** 左右不同圆角的矩形路径 (Canvas roundRect 不支持逐角, 用 arcTo 拼) */
  private roundRectPath(x: number, y: number, w: number, h: number,
    leftRadius: number, rightRadius: number): void {
    const lr: number = Math.min(leftRadius, w / 2, h / 2);
    const rr: number = Math.min(rightRadius, w / 2, h / 2);
    this.canvasContext.beginPath();
    this.canvasContext.moveTo(x + lr, y);
    this.canvasContext.lineTo(x + w - rr, y);
    this.canvasContext.arcTo(x + w, y, x + w, y + rr, rr);
    this.canvasContext.lineTo(x + w, y + h - rr);
    this.canvasContext.arcTo(x + w, y + h, x + w - rr, y + h, rr);
    this.canvasContext.lineTo(x + lr, y + h);
    this.canvasContext.arcTo(x, y + h, x, y + h - lr, lr);
    this.canvasContext.lineTo(x, y + lr);
    this.canvasContext.arcTo(x, y, x + lr, y, lr);
    this.canvasContext.closePath();
  }

  /** 幽灵几何 (MaterialSliderGhost): 段 h16 全圆角 + 两端 4×44 细条 */
  private ghostGeometry(): number[] {
    const min: number = Math.min(this.minValue, this.maxValue);
    const max: number = Math.max(this.minValue, this.maxValue);
    const gs: number = Math.max(min, Math.min(this.initialStart, max));
    const ge: number = Math.max(gs, Math.min(this.initialEnd, max));
    const sx: number = materialSliderGhostX(this.trackWidth, this.fractionOf(gs), this.steps(), 4, 16);
    const ex: number = materialSliderGhostX(this.trackWidth, this.fractionOf(ge), this.steps(), 4, 16);
    return [sx, ex];
  }

  build() {
    // Android IntRangeSlider.kt:76-108: Column spacedBy4 { Row SpaceBetween
    // (label labelLarge onSurfaceVariant + summary labelLarge SemiBold onSurface);
    // hasTwoStops 才画滑杆 } — 无两端数字读数
    Column({ space: 4 }) {
      Row() {
        if (this.label.length > 0) {
          Text(this.label)
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .lineHeight(SleepyTypography.labelLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant);
          Blank();
        }
        Text(this.summary)
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .lineHeight(SleepyTypography.labelLarge.lineHeight)
          .fontWeight(600)
          .fontColor(colors(this.isDark).onSurface);
      }
      .width('100%')
      .alignItems(VerticalAlign.Center);
      // Android IntRangeSlider.kt:70 hasTwoStops = maxValue >= minValue + 1:
      // 只有一个可选档位时退化成静态读数, 不画轨道不吃手势。
      if (this.maxValue >= this.minValue + 1) {
        Stack({ alignContent: Alignment.Start }) {
          Canvas(this.canvasContext)
            .width('100%')
            .height(44)
            // minimumInteractiveComponentSize: 触达区扩到 48 (视觉仍 44)
            .responseRegion({ x: 0, y: -2, width: '100%', height: 48 })
            .accessibilityText(this.label.length > 0 ? `${this.label} ${this.summary}` : this.summary)
            .onAreaChange((_oldArea: Area, newArea: Area): void => {
              this.trackWidth = Number(newArea.width);
              this.syncGhostVisibility();
              this.draw();
            })
            .onReady((): void => {
              this.trackWidth = Number(this.canvasContext.width);
              this.draw();
            })
            .onTouch((event: TouchEvent): void => {
              this.handleTouch(event);
            });
          // MaterialSliderGhost: AnimatedVisibility(sleepyPopupEnter/Exit),
          // 纯装饰不吃手势 (hitTestBehavior None)
          if (this.ghostVisible) {
            Canvas(this.ghostContext)
              .width('100%')
              .height(44)
              .hitTestBehavior(HitTestMode.None)
              .transition(sleepyPopupTransition())
              .onAreaChange((_oldArea: Area, newArea: Area): void => {
                this.drawGhost();
              })
              .onReady((): void => {
                this.drawGhost();
              });
          }
        }
        .width('100%')
        .height(44);
      }
    }
    .width('100%');
  }

  private ghostContext: CanvasRenderingContext2D = new CanvasRenderingContext2D();

  private drawGhost(): void {
    const width: number = this.ghostContext.width;
    const height: number = this.ghostContext.height;
    if (width <= 0 || height <= 0 || !this.ghostVisible) {
      return;
    }
    const palette: WakeUpColorScheme = colors(this.isDark);
    const y: number = height / 2;
    const pos: number[] = this.ghostGeometry();
    const sx: number = pos[0];
    const ex: number = pos[1];
    this.ghostContext.clearRect(0, 0, width, height);
    // 轨道段: primary@0.25 h16 全圆角 (kt MaterialSliderGhost range=true)
    if (Math.abs(ex - sx) >= 1) {
      this.ghostContext.fillStyle = ghostColor(palette.primary, '40');
      this.ghostContext.beginPath();
      const x0: number = Math.min(sx, ex);
      const w: number = Math.abs(ex - sx);
      this.ghostContext.moveTo(x0 + 8, y - 8);
      this.ghostContext.arcTo(x0 + w, y - 8, x0 + w, y + 8, 8);
      this.ghostContext.arcTo(x0 + w, y + 8, x0, y + 8, 8);
      this.ghostContext.arcTo(x0, y + 8, x0, y - 8, 8);
      this.ghostContext.arcTo(x0, y - 8, x0 + w, y - 8, 8);
      this.ghostContext.closePath();
      this.ghostContext.fill();
    }
    // 两端细条: primary@0.40 4×44 全圆角
    this.ghostContext.fillStyle = ghostColor(palette.primary, '66');
    for (const cx of [sx, ex]) {
      this.ghostContext.beginPath();
      this.ghostContext.moveTo(cx - 2 + 2, y - 22);
      this.ghostContext.arcTo(cx + 2, y - 22, cx + 2, y + 22, 2);
      this.ghostContext.arcTo(cx + 2, y + 22, cx - 2, y + 22, 2);
      this.ghostContext.arcTo(cx - 2, y + 22, cx - 2, y - 22, 2);
      this.ghostContext.arcTo(cx - 2, y - 22, cx + 2, y - 22, 2);
      this.ghostContext.closePath();
      this.ghostContext.fill();
    }
  }
}
