/**
 * EdgePeek — 拖课到周缘自动翻页的边缘窥视预览条
 * 1:1 翻译 ui/component/EdgePeek.kt (135L)
 *
 * Android 消费方映射 (grep 实测):
 *   - ui/component/CourseTableView.kt:1469/1477  FloatEdgePeek(左/右) — 浮卡拖拽驻留翻页预览
 *   - ui/component/CourseTableView.kt:894-895    FLOAT_EDGE_DWELL_MS 驻留计时
 *   - ui/component/FloatDragGeometry.kt:32/35/36 FLOAT_EDGE_SLOP_DP / FLOAT_EDGE_ZONE_DP 判区
 *   - ui/screen/schedule/ScheduleScreen.kt:509-510 FLOAT_PAGE_ANIM_MS + FLOAT_PAGE_EASING 翻页动画
 * 鸿蒙端接线已完成 (grep 实测): components/FloatDragLayer.ets:35-37 导入本组件与
 * FLOAT_EDGE_ZONE_DP / FLOAT_EDGE_DWELL_MS 等常量, :222/264-266 消费判区/驻留计时,
 * :813-831 渲染左右 FloatEdgePeek 预览条; pages/SchedulePage.ets 提供翻页动画接线。
 */
import { curves } from '@kit.ArkUI';
import { colors } from '../theme/Theme';

/** 边缘触发区宽度 dp (EdgePeek.kt:45, 2026-10-30 用户裁决) */
export const FLOAT_EDGE_ZONE_DP: number = 10;
/** 驻留换页时长 ms (EdgePeek.kt:46) */
export const FLOAT_EDGE_DWELL_MS: number = 500;
/** 驻留计时采样间隔 (EdgePeek.kt:48) */
export const FLOAT_EDGE_DWELL_STEP_MS: number = 50;
/** 翻页动画时长 ms (EdgePeek.kt:49) */
export const FLOAT_PAGE_ANIM_MS: number = 300;
/** 吸附跳格动画时长 ms (EdgePeek.kt:59) */
export const FLOAT_SNAP_ANIM_MS: number = 150;
/** 预览条淡入起点进度 (EdgePeek.kt:60) */
export const FLOAT_PEEK_FADE_START: number = 0.35;
/** 预览条入场缩放 (EdgePeek.kt:61) */
export const FLOAT_PEEK_ENTER_SCALE: number = 1.10;
/** 防误触水平位移 dp (EdgePeek.kt:63) */
export const FLOAT_EDGE_SLOP_DP: number = 8;

/** 翻页动画曲线 (0.1,0.1,0,1) — 预测性返回官方规格 (EdgePeek.kt:64) */
export function floatPageEasing(): ICurve {
  return curves.cubicBezierCurve(0.1, 0.1, 0.0, 1.0);
}

/** 目标页课列剪影三根短条的宽度比 (EdgePeek.kt:125) */
const PEEK_STRIPE_WIDTHS: number[] = [0.9, 0.6, 0.75];

/** '#RRGGBB' -> '#AARRGGBB' (与 FloatDragLayer.ets 同一口径) */
function withAlpha(hex: string, alphaHex: string): string {
  if (hex.length === 7) {
    return '#' + alphaHex + hex.substring(1);
  }
  return hex;
}

/**
 * 周缘的「这一页即将翻过去」预览条 — 仿预测性返回的目标页窥视 (EdgePeek.kt:73-135)。
 * 驻留进度从 FLOAT_PEEK_FADE_START 起淡入; 缩放从 FLOAT_PEEK_ENTER_SCALE 收敛到 1
 * (锚点在外缘侧); blocked = 学期边界: 固定低透明度示形, 永不触发翻页 (kt:70)。
 * 纯装饰层: 无手势消费 (kt:71)。
 */
@Component
export struct FloatEdgePeek {
  /** 方向: <0 左缘, >=0 右缘 (EdgePeek.kt:83) */
  @Prop dir: number = 1;
  /** 驻留进度 [0,1] (EdgePeek.kt:76 progress) */
  @Prop progress: number = 0;
  /** 目标周号文案 — Android stringResource(R.string.schedule_week_prefix, targetWeek) (kt:117) */
  @Prop weekLabel: string = '';
  /** 学期边界封锁 (EdgePeek.kt:78 blocked) */
  @Prop blocked: boolean = false;
  /** 入场缩放 (EdgePeek.kt:79 scale) */
  @Prop peekScale: number = 1;
  @Prop isDark: boolean = false;

  /** 透明度 (EdgePeek.kt:84-89 逐分支) */
  private peekAlpha(): number {
    if (this.progress <= 0) {
      return 0;
    }
    if (this.blocked) {
      return 0.35;
    }
    if (this.progress < FLOAT_PEEK_FADE_START) {
      return 0;
    }
    const a: number = (this.progress - FLOAT_PEEK_FADE_START) / (1.0 - FLOAT_PEEK_FADE_START);
    return Math.min(Math.max(a, 0.0), 1.0);
  }

  /** 收敛缩放 (EdgePeek.kt:90) */
  private peekShrink(): number {
    if (this.blocked) {
      return 1.0;
    }
    const p: number = Math.min(Math.max(this.progress, 0.0), 1.0);
    return FLOAT_PEEK_ENTER_SCALE - (FLOAT_PEEK_ENTER_SCALE - 1.0) * p;
  }

  build() {
    Column({ space: 6 * this.peekScale }) {
      Text(this.weekLabel)
        .fontSize(11 * this.peekScale)
        // kt:119 labelMedium.copy(fontWeight = SemiBold) — SemiBold 用数值 600
        .fontWeight(600)
        .fontColor(this.blocked
          ? colors(this.isDark).onSurfaceVariant
          : colors(this.isDark).primary)
        .maxLines(1)
      // 目标页课列剪影 — 三根圆角短条暗示「那里有一张课表」 (kt:124-132)
      ForEach(PEEK_STRIPE_WIDTHS, (w: number) => {
        Row()
          .width(30 * this.peekScale * w)
          .height(4 * this.peekScale)
          .borderRadius(2 * this.peekScale)
          .backgroundColor(withAlpha(colors(this.isDark).primary, '40'))
      }, (w: number): string => 'peek-stripe-' + String(w))
    }
    .alignItems(this.dir < 0 ? HorizontalAlign.Start : HorizontalAlign.End)
    .padding({ left: 8 * this.peekScale, right: 8 * this.peekScale })
    .width(56 * this.peekScale)
    .height('100%')
    .borderRadius(this.dir < 0
      ? { topLeft: 0, bottomLeft: 0, topRight: 16 * this.peekScale, bottomRight: 16 * this.peekScale }
      : { topLeft: 16 * this.peekScale, bottomLeft: 16 * this.peekScale, topRight: 0, bottomRight: 0 })
    .backgroundColor(withAlpha(colors(this.isDark).surfaceContainerHigh, 'F0'))
    .opacity(this.peekAlpha())
    .scale({
      x: this.peekShrink(),
      y: this.peekShrink(),
      centerX: this.dir < 0 ? '0%' : '100%',
      centerY: '50%'
    })
  }
}
