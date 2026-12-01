import { router, promptAction, mediaquery } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import {
  AppPrefs, START_VIEW_CARDS, START_VIEW_TODAY, STORAGE_KEY_START_VIEW,
  getThemeMode, isDarkMode, setSystemDarkSnapshot, THEME_MODE_SYSTEM, STORAGE_KEY_NAV_DOCK
} from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { PillNavigationBar, NavItem, NavIconMotionKey, SinglePageTabContent } from '../components/NavigationComponents';
import { SchedulePage } from './SchedulePage';
import { TodayPage } from './TodayPage';
import { ManagementPage } from './ManagementPage';
import { MinePage } from './MinePage';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import {
  DeepLinkPayload, DEEP_LINK_TARGET_TODAY, DEEP_LINK_TARGET_AGENDA,
  AGENDA_EXTRA_DATE, subscribeDeepLink, takePendingDeepLink
} from '../entryability/CardDeepLink';
import { dismissUpdateNotice, openReleasePage } from '../utils/UpdateNotifier';
import { WidgetUpdater } from '../widgets/WidgetUpdater';

@Entry
@Component
struct MainPage {
  @State selectedIndex: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** 启动视图 — 对齐 Android SleepyNavHost.startViewFlow */
  @StorageProp(STORAGE_KEY_START_VIEW) startView: string = START_VIEW_CARDS;
  /** 更新横幅可见性 — UpdateNotifier 冷启动检查后发布 (对齐 Android SleepyNavHost 全局横幅) */
  @StorageProp('sleepy_update_notice_visible') updateNoticeVisible: boolean = false;
  /** 横幅展示的新版本号 — UpdateNotifier 写入 (形如 1.2.3, 不带 v 前缀) */
  @StorageProp('sleepy_update_available_version') updateAvailableVersion: string = '';
  private navItems: NavItem[] = MainPage.createNavItems();
  /** 深链退订函数 */
  private unsubscribeDeepLink: (() => void) | null = null;
  /** 上一次返回键时刻 — 双击退出的间隔判定 */
  private lastBackAt: number = 0;
  /** 待推的议程日期 — 页面尚未显示时先存着, 显示后再推 */
  private pendingAgendaDate: string = '';
  /** 页面是否已显示 — 只有显示后才做 router 操作 */
  private pageShown: boolean = false;
  /** 系统深浅 mediaquery 监听 — prefers-color-scheme 信号源 (theme_mode 跟随系统档) */
  private systemDarkQuery: mediaquery.MediaQueryListener | null = null;
  /** 底栏形态 — nav_dock 偏好 (false=贴底通栏, true=悬浮药丸 Dock), AppStorage 订阅 */
  @StorageProp(STORAGE_KEY_NAV_DOCK) navDock: boolean = false;

