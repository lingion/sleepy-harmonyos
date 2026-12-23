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
 *   1. 取课走 HolidayTransferOps.coursesForDate 映射口径 (Android DailyAgendaLoader.kt:27
 *      经 repo.getCoursesForDate → ScheduleRepository.kt:746 → ops.coursesForDate 同源):
 *      补班日显示被调走那天的课, 放假日为空, 未映射按目标日自然星期。
 *      映射数据源 = AppPrefs holiday_transfer_* 键(per-table), 按表 getHolidayTransfers 拉取。
 *   2. 周次/学期限定统一由 HolidayTransferOps.coursesForDate 内部 DateUtils 口径完成,
 *      与全仓其他取课路径同源。
 */
import { common } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity, parseNodes, NodeTime } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { HolidayReminderPolicy } from '../widgets/HolidayReminderPolicy';
import { ensureYearLoaded } from '../utils/HolidayManager';
import { resolveReminderTableScope } from '../widgets/ReminderTableScope';
import { WidgetTableResolver } from '../widgets/WidgetTableResolver';
import { AppPrefs, getHolidayTransfers } from '../utils/AppPrefs';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';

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

/**
 * "H:mm"/"HH:mm" 严格归一 — 对齐 Java LocalTime.parse(ISO_LOCAL_TIME):
 * 时 0-23、分 0-59, 秒位不接受(本课表域无秒), 非法返回 null。
 * Android buildDailyScheduleSummary/buildDailyAgenda 的 runCatching{LocalTime.parse}
 * 失败即 null, 不是"原样透传字符串"。
 */
