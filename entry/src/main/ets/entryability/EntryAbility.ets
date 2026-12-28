import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { i18n } from '@kit.LocalizationKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { UndoManager } from '../model/UndoManager';
import { isDarkMode, getThemeKey, publishViewPrefs, publishCourseColorPrefs, publishAliasPrefs, publishHolidayGreyPrefs, isHighRefresh, getLanguage, publishNavDockPref, isReminderEnabled, STORAGE_KEY_REMINDER_ENABLED } from '../utils/AppPrefs';
import { publishScheduleDisplayPrefs } from '../utils/ScheduleDisplayPrefs';
import { applyHighRefreshRate } from '../utils/HighRefreshRate';
import { initThemeStorage } from '../theme/Theme';
import { startSystemBarSync, stopSystemBarSync } from '../utils/SystemBarSync';
import { publishDockThemePref } from '../components/DockThemeSelector';
import { readDeepLink, publishDeepLink } from './CardDeepLink';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import {
  ensureNotificationPermission, reconcileLiveCard as reconcileCourseLiveCard, reconcileLiveCardAfterDataChange
} from '../utils/LiveCard';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { publishPeriodHeaderPrefs } from '../utils/PeriodHeaderFormatter';
import { publishGridCardTextPrefs } from '../utils/GridCardTextSpec';
import { publishViewportPolicyPrefs } from '../utils/TimetableViewportPolicy';
import { hasPrivacyConsent, publishPrivacyConsentState, runConsentGatedStartup } from '../utils/PrivacyConsent';
import { handleExternalImportWant, openExternalImportPage } from './ExternalImport';

const TAG = 'EntryAbility';
const DOMAIN = 0x0001;

