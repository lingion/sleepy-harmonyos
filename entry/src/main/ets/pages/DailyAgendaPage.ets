/**
 * DailyAgendaPage — 每日议程
 * 对齐 Android ui/screen/today/DailyAgendaActivity.kt (130 行)
 *
 * Android 侧是独立 Activity, 由提醒通知点击拉起, 带一个日期参数
 * (DailyAgendaRoute.EXTRA_DATE = "agenda_date", 值为 "yyyy-MM-dd")。
 * 鸿蒙端对应为路由 pages/DailyAgendaPage, 参数同样用 router.pushUrl 的 params 传,
 * 键名沿用 agenda_date 以保持两端通知深链一致。
 *
 * 数据链路对齐 Android:
 *   loadDailyAgenda → getReminderTables(按提醒作用域过滤)
 *                    → hydratedWith(绑定作息表 + 按日期的组合作息)
 *                    → 节假日提醒闸门 HolidayReminderPolicy
 *                    → getCoursesForDate(fixedDate 命中 + 自然星期命中且在周次范围)
 *                    → buildDailyScheduleSummary(算开始时间, 无开始时间的排最后)
 *                    → buildDailyAgenda(跨课表合并同一次课)
 *
 * 平台差异(必须说清):
 *   1. Android 的 HolidayTransferOps 支持用户手填「调课」映射(源日期 → 目标日期),
 *      补班日会显示被调走那天的课。鸿蒙端没有这份数据源(AppPrefs 无 holiday_transfer_* 键),
 *      故议程按目标日期自己的星期/周次取课, 不做跨日调课。
 *   2. Android 用 DateUtils.currentWeek(把学期开始日归一到所在周周一)。
 *      鸿蒙 utils/DateUtils.currentWeek 不做这个归一, 故此处直接用
 *      widgets/CourseReminderWindow 的同口径实现。
 */
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity, parseNodes, NodeTime } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseReminderWindow } from '../widgets/CourseReminderWindow';
import { HolidayReminderPolicy } from '../widgets/HolidayReminderPolicy';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

// ─── 路由参数 ─────────────────────────────────────────────────

/** 与 Android DailyAgendaRoute.EXTRA_DATE 同名 */
export const AGENDA_EXTRA_DATE: string = 'agenda_date';

/** Android DailyAgendaRoute.parse — "yyyy-MM-dd" → Date; 非法 → null */
export function parseAgendaDate(raw: string | null | undefined): Date | null {
  if (raw === null || raw === undefined || raw === '') {
    return null;
  }
  const m: RegExpExecArray | null = new RegExp('^(\\d{4})-(\\d{2})-(\\d{2})$').exec(raw.trim());
  if (m === null) {
    return null;
  }
  const y: number = Number(m[1]);
  const mo: number = Number(m[2]);
  const d: number = Number(m[3]);
  if (isNaN(y) || isNaN(mo) || isNaN(d) || mo < 1 || mo > 12 || d < 1 || d > 31) {
    return null;
  }
  const date: Date = new Date(y, mo - 1, d);
  if (date.getFullYear() !== y || date.getMonth() !== mo - 1 || date.getDate() !== d) {
    return null;
  }
  return date;
}

