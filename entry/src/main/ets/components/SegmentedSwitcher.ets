/**
 * SegmentedSwitcher — 分段选择器
 * 1:1 翻译 SegmentedSwitcher.kt (581 lines) 双分支:
 * classic (kt:219-264 else 侧):
 *   容器 surfaceContainer (调用方嵌卡时传 containerHighest 降一级), 高 44, 圆角 14, 内距 4;
 *   thumb = secondaryContainer 色块 (高 36 = 44−2×4, 圆角 12 = kt:220 restingShape),
 *   弹簧滑移 (SleepyThumbSpring);
 *   文字 labelLarge 14sp, 选中 SemiBold / 未选中 Medium;
 *   字色按「字符矩形 ∩ thumb 矩形」覆盖率 lerp — 色块扫过哪个字哪个字变色 (segmentLabelColor);
 *   badge: labelSmall 11sp Bold, 4/1 内距, 4 圆角, 选中 accent@0.14 底 + accent 字。
 * glass (kt:219-264 glassActive 侧):
 *   trackShape/restingShape = RoundedCornerShape(50) 百分比胶囊;
 *   verticalInset 2 / horizontalInset 0 / lensInset 2 (kt:221/259/260);
 *   容器 surfaceContainerHigh (kt:370, containerColor 覆写优先);
 *   visualHeight = max(32, 文字高+4) (kt:255), 外层高 = max(occupiedHeight?:48, visualHeight) (kt:264);
 *   轨道在外层内垂直居中 (kt:484 trackHeight ≤ height), 点击区 = 外层全高 (kt:486);
 *   badge 9sp/11lh Bold (kt:223-227);
 *   光学 lens 折射/lift 是 Android 玻璃专属, 鸿蒙对位 resting 色块 (平台差异如实记录)。
 */

import { SleepyShapes, SleepyTypography, colors } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { sleepyThumbSpring, intervalCoverage, sleepyColorLerp } from './SleepyMotion';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';

@Component
export struct SegmentedSwitcher {
  @Prop labels: string[] = [];
  @Prop @Watch('syncThumb') selectedIndex: number = 0;
  @Prop isDark: boolean = false;
  onSelect?: (index: number) => void;

  /**
   * 可选徽标 — 与 labels 同序, 空串不渲染。对齐 Android SegmentOption.badge
   * (「实验」胶囊): labelSmall 11sp 粗体, 4dp 水平 / 1dp 垂直内边距, 4dp 圆角,
   * 选中态 accent 14% 底 + accent 字, 未选中态 中性色 8% 底。
   */
  @Prop badges: string[] = [];
  /** Android containerColor = surfaceContainerHighest (嵌进 surfaceContainer 卡片时降一级保对比) */
  @Prop containerHighest: boolean = false;
  /** Android occupiedHeight (kt:155/264): glass 外层占位高, 0 = 未传 → 48; classic 恒 44 忽略 */
  @Prop occupiedHeight: number = 0;
  /** Android trackHeight: glass 轨道最小高, 0 = 未传 → 32; classic 恒 44 忽略 */
  @Prop requestedTrackHeight: number = 0;

  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  /** thumb 弹簧位置 (段索引坐标系) — Android classicPosition Animatable 同义 */
  @State private thumbPos: number = 0;
  /** 轨道实测宽 (扣内距) */
  @State private trackWidth: number = 0;
  private appeared: boolean = false;

  aboutToAppear(): void {
    this.thumbPos = this.selectedIndex;
    this.appeared = true;
  }

  /** 选中项由外部改变 (恢复默认、返回页面重读) 时滑块跟着走, 不等尺寸变化 */
  private syncThumb(): void {
    if (this.thumbPos !== this.selectedIndex) {
      this.thumbPos = this.selectedIndex;
    }
  }

