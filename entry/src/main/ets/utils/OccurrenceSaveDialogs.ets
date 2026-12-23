/**
 * OccurrenceSaveDialogs — 保存链决策弹窗, 1:1 移植 Android
 * ui/screen/edit/OccurrenceSaveDialogs.kt 的 ask/destinations/confirmConflicts
 * (:36-95): Android 用 suspendCancellableCoroutine + Compose 宿主挂起,
 * 鸿蒙端用 promptAction.showDialog 的 Promise 承载同一挂起点;
 * 取消/关闭 = answer(null) → 返回 null。
 */
import { Context } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { CourseOccurrences } from '../model/CourseOccurrence';
import { currentWeek, semesterStatus, SemesterStatus } from './DateUtils';
import { HolidayTransferEntry } from './WeekDisplayResolver';
import { colors, STORAGE_KEY_IS_DARK } from '../theme/Theme';

export class OccurrenceSaveDialogs {
  /** ask — 对齐 Android OccurrenceSaveDialogs.ask (:36-45) */
  static async ask(context: Context, title: string, message: string,
    choices: string[]): Promise<number | null> {
    const accent: string = colors(AppStorage.get<boolean>(STORAGE_KEY_IS_DARK) ?? false).primary;
    const buttons: promptAction.Button[] = [];
    for (const c of choices) {
      const b: promptAction.Button = { text: c, color: accent };
      buttons.push(b);
    }
    try {
      const res: promptAction.ShowDialogSuccessResponse = await promptAction.showDialog({
        title: title,
        message: message,
        buttons: buttons
      });
      return res.index;
    } catch (e) {
      return null;
    }
  }

  /**
   * 带「返回检查」的询问 — 对齐 Android OccurrenceSaveDialogHost (:99-121): 除选项外固定有一个返回按钮。
   * 选返回、点弹窗外或按返回键都得到 null; 其余返回选项序号。
   */
  private static async decide(context: Context, title: string, message: string,
    choices: string[]): Promise<number | null> {
    const goBack: string = context.resourceManager.getStringSync($r('app.string.conflict_detail_go_back'));
    const pick: number | null = await OccurrenceSaveDialogs.ask(context, title, message, [goBack].concat(choices));
    return pick === null || pick === 0 ? null : pick - 1;
  }

  /**
   * destinations — 调休询问链, 对齐 Android OccurrenceSaveDialogs.destinations
   * (:48-92): 对每个受调休影响的日期询问「随调休/直接安排」(直接安排须过覆盖
   * 确认; 随调休则重定到源日), 拆掉与该日冲突的原周段。返回 null = 用户取消。
   */
  static async destinations(context: Context, drafts: CourseEntity[], table: TimeTableEntity,
    transfers: HolidayTransferEntry[]): Promise<CourseEntity[] | null> {
    let result: CourseEntity[] = [];
    for (const draft of drafts) {
      if (draft.fixedDate !== null && draft.fixedDate !== undefined) {
        result.push(draft);
        continue;
      }
      let remaining: CourseEntity[] = [draft];
      // 受影响日期 = source+target 去重升序 — 对齐 Android :53
      const seen: Set<string> = new Set<string>();
      const affected: string[] = [];
      for (const t of transfers) {
        if (!seen.has(t.sourceDate)) {
          seen.add(t.sourceDate);
          affected.push(t.sourceDate);
        }
        if (!seen.has(t.targetDate)) {
          seen.add(t.targetDate);
          affected.push(t.targetDate);
        }
      }
      affected.sort();
      for (const date of affected) {
        const parts: string[] = date.split('-');
        const d: Date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
        const week: number = currentWeek(table.startDate, d);
        const dow: number = d.getDay() === 0 ? 7 : d.getDay();
        if (semesterStatus(table.startDate, table.maxWeek, d) !== SemesterStatus.IN_RANGE
          || draft.day !== dow || !draft.inWeek(week)) {
          continue;
        }
        let incoming: HolidayTransferEntry | null = null;
        let outgoing: HolidayTransferEntry | null = null;
        for (const t of transfers) {
          if (t.targetDate === date) { incoming = t; }
          if (t.sourceDate === date) { outgoing = t; }
        }
        let resolved: CourseEntity | null = null;
        if (incoming !== null) {
          const pick: number | null = await OccurrenceSaveDialogs.decide(context,
            context.resourceManager.getStringSync($r('app.string.occurrence_destination_title')),
            context.resourceManager.getStringSync($r('app.string.occurrence_destination_message').id,
              draft.courseName, date, incoming.sourceDate),
            [
              context.resourceManager.getStringSync($r('app.string.occurrence_follow_transfer')),
              context.resourceManager.getStringSync($r('app.string.occurrence_direct'))
            ]);
          if (pick === 0) {
            const sp: string[] = incoming.sourceDate.split('-');
            const sd: Date = new Date(Number(sp[0]), Number(sp[1]) - 1, Number(sp[2]));
            if (semesterStatus(table.startDate, table.maxWeek, sd) !== SemesterStatus.IN_RANGE) {
              throw new Error(context.resourceManager.getStringSync(
                $r('app.string.occurrence_invalid_date')));
            }
            resolved = CourseOccurrences.atDate(draft, incoming.sourceDate, table, false);
          } else if (pick === 1) {
            if (await OccurrenceSaveDialogs.decide(context,
              context.resourceManager.getStringSync($r('app.string.occurrence_overwritten_title')),
              context.resourceManager.getStringSync($r('app.string.occurrence_overwritten_message').id,
                draft.courseName, date, incoming.sourceDate),
              [context.resourceManager.getStringSync($r('app.string.occurrence_direct_anyway'))]) === null) {
              return null;
            }
            resolved = CourseOccurrences.atDate(draft, date, table, false);
          } else {
            return null;
          }
        } else {
          // 对齐 Android :90 outgoing!! — 局部常量收窄满足 ArkTS 严格空值检查
          const src = outgoing;
          if (src === null) {
            return null;
          }
          const notice: number | null = await OccurrenceSaveDialogs.decide(context,
            context.resourceManager.getStringSync($r('app.string.occurrence_transfer_title')),
            context.resourceManager.getStringSync($r('app.string.occurrence_transfer_message').id,
              draft.courseName, date, src.targetDate),
            [context.resourceManager.getStringSync($r('app.string.occurrence_continue'))]);
          if (notice === null) {
            return null;
          }
          resolved = CourseOccurrences.atDate(draft, date, table, false);
        }
        if (resolved === null) {
          return null;
        }
        // 拆掉与该日冲突的原周段 — 对齐 Android :84-86
        let kept: CourseEntity[] = [];
        for (const row of remaining) {
          if (row.inWeek(week)) {
            kept = kept.concat(CourseOccurrences.without(row, date, table.startDate));
          } else {
            kept.push(row);
          }
        }
        remaining = kept;
        result.push(resolved);
      }
      result = result.concat(remaining);
    }
    return result;
  }

  /** confirmConflicts — 对齐 Android OccurrenceSaveDialogs.confirmConflicts (:94-95) */
  static async confirmConflicts(context: Context, details: string[]): Promise<boolean> {
    if (details.length === 0) {
      return true;
    }
    const pick: number | null = await OccurrenceSaveDialogs.decide(context,
      context.resourceManager.getStringSync($r('app.string.conflict_detail_title')),
      details.join('\n'),
      [context.resourceManager.getStringSync($r('app.string.conflict_detail_save_anyway'))]);
    return pick !== null;
  }
}
