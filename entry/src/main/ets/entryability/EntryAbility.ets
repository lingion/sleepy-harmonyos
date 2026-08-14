import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { window } from '@kit.ArkUI';
import { formBindingData, formProvider, formInfo } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CourseNotificationScheduler } from '../widgets/CourseNotificationScheduler';
import { isDarkMode, getThemeKey } from '../utils/AppPrefs';
import { initThemeStorage } from '../theme/Theme';

const TAG = 'EntryAbility';
const DOMAIN = 0x0001;

interface FormInfoInternal extends formInfo.FormInfo {
  formId?: string;
}

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'onCreate');
    // 初始化全局响应式主题状态（AppStorage），在首个页面 build 前写入初值。
    // 自由函数版 AppPrefs 基于 getPreferencesSync，可在 onCreate 同步调用。
    try {
      initThemeStorage(isDarkMode(this.context), getThemeKey(this.context));
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `initThemeStorage failed: ${e}`);
    }
    this.rescheduleNotifications();
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/MainPage', (err: BusinessError) => {
      if (err.code) {
        console.error(`Failed to load: ${JSON.stringify(err)}`);
        return;
      }
    });
  }

  onWindowStageDestroy(): void {}

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'onForeground — triggering widget refresh');
    // ── Refresh all widgets when app comes to foreground ──
    // Equivalent to Android: onResume → AppWidgetManager.updateAppWidget()
    this.refreshAllWidgets();
    // ── Reschedule notifications (catches days where reminderAgent fired without code) ──
    this.rescheduleNotifications();
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'onBackground');
    // ── Refresh widgets when app goes to background ──
    // Equivalent to Android: onPause → AppWidgetManager.updateAppWidget()
    this.refreshAllWidgets();
  }

  /**
   * Trigger update for all active form widgets.
   * Similar to Android AppWidgetManager.notifyAppWidgetViewDataChanged().
   */
  private async refreshAllWidgets(): Promise<void> {
    try {
      const forms = await formProvider.getFormsInfo();
      for (const form of forms) {
        const fid = (form as FormInfoInternal).formId || '';
        try {
          await formProvider.updateForm(fid, formBindingData.createFormBindingData({}));
        } catch (e) {
          hilog.warn(DOMAIN, TAG, `Failed to trigger refresh for form ${fid}: ${e}`);
        }
      }
      hilog.info(DOMAIN, TAG, `Triggered refresh for ${forms.length} widgets`);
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
}