  private badgeAt(index: number): string {
    return index < this.badges.length ? this.badges[index] : '';
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /** glass visualHeight = max(trackHeight?:32, 最高文字行高 + 2×verticalInset) (kt:255) */
  private visualHeight(): number {
    if (!this.glass()) {
      return 44;
    }
    let maxTextH: number = 0;
    const mu = this.getUIContext().getMeasureUtils();
    for (let i = 0; i < this.labels.length; i++) {
      const size: SizeOptions = mu.measureTextSize({
        textContent: this.labels[i],
        fontSize: SleepyTypography.labelLarge.fontSize,
        fontWeight: this.selectedIndex === i ? 600 : 500
      });
      const h: number = px2vp(Number(size.height));
      if (h > maxTextH) {
        maxTextH = h;
      }
    }
    return Math.max(this.requestedTrackHeight > 0 ? this.requestedTrackHeight : 32, maxTextH + 4);
  }

  /** 外层高: glass = max(occupiedHeight?:trackHeight?:48, visualHeight); classic 44 (kt:264) */
  private outerHeight(): number {
    if (!this.glass()) {
      return 44;
    }
    const fallback: number = this.requestedTrackHeight > 0 ? this.requestedTrackHeight : 48;
    const occupied: number = this.occupiedHeight > 0 ? this.occupiedHeight : fallback;
    return Math.max(occupied, this.visualHeight());
  }

  /** 轨道高: glass = min(visualHeight, 外层); classic = 外层 (kt:484) */
  private trackHeight(): number {
    return this.glass() ? Math.min(this.visualHeight(), this.outerHeight()) : 44;
  }

  private vInset(): number {
    return this.glass() ? 2 : 4;
  }

  private hInset(): number {
    return this.glass() ? 0 : 4;
  }

  private lensInset(): number {
    return this.glass() ? 2 : 0;
  }

  private seatWidth(): number {
    return this.labels.length > 0 ? this.trackWidth / this.labels.length : 0;
  }

  /** 单段文字可用宽: 两侧各留 4, 有徽标时再让出徽标的位置 */
  private labelMaxWidth(index: number): number | string {
    const seat: number = this.seatWidth();
    return seat > 0 ? Math.max(0, seat - 8 - (this.badgeAt(index) !== '' ? 40 : 0)) : '100%';
  }

  private thumbLeft(): number {
    return this.hInset() + this.lensInset() + this.thumbPos * this.seatWidth();
  }

  private thumbWidth(): number {
    return Math.max(0, this.seatWidth() - this.lensInset() * 2);
  }

  private thumbHeight(): number {
    return this.trackHeight() - this.vInset() * 2;
  }

  private thumbRadius(): number | string {
    return this.glass() ? '50%' : 12;
  }

  private trackRadius(): number | string {
    return this.glass() ? '50%' : SleepyShapes.large;
  }

  private trackColor(): string {
    if (this.containerHighest) {
      return colors(this.isDark).surfaceContainerHighest;
    }
    return this.glass() ? colors(this.isDark).surfaceContainerHigh : colors(this.isDark).surfaceContainer;
  }

  /** 轨道 y = (外层−轨道)/2 居中 (kt:497 track.placeRelative) */
  private trackTop(): number {
    return (this.outerHeight() - this.trackHeight()) / 2;
  }

  /** 字符级覆盖着色 — Android segmentLabelColor: 文字居中后逐字与 thumb 求交 (这里按整词近似包络) */
  private labelColor(index: number): string {
    const seat: number = this.seatWidth();
    if (seat <= 0 || this.trackWidth <= 0) {
      return this.selectedIndex === index
        ? colors(this.isDark).onSecondaryContainer : colors(this.isDark).onSurfaceVariant;
    }
    const mu = this.getUIContext().getMeasureUtils();
    const size: SizeOptions = mu.measureTextSize({
      textContent: this.labels[index],
      fontSize: SleepyTypography.labelLarge.fontSize,
      fontWeight: this.selectedIndex === index ? 600 : 500
    });
    const textW: number = px2vp(Number(size.width));
    const segStart: number = index * seat + (seat - textW) / 2;
    const thumbStart: number = this.thumbPos * seat;
    const coverage: number = intervalCoverage(thumbStart, thumbStart + seat, segStart, segStart + textW);
    return sleepyColorLerp(colors(this.isDark).onSurfaceVariant, colors(this.isDark).onSecondaryContainer, coverage);
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      // 轨道底 — glass surfaceContainerHigh / classic surfaceContainer (kt:370),
      // glass 轨道高 = visualHeight 且在外层内居中 (kt:484/497)
      Row()
        .width('100%')
        .height(this.trackHeight())
        .borderRadius(this.trackRadius())
        .backgroundColor(this.trackColor())
        .position({ x: 0, y: this.trackTop() })
        .hitTestBehavior(HitTestMode.None);
      // thumb 色块 — 弹簧滑移; classic restingShape r12 / glass r50% 胶囊 (kt:220),
      // 高 = 轨道高 − 2×verticalInset (classic 36 / glass visual−4), glass 左右各再缩 lensInset2 (kt:260/380)
      Row()
        .width(this.thumbWidth())
        .height(this.thumbHeight())
        .borderRadius(this.thumbRadius())
        .backgroundColor(colors(this.isDark).secondaryContainer)
        .position({ x: this.thumbLeft(), y: this.trackTop() + this.vInset() })
        .animation({ curve: sleepyThumbSpring() })
        .hitTestBehavior(HitTestMode.None);
      Row() {
        ForEach(this.labels, (label: string, index: number) => {
          Row({ space: 4 }) {
            Text(label)
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontWeight(this.selectedIndex === index ? 600 : FontWeight.Medium)
              .fontColor(this.labelColor(index))
              // 段放不下时缩小字号, 文字始终留在色块里
              .maxLines(1)
              .minFontSize(10)
              .maxFontSize(SleepyTypography.labelLarge.fontSize)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.labelMaxWidth(index) })
              .textAlign(TextAlign.Center);
            if (this.badgeAt(index) !== '') {
              Text(this.badgeAt(index))
                .fontSize(this.glass() ? 9 : 11)
                .lineHeight(this.glass() ? 11 : 15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.selectedIndex === index ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.selectedIndex === index
                  ? withAlpha(colors(this.isDark).primary, 0.14)
                  : withAlpha(colors(this.isDark).onSurfaceVariant, 0.08));
            }
          }
            .justifyContent(FlexAlign.Center)
            .layoutWeight(1)
            .height('100%')
            .onClick(() => {
              if (this.onSelect && index !== this.selectedIndex) {
                this.thumbPos = index;
                this.onSelect(index);
              }
            });
        }, (label: string) => label);
      }
      .width('100%')
      .height('100%')
      // 点击区 = 外层全高 (kt:486 clickHeight = height), 文字垂直居中即轨道中心
      // (轨道在外层内居中, kt:497); 水平内距 classic 4 / glass 0 (kt:259)
      .padding({ left: this.hInset(), right: this.hInset() });
    }
    .width('100%')
    .height(this.outerHeight())
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width) - this.hInset() * 2;
      if (w > 0 && w !== this.trackWidth) {
        this.trackWidth = w;
      }
      if (this.appeared && this.thumbPos !== this.selectedIndex) {
        this.thumbPos = this.selectedIndex;
      }
    });
  }
}
