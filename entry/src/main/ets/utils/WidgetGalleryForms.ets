import { Want } from '@kit.AbilityKit';

/** 卡片编号对应的卡片名 — 与 resources/base/profile/form_config.json 的 name 一致 */
export function galleryFormName(key: string): string {
  if (key === 'weekgrid44') return 'WeekGridWidgetCard';
  if (key === 'weekgrid42v') return 'WeekGridWideWidgetCard';
  if (key === 'weekgrid42h') return 'WeekGridWideHWidgetCard';
  if (key === 'weekgrid22') return 'WeekGridSmallWidgetCard';
  if (key === 'today44') return 'TodayWidgetCard';
  if (key === 'today42') return 'TodayWideWidgetCard';
  if (key === 'today22') return 'TodaySmallWidgetCard';
  if (key === 'weeklist44') return 'WeekListWidgetCard';
  if (key === 'weeklist42') return 'WeekListWideWidgetCard';
  if (key === 'weeklist22') return 'WeekListSmallWidgetCard';
  if (key === 'weekview44') return 'WeekViewWidgetCard';
  if (key === 'weekview22') return 'WeekViewSmallWidgetCard';
  if (key === 'twoday44') return 'TwoDayWidgetCard';
  if (key === 'twoday42') return 'TwoDayWideWidgetCard';
  if (key === 'twoday22') return 'TwoDaySmallWidgetCard';
  return '';
}

/** 卡片尺寸枚举 — formInfo.FormDimension: 2 = 2x2, 3 = 2x4, 4 = 4x4 */
export function galleryFormDimension(key: string): number {
  if (key.indexOf('44') >= 0) return 4;
  if (key.indexOf('42') >= 0) return 3;
  return 2;
}

/**
 * 打开系统卡片管理页的参数。只给包名时系统不知道要加哪一款,
 * 必须带上卡片扩展名、模块名、卡片名和尺寸。
 */
export function buildFormManagerWant(key: string): Want {
  const parameters: Record<string, Object> = {
    'ohos.extra.param.key.form_dimension': galleryFormDimension(key),
    'ohos.extra.param.key.form_name': galleryFormName(key),
    'ohos.extra.param.key.module_name': 'entry'
  };
  const want: Want = {
    bundleName: 'com.lingion.sleepy',
    abilityName: 'ScheduleWidget',
    parameters: parameters
  };
  return want;
}
