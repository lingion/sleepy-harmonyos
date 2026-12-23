/**
 * ScheduleWidget — 小组件的 FormExtensionAbility 入口。
 *
 * 只负责生命周期: 添加、定时刷新、卡面事件、移除。
 * 数据装载与推送在 WidgetPublisher, 主 App 进程经 WidgetUpdater 走同一份代码。
 */

import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { initStr } from './WidgetData';
import { AppPrefs as GlobalAppPrefs } from '../utils/AppPrefs';
import {
  CardLinkParams, parseCardEvent, TODAY_NAV_PREV, TODAY_NAV_NEXT, TODAY_NAV_RESET
} from './WidgetCards';
import { removeTodayNav } from '../utils/WidgetDateNavPrefs';
import { removeWidgetInstancePrefs } from './WidgetBindingPrefs';
import { TodayWidgetAppearanceStore } from './TodayWidgetAppearance';
import { FormLoadingData, WidgetPublisher } from './WidgetPublisher';

const TAG = 'ScheduleWidget';
const DOMAIN = 0x0001;
/** 除主偏好、自定义主题、小组件外观外, 卡片还要读的偏好文件 */
const INSTANCE_PREFS_FILES: string[] = ['widget_instance_prefs'];
/** 刚添加的卡片立即取数: 最多 3 次, 间隔递增; 都失败时由 WidgetPublisher 安排系统重试 */
const FIRST_PUBLISH_DELAYS_MS: number[] = [0, 800, 2500];

export default class ScheduleWidget extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, TAG, 'onAddForm');
    // 扩展进程冷启动即落定 AppPrefs.context, 避免 WithoutContext 系列退化到
    // 仅测试环境可用的 AbilityDelegator 兜底(生产环境必抛 TypeError, 见 hilog)。
    GlobalAppPrefs.init(this.context);
    // 先返回加载态, 随即取数推送。不等系统下一次定时刷新: 那可能是半小时之后。
    const params: Record<string, Object> = want.parameters ?? {};
    const formId: string = String(params[formInfo.FormParam.IDENTITY_KEY] ?? '');
    const formName: string = String(params[formInfo.FormParam.NAME_KEY] ?? '');
    const dimension: string = String(params[formInfo.FormParam.DIMENSION_KEY] ?? '');
    if (formId !== '') {
      this.publishNewForm(formId, formName, dimension);
    }
    return formBindingData.createFormBindingData(new FormLoadingData());
  }

  /**
   * 扩展进程常驻时偏好停在它启动那一刻的副本, 主 App 之后改的主题、当前课表、
   * 显示设置都读不到。每次取数前让下一次读取直接来自磁盘。
   */
  private readFreshPrefs(): void {
    GlobalAppPrefs.reloadFromDisk(this.context, INSTANCE_PREFS_FILES);
  }

  private async publishNewForm(formId: string, formName: string, dimension: string): Promise<void> {
    for (const delay of FIRST_PUBLISH_DELAYS_MS) {
      // 首次也让出一轮: onAddForm 返回后系统才登记这张卡片
      await new Promise<void>((resolve: () => void) => setTimeout(resolve, delay));
      try {
        this.readFreshPrefs();
        await new WidgetPublisher(this.context).publish(formId, formName, dimension);
        return;
      } catch (e) {
        hilog.warn(DOMAIN, TAG, `first publish failed: ${e}`);
      }
    }
  }

  async onUpdateForm(formId: string): Promise<void> {
    hilog.info(DOMAIN, TAG, `onUpdateForm: ${formId}`);
    // 同一扩展进程可能先收到 onUpdateForm(进程被系统复用时 onAddForm 不会重入),
    // 这里再落一次保证 context 就绪, 幂等。
    GlobalAppPrefs.init(this.context);
    try {
      this.readFreshPrefs();
      await new WidgetPublisher(this.context).publish(formId);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `onUpdateForm failed: ${e}`);
    }
  }

  /**
   * 卡片点击事件。跳转类点击由卡面 postCardAction('router') 直接拉起 UIAbility,
   * 不经过这里; 这里只处理今日卡就地翻页的 message 事件。
   */
  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, `onFormEvent: ${formId}, ${message}`);
    // 导航分支会读偏好与字符串资源, 同 onUpdateForm 一样先落定 context
    // (扩展进程被复用时 onAddForm 不会重入, 不能假定已初始化)。
    GlobalAppPrefs.init(this.context);
    initStr(this.context);
    try {
      const parsed: CardLinkParams | null = parseCardEvent(message);
      if (parsed === null) return;
      // 今日卡日期导航 (Android handleNav): prev/next/reset 就地重推数据, 不拉起 App
      if (parsed.target === TODAY_NAV_PREV || parsed.target === TODAY_NAV_NEXT
        || parsed.target === TODAY_NAV_RESET) {
        this.readFreshPrefs();
        new WidgetPublisher(this.context).handleTodayNav(formId, parsed.target);
        return;
      }
      hilog.info(DOMAIN, TAG, `onFormEvent pass-through target=${parsed.target} (routed by card router event)`);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `onFormEvent handling failed: ${e}`);
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onRemoveForm: ${formId}`);
    // Android 各 Provider.onDeleted: 清绑定/滚动/紧凑窗口/宽档标签侧 + 今日导航态。
    // formId 系统可能复用, 残留偏好会让新实例继承前任设置。
    try {
      removeWidgetInstancePrefs(this.context, formId);
      removeTodayNav(this.context, formId);
      // Android 各 Provider.onDeleted v110: TodayWidgetAppearanceStore.remove(context, id)
      TodayWidgetAppearanceStore.remove(this.context, formId);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, `onRemoveForm cleanup failed: ${e}`);
    }
  }

  onCastToNormalForm(formId: string): void {
    hilog.info(DOMAIN, TAG, `onCastToNormalForm: ${formId}`);
  }
}
