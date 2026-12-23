import { mediaquery } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import {
  AppPrefs, START_VIEW_CARDS, START_VIEW_TODAY, STORAGE_KEY_START_VIEW,
  getThemeMode, isDarkMode, setSystemDarkSnapshot, THEME_MODE_SYSTEM, STORAGE_KEY_NAV_DOCK,
  STORAGE_KEY_REMINDER_ENABLED
} from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { PillNavigationBar, NavItem, NavIconMotionKey, SinglePageTabContent, NavDockSpec } from '../components/NavigationComponents';
import { STORAGE_KEY_HOME_SHOWN } from '../components/PillNavigationBar';
import { SchedulePage } from './SchedulePage';
import { TodayPage } from './TodayPage';
import { ManagementPage } from './ManagementPage';
import { MinePage } from './MinePage';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import {
  DeepLinkPayload, DEEP_LINK_TARGET_TODAY, DEEP_LINK_TARGET_AGENDA,
  DEEP_LINK_TARGET_WIDGET_CONFIGURE, AGENDA_EXTRA_DATE, subscribeDeepLink, takePendingDeepLink
} from '../entryability/CardDeepLink';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import { withAlpha } from '../utils/HolidayGrey';
import { closeTopBackLayer } from '../utils/BackLayers';
import { PrivacyConsentDialog } from '../components/PrivacyConsentDialog';
import {
  STORAGE_KEY_PRIVACY_CONSENT_PENDING, recordPrivacyConsent, runPostConsentStartup, openPrivacyPolicy
} from '../utils/PrivacyConsent';

@Entry
@Component
struct MainPage {
  @State selectedIndex: number = 0;
  /** 我的页重建版本号 — 切回我的页签/子页返回时递增, ForEach key 驱动 MinePage 重建直读偏好 */
  @State mineRefreshVersion: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** 启动视图 — 对齐 Android SleepyNavHost.startViewFlow */
  @StorageProp(STORAGE_KEY_START_VIEW) startView: string = START_VIEW_CARDS;
  /** 宽屏双栏态 — 容器宽 >= 600vp 时启用 (Android WindowWidthSizeClass 非 Compact 阈值) */
  @State isWideScreen: boolean = false;
  @State private navItems: NavItem[] = MainPage.createNavItems();
  /** 深链退订函数 */
  private unsubscribeDeepLink: (() => void) | null = null;
  /** 上一次返回键时刻 — 双击退出的间隔判定 */
  private lastBackAt: number = 0;
  /** 待推的议程日期 — 页面尚未显示时先存着, 显示后再推 */
  private pendingAgendaDate: string = '';
  /** 待推的小组件配置 formId — 冷启动深链先存, onPageShow 再推 (同议程深链时机) */
  private pendingWidgetConfigureFormId: string = '';
  /** 页面是否已显示 — 只有显示后才做 router 操作 */
  private pageShown: boolean = false;
  /** 系统深浅 mediaquery 监听 — prefers-color-scheme 信号源 (theme_mode 跟随系统档) */
  private systemDarkQuery: mediaquery.MediaQueryListener | null = null;
  /** 底栏形态 — nav_dock 偏好 (false=贴底通栏, true=悬浮药丸 Dock), AppStorage 订阅 */
  @StorageProp(STORAGE_KEY_NAV_DOCK) navDock: boolean = false;
  /** 更新提醒可见状态 — Android updateNoticeVisible 只点亮 Mine 相关导航项 */
  @StorageProp('sleepy_update_notice_visible') updateNoticeVisible: boolean = false;
  /** 隐私政策待同意 — EntryAbility.onCreate 发布, true 时首帧即挂模态同意弹窗 */
  @StorageProp(STORAGE_KEY_PRIVACY_CONSENT_PENDING) privacyConsentPending: boolean = false;

