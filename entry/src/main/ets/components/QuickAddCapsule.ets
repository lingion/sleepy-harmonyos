/**
 * QuickAddCapsule — 对齐 Android QuickAddCourse.kt 的格内快捷加课胶囊。
 * 只负责视觉与手势；位置、尺寸、节次吸附均由 CardsGridView 的真实网格几何给出。
 */
import { colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

export const QUICK_ADD_HANDLE_HEIGHT: number = 14;

@Component
export struct QuickAddCapsule {
  capsuleWidth: number = 0;
  capsuleHeight: number = 48;
  startNode: number = 1;
  endNode: number = 1;
  resizable: boolean = true;
  onConfirm?: () => void;
  onResizeStart?: (isTop: boolean) => void;
  onResize?: (isTop: boolean, offsetY: number) => void;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Column() {
      if (this.resizable) {
        this.ResizeHandle(true);
      }
      Stack() {
        Image($r('app.media.ic_add'))
          .width(20)
          .height(20)
          .fillColor(colors(this.isDark).onPrimaryContainer);
      }
      .layoutWeight(1)
      .width('100%')
      .onClick((): void => { if (this.onConfirm !== undefined) this.onConfirm(); })
      .accessibilityText($r('app.string.occurrence_quick_add', this.startNode, this.endNode));
      if (this.resizable) {
        this.ResizeHandle(false);
      }
    }
    .width(this.capsuleWidth).height(this.capsuleHeight)
    .backgroundColor(withAlpha(colors(this.isDark).primaryContainer, 'E6'))
    .border({ width: 1, color: colors(this.isDark).primary })
    .borderRadius(12)
    .shadow({ radius: 10, color: '#22000000', offsetY: 2 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center);
  }

  @Builder
  ResizeHandle(isTop: boolean) {
    Stack() {
      Row()
        .width(16)
        .height(3)
        .borderRadius(50)
        .backgroundColor(colors(this.isDark).primary);
    }
    .width('100%')
    .height(QUICK_ADD_HANDLE_HEIGHT)
    .accessibilityText(isTop
      ? $r('app.string.occurrence_quick_add_start')
      : $r('app.string.occurrence_quick_add_end'))
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 1 })
        .onActionStart((): void => { this.emitResizeStart(isTop); })
        .onActionUpdate((e: GestureEvent): void => { this.emitResize(isTop, e.offsetY); })
    );
  }

  private emitResizeStart(isTop: boolean): void {
    if (this.onResizeStart !== undefined) this.onResizeStart(isTop);
  }

  private emitResize(isTop: boolean, offsetY: number): void {
    if (this.onResize !== undefined) this.onResize(isTop, offsetY);
  }
}

function withAlpha(hex: string, alpha: string): string {
  return hex.length === 7 ? '#' + alpha + hex.substring(1) : hex;
}
