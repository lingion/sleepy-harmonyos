/**
 * TabPage — 页签容器组件
 * 1:1 翻译 ui/component/TabPage.kt (56L): SinglePageTabContent
 *
 * 切页不与旧页并排组合: 新页只做轻微整层上移+缩放入场 (TabPage.kt:21-25 头注释语义),
 * 旧页立即离场 (ArkUI 条件渲染天然如此, 对应 kt:42 key(targetState) 整组重建)。
 *
 * Android 消费方映射 (grep 实测):
 *   - MainActivity.kt:385  MainTabContent -> SinglePageTabContent(currentTab)
 *   - SleepyNavHost.kt:1166 RightHalfTabContent -> SinglePageTabContent(currentTab)
 * 鸿蒙端对齐主消费方: pages/MainPage.ets 底栏页签内容切换 (MainActivity 对应物)。
 *
 * 平台差异: kt:35 fastSpatialSpec (motionScheme 弹簧) -> ArkUI 无同名档,
 * 用 300ms FastOutSlowIn 显式动画近似; 8.dp 上移距离逐位一致 (kt:36)。
 */
import { SLEEPY_CONTENT_SCALE_START } from './SleepyMotion';
import { colors } from '../theme/Theme';

/** 空内容默认 builder — @BuilderParam 缺省 */
@Builder
function emptyTabContent() {
  Stack();
}

@Component
export struct SinglePageTabContent {
  /** 目标页签 — 变化即重放入场 (TabPage.kt:28-39) */
  @Prop @Watch('onTargetChange') targetState: number = 0;
  /** 深浅色 — 底衬取 colorScheme.background (TabPage.kt:41) */
  @Prop isDark: boolean = false;
  /** 页签内容 — 宿主页签条件渲染, 旧页立即离场 */
  @BuilderParam content: () => void = emptyTabContent;

  /** 是否已展示过首页 — 首次不播入场 (TabPage.kt:31-33 hasDisplayedPage) */
  private hasDisplayedPage: boolean = false;
  @State private enterScale: number = 1;
  @State private enterTy: number = 0;

  aboutToAppear(): void {
    // 首组合 progress=1 (无入场), 之后的变化才动画 (TabPage.kt:32)
    this.hasDisplayedPage = true;
  }

  private onTargetChange(): void {
    if (!this.hasDisplayedPage) {
      this.hasDisplayedPage = true;
      return;
    }
    // 入场起点 (TabPage.kt:44-49): scale 从 SleepyContentScaleStart(0.97), 上移 8
    this.enterScale = SLEEPY_CONTENT_SCALE_START;
    this.enterTy = 8;
    // 延后一帧再起动画: 避免 ArkUI 把"落起点"与"动画到终点"两步同帧合并 (平台差异)
    setTimeout((): void => {
      this.getUIContext().animateTo({ duration: 300, curve: Curve.FastOutSlowIn },
        (): void => {
          this.enterScale = 1;
          this.enterTy = 0;
        });
    }, 16);
  }

  build() {
    Stack() {
      Column() {
        this.content();
      }
      .width('100%')
      .height('100%')
      .scale({ x: this.enterScale, y: this.enterScale })
      .translate({ y: this.enterTy })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background)
  }
}