  private static createNavItems(): NavItem[] {
    const items: NavItem[] = [];
    // 动效键 — 对齐 Android MainActivity.kt:238-241 Tab 枚举 motionKey 逐项映射
    const schedule = new NavItem();
    schedule.icon = $r('app.media.ic_calendar_month');
    schedule.label = $r('app.string.tab_schedule');
    schedule.route = 'pages/SchedulePage';
    schedule.motionKey = NavIconMotionKey.PAGE_FLIP;
    items.push(schedule);
    const today = new NavItem();
    today.icon = $r('app.media.ic_today');
    today.label = $r('app.string.tab_today');
    today.route = 'pages/TodayPage';
    today.motionKey = NavIconMotionKey.HOP;
    items.push(today);
    const manage = new NavItem();
    manage.icon = $r('app.media.ic_settings');
    manage.label = $r('app.string.tab_manage');
    manage.route = 'pages/ManagementPage';
    manage.motionKey = NavIconMotionKey.GEAR_SPIN;
    items.push(manage);
    const mine = new NavItem();
    mine.icon = $r('app.media.ic_person');
    mine.label = $r('app.string.tab_mine');
    mine.route = 'pages/MinePage';
    mine.motionKey = NavIconMotionKey.JELLY;
    items.push(mine);
    return items;
  }

  /**
   * 底栏页签顺序 — 对齐 Android SleepyNavHost.orderedTabs:
   *   start_view == "today" → [今日, 课表, 课表管理, 我的]
   *   否则                   → [课表, 今日, 课表管理, 我的]
   * 课表与今日两个页签的相对顺序随设置变化, 课表管理与我的永远在后面。
   */
  private orderedNavItems(): NavItem[] {
    const schedule: NavItem = this.navItems[0];
    const today: NavItem = this.navItems[1];
    const rest: NavItem[] = [this.navItems[2], this.navItems[3]];
    const ordered: NavItem[] = this.startView === START_VIEW_TODAY
      ? [today, schedule, rest[0], rest[1]]
      : [schedule, today, rest[0], rest[1]];
    const out: NavItem[] = [];
    for (let i = 0; i < ordered.length; i++) {
      const item: NavItem = ordered[i];
      const copy: NavItem = new NavItem();
      copy.icon = item.icon;
      copy.label = item.label;
      copy.route = item.route;
      copy.motionKey = item.motionKey;
      copy.badge = item === this.navItems[3] && this.updateNoticeVisible;
      out.push(copy);
    }
    return out;
  }

  /** 当前所在页签在 orderedNavItems 里的下标 */
  private selectedOrderedIndex(): number {
    if (this.selectedIndex === 1) {
      return this.startView === START_VIEW_TODAY ? 0 : 1;
    }
    if (this.selectedIndex === 0) {
      return this.startView === START_VIEW_TODAY ? 1 : 0;
    }
    return this.selectedIndex;
  }

  /** orderedNavItems 的下标 → 内部固定页签下标 */
  private tabIndexForOrdered(orderedIndex: number): number {
    const todayFirst: boolean = this.startView === START_VIEW_TODAY;
    if (orderedIndex === 0) {
      return todayFirst ? 1 : 0;
    }
    if (orderedIndex === 1) {
      return todayFirst ? 0 : 1;
    }
    return orderedIndex;
  }

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(this.getUIContext().getHostContext()!);

      // 启动默认页签 — 对齐 Android MainActivity:
      //   AppPrefs.getStartView(context) == "today" → Tab.Today, 否则 Tab.Schedule
      if (this.startView === START_VIEW_TODAY) {
        this.selectedIndex = 1;
      }

      // 卡片点击深链 — 对齐 Android MainActivity.handleDeepLinkIntent()
      // 订阅后先取一次冷启动积压的那条, 再等后续推送。
      if (!this.unsubscribeDeepLink) {
        this.unsubscribeDeepLink = subscribeDeepLink((payload: DeepLinkPayload) => {
          this.handleDeepLink(payload);
        });
        const pending: DeepLinkPayload | null = takePendingDeepLink();
        if (pending !== null) {
          this.handleDeepLink(pending);
        }
      }

