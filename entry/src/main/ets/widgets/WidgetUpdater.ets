/**
 * WidgetUpdater — 课表或设置变更后刷新所有已放置的小组件 (Android WidgetUpdater.kt 对应物)。
 *
 * formProvider.updateForm 只把数据交给卡面, 不会触发扩展进程的 onUpdateForm,
 * 所以这里由主 App 进程自己算出每张卡片的整包数据再推。
 * 定期刷新由 form_config.json 的 updateDuration 与 setFormNextRefreshTime 负责。
 */

import { Context } from '@kit.AbilityKit';
import { formProvider, formInfo } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { prefsContextOrNull } from '../utils/AppPrefs';
import { reloadTodayNav } from '../utils/WidgetDateNavPrefs';
import { WidgetPublisher } from './WidgetPublisher';

const TAG = 'WidgetUpdater';
const DOMAIN = 0x0001;
const MAX_RETRIES = 3;
const RETRY_DELAY_MS = 500;

export class WidgetUpdater {
  /** 正在进行的一轮刷新; 期间的新请求合并成紧接着的一轮 */
  private static running: Promise<void> | null = null;
  private static dirty: boolean = false;

  /**
   * 用当前数据刷新全部已放置的小组件。
   *
   * 刷新期间再次调用不会并发重复推送, 而是在本轮结束后补跑一轮, 保证最后一次
   * 数据变更一定落到卡面。3 次重试后仍有卡片失败则抛错, 由调用方决定是否提示。
   */
  static async refreshAll(context: Context | null = null): Promise<void> {
    const ctx: Context | null = context ?? prefsContextOrNull();
    if (ctx === null) {
      throw new Error('Widget refresh failed: no context');
    }
    WidgetUpdater.dirty = true;
    if (WidgetUpdater.running === null) {
      WidgetUpdater.running = WidgetUpdater.drain(ctx);
    }
    await WidgetUpdater.running;
  }

  private static async drain(context: Context): Promise<void> {
    try {
      while (WidgetUpdater.dirty) {
        WidgetUpdater.dirty = false;
        await WidgetUpdater.publishAll(context);
      }
    } finally {
      WidgetUpdater.running = null;
    }
  }

  private static async publishAll(context: Context): Promise<void> {
    const raw = await formProvider.getPublishedRunningFormInfos();
    let pending: formInfo.RunningFormInfo[] = Array.isArray(raw) ? raw : [];
    reloadTodayNav(context);
    const publisher = new WidgetPublisher(context);
    for (let attempt = 1; attempt <= MAX_RETRIES && pending.length > 0; attempt++) {
      const failed: formInfo.RunningFormInfo[] = [];
      for (const form of pending) {
        try {
          await publisher.publish(form.formId, form.formName, String(form.dimension || ''));
        } catch (e) {
          failed.push(form);
          hilog.warn(DOMAIN, TAG, `publish failed for ${form.formId}: ${e}`);
        }
      }
      hilog.info(DOMAIN, TAG, `forms updated: ${pending.length - failed.length}/${pending.length} (attempt ${attempt})`);
      pending = failed;
      if (pending.length > 0 && attempt < MAX_RETRIES) {
        await new Promise<void>((resolve: () => void) => setTimeout(resolve, RETRY_DELAY_MS));
      }
    }
    if (pending.length > 0) {
      throw new Error(`Widget refresh failed after ${MAX_RETRIES} attempts: ${pending.length} form(s)`);
    }
  }
}