export function normalizeAgendaClock(raw: string): string | null {
  const text: string = raw.trim();
  const m: RegExpExecArray | null = new RegExp('^(\\d{1,2}):(\\d{2})$').exec(text);
  if (m === null) {
    return null;
  }
  const h: number = Number(m[1]);
  const min: number = Number(m[2]);
  if (h > 23 || min > 59) {
    return null;
  }
  return `${String(h).padStart(2, '0')}:${m[2]}`;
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
 * 某表某天的课程 — 对齐 Android ScheduleRepository.getCoursesForDate
 * (ScheduleRepository.kt:746 → ops.coursesForDate; DailyAgendaLoader.kt:27 同源)。
 *
 * 直接走 HolidayTransferOps.coursesForDate 映射口径:
 * 补班日取源日的课, 放假日为空, 未映射按目标日自然星期。
 */
export function coursesForDate(
  dateText: string,
  table: TimeTableEntity,
  courses: CourseEntity[],
  transfers: HolidayTransferEntry[]
): CourseEntity[] {
  return HolidayTransferOps.coursesForDate(dateText, table.startDate, table.maxWeek, courses, transfers);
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
  @State scrollY: number = 0;
  private scroller: Scroller = new Scroller();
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
  /** Android repeatOnLifecycle(STARTED) { reload.collectLatest { refresh() } } —
   * 每次回前台(STARTED)都重新拉一遍; 首拉在 aboutToAppear, 回前台走 onPageShow */
  private firstShowConsumed: boolean = false;

  private hostContext(): common.Context {
    return this.getUIContext().getHostContext()!;
  }

  async aboutToAppear(): Promise<void> {
    // 路由参数/context 必须在首个 await 前同步捕获 (await 后 UI context 可能失效, 100001)
    const pageContext: Context = this.hostContext();
    const params: Record<string, Object> = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    try {
      await AppPrefs.init(pageContext);
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());

      // 解析路由参数; 非法 → 退出页面(Android 是 finish())
      const raw: string = params ? (params[AGENDA_EXTRA_DATE] as string) : '';
      const parsed: Date | null = parseAgendaDate(raw);
      if (parsed === null) {
        console.error('DailyAgendaPage: invalid agenda_date param, closing page');
        this.invalidDate = true;
        this.getUIContext().getRouter().back();
        return;
      }
      this.agendaDate = parsed;

      await this.refresh();
      this.firstShowConsumed = true;
    } catch (e) {
      console.error('DailyAgendaPage: load failed', e);
      this.failed = true;
    }
  }

  /** 回前台重读 — Android STARTED 生命周期每次进入都 collectLatest 触发 refresh */
  onPageShow(): void {
    if (!this.firstShowConsumed || this.invalidDate || this.repo === null) {
      return;
    }
    this.refresh();
  }

  /** 重新加载 — 对齐 Android reload counter 触发的 refresh() */
  async refresh(): Promise<void> {
    this.failed = false;
    try {
      if (this.repo === null) {
        // 首次打开数据库失败后, 重试要能重新打开
        this.repo = new ScheduleRepository(await SleepyDatabase.init(this.hostContext()));
      }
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

    // 节假日年数据预热 — 同步判定(HolidayReminderPolicy)前 await 取数,
    // 预热后与 Android suspend 链路同值(两级取数口径见 HolidayManager 头注释)。
    const ctx0: common.UIAbilityContext = this.hostContext() as common.UIAbilityContext;
    try {
      await ensureYearLoaded(ctx0, [target.getFullYear()]);
    } catch (e) {
      console.warn('DailyAgendaPage: holiday warm-up failed', e);
    }

    // 每表独立提醒 — 对齐 Android loadDailyAgenda 的 getReminderTables():
    // 复用 widgets/ReminderTableScope 的作用域解析(当前表 = WidgetTableResolver 口径),
    // 不再留本页的旧副本(旧副本按"默认表"选表, 与 #143 语义不一致)。
    const tables: TimeTableEntity[] = await this.repo.getAllTables();
    const current: TimeTableEntity | null = await WidgetTableResolver.resolveCurrentTable();
    const scope: Map<number, boolean> =
      resolveReminderTableScope(tables, current === null ? -1 : current.id);

    const enabledTables: TimeTableEntity[] = [];
    for (const t of tables) {
      if (scope.get(t.id) === true) {
        enabledTables.push(t);
      }
    }
    const ctx: common.UIAbilityContext = this.hostContext() as common.UIAbilityContext;

    // 节假日提醒闸门 — 对齐 Android activeTables 过滤(按表传 tableId, 调休放假日规则按表判定)
    const activeTables: TimeTableEntity[] = [];
    for (const t of enabledTables) {
      if (HolidayReminderPolicy.allowsReminder(ctx, target, t.id)) {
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
      const all: CourseEntity[] = await this.repo.getCourses(table.id);
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(this.hostContext(), table.id);
      const courses: CourseEntity[] = coursesForDate(dateText, table, all, transfers);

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
        // Android buildDailyScheduleSummary: customTime = startTime.takeIf { ownTime && isNotBlank };
        // customTime 非空但解析失败 → start=null(不回退节次表); 仅 customTime 为空才查节次
        const customTime: string = course.ownTime ? course.startTime.trim() : '';
        if (customTime !== '') {
          start = normalizeAgendaClock(customTime);
        } else {
          const startNode: NodeTime | undefined = nodeTimes.get(course.startNode);
          start = startNode ? normalizeAgendaClock(startNode.start) : null;
        }
        // Android buildDailyAgenda end: ownTime → LocalTime.parse(endTime) 可失败;
        // 否则按 endNode 查节次表(注意 Android 不要求 ownTime, 只看 endTime 解析)
        if (course.ownTime) {
          end = normalizeAgendaClock(course.endTime);
        } else {
          const endNode: number = course.startNode + course.step - 1;
          const endHit: NodeTime | undefined = nodes.find((n: NodeTime): boolean => n.node === endNode);
          end = endHit ? normalizeAgendaClock(endHit.end) : null;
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
  AgendaCard(item: AgendaItem) {
    Column({ space: 4 }) {
      Text(item.timeText(this.hostContext().resourceManager.getStringSync($r('app.string.agenda_time_unknown'))))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).primary);
      Text(item.courseName)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface);
      Text(item.room.trim() === '' ? $r('app.string.notif_room_unknown') : item.room)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurfaceVariant);
      Text(item.sourceNames(this.hostContext().resourceManager.getStringSync($r('app.string.agenda_table_unknown'))))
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
      SleepySubpageScaffold({
        title: $r('app.string.agenda_title'),
        onBack: (): void => { this.getUIContext().getRouter().back(); },
        contentOffsetY: this.scrollY,
        content: (): void => { this.PageBody(); }
      })
    }
    .width('100%').height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  @Builder
  PageBody() {
    Column() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          Text(fullLocalizedDate(this.agendaDate, this.hostContext()))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%');

          if (this.invalidDate) {
            // Android: 日期参数非法 → finish(), 页面直接退出, 不渲染任何内容
          } else if (this.failed) {
            Text($r('app.string.agenda_load_error'))
              .fontSize(16)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            Text($r('app.string.holiday_data_retry'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).primary)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .onClick(() => { this.refresh(); });
          } else if (this.agenda === null) {
            Text($r('app.string.loading'))
              .fontSize(16)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
          } else if (this.agenda.items.length === 0) {
            Text($r('app.string.agenda_empty'))
              .fontSize(16)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
          } else {
            Text(this.hostContext().resourceManager.getStringSync($r('app.string.agenda_count').id, this.agenda.items.length, this.agenda.tableCount))
              .fontSize(16)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%');
            ForEach(this.agenda.items, (item: AgendaItem, index: number) => {
              this.AgendaCard(item);
            }, (item: AgendaItem, index: number) => `${index}-${item.courseName}-${item.room}-${item.timeText('')}-${item.sourceNames('')}`);
          }

          Blank().height(16);
        }
        .width('100%')
        .padding({ left: 16, right: 16 });
      }
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
    }
    .width('100%').height('100%');
  }
}