      // 系统深浅监听 — 对齐 Android MainActivity.kt:163-168 uiMode 配置变化重算 dark。
      // 鸿蒙 UIAbility config.colorMode 在应用未 setColorMode 时恒 NOT_SET 拿不到系统值,
      // 用 ArkUI mediaquery prefers-color-scheme 做同语义信号源; 快照落盘供小组件进程
      // 三态求值 (Android 各进程直读系统 config, 鸿蒙平台差异桥接)。
      if (!this.systemDarkQuery) {
        const q = this.getUIContext().getMediaQuery().matchMediaSync('(prefers-color-scheme: dark)');
        this.systemDarkQuery = q;
        setSystemDarkSnapshot(this.getUIContext().getHostContext()!, q.matches);
        this.applyThemeFollowSystem(q.matches);
        q.on('change', (result: mediaquery.MediaQueryResult) => {
          try {
            const ctx = this.getUIContext().getHostContext()!;
            setSystemDarkSnapshot(ctx, result.matches);
            this.applyThemeFollowSystem(result.matches);
          } catch (err) {
            console.error('[MainPage] system dark change failed:', err);
          }
        });
      }
    } catch (e) {
      console.error(`[MainPage] aboutToAppear failed: ${e}`);
    }
  }

  /**
   * 系统深浅联动 — 对齐 Android MainActivity applyTheme: 系统档下系统深浅变化时
   * 重算有效深浅并广播 + 刷新小组件; 值未变化时不动 (Android remember(systemDark)
   * 重算只在变化时生效, 不产生多余 widget 刷新)。
   */
  private applyThemeFollowSystem(systemDark: boolean): void {
    if (getThemeMode(this.getUIContext().getHostContext()!) !== THEME_MODE_SYSTEM) {
      return;
    }
    const dark: boolean = isDarkMode(this.getUIContext().getHostContext()!, systemDark);
    if (dark === SleepyThemeContext.isDark) {
      return;
    }
    SleepyThemeContext.fromPrefs(dark, AppPrefs.getThemeKey());
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error('[MainPage] 切换深浅色后刷新小组件失败: ' + e.message);
    });
  }

  aboutToDisappear(): void {
    if (this.unsubscribeDeepLink) {
      this.unsubscribeDeepLink();
      this.unsubscribeDeepLink = null;
    }
    if (this.systemDarkQuery) {
      this.systemDarkQuery.off('change');
      this.systemDarkQuery = null;
    }
  }

  /**
   * 页面显示回调 — 冷启动深链在这里落地。
   *
   * 冷启动时 EntryAbility.onCreate 先 publishDeepLink, MainPage.aboutToAppear
   * 订阅后取走待消费槽, 但那会儿页面还没显示, 直接 router.pushUrl 会失败。
   * onPageShow 是页面真正可见的时点, 这时才推议程页。
   */
  onPageShow(): void {
    this.pageShown = true;
    // 课表页和今日页是常驻子组件, 收不到页面显示回调; 用版本号通知它们重读设置和日期
    AppStorage.setOrCreate<number>(STORAGE_KEY_HOME_SHOWN, (AppStorage.get<number>(STORAGE_KEY_HOME_SHOWN) ?? 0) + 1);
    this.refreshMineReminderSummary();
    // 隐私同意前不执行卡片深链跳转 (留在待推槽, 同意后再推)
    if (this.privacyConsentPending) {
      return;
    }
    if (this.pendingAgendaDate.length > 0) {
      const date: string = this.pendingAgendaDate;
      this.pendingAgendaDate = '';
      this.pushDailyAgenda(date);
    }
    if (this.pendingWidgetConfigureFormId.length > 0) {
      const formId: string = this.pendingWidgetConfigureFormId;
      this.pendingWidgetConfigureFormId = '';
      this.pushWidgetConfigure(formId);
    }
  }

  /**
   * 消费一条卡片点击深链。
   *
   * Android: MainActivity 查到课程后 → SleepyNavHost 打开 AddCourse 编辑页。
   * 鸿蒙: 有课程 id → 跳 AddCoursePage 编辑该课程; 只有 target → 切到对应页签。
   *
   * 议程深链(target='agenda')来自课程提醒通知点击:
   *   Android  DailyAgendaActivity.pendingIntent → 直接起 Activity(自带 agenda_date extra)
   *   鸿蒙    router.pushUrl('pages/DailyAgendaPage', params: { agenda_date })
   */
  private handleDeepLink(payload: DeepLinkPayload): void {
    if (payload.target === DEEP_LINK_TARGET_AGENDA) {
      this.openDailyAgenda(payload.agendaDate);
      return;
    }
    if (payload.target === DEEP_LINK_TARGET_WIDGET_CONFIGURE) {
      this.openWidgetConfigure(payload.widgetFormId);
      return;
    }
    if (payload.courseId > 0) {
      this.openCourseEditor(payload.courseId);
      return;
    }
    if (payload.target === DEEP_LINK_TARGET_TODAY) {
      this.selectedIndex = 1;
    } else {
      this.selectedIndex = 0;
    }
  }

  /**
   * 打开每日议程页 — 对齐 Android DailyAgendaActivity。
   *
   * 日期缺失/非法时对齐 Android 的 finish() 语义: 不开页(议程页自己也会因
   * 参数非法退出), 这里直接忽略, 避免推一个空页面进去。
   *
   * 时机: 冷启动时深链在 aboutToAppear 里到, 那时页面还没显示,
   * router.pushUrl 会报 "Page stack error"/页面未就绪; 故先存住,
   * 等 onPageShow 再推。热启动时页面早已显示, 直接推。
   */
  private openDailyAgenda(agendaDate: string): void {
    if (agendaDate.length === 0) {
      console.warn('[MainPage] agenda deep link without date, ignored');
      return;
    }
    if (!this.pageShown) {
      this.pendingAgendaDate = agendaDate;
      return;
    }
    this.pushDailyAgenda(agendaDate);
  }

  /** 真正执行路由跳转 */
  private pushDailyAgenda(agendaDate: string): void {
    const params: Record<string, Object> = {};
    params[AGENDA_EXTRA_DATE] = agendaDate;
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/DailyAgendaPage',
      params: params
    }).catch((e: Error): void => {
      console.error('[MainPage] openDailyAgenda failed: ' + e.message);
    });
  }

  /**
   * 打开小组件实例配置页 — 对齐 Android TwoDay footerConfigurePi →
   * WidgetConfigureActivity(appWidgetId)。卡片进程 onFormEvent 把 formId
   * 经 want.parameters.widgetFormId 送进来; 这里推 WidgetEditPage。
   * 时机与议程深链一致: 页面未显示先存 pending, onPageShow 再推。
   */
  private openWidgetConfigure(formId: string): void {
    if (!this.pageShown) {
      this.pendingWidgetConfigureFormId = formId;
      return;
    }
    this.pushWidgetConfigure(formId);
  }

  private pushWidgetConfigure(formId: string): void {
    const params: Record<string, Object> = {};
    params['formId'] = formId;
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/WidgetEditPage',
      params: params
    }).catch((e: Error): void => {
      console.error('[MainPage] openWidgetConfigure failed: ' + e.message);
    });
  }

  /** 打开课程编辑页 — 对齐 Android navigator.openAddCourse(courseId, editing = true) */
  private openCourseEditor(courseId: number): void {
    this.openCourseEditorAsync(courseId).catch((e: Error): void => {
      console.error('[MainPage] openCourseEditor failed: ' + e.message);
    });
  }

  private async openCourseEditorAsync(courseId: number): Promise<void> {
    try {
      const db: SleepyDatabase = await SleepyDatabase.init(this.getUIContext().getHostContext()!);
      const repo: ScheduleRepository = new ScheduleRepository(db);
      const course = await repo.getCourse(courseId);
      if (!course) {
        console.warn('[MainPage] deep link course not found: ' + String(courseId));
        return;
      }
      // 课表页在前台: 先切到课表页签, 课表页再定位到该课程
      this.selectedIndex = 0;
      await this.getUIContext().getRouter().pushUrl({
        url: 'pages/AddCoursePage',
        params: { editingCourseId: course.id, tableId: course.tableId }
      });
    } catch (e) {
      console.error('[MainPage] openCourseEditor failed: ' + String(e));
    }
  }

  /** 跳转失败只记日志, 不留未处理的异常 */
  private onPushFailed: (e: Error) => void = (e: Error): void => {
    console.error('[MainPage] 页面跳转失败: ' + e.message);
  };

  private selectTab(index: number): void {
    this.selectedIndex = this.tabIndexForOrdered(index);
    this.refreshMineReminderSummary();
  }

  /**
   * 我的页摘要回读 — Android MineScreen.kt:97-99 重组时直读 AppPrefs.isReminderEnabled。
   * MinePage 是 @Component: 子页返回不触发其 onPageShow, 同页签重复点击也不走 selectTab,
   * 故子页返回(onPageShow)与切页签(selectTab)两个入口都重发布。
   */
  private refreshMineReminderSummary(): void {
    if (this.selectedIndex !== 3) { return; }
    try {
      AppStorage.setOrCreate<boolean>(STORAGE_KEY_REMINDER_ENABLED, AppPrefs.isReminderEnabled());
      // Previewer 的 @StorageProp 跨组件传播不可靠 (实测 AppStorage 已更新但子组件不重渲染);
      // 版本号递增让 ForEach key 重建 MinePage, aboutToAppear 直读偏好 —
      // 对齐 Android key(targetState) 整组重建 + MineScreen 重组直读语义, 真机同样成立。
      this.mineRefreshVersion++;
    } catch (e) {
      console.error('MainPage: reminder summary refresh failed', e);
    }
  }

  /**
   * 宽屏右半区当前页签 — Android SleepyNavHost.kt:433 effectiveRightTab 派生:
   * 当前在课表页签时右半区派生为今日, 否则右半区跟随当前页签。
   */
  private effectiveRightTab(): number {
    return this.selectedIndex === 0 ? 1 : this.selectedIndex;
  }

  private navExtra(): number {
    return this.navDock ? NavDockSpec.capsuleHeight + NavDockSpec.bottomFloat : 0;
  }

  /**
   * 宽屏双栏 (Master-Detail) — 完整翻译 SleepyNavHost.kt:426-584 非 Compact 分支:
   *   左 50% = SchedulePage 永久固定; 右 50% = 今日/课表管理/我的 (跟用户切 rail 项);
   *   Rail: 当前选中的页签跟课表组合成跑道胶囊(强高亮 primaryContainer), 其余两个普通单图标;
   *   两侧圆角 16 surfaceContainerLow, 中间 12vp 暗沟槽 (Android SleepyNavHost.kt:561-568)。
   */
  @Builder
  wideScreenLayout() {
    Row() {
      this.navigationRailBuilder();
      Row() {
        // 左: 课表永久固定 (Android SleepyNavHost.kt:549-560)
        Column() {
          SchedulePage({
            onGoManage: (): void => { this.selectedIndex = 2; },
            onManualAddCourse: (tableId: number): void => { this.getUIContext().getRouter().pushUrl({ url: 'pages/AddCoursePage', params: { tableId: tableId } }).catch(this.onPushFailed); }
          });
        }
        .layoutWeight(1)
        .height('100%')
        .borderRadius(16)
        .backgroundColor(colors(this.isDark).surfaceContainerLow)
        .clip(true)

        // 12vp 沟槽 — 背景即 background, 左右各 16 间距 (Android spacedBy(16) + 12dp Box)
        Column()
          .width(12)
          .height('100%')
          .backgroundColor(colors(this.isDark).background)
          .margin({ left: 16, right: 16 })

        // 右: 今日/课表管理/我的 (Android RightHalfContent, SleepyNavHost.kt:781-871)
        Column() {
          this.rightPane();
        }
        .layoutWeight(1)
        .height('100%')
        .borderRadius(16)
        .backgroundColor(colors(this.isDark).surfaceContainerLow)
        .clip(true)
      }
      .layoutWeight(1)
      .height('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    }
    .width('100%')
    .layoutWeight(1)
  }

  /** 右半区内容 — Android RightHalfContent: 今日/课表管理/我的三页分发 (else 分支回落今日) */
  @Builder
  rightPane() {
    if (this.effectiveRightTab() === 1) {
      TodayPage({ compactPane: true });
    } else if (this.effectiveRightTab() === 2) {
      ManagementPage({
        onImportRequested: (): void => { this.getUIContext().getRouter().pushUrl({ url: 'pages/imports/JwImportPage' }).catch(this.onPushFailed); },
        onManualAddRequested: (tableId: number): void => { this.getUIContext().getRouter().pushUrl({ url: 'pages/imports/AddTablePage', params: { addingCourses: true, targetTableId: tableId } }).catch(this.onPushFailed); },
        onOpenAllTables: (): void => { this.getUIContext().getRouter().pushUrl({ url: 'pages/AllTablesPage' }).catch(this.onPushFailed); }
      });
    } else if (this.effectiveRightTab() === 3) {
      // 宽屏同样用版本号 key 重建, 否则计数只在首次挂载读一次 (AGC 审核: 我的页计数恒为 0)
      ForEach([this.mineRefreshVersion], (_v: number) => {
        MinePage();
      }, (v: number) => 'mine-wide-' + v);
    } else {
      TodayPage({ compactPane: true });
    }
  }

  /**
   * NavigationRail — Android SleepyNavHost.kt:442-533:
   * 当前选中的页签与课表合成跑道胶囊(强高亮), 其余两个普通 NavigationRailItem 单图标;
   */
  @Builder
  navigationRailBuilder() {
    Column({ space: 4 }) {
      if (this.effectiveRightTab() === 1) {
        this.railCapsule(1);
      } else {
        this.railPlain(1);
      }
      if (this.effectiveRightTab() === 2) {
        this.railCapsule(2);
      } else {
        this.railPlain(2);
      }
      if (this.effectiveRightTab() === 3) {
        this.railCapsule(3);
      } else {
        this.railPlain(3);
      }
    }
    .width(80)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(colors(this.isDark).background)
  }

  /**
   * 跑道胶囊导航项 — CombinedRailItem (SleepyNavHost.kt:704-756):
   * 56 宽全圆角胶囊, 上下两半各塞图标, 中线分隔; 选中整组强高亮 primaryContainer;
   * 底半图标右上角不带红点 (更新提醒只在 About 页顶部横幅)。
   */
  @Builder
  railCapsule(slot: number) {
    Column() {
      Column() {
        Stack() {
          Image(this.navItems[0].icon)
            .width(22).height(22)
            .fillColor(colors(this.isDark).onPrimaryContainer);
        }
        .width(28)
        .height(28)

        Row()
          .height(0.5)
          .width(36)
          .backgroundColor(withAlpha(colors(this.isDark).onSurfaceVariant, 0.3))
          .margin({ left: 10, right: 10 })

        Stack() {
          Image(this.navItems[slot].icon)
            .width(22).height(22)
            .fillColor(colors(this.isDark).onPrimaryContainer);
          if (slot === 3 && this.updateNoticeVisible) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(4)
              .backgroundColor(colors(this.isDark).primary)
              .offset({ x: 10, y: -10 })
          }
        }
        .width(28)
        .height(28)
      }
      .width(56)
      .borderRadius(28)
      .backgroundColor(colors(this.isDark).primaryContainer)
      .padding({ top: 4, bottom: 4 })
      .alignItems(HorizontalAlign.Center)
    }
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .accessibilityGroup(true)
    .accessibilityText(this.navItems[slot].label as Resource)
    // 侧栏切页签同样刷新「我的」计数 (宽屏原先不走 selectTab, 计数不重读)
    .onClick((): void => { this.selectedIndex = slot; this.refreshMineReminderSummary(); })
  }

  /**
   * 普通导航项 — PlainRailItem (SleepyNavHost.kt:762-774): 单图标 + 标签,
   * Android 该路径恒传 selected=false (非选中样式 onSurfaceVariant), 仅我的可带红点。
   */
  @Builder
  railPlain(slot: number) {
    Column({ space: 4 }) {
      Stack() {
        Image(this.navItems[slot].icon)
          .width(24).height(24)
          .fillColor(colors(this.isDark).onSurfaceVariant)
        // 直接读状态: 按值传入的布尔在更新提醒到达后不会触发重绘
        if (slot === 3 && this.updateNoticeVisible) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(colors(this.isDark).primary)
            .offset({ x: 11, y: -11 })
        }
      }
      .width(24)
      .height(24)

      Text(this.navItems[slot].label)
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .accessibilityGroup(true)
    .accessibilityText(this.navItems[slot].label as Resource)
    // 侧栏切页签同样刷新「我的」计数 (宽屏原先不走 selectTab, 计数不重读)
    .onClick((): void => { this.selectedIndex = slot; this.refreshMineReminderSummary(); })
  }

  /**
   * 返回键 — 对齐 Android SleepyNavHost.MainRoute 的两级 BackHandler:
   *   不在默认主页 → 先回默认主页
   *   在默认主页   → 2 秒内再按一次才退出, 否则提示「再按一次返回退出」
   * 默认主页 = start_view 决定的第一个页签 (today → 今日, 否则 课表);
   * 宽屏双栏时默认主页恒为课表 (Android 宽屏分支 BackHandler: 非 Schedule → 回 Schedule)。
   */
  onBackPress(): boolean {
    // 有浮层先关浮层 (Android 各浮层自己的 BackHandler)
    if (closeTopBackLayer()) {
      return true;
    }
    const homeIndex: number = this.isWideScreen ? 0 : (this.startView === START_VIEW_TODAY ? 1 : 0);
    if (this.selectedIndex !== homeIndex) {
      this.selectedIndex = homeIndex;
      return true;
    }
    const now: number = systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE);
    if (now - this.lastBackAt < 2000) {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext()! as common.UIAbilityContext;
      ctx.terminateSelf().catch((e: Error): void => {
        console.error('[MainPage] terminateSelf failed: ' + e.message);
      });
      return true;
    }
    this.lastBackAt = now;
    this.getUIContext().getPromptAction().showToast({ message: this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.exit_press_back_again')) });
    return true;
  }

  /** 页签内容 — 原 build 内 if/else 原样搬移; 条件渲染即 Android key(targetState) 离场语义 */
  @Builder
  tabContentBuilder() {
    if (this.selectedIndex === 0) {
      SchedulePage({
        onGoManage: () => { this.selectedIndex = 2; },
        onManualAddCourse: (tableId: number): void => { this.getUIContext().getRouter().pushUrl({ url: 'pages/AddCoursePage', params: { tableId: tableId } }).catch(this.onPushFailed); }
      });
    } else if (this.selectedIndex === 1) {
      TodayPage({ navExtra: this.navExtra() });
    } else if (this.selectedIndex === 2) {
      ManagementPage({
        navExtra: this.navExtra(),
        onImportRequested: () => { this.getUIContext().getRouter().pushUrl({ url: 'pages/imports/JwImportPage' }).catch(this.onPushFailed); },
        onManualAddRequested: (tableId: number) => { this.getUIContext().getRouter().pushUrl({ url: 'pages/imports/AddTablePage', params: { addingCourses: true, targetTableId: tableId } }).catch(this.onPushFailed); },
        onOpenAllTables: () => { this.getUIContext().getRouter().pushUrl({ url: 'pages/AllTablesPage' }).catch(this.onPushFailed); }
      });
    } else {
      ForEach([this.mineRefreshVersion], (_v: number) => {
        MinePage({ navExtra: this.navExtra() });
      }, (v: number) => 'mine-' + v);
    }
  }

  build() {
    Stack() {
    Column() {
      if (this.isWideScreen) {
        // 宽屏双栏 (Android SleepyNavHost 非 Compact 分支): Rail + 左课表右副页, 无底栏
        this.wideScreenLayout();
      } else {
        // 底栏双形态 — 对齐 Android SleepyNavHost.kt:815/857: dock=true 时悬浮药丸
        // 叠在内容之上 (FAB 语义: 内容画到屏底, 滚动范围多留 Dock 总高), 贴底时通栏。
        Stack({ alignContent: Alignment.Bottom }) {
        Stack() {
          // 页签切换入场 — 对齐 Android MainActivity.kt:385 MainTabContent -> SinglePageTabContent
          // (TabPage.kt:44-49: 旧页立即离场, 新页 0.97 缩放 + 8 上移入场)
          SinglePageTabContent({
            targetState: this.selectedIndex,
            isDark: this.isDark,
            content: (): void => { this.tabContentBuilder(); }
          })
        }
        .width('100%')
        .height('100%')
        // Dock 总高 = 胶囊 64 + 底边悬浮 12 (NavDockSpec), 内容滚动范围追加该余量
        // (Android LocalNavExtraBottomPadding 同语义)
        .padding({ bottom: 0 });

        if (this.navDock) {
          PillNavigationBar({
            selectedIndex: this.selectedOrderedIndex(),
            items: this.orderedNavItems(),
            isDark: this.isDark,
            dock: true,
            onSelect: (index: number) => { this.selectTab(index); }
          })
          // 系统默认布局已把页面放在手势条之上, 这里只留悬浮间距, 不再叠加避让高度
          .margin({ bottom: NavDockSpec.bottomFloat });
        }
        }
        .layoutWeight(1)
        .width('100%');
      }

      if (!this.isWideScreen && !this.navDock) {
        PillNavigationBar({
          selectedIndex: this.selectedOrderedIndex(),
          items: this.orderedNavItems(),
          isDark: this.isDark,
          onSelect: (index: number) => { this.selectTab(index); }
        });
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const width: number = newArea.width as number;
      const height: number = newArea.height as number;
      const wide: boolean = width >= 600 && width >= height;
      if (wide !== this.isWideScreen) {
        this.isWideScreen = wide;
      }
    });

      // 首次启动隐私政策同意弹窗 (AGC 审核 1.1.0 / 《审核指南》7.5) — 模态, 盖住全部界面
      if (this.privacyConsentPending) {
        PrivacyConsentDialog({
          isDark: this.isDark,
          onAgree: (): void => {
            const ctx: common.UIAbilityContext = this.getUIContext().getHostContext()! as common.UIAbilityContext;
            recordPrivacyConsent(ctx);
            runPostConsentStartup(ctx);
            // 补推冷启动积压的卡片深链
            this.onPageShow();
          },
          onDecline: (): void => {
            const ctx: common.UIAbilityContext = this.getUIContext().getHostContext()! as common.UIAbilityContext;
            ctx.terminateSelf().catch((e: Error): void => {
              console.error('[MainPage] terminateSelf failed: ' + e.message);
            });
          },
          onOpenPolicy: (): void => {
            openPrivacyPolicy(this.getUIContext().getHostContext()! as common.UIAbilityContext);
          }
        });
      }
    }
    .width('100%')
    .height('100%')
    // 状态栏和手势条区域用同一底色铺满, 否则露出窗口默认白底
    .backgroundColor(colors(this.isDark).background)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]);
  }
}
