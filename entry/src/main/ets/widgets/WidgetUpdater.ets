/**
 * WidgetUpdater — 完整翻译 WidgetUpdater.kt
 * Widget 主动更新调度器：
 * — 数据变更时调用 notifyDataChanged
 * — 同时刷新所有 Form Kit 小组件
 * — 带重试机制（3次，每次间隔500ms）
 * — 定期刷新通过 form_config.json 的 updateDuration 配置
 *
 * 原 Kotlin: WidgetUpdater object
 * 对应 HarmonyOS: formProvider API
 */

import { formProvider, formBindingData, formInfo } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'WidgetUpdater';
const DOMAIN = 0x0001;
const MAX_RETRIES = 3;
const RETRY_DELAY_MS = 500;

export class WidgetUpdater {
  /**
   * 注册定期刷新（幂等）。
   * 原 Kotlin: WidgetUpdater.schedule(context)
   *
   * HarmonyOS: 定期刷新在 form_config.json 中配置 updateDuration,
   * 或在 FormExtensionAbility 中通过 formProvider.updateForm 手动触发。
   * 此处仅记录日志，实际定时机制由系统管理。
   */
  static schedule(): void {
    hilog.info(DOMAIN, TAG, 'schedule: periodic refresh configured via form_config.json updateDuration');
  }

  /**
   * 立即刷新所有已放置的小组件。
   * 带重试：确保最终生效。
   *
   * 原 Kotlin: WidgetUpdater.notifyDataChanged(context)
   *   — 遍历 TodayWidget / WeekListWidget / WeekGridWidget / TwoDayWidget
   *   — 每个调 .update(context, id)
   *   — 失败重试最多 3 次
   *
   * HarmonyOS: formProvider.updateForm 触发 FormExtensionAbility.onUpdateForm
   * ScheduleWidget.onUpdateForm 内部分发到正确的卡类型。
   *
   * @param formIds 所有已放置小组件的 formId 列表
   */
  static async notifyDataChanged(formIds: string[]): Promise<void> {
    if (!formIds || formIds.length === 0) {
      hilog.info(DOMAIN, TAG, 'notifyDataChanged: no forms to update');
      return;
    }

    hilog.info(DOMAIN, TAG, `notifyDataChanged: updating ${formIds.length} forms`);
    let pendingIds: string[] = formIds.slice();
    for (let attempt = 1; attempt <= MAX_RETRIES && pendingIds.length > 0; attempt++) {
      const failedIds: string[] = [];
      for (const formId of pendingIds) {
        try {
          await formProvider.updateForm(formId, formBindingData.createFormBindingData({}));
        } catch (e) {
          failedIds.push(formId);
          hilog.warn(DOMAIN, TAG, `updateForm failed for ${formId}: ${e}`);
        }
      }
      hilog.info(DOMAIN, TAG, `forms updated: ${pendingIds.length - failedIds.length}/${pendingIds.length} (attempt ${attempt})`);
      pendingIds = failedIds;
      if (pendingIds.length > 0 && attempt < MAX_RETRIES) {
        await new Promise<void>((resolve: () => void) => setTimeout(resolve, RETRY_DELAY_MS));
      }
    }
    if (pendingIds.length > 0) {
      hilog.error(DOMAIN, TAG, `form refresh incomplete after ${MAX_RETRIES} attempts: ${pendingIds.join(',')}`);
    }
  }

  /**
   * 获取当前所有已放置小组件的 formId。
   * 调用方先获取 formIds，再传入 notifyDataChanged。
   *
   * @returns formId 数组
   */
  static async getFormIds(): Promise<string[]> {
    try {
      const forms = await formProvider.getPublishedRunningFormInfos();
      return forms.map((f: formInfo.RunningFormInfo): string => f.formId);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `getFormsInfo failed: ${e}`);
      return [];
    }
  }

  /**
   * 便捷方法：自动获取 formIds 并刷新所有小组件。
   * 等同于 Kotlin WidgetUpdater.notifyDataChanged()。
   */
  static async refreshAll(): Promise<void> {
    try {
      const formIds = await WidgetUpdater.getFormIds();
      await WidgetUpdater.notifyDataChanged(formIds);
    } catch (e) {
      hilog.error(DOMAIN, TAG, `refreshAll failed: ${e}`);
    }
  }
}