  private static createNavItems(): NavItem[] {
    const items: NavItem[] = [];
    // 动效键 — 对齐 Android MainActivity.kt:238-241 Tab 枚举 motionKey 逐项映射
    const schedule = new NavItem();
    schedule.icon = $r('sys.symbol.calendar');
    schedule.label = '';
    schedule.route = 'pages/SchedulePage';
    schedule.motionKey = NavIconMotionKey.PAGE_FLIP;
    items.push(schedule);
    const today = new NavItem();
    today.icon = $r('sys.symbol.calendar_badge_clock');
    today.label = '';
    today.route = 'pages/TodayPage';
    today.motionKey = NavIconMotionKey.HOP;
    items.push(today);
    const manage = new NavItem();
    manage.icon = $r('sys.symbol.gearshape');
    manage.label = '';
    manage.route = 'pages/ManagementPage';
    manage.motionKey = NavIconMotionKey.GEAR_SPIN;
    items.push(manage);
    const mine = new NavItem();
    mine.icon = $r('sys.symbol.person');
    mine.label = '';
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
    // 徽标 — 对齐 Android SleepyNavHost.kt:606: badge = updateNoticeVisible && tab == Mine
    const out: NavItem[] = [];
    for (let i = 0; i < ordered.length; i++) {
      const item: NavItem = ordered[i];
      const copy: NavItem = new NavItem();
      copy.icon = item.icon;
      copy.label = item.label;
      copy.route = item.route;
      copy.motionKey = item.motionKey;
      copy.badge = item.route === 'pages/MinePage' && this.updateNoticeVisible;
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
      await AppPrefs.init(getContext(this));

      // 底栏标签 — 静态创建时无组件上下文, 这里用本地化资源填齐
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const labels: string[] = [
        ctx.resourceManager.getStringByNameSync('tab_schedule'),
        ctx.resourceManager.getStringByNameSync('tab_today'),
        ctx.resourceManager.getStringByNameSync('tab_manage'),
        ctx.resourceManager.getStringByNameSync('tab_mine')
      ];
      for (let i = 0; i < this.navItems.length && i < labels.length; i++) {
        this.navItems[i].label = labels[i];
      }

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
        setSystemDarkSnapshot(getContext(this), q.matches);
        this.applyThemeFollowSystem(q.matches);
        q.on('change', (result: mediaquery.MediaQueryResult) => {
          try {
            const ctx = getContext(this);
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
    if (getThemeMode(getContext(this)) !== THEME_MODE_SYSTEM) {
      return;
    }
    const dark: boolean = isDarkMode(getContext(this), systemDark);
    if (dark === SleepyThemeContext.isDark) {
      return;
    }
    SleepyThemeContext.fromPrefs(dark, AppPrefs.getThemeKey());
    WidgetUpdater.refreshAll();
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
    if (this.pendingAgendaDate.length > 0) {
      const date: string = this.pendingAgendaDate;
      this.pendingAgendaDate = '';
      this.pushDailyAgenda(date);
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
    router.pushUrl({
      url: 'pages/DailyAgendaPage',
      params: params
    }).catch((e: Error): void => {
      console.error('[MainPage] openDailyAgenda failed: ' + e.message);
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
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      const repo: ScheduleRepository = new ScheduleRepository(db);
      const course = await repo.getCourse(courseId);
      if (!course) {
        console.warn('[MainPage] deep link course not found: ' + String(courseId));
        return;
      }
      // 课表页在前台: 先切到课表页签, 课表页再定位到该课程
      this.selectedIndex = 0;
      router.pushUrl({
        url: 'pages/AddCoursePage',
        params: { editingCourseId: course.id, tableId: course.tableId }
      });
    } catch (e) {
      console.error('[MainPage] openCourseEditor failed: ' + String(e));
    }
  }

  private selectTab(index: number): void {
    this.selectedIndex = this.tabIndexForOrdered(index);
  }

  /**
   * 返回键 — 对齐 Android SleepyNavHost.MainRoute 的两级 BackHandler:
   *   不在默认主页 → 先回默认主页
   *   在默认主页   → 2 秒内再按一次才退出, 否则提示「再按一次返回退出」
   * 默认主页 = start_view 决定的第一个页签 (today → 今日, 否则 课表)。
   */
  onBackPress(): boolean {
    const homeIndex: number = this.startView === START_VIEW_TODAY ? 1 : 0;
    if (this.selectedIndex !== homeIndex) {
      this.selectedIndex = homeIndex;
      return true;
    }
    const now: number = systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE);
    if (now - this.lastBackAt < 2000) {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      ctx.terminateSelf().catch((e: Error): void => {
        console.error('[MainPage] terminateSelf failed: ' + e.message);
      });
      return true;
    }
    this.lastBackAt = now;
    promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.exit_press_back_again')) });
    return true;
  }

  /** 页签内容 — 原 build 内 if/else 原样搬移; 条件渲染即 Android key(targetState) 离场语义 */
  @Builder
  tabContentBuilder() {
    if (this.selectedIndex === 0) {
      SchedulePage({
        onGoManage: () => { this.selectedIndex = 2; }
      });
    } else if (this.selectedIndex === 1) {
      TodayPage();
    } else if (this.selectedIndex === 2) {
      ManagementPage({
        onImportRequested: () => { router.pushUrl({ url: 'pages/imports/JwImportPage' }); },
        onCreateRequested: (tableId: number) => { router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: tableId } }); },
        onManualAddRequested: (tableId: number) => { router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: tableId } }); },
        onEditRequested: (tableId: number) => { router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: tableId } }); }
      });
    } else {
      MinePage();
    }
  }

  build() {
    Column() {
      // ── 更新横幅 (对齐 Android SleepyNavHost 全局横幅): 顶部横幅区, 内容壳层之上 ──
      // @StorageProp 订阅 AppStorage 键, UpdateNotifier 发布/清除时横幅即时出现/消失。
      if (this.updateNoticeVisible) {
        Row() {
          Text($r('app.string.update_found_title', this.updateAvailableVersion))
            .fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onPrimaryContainer)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis });
          // 主操作 — 打开 GitHub Release 页 (UpdateNotifier.openReleasePage)
          Text($r('app.string.pg_view_update'))
            .fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).primaryContainer)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(colors(this.isDark).onPrimaryContainer)
            .onClick(() => { openReleasePage(getContext(this)); });
          // 次操作 — 按版本记忆忽略, 下一版自然重新显示 (dismissUpdateNotice 写已忽略版本)
          Text($r('app.string.pg_dismiss_update'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimaryContainer)
            .margin({ left: 8 })
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .onClick(() => {
              const version: string = this.updateAvailableVersion;
              if (version.length > 0) {
                dismissUpdateNotice(getContext(this), version);
                // 本地即时隐藏兜底 — dismissUpdateNotice 内部也会置 NOTICE_KEY=false
                this.updateNoticeVisible = false;
              }
            });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .backgroundColor(colors(this.isDark).primaryContainer)
        .alignItems(VerticalAlign.Center);
      }

      // 底栏双形态 — 对齐 Android SleepyNavHost.kt:815/857: dock=true 时悬浮药丸
      // 叠在内容之上 (FAB 语义: 内容画到屏底, 滚动范围多留 Dock 总高), 贴底时通栏。
      Stack({ alignContent: Alignment.Bottom }) {
        Stack() {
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
        .padding({ bottom: this.navDock ? 76 : 0 });

        if (this.navDock) {
          PillNavigationBar({
            selectedIndex: this.selectedOrderedIndex(),
            items: this.orderedNavItems(),
            isDark: this.isDark,
            dock: true,
            onSelect: (index: number) => { this.selectTab(index); }
          })
          // NavDockSpec.bottomFloat = 12 — 胶囊底边悬于手势条上方
          .margin({ bottom: 12 });
        }
      }
      .layoutWeight(1)
      .width('100%');

      if (!this.navDock) {
        PillNavigationBar({
          selectedIndex: this.selectedOrderedIndex(),
          items: this.orderedNavItems(),
          isDark: this.isDark,
          onSelect: (index: number) => { this.selectTab(index); }
        });
      }    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }
}