export default class EntryAbility extends UIAbility {
  private timeChangeSubscriber: commonEventManager.CommonEventSubscriber | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    ScheduleRepository.setDataChangedHook((): void => {
      reconcileLiveCardAfterDataChange();
    });
    hilog.info(DOMAIN, TAG, 'onCreate');
    this.subscribeTimeChange();
    // 隐私政策同意闸门 (AGC 审核 1.1.0 用户隐私-问题1 / 《审核指南》7.5):
    // 未同意当前版本政策前不初始化 AGConnect、不联网检查更新、不申请通知权限;
    // 同意后由 MainPage 调 runConsentGatedStartup 补跑。
    const privacyConsented: boolean = publishPrivacyConsentState(this.context);
    if (privacyConsented) {
      runConsentGatedStartup(this.context);
    }
    // 语言偏好冷启动施加 — 对齐 Android LocaleHelper.wrapDefault 恒包装(存储码, 默认 zh-CN)。
    // AppPrefs 是唯一真源, 系统侧持久化只作兜底, 每次 onCreate 都施加;
    // setAppPreferredLanguage 无热切换语义, 资源按偏好语言在冷启动时加载。
    try {
      i18n.System.setAppPreferredLanguage(getLanguage(this.context));
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `setAppPreferredLanguage failed: ${e}`);
    }
    // 初始化全局响应式主题状态（AppStorage），在首个页面 build 前写入初值。
    // 自由函数版 AppPrefs 基于 getPreferencesSync，可在 onCreate 同步调用。
    try {
      initThemeStorage(isDarkMode(this.context), getThemeKey(this.context));
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `initThemeStorage failed: ${e}`);
    }
    // 启动视图偏好 (start_view / show_view_switcher) 发布到 AppStorage,
    // 让首页底栏顺序与课表视图切换器在首帧就拿到正确初值。
    try {
      publishViewPrefs(this.context);
      AppStorage.setOrCreate<boolean>(STORAGE_KEY_REMINDER_ENABLED, isReminderEnabled(this.context));
      AppStorage.setOrCreate<string>('sleepy_language', getLanguage(this.context));
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishViewPrefs failed: ${e}`);
    }
    // 界面风格 (经典 / 液态玻璃) 冷启动发布, 否则进外观页之前全部页面都按经典渲染。
    try {
      publishDockThemePref(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishDockThemePref failed: ${e}`);
    }
    // 底栏形态偏好冷启动发布 (nav_dock) — 对齐 Android MainActivity navDockFlow 收集下发布,
    // 让 MainPage @StorageProp 首帧拿到正确初值 (悬浮 Dock / 贴底通栏)。
    try {
      publishNavDockPref(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishNavDockPref failed: ${e}`);
    }
    // 课程配色三档偏好 (mode / seed / colorless) 发布到 AppStorage,
    // 让课表页/今日页的 @StorageProp 订阅者在首帧就拿到正确初值
    // (对齐 Android CourseHueStore.start 的 changeBus 订阅)。
    try {
      publishCourseColorPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishCourseColorPrefs failed: ${e}`);
    }
    // 三个别名开关 (week / grid / widget) 发布到 AppStorage,
    // 让课表页与小组件卡片的 @StorageProp 订阅者在首帧就拿到正确初值。
    try {
      publishAliasPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishAliasPrefs failed: ${e}`);
    }
    // 节假日灰显四项 (放假 / 周末 / 样式 / 忽略调休) 冷启动发布, 否则课表按默认值灰显。
    try {
      publishHolidayGreyPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishHolidayGreyPrefs failed: ${e}`);
    }
    // 课表显示设置 12 项 (缩放/圆角/副信息/行高系/分隔线/长课间/两栏/隐藏无课日)
    // 发布到 AppStorage, 让 CardsGridView / FullWeekView 的 @StorageProp
    // 订阅者在首帧就拿到正确初值 (读写层 utils/ScheduleDisplayPrefs.ets)。
    try {
      publishScheduleDisplayPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishScheduleDisplayPrefs failed: ${e}`);
    }
    // 节次表头/视口偏好冷启动发布 (合并阶段接线: CourseTableView @StorageProp 订阅者首帧初值)
    try {
      publishPeriodHeaderPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishPeriodHeaderPrefs failed: ${e}`);
    }
    // 网格卡片文字(课程名/副信息)设置的版本号冷启动发布一次, 使 CourseTableView/ConflictCards
    // 的 @StorageProp 订阅者首帧就能收到变更通知 (932c0c43c/#576)。
    try {
      publishGridCardTextPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishGridCardTextPrefs failed: ${e}`);
    }
    try {
      publishViewportPolicyPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `publishViewportPolicyPrefs failed: ${e}`);
    }
    // 外部导入接收 — 分享/打开方式拉起时提取内容进待消费槽 (无 import want 时清槽防误弹)
    try {
      handleExternalImportWant(want);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `handleExternalImportWant failed: ${e}`);
    }
    // 更新静默检查已并入 runConsentGatedStartup (同意后才联网)。
    // 隐私同意前不排程提醒/不申请通知权限/不对账实况卡片 (排程链路可能联网拉节假日数据);
    // 同意后由 MainPage 调 runPostConsentStartup 补跑。
    if (privacyConsented) {
      this.rescheduleNotifications();
      // 通知权限真实申请 — 对齐 Android POST_NOTIFICATIONS"首次开启提醒时"的申请时机。
      // 内部有 isReminderEnabled 闸门(未开提醒不打扰)与 isNotificationEnabled 预检(已授权不弹窗),
      // 用户拒绝仅记日志, 不崩、不打断启动。
      try {
        this.requestNotificationPermission();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, `requestNotificationPermission failed: ${e}`);
      }
      // 课前实况卡片对账 — 对齐 Android reconcileActiveFluidCloud(启动/回前台对账):
      // now 在任一节课 [notifyEpoch, classEpoch] 窗口内 → 拉起实况窗或降级持续通知, 否则停止。
      try {
        this.reconcileLiveCard();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, `reconcileLiveCard failed: ${e}`);
      }
    }
    // 撤回子系统: 冷启动读撤回深度偏好并立即施加(0 清两栈 / 正数裁剪 / 负数无限),
    // 同时把两栈状态广播到 AppStorage, 让课表页的 @StorageProp 订阅者在首帧拿到初值。
    // 对齐 Android SleepyApp.onCreate 的 UndoManager.applyMaxDepth(AppPrefs.getUndoDepth(this))。
    try {
      UndoManager.applyDepthFromPrefs(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `applyDepthFromPrefs failed: ${e}`);
    }
    // 高刷新率(流畅优先): 按开关声明渲染帧率 —— 对齐 Android MainActivity.onCreate
    // 里的 HighRefreshRate.apply(this, AppPrefs.isHighRefresh(this))。
    // 不表态会被系统省电逻辑限到 60Hz, 所以启动就要表态。
    try {
      applyHighRefreshRate(isHighRefresh(this.context));
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `applyHighRefreshRate failed: ${e}`);
    }
    // 卡片点击冷启动: want 里带路由参数, 写进深链通道供首页消费
    this.handleDeepLink(want);
  }

  /**
   * 卡片点击拉起 app 时的深链处理 — 对齐 Android MainActivity.handleDeepLinkIntent()。
   *
   * Android: onCreate / onNewIntent 都读 EXTRA_COURSE_ID, 查到课程后打开课程详情。
   * 鸿蒙: 卡片用 postCardAction(action='router') 拉起本 Ability, 参数在 want.parameters;
   * 这里解析后写进深链通道, MainPage 订阅并执行跳转。
   */
  onNewWant(want: Want): void {
    hilog.info(DOMAIN, TAG, 'onNewWant');
    this.handleDeepLink(want);
    // 外部导入热启动: 提取在途内容并推导入页 (Android onNewIntent → ImportReceiverActivity 同款)
    try {
      handleExternalImportWant(want);
      // 隐私同意前不推导入页 (在途内容留在待消费槽, 同意后由 MainPage 补推)
      if (hasPrivacyConsent(this.context)) {
        openExternalImportPage(this.context);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `external import onNewWant failed: ${e}`);
    }
  }

  private handleDeepLink(want: Want): void {
    try {
      const payload = readDeepLink(want);
      if (payload !== null) {
        publishDeepLink(payload);
        hilog.info(DOMAIN, TAG,
          `deep link target=${payload.target} courseId=${payload.courseId} day=${payload.day} ` +
          `startNode=${payload.startNode} agendaDate=${payload.agendaDate}`);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `handleDeepLink failed: ${e}`);
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'onDestroy');
    this.unsubscribeTimeChange();
  }

  // 动态订阅只在进程存活时收得到; 进程不在时的改动由下次回前台的重排覆盖。
  private subscribeTimeChange(): void {
    try {
      const info: commonEventManager.CommonEventSubscribeInfo = {
        events: [
          commonEventManager.Support.COMMON_EVENT_TIME_CHANGED,
          commonEventManager.Support.COMMON_EVENT_TIMEZONE_CHANGED
        ]
      };
      const subscriber: commonEventManager.CommonEventSubscriber = commonEventManager.createSubscriberSync(info);
      commonEventManager.subscribe(subscriber, (err: BusinessError, data: commonEventManager.CommonEventData): void => {
        if (err && err.code) {
          hilog.warn(DOMAIN, TAG, `time change event failed: ${err.code}`);
          return;
        }
        this.handleTimeChange();
      });
      this.timeChangeSubscriber = subscriber;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `subscribeTimeChange failed: ${e}`);
    }
  }

  private unsubscribeTimeChange(): void {
    if (this.timeChangeSubscriber === null) {
      return;
    }
    try {
      commonEventManager.unsubscribe(this.timeChangeSubscriber);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `unsubscribeTimeChange failed: ${e}`);
    }
    this.timeChangeSubscriber = null;
  }

  /**
   * 改时间/改时区后, 已发布提醒的时刻与小组件内容都要重算 — 对齐 Android BootReceiver。
   * scheduleAll 内部在提醒关闭时只撤不排; 三步各自兜错, 互不阻塞。
   */
  private handleTimeChange(): void {
    this.refreshAllWidgets();
    if (!hasPrivacyConsent(this.context)) {
      return;
    }
    this.rescheduleNotifications();
    this.reconcileLiveCard();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/MainPage', (err: BusinessError) => {
      if (err.code) {
        console.error(`Failed to load: ${JSON.stringify(err)}`);
        return;
      }
      try {
        startSystemBarSync(windowStage.getMainWindowSync());
      } catch (e) {
        hilog.warn(DOMAIN, TAG, `startSystemBarSync failed: ${e}`);
      }
      // 外部导入: 首页挂载后若在途提取有内容则推导入页 (extimport 代理接线说明)
      // 隐私同意前不推 (同意后由 MainPage 补推)
      if (hasPrivacyConsent(this.context)) {
        openExternalImportPage(this.context);
      }
    });
  }

  onWindowStageDestroy(): void {
    stopSystemBarSync();
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'onForeground — triggering widget refresh');
    // ── Refresh all widgets when app comes to foreground ──
    // Equivalent to Android: onResume → AppWidgetManager.updateAppWidget()
    this.refreshAllWidgets();
    // 隐私同意前不排程提醒/不对账实况卡片/不申请权限 (排程链路可能联网拉节假日数据)
    if (!hasPrivacyConsent(this.context)) {
      return;
    }
    // ── Reschedule notifications (catches days where reminderAgent fired without code) ──
    this.rescheduleNotifications();
    // ── 通知权限申请 + 实况卡片对账(同 onCreate 的两个钩子, 回前台再次对账) ──
    try {
      this.requestNotificationPermission();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `requestNotificationPermission failed: ${e}`);
    }
    try {
      this.reconcileLiveCard();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `reconcileLiveCard failed: ${e}`);
    }
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'onBackground');
    // ── Refresh widgets when app goes to background ──
    // Equivalent to Android: onPause → AppWidgetManager.updateAppWidget()
    this.refreshAllWidgets();
  }

  /**
   * 用当前数据重推全部小组件 — 对应 Android notifyAppWidgetViewDataChanged()。
   * 必须推完整数据: updateForm 不会触发扩展进程重新取数。
   */
  private async refreshAllWidgets(): Promise<void> {
    try {
      await WidgetUpdater.refreshAll(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `refreshAllWidgets failed: ${e}`);
    }
  }

  /**
   * Reschedule all course notifications — equivalent to Android BootReceiver + daily reschedule.
   *
   * Android uses AlarmManager + BroadcastReceiver, so the 00:05 alarm executes code
   * (BeforeClassScheduleReceiver.onReceive) to set up individual before-class alarms for the day.
   *
   * HarmonyOS reminderAgentManager only fires notifications — no code execution callback.
   * Therefore we reschedule on every app foreground + startup to ensure today's alarms are set.
   */
  private async rescheduleNotifications(): Promise<void> {
    try {
      const ctx = this.context;
      const scheduler = new CourseNotificationScheduler(ctx);
      await scheduler.scheduleAll();
      hilog.info(DOMAIN, TAG, 'Notifications rescheduled');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `rescheduleNotifications failed: ${e}`);
    }
  }

  /**
   * 通知权限真实申请 — 见 LiveCard.ensureNotificationPermission。
   * 鸿蒙提醒排程了但从未弹过系统授权框(全库零处 requestEnableNotification),
   * 这里补上真实申请; 用户拒绝仅记日志, 不崩。
   */
  private async requestNotificationPermission(): Promise<void> {
    try {
      await ensureNotificationPermission(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `ensureNotificationPermission failed: ${e}`);
    }
  }

  /**
   * 课前实况卡片对账 — 见 LiveCard.reconcileLiveCard。
   * 对齐 Android reconcileActiveFluidCloud: 启动/回前台时, now 在任一节课
   * [notifyEpoch, classEpoch] 课前窗口内 → 投放(实况窗优先, 降级持续通知), 否则停止。
   */
  private async reconcileLiveCard(): Promise<void> {
    try {
      await reconcileCourseLiveCard(this.context);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `reconcileLiveCard failed: ${e}`);
    }
  }
}