/** "yyyy-MM-dd" */
function formatDate(date: Date): string {
  const y: number = date.getFullYear();
  const mo: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${mo}-${d}`;
}

/** "yyyyMMdd" 整数 — 供 PeriodTableEntity.effectiveTimeJson 用 */
function ymdNumber(date: Date): number {
  const y: number = date.getFullYear();
  const mo: number = date.getMonth() + 1;
  const d: number = date.getDate();
  return y * 10000 + mo * 100 + d;
}

/** "yyyy-MM-dd" → Date */
function parseYmd(text: string): Date {
  const parts: string[] = text.split('-');
  const y: number = Number(parts[0]);
  const mo: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(mo) || isNaN(d)) {
    return new Date(0);
  }
  return new Date(y, mo - 1, d);
}

/**
 * 本地化完整日期 — 对齐 Android DateTimeFormatter.ofLocalizedDate(FULL) 的本地化语义。
 * 日期骨架与星期全名分别走 sw_agenda_date_full 与 sw_day_names_full 资源 (六语言),
 * 各语言占位符顺序自定 (en "Sunday, 11/30/2026", es "domingo 30/11/2026", zh/ja 年月日)。
 */
function fullLocalizedDate(date: Date, ctx: Context): string {
  const fullNames: string[] = ctx.resourceManager.getStringArrayValueSync($r('app.strarray.sw_day_names_full').id);
  const weekday: string = fullNames[date.getDay()];
  const y: string = String(date.getFullYear());
  const m: string = String(date.getMonth() + 1);
  const d: string = String(date.getDate());
  return ctx.resourceManager.getStringByNameSync('sw_agenda_date_full', y, m, d, weekday);
}

// ─── 议程数据模型 ─────────────────────────────────────────────

/** 一条议程项的来源(某张表里的某门课) */
export class AgendaSource {
  table: TimeTableEntity | null = null;
  course: CourseEntity | null = null;
  /** 开始时间 "HH:mm"; null = 时间待定 */
  startTime: string | null = null;
  /** 结束时间 "HH:mm"; null = 无 */
  endTime: string | null = null;
}

/** 一条议程项 — 对齐 Android DailyAgendaItem */
export class AgendaItem {
  sources: AgendaSource[] = [];
  /** 第一条来源的课名 — Android 取 item.first.course.courseName */
  courseName: string = '';
  /** 第一条来源的教室 — Android 取 item.first.course.room */
  room: string = '';

  /** 第一条来源 */
  first(): AgendaSource | null {
    return this.sources.length > 0 ? this.sources[0] : null;
  }

  /**
   * 课表名列表 — 对齐 Android DailyAgendaItem.sourceNames
   * 未命名课表的兜底文案由调用方传本地化字符串(类内无组件上下文)
   */
  sourceNames(unknownTableLabel: string): string {
    const names: string[] = [];
    for (const s of this.sources) {
      const name: string = s.table ? s.table.name.trim() : '';
      names.push(name === '' ? unknownTableLabel : name);
    }
    return names.join(' · ');
  }

  /**
   * 时间文案 — 对齐 Android DailyAgendaItem.timeText(起始–结束, 中间是短横线)
   * 时间待定的兜底文案由调用方传本地化字符串(类内无组件上下文)
   */
  timeText(unknownTimeLabel: string): string {
    const first: AgendaSource | null = this.first();
    const start: string | null = first ? first.startTime : null;
    if (start === null) {
      return unknownTimeLabel;
    }
    const end: string | null = first ? first.endTime : null;
    return end !== null ? `${start}–${end}` : start;
  }
}

/** 议程整体 — 对齐 Android DailyAgenda */
export class Agenda {
  items: AgendaItem[] = [];
  /** 参与本次议程的课表数 — 对齐 Android DailyAgenda.tableCount */
  tableCount: number = 0;
}

/**
 * 计算某表的提醒是否生效 — 对齐 Android ReminderTableScope.resolveReminderTableScope。
 *
 * 有任何一张表做过手动覆盖 → 只看每张表自己的 reminderOverride;
 * 否则 → 只有选中的那张表(默认表)参与提醒。
 */
export function resolveReminderScope(tables: TimeTableEntity[]): boolean[] {
  let customized: boolean = false;
  for (const t of tables) {
    if (t.reminderOverride !== null && t.reminderOverride !== undefined) {
      customized = true;
      break;
    }
  }
  const selected: TimeTableEntity | undefined =
    tables.find((t: TimeTableEntity) => t.isDefault) ?? tables[0];
  const selectedId: number = selected ? selected.id : -1;
  const result: boolean[] = [];
  for (const t of tables) {
    if (customized) {
      result.push(t.reminderOverride === true);
    } else {
      result.push(t.id === selectedId && t.reminderEnabled);
    }
  }
  return result;
}

/**
 * 某表某天的课程 — 对齐 Android HolidayTransferOps.coursesForDate 的无调课退化版。
 *
 * fixedDate 命中的课 + 自然星期命中且在学期周次范围内的课。
 * 鸿蒙端没有调课映射数据源, 故 source 恒等于当天。
 */
export function coursesForDate(
  dateText: string,
  dayOfWeek: number,
  week: number,
  table: TimeTableEntity,
  courses: CourseEntity[]
): CourseEntity[] {
  const inSemester: boolean =
    CourseReminderWindow.isInSemester(table.startDate, table.maxWeek, parseYmd(dateText));
  const result: CourseEntity[] = [];
  for (const c of courses) {
    if (c.fixedDate === dateText) {
      result.push(c);
      continue;
    }
    if (inSemester && c.fixedDate === null && c.day === dayOfWeek && c.inWeek(week)) {
      result.push(c);
    }
  }
  return result;
}

/**
 * 合并跨课表的同一次课 — 对齐 Android buildDailyAgenda。
 *
 * 只有「开始+结束时间完整、结束晚于开始、课名非空、教室非空」的课才可能判为同一课;
 * 且只在不同课表之间合并(同一张表里的重复课不合并)。
 */
export function buildAgenda(entries: AgendaSource[]): Agenda {
  const groups: AgendaItem[] = [];
  for (const entry of entries) {
    if (entry.course === null) {
      continue;
    }
    const end: string | null = entry.endTime;
    const start: string | null = entry.startTime;
    const identifiable: boolean =
      start !== null && end !== null && end > start &&
      entry.course.courseName.trim() !== '' && entry.course.room.trim() !== '';
    let mergedIndex: number = -1;
    if (identifiable) {
      for (let i: number = 0; i < groups.length; i++) {
        if (!sameIdentity(groups[i], entry)) {
          continue;
        }
        // 只在不同课表之间合并
        let sameTable: boolean = false;
        for (const s of groups[i].sources) {
          if (s.table && entry.table && s.table.id === entry.table.id) {
            sameTable = true;
            break;
          }
        }
        if (!sameTable) {
          mergedIndex = i;
          break;
        }
      }
    }
    if (mergedIndex < 0) {
      const item = new AgendaItem();
      item.sources = [entry];
      item.courseName = entry.course.courseName;
      item.room = entry.course.room;
      groups.push(item);
    } else {
      groups[mergedIndex].sources = groups[mergedIndex].sources.concat([entry]);
    }
  }
  const agenda = new Agenda();
  agenda.items = groups;
  const tableIds: number[] = [];
  for (const item of groups) {
    for (const s of item.sources) {
      if (s.table) {
        tableIds.push(s.table.id);
      }
    }
  }
  agenda.tableCount = tableIds.filter((id: number, idx: number): boolean => tableIds.indexOf(id) === idx).length;
  return agenda;
}

/** 两个来源是否指向同一次课 — 对齐 Android Identity(date, start, end, name, room, teacher) */
function sameIdentity(group: AgendaItem, entry: AgendaSource): boolean {
  const first: AgendaSource | null = group.first();
  if (first === null || first.course === null || entry.course === null) {
    return false;
  }
  if (first.startTime !== entry.startTime) return false;
  if (first.endTime !== entry.endTime) return false;
  if (first.course.courseName !== entry.course.courseName) return false;
  if (first.course.room !== entry.course.room) return false;
  if (first.course.teacher !== entry.course.teacher) return false;
  return true;
}

// ─── 页面 ─────────────────────────────────────────────────────

@Entry
@Component
struct DailyAgendaPage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  /** 目标日期 */
  @State agendaDate: Date = new Date();
  /** 议程数据; null = 加载中 */
  @State agenda: Agenda | null = null;
  /** 加载失败 */
  @State failed: boolean = false;
  /** 日期参数非法 — 页面直接退出 */
  @State invalidDate: boolean = false;

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());

      // 解析路由参数; 非法 → 退出页面(Android 是 finish())
      const params: Record<string, Object> = router.getParams() as Record<string, Object>;
      const raw: string = params ? (params[AGENDA_EXTRA_DATE] as string) : '';
      const parsed: Date | null = parseAgendaDate(raw);
      if (parsed === null) {
        console.error('DailyAgendaPage: invalid agenda_date param, closing page');
        this.invalidDate = true;
        router.back();
        return;
      }
      this.agendaDate = parsed;

      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      await this.refresh();
    } catch (e) {
      console.error('DailyAgendaPage: load failed', e);
      this.failed = true;
    }
  }

  /** 重新加载 — 对齐 Android reload counter 触发的 refresh() */
  async refresh(): Promise<void> {
    this.failed = false;
    try {
      this.agenda = await this.loadAgenda(this.agendaDate);
    } catch (e) {
      console.error('DailyAgendaPage: Unable to load agenda', e);
      this.failed = true;
    }
  }

  /** 装载议程 — 对齐 Android loadDailyAgenda + buildDailyAgenda */
  private async loadAgenda(target: Date): Promise<Agenda> {
    if (this.repo === null) {
      throw new Error('repository not ready');
    }
    const dateText: string = formatDate(target);
    const dayOfWeek: number = CourseReminderWindow.dayOfWeek(target);

    const tables: TimeTableEntity[] = await this.repo.getAllTables();
    const scope: boolean[] = resolveReminderScope(tables);
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;

    const enabledTables: TimeTableEntity[] = [];
    for (let i: number = 0; i < tables.length; i++) {
      if (scope[i]) {
        enabledTables.push(tables[i]);
      }
    }

    // 节假日提醒闸门 — 对齐 Android activeTables 过滤
    const activeTables: TimeTableEntity[] = [];
    for (const t of enabledTables) {
      if (HolidayReminderPolicy.allowsReminder(ctx, target)) {
        activeTables.push(t);
      }
    }

    const entries: AgendaSource[] = [];
    for (const table of activeTables) {
      // 绑定作息表 → 按日期的组合作息 — 对齐 Android hydratedWith
      let timeJson: string = table.timeJson;
      if (table.periodTableId !== null && table.periodTableId !== undefined) {
        const period = await this.repo.getPeriodTable(table.periodTableId);
        if (period !== null) {
          timeJson = period.effectiveTimeJson(ymdNumber(target));
        }
      }
      const week: number = CourseReminderWindow.currentWeek(table.startDate, target);
      const all: CourseEntity[] = await this.repo.getCourses(table.id);
      const courses: CourseEntity[] = coursesForDate(dateText, dayOfWeek, week, table, all);

      // 开始/结束时间 — 对齐 Android buildDailyScheduleSummary + buildDailyAgenda 的 end 计算
      const nodeTimes: Map<number, NodeTime> = new Map<number, NodeTime>();
      const nodes: NodeTime[] = parseNodes(timeJson);
      for (const n of nodes) {
        nodeTimes.set(n.node, n);
      }
      for (const course of courses) {
        const source = new AgendaSource();
        source.table = table;
        source.course = course;
        let start: string | null = null;
        let end: string | null = null;
        if (course.ownTime) {
          if (course.startTime.trim() !== '') {
            start = course.startTime.trim();
          }
          if (course.endTime.trim() !== '') {
            end = course.endTime.trim();
          }
        } else {
          const startNode: NodeTime | undefined = nodeTimes.get(course.startNode);
          start = startNode ? startNode.start : null;
          const endNode: number = course.startNode + course.step - 1;
          const endHit: NodeTime | undefined = nodes.find((n: NodeTime): boolean => n.node === endNode);
          end = endHit ? endHit.end : null;
        }
        source.startTime = start;
        source.endTime = end;
        entries.push(source);
      }
    }

    // 排序: 无开始时间的排最后 — 对齐 Android compareBy { it.startTime == null }.thenBy { it.startTime }
    entries.sort((a: AgendaSource, b: AgendaSource): number => {
      const aNull: boolean = a.startTime === null;
      const bNull: boolean = b.startTime === null;
      if (aNull !== bNull) {
        return aNull ? 1 : -1;
      }
      if (a.startTime === null || b.startTime === null) {
        return 0;
      }
      return a.startTime < b.startTime ? -1 : (a.startTime > b.startTime ? 1 : 0);
    });

    return buildAgenda(entries);
  }

  // ── UI ──

  @Builder
  TopBar() {
    Row() {
      Image($r('sys.symbol.chevron_left'))
        .width(24).height(24).fillColor(colors(this.isDark).onBackground)
        .onClick(() => { router.back(); });
      Text($r('app.string.agenda_title'))
        .fontSize(18).fontWeight(FontWeight.Bold)
        .fontColor(colors(this.isDark).onBackground)
        .margin({ left: 8 });
    }
    .width('100%').padding(16);
  }

  @Builder
  AgendaCard(item: AgendaItem) {
    Column() {
      Text(item.timeText(getContext(this).resourceManager.getStringSync($r('app.string.agenda_time_unknown'))))
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface);
      Text(item.courseName)
        .fontSize(16)
        .fontColor(colors(this.isDark).onSurface);
      Text(item.room.trim() === '' ? $r('app.string.notif_room_unknown') : item.room)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface);
      Text(item.sourceNames(getContext(this).resourceManager.getStringSync($r('app.string.agenda_table_unknown'))))
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant);
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainer);
  }

  build() {
    Column() {
      this.TopBar();

      Scroll() {
        Column({ space: 12 }) {
          Text(fullLocalizedDate(this.agendaDate, getContext(this)))
            .fontSize(16)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%');

          if (this.invalidDate) {
            // Android: 日期参数非法 → finish(), 页面直接退出, 不渲染任何内容
          } else if (this.failed) {
            Text($r('app.string.agenda_load_error'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            Button($r('app.string.pg_retry'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onPrimary)
              .backgroundColor(colors(this.isDark).primary)
              .borderRadius(12)
              .onClick(() => { this.refresh(); });
          } else if (this.agenda === null) {
            Text($r('app.string.loading'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
          } else if (this.agenda.items.length === 0) {
            Text($r('app.string.agenda_empty'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
          } else {
            Text($r('app.string.agenda_count', this.agenda.items.length, this.agenda.tableCount))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            ForEach(this.agenda.items, (item: AgendaItem, index: number) => {
              this.AgendaCard(item);
            }, (item: AgendaItem, index: number) => `agenda-${index}`);
          }

          Blank().height(16);
        }
        .width('100%')
        .padding({ left: 16, right: 16 });
      }
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1);
    }
    .width('100%').height('100%')
    .backgroundColor(colors(this.isDark).background);
  }
}
