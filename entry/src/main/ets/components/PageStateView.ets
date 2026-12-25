/**
 * PageStateView — 页面级状态占位: 加载中、空态、读取失败(可重试)。
 * 只负责内容本身, 高度与在页面中的位置由调用方的容器决定。
 */
import { colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

@Component
export struct PageStateView {
  @Prop loading: boolean = false;
  @Prop message: ResourceStr = '';
  /** 补充说明; 空串不显示 */
  @Prop detail: ResourceStr = '';
  @Prop retryable: boolean = false;
  onRetry: () => void = (): void => {};

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  build() {
    Column({ space: 12 }) {
      if (this.loading) {
        LoadingProgress().width(36).height(36);
      }
      Text(this.message)
        .fontSize(16)
        .lineHeight(24)
        .fontColor(this.retryable ? colors(this.isDark).onSurface : colors(this.isDark).onSurfaceVariant)
        .textAlign(TextAlign.Center);
      if (this.detail !== '') {
        Text(this.detail)
          .fontSize(14)
          .lineHeight(20)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .textAlign(TextAlign.Center);
      }
      if (this.retryable) {
        Text($r('app.string.pg_retry'))
          .fontSize(14)
          .lineHeight(20)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .height(40)
          .padding({ left: 24, right: 24 })
          .borderRadius(20)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .onClick((): void => { this.onRetry(); });
      }
    }
    .width('100%')
    .padding(24)
    .alignItems(HorizontalAlign.Center);
  }
}
