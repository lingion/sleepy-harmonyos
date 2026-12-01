/**
 * ReminderTableScope — 每表独立提醒的作用域解析(Android #143)
 *
 * 移植自 Android 真源:
 *   data/repository/ReminderTableScope.kt          — resolveReminderTableScope 纯函数
 *   widget/notification/DailyAgenda.kt             — notificationSourceLabels(表名来源标注)
 *
 * Android 语义(1:1):
 *   任一课表做过手动覆盖(reminderOverride != null) → 完全按各表 override 决定;
 *   否则 → 只有"选中的表"(selectedTableId, 无则默认表, 再无则第一张)参与提醒。
 *   Android 的 selectedTableId = AppPrefs.getCurrentTableId(持久化选中课表);
 *   鸿蒙端"选中的表"还没有持久化键(data 域缺口), 这里传入
 *   WidgetTableResolver.resolveCurrentTable() 的结果 id — 它是鸿蒙端
 *   小组件/提醒侧现行的"当前表"口径, 行为等价于 Android 的 selected 回退链。
 */

import { TimeTableEntity } from '../model/ScheduleData';

const TAG = 'ReminderTableScope';

/** 每表生效提醒开关(id → 生效值) — Android 返回改写 reminderEnabled 的表列表, 鸿蒙端以 Map 等价承载 */
export function resolveReminderTableScope(
  tables: TimeTableEntity[],
  selectedTableId: number
): Map<number, boolean> {
  const result: Map<number, boolean> = new Map<number, boolean>();
  let customized: boolean = false;
  for (const table of tables) {
    if (table.reminderOverride !== null && table.reminderOverride !== undefined) {
      customized = true;
      break;
    }
  }
  const selected: TimeTableEntity | undefined =
    tables.find((t: TimeTableEntity): boolean => t.id === selectedTableId) ??
    tables.find((t: TimeTableEntity): boolean => t.isDefault) ??
    tables[0];
  for (const table of tables) {
    const enabled: boolean = customized
      ? table.reminderOverride === true
      : table.id === (selected?.id ?? -1) && table.reminderEnabled;
    result.set(table.id, enabled);
  }
  return result;
}

/**
 * 多表来源标注 — Android DailyAgenda.kt notificationSourceLabels 的 1:1 移植。
 * 只在开启提醒的表多于一张时才有标注(单表无来源语义); 标签 = 表名
 * (16 码点内原样, 超出取首 8 + … + 末 7 码点, 两端都保住), 重名加 #id 区分。
 */
export function notificationSourceLabels(tables: TimeTableEntity[], unknownTable: string): Map<number, string> {
  const result: Map<number, string> = new Map<number, string>();
  const distinct: TimeTableEntity[] = [];
  const seen: Set<number> = new Set<number>();
  for (const t of tables) {
    if (seen.has(t.id)) continue;
    seen.add(t.id);
    distinct.push(t);
  }
  if (distinct.length <= 1) {
    return result;
  }
  const labels: Map<number, string> = new Map<number, string>();
  for (const table of distinct) {
    const name: string = table.name.trim().length > 0 ? table.name.trim() : unknownTable;
    // 按 Unicode 码点切分(代理对面每个码点算 1) — 对齐 Android codePoints 口径
    const points: number[] = [];
    let idx: number = 0;
    while (idx < name.length) {
      const cp: number = name.codePointAt(idx) ?? 0;
      points.push(cp);
      idx = idx + (cp > 0xffff ? 2 : 1);
    }
    const toText = (cps: number[]): string =>
      cps.map((cp: number): string => String.fromCodePoint(cp)).join('');
    const label: string = points.length <= 16
      ? name
      : toText(points.slice(0, 8)) + '…' + toText(points.slice(points.length - 7));
    labels.set(table.id, label);
  }
  // 重名消歧: 重名的名字统一追加 " #id" — 对齐 Android while (labels.values.toSet().size != labels.size)
  let needDisambiguate: boolean = false;
  const valueSet: Set<string> = new Set<string>();
  labels.forEach((name: string): void => {
    if (valueSet.has(name)) needDisambiguate = true;
    valueSet.add(name);
  });
  if (needDisambiguate) {
    const counts: Map<string, number> = new Map<string, number>();
    labels.forEach((name: string): void => {
      counts.set(name, (counts.get(name) ?? 0) + 1);
    });
    labels.forEach((name: string, id: number): void => {
      if ((counts.get(name) ?? 0) > 1) {
        labels.set(id, `${name} #${id}`);
      }
    });
  }
  labels.forEach((name: string, id: number): void => {
    result.set(id, name);
  });
  return result;
}
