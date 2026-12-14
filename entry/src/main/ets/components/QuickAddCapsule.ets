/**
 * QuickAddCapsule — 对齐 Android QuickAddCourse.kt 的格内快捷加课胶囊。
 * 只负责视觉与手势；位置、尺寸、节次吸附均由 CardsGridView 的真实网格几何给出。
 */
import { colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';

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
  /** kt:88-89 — controlFill 玻璃宿主下透明; Material 分支才有 1dp primary 描边 */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = 'classic';

  build() {
    Column() {
      if (this.resizable) {
        this.ResizeHandle(true);
      }
      Stack() {
        // kt QuickAddCourse.kt:97 — Text("+", headlineSmall, onPrimaryContainer)
        // 居中, 非图标 (Material headlineSmall = 24sp/32 Normal)
        Text('+')
          .fontSize(24)
          .lineHeight(32)
          .fontColor(colors(this.isDark).onPrimaryContainer);
      }
      .layoutWeight(1)
      .width('100%')
      .onClick((): void => { if (this.onConfirm !== undefined) this.onConfirm(); })
      .accessibilityText(getContext(this).resourceManager.getStringSync($r('app.string.occurrence_quick_add').id, this.startNode, this.endNode));
      if (this.resizable) {
        this.ResizeHandle(false);
      }
    }
    .width(this.capsuleWidth).height(this.capsuleHeight)
    // kt:92 controlFill(primaryContainer) — Material 分支 = 原色不透明
    // (E6 半透明是凭空多加, Android 无此形态); 玻璃宿主 → 透明 (GlassControlModifier.kt:294-295)
    .backgroundColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS
      ? Color.Transparent : colors(this.isDark).primaryContainer)
    .border(this.dockTheme === DOCK_THEME_LIQUID_GLASS
      ? { width: 0 } : { width: 1, color: colors(this.isDark).primary })
    .borderRadius(12)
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
