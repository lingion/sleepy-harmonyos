/**
 * ConflictDetailReport — 保存课表时的冲突明细报告 (v7.10.16t 配套)
 *
 * 1:1 移植 Android util/ConflictDetailReporter.kt 的判定语义:
 * 只报「新草稿参与的冲突」, 存量课之间的互撞不报 (那是既有状态, 与本次保存无关)。
 * 重叠判定分钟级优先: ownTime 课用自身起止, 常规课用节次起止 (effectiveCourseTime
 * 同一契约, 复用 ConflictLayout.realIntervalOf); 时间不可解析回落节点区间 (保守)。
 * 公共上课周取交集并继承奇偶限定 (type 1=单周, 2=双周, 两方限定不同必然无公共周)。
 *
 * 对齐本任务书的增强: Android 明细只到「节次交集 + 周次交集」, 任务书另要求
 * 「重叠区间 + 重叠时长」— ConflictDetailItem 额外携带 overlapStartText/
 * overlapEndText/overlapMinutes (分钟域交集; 不可解析时为空串/0), 并提供
 * DEFAULT_REPORT_TEMPLATE_FULL 模板把草稿课名、重叠区间、时长一起拼进句子。
 *
 * ArkTS 约束遵守: 无 enum, 无 any/unknown, 无 regex 字面量 (占位符用 split/join),
 * 无解构/展开, 无嵌套具名函数。
 */
import { Context } from '@kit.AbilityKit';
import { CourseEntity } from '../model/ScheduleData';
import { colors, SleepyShapes } from '../theme/Theme';
import { DEFAULT_TIME_JSON } from '../utils/TimeTableUtils';
import { commonWeeksText, localizedDayName } from '../utils/LocalizedText';
import { realIntervalOf, minutesToClock, ConflictInterval } from './ConflictLayout';
import { DialogActionButtons } from './DialogActionButtons';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import {
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur,
  dialogBlurOptions
} from './GlassDialogShell';

/** 一条冲突明细 — 哪两门课、星期几、节次交集、周次交集、分钟级重叠区间与时长 */
export class ConflictDetailItem {
  existingName: string = '';
  draftName: string = '';
  day: number = 0;
  dayText: string = '';
  nodeRangeText: string = '';
  weekText: string = '';
  /** 分钟级重叠开始 (HH:mm); 时间不可解析时为空串 */
  overlapStartText: string = '';
  /** 分钟级重叠结束 (HH:mm); 时间不可解析时为空串 */
  overlapEndText: string = '';
  /** 分钟级重叠时长 (分钟); 时间不可解析时为 0 */
  overlapMinutes: number = 0;
}

/** Android conflict_detail_line 资源模板 (4 占位)。模块级取值需要 context。 */
export function getDefaultReportTemplate(ctx: Context): string {
  return ctx.resourceManager.getStringSync($r('app.string.conflict_detail_line'));
}

/** 全量模板: 草稿课名 + 分钟级重叠区间 + 重叠时长 (%5-%8 占位, 前 4 占位同上)。 */
export function getDefaultReportTemplateFull(ctx: Context): string {
  return ctx.resourceManager.getStringSync($r('app.string.cmp_conflict_line_full'));
}

/** day_names 资源星期名 (下标 = day-1)。 */
export function getDefaultDayNames(ctx: Context): string[] {
  const names: string[] = ctx.resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
  const out: string[] = [];
  for (let i = 0; i < names.length; i++) {
    out.push(names[i]);
  }
  return out;
}

/** 调用方没给 context 时的星期名 */
function fallbackDayNames(): string[] {
  return [1, 2, 3, 4, 5, 6, 7].map((day: number): string => localizedDayName(day));
}

/** 顺序替换模板中的 %N$s 占位符 (无 regex, split/join 实现) */
function fillTemplate(template: string, parts: string[]): string {
  let out: string = template;
  for (let i = 0; i < parts.length; i++) {
    const token: string = '%' + String(i + 1) + '$s';
    out = out.split(token).join(parts[i]);
  }
  return out;
}

/** 模板拼行 — parts 顺序: 星期/节次交集/周次/存量课名/草稿课名/重叠起/重叠止/重叠分钟 */
export function formatDetail(item: ConflictDetailItem, template: string): string {
  const minutesText: string = item.overlapMinutes > 0 ? String(item.overlapMinutes) : '?';
  return fillTemplate(template, [
    item.dayText,
    item.nodeRangeText,
    item.weekText,
    item.existingName,
    item.draftName,
    item.overlapStartText,
    item.overlapEndText,
    minutesText,
  ]);
}

// ─── 内部: 区间与周次判定 (对齐 Android ConflictDetailReporter 私有节) ──

/** 公共上课周交集结果 — first..last 为实际命中周 (限定课区间尾可能无命中周) */
class CommonWeeks {
  first: number = 0;
  last: number = 0;
  /** 1=单周 2=双周 null=无限定 */
  parity: number | null = null;
  /** 两侧 inWeek 同时命中的全部周 (显式周集合课按此列出) */
  list: number[] = [];
  /** 任一方为 type=3 显式周集合 — 周文案按列表输出且不带单双周前缀 */
  explicit: boolean = false;
}

/** 命中对 — 存量课 + 公共周 + 分钟级重叠信息 */
class DetailHit {
  s: CourseEntity = new CourseEntity();
  weeks: CommonWeeks = new CommonWeeks();
  overlapStartText: string = '';
  overlapEndText: string = '';
  overlapMinutes: number = 0;
}

/** 交集节点范围 (闭区间); 无交集返回 null */
class NodeRange {
  lo: number = 0;
  hi: number = 0;
}

/** ownTime 课 startNode 只是 UI 占位, 比较前先归一化到真实节点号 (issue#23 Fix 3) */
function normalizedForCompare(c: CourseEntity, timeJson: string): CourseEntity {
  if (!c.ownTime) {
    return c;
  }
  return c.normalizeNode(timeJson);
}

/** 节点区间 (闭区间) 相交 */
function nodesOverlap(a: CourseEntity, b: CourseEntity): boolean {
  const aEnd: number = a.startNode + a.step - 1;
  const bEnd: number = b.startNode + b.step - 1;
  return a.startNode <= bEnd && b.startNode <= aEnd;
}

/** 节次交集 (闭区间), 无交集返回 null */
function nodeIntersection(a: CourseEntity, b: CourseEntity): NodeRange | null {
  const lo: number = Math.max(a.startNode, b.startNode);
  const hi: number = Math.min(a.startNode + a.step - 1, b.startNode + b.step - 1);
  if (lo > hi) {
    return null;
  }
  const r: NodeRange = new NodeRange();
  r.lo = lo;
  r.hi = hi;
  return r;
}

/** 单周次是否命中该类型限定 (0/3 及其他类型按区间内每周处理) */
/** 公共上课周: 实际命中闭区间 + 奇偶限定; 无公共周返回 null */
function commonWeeks(a: CourseEntity, b: CourseEntity): CommonWeeks | null {
  const lo: number = Math.max(a.startWeek, b.startWeek);
  const hi: number = Math.min(a.endWeek, b.endWeek);
  if (lo > hi) {
    return null;
  }
  const parity: number | null = a.type === 1 || b.type === 1 ? 1
    : (a.type === 2 || b.type === 2 ? 2 : null);
  let first: number = -1;
  let last: number = -1;
  const list: number[] = [];
  for (let week = lo; week <= hi; week++) {
    if (a.inWeek(week) && b.inWeek(week)) {
      list.push(week);
      if (first < 0) {
        first = week;
      }
      last = week;
    }
  }
  if (first < 0) {
    return null;
  }
  const w: CommonWeeks = new CommonWeeks();
  w.first = first;
  w.last = last;
  w.parity = parity;
  w.list = list;
  w.explicit = (a.type === 3 && a.explicitWeeks() !== null) || (b.type === 3 && b.explicitWeeks() !== null);
  return w;
}

/** 节次交集文案: 单节 "5", 连节 "3-4" */
function nodeRangeTextOf(draft: CourseEntity, s: CourseEntity): string {
  const r: NodeRange | null = nodeIntersection(draft, s);
  if (r === null) {
    return '';
  }
  return r.lo === r.hi ? String(r.lo) : String(r.lo) + '-' + String(r.hi);
}

/** 周文案: 「第1-16周」/「第5-8周」/「单周 第1-15周」/「双周 第2-14周」/单周点「第5周」 */
function weekTextOf(weeks: CommonWeeks): string {
  if (weeks.explicit) {
    return commonWeeksText(weeks.list.join(','), weeks.list.length === 1, 0);
  }
  const single: boolean = weeks.first === weeks.last;
  const range: string = single ? String(weeks.first) : `${weeks.first}-${weeks.last}`;
  return commonWeeksText(range, single, weeks.parity);
}

/**
 * 一对课的重叠判定 + 分钟级重叠信息:
 * 两课都能解析出真实时间区间 → 分钟域半开区间相交并给出重叠起止/时长;
 * 任一解析失败 → 回落节点区间判定 (数据脏时保守), 重叠字段留空/0。
 */
function hitOf(a: CourseEntity, b: CourseEntity, timeJson: string): DetailHit | null {
  const weeks: CommonWeeks | null = commonWeeks(a, b);
  if (weeks === null) {
    return null;
  }
  const hit: DetailHit = new DetailHit();
  hit.s = b;
  hit.weeks = weeks;
  const ivA: ConflictInterval | null = realIntervalOf(a, timeJson);
  const ivB: ConflictInterval | null = realIntervalOf(b, timeJson);
  if (ivA !== null && ivB !== null) {
    const lo: number = Math.max(ivA.lo, ivB.lo);
    const hi: number = Math.min(ivA.hi, ivB.hi);
    if (lo >= hi) {
      return null;
    }
    hit.overlapStartText = minutesToClock(lo);
    hit.overlapEndText = minutesToClock(hi);
    hit.overlapMinutes = hi - lo;
  } else if (!nodesOverlap(a, b)) {
    return null;
  }
  return hit;
}

/**
 * 找出草稿与存量课的全部冲突 (同 day + 真实时间区间相交 + 公共上课周)。
 * 每对 (草稿, 存量) 至多一条明细; 按存量课真实节点位置升序 (表单从上往下读)。
 * dayNames 传 null 按当前语言取; timeJson 缺省 DEFAULT_TIME_JSON。
 */
export function draftConflictDetails(
  drafts: CourseEntity[],
  stored: CourseEntity[],
  dayNames: string[] | null,
  timeJson: string = DEFAULT_TIME_JSON,
  ctx?: Context): ConflictDetailItem[] {
  if (drafts.length === 0 || stored.length === 0) {
    return [];
  }
  const names: string[] = dayNames !== null ? dayNames
    : (ctx !== undefined ? getDefaultDayNames(ctx) : fallbackDayNames());
  const normalizedDrafts: CourseEntity[] = [];
  for (const d of drafts) {
    normalizedDrafts.push(normalizedForCompare(d, timeJson));
  }
  const normalizedStored: CourseEntity[] = [];
  for (const s of stored) {
    normalizedStored.push(normalizedForCompare(s, timeJson));
  }
  const byDay: Map<number, CourseEntity[]> = new Map<number, CourseEntity[]>();
  for (const s of normalizedStored) {
    const bucket: CourseEntity[] | undefined = byDay.get(s.day);
    if (bucket === undefined) {
      byDay.set(s.day, [s]);
    } else {
      bucket.push(s);
    }
  }
  const out: ConflictDetailItem[] = [];
  for (let idx = 0; idx < drafts.length; idx++) {
    const draft: CourseEntity = drafts[idx];
    const nDraft: CourseEntity = normalizedDrafts[idx];
    const candidates: CourseEntity[] | undefined = byDay.get(nDraft.day);
    if (candidates === undefined) {
      continue;
    }
    const hits: DetailHit[] = [];
    for (const s of candidates) {
      const hit: DetailHit | null = hitOf(nDraft, s, timeJson);
      if (hit !== null) {
        hits.push(hit);
      }
    }
    hits.sort((h1: DetailHit, h2: DetailHit): number => h1.s.startNode - h2.s.startNode);
    for (const hit of hits) {
      const item: ConflictDetailItem = new ConflictDetailItem();
      item.existingName = hit.s.courseName;
      item.draftName = draft.courseName;
      item.day = draft.day;
      const di: number = draft.day - 1;
      item.dayText = di >= 0 && di < names.length ? names[di] : '';
      item.nodeRangeText = nodeRangeTextOf(nDraft, hit.s);
      item.weekText = weekTextOf(hit.weeks);
      item.overlapStartText = hit.overlapStartText;
      item.overlapEndText = hit.overlapEndText;
      item.overlapMinutes = hit.overlapMinutes;
      out.push(item);
    }
  }
  return out;
}

/** 保存时冲突报告弹窗 — 1:1 对齐 Android ui/screen/edit/OccurrenceSaveDialogs.kt:100-124
 *  OccurrenceSaveDialogHost 双分支 (kt:101 nativeActions):
 *  glass = GlassAlertDialog 原生壳 (max320/r34/h30v22-4/标题17-21SemiBold/正文16-19/
 *          scrim Black@0.2|0.48), DialogActionButtons 放壳底部 confirm 槽;
 *  classic = M3 AlertDialog: surfaceContainerHigh / extraLarge28 / 84% 宽 / padding24 /
 *          scrim '#99000000', 标题 headlineSmall24/32 底16,
 *          正文 = details.joinToString("\n") bodyMedium14/20 heightIn(max 300) 滚动,
 *          Spacer16 (kt:118) → DialogActionButtons 在 text 尾;
 *  confirm = conflict_detail_save_anyway destructive=true → errorContainer (kt:95),
 *  dismiss = conflict_detail_go_back; Android 无副标题行。 */
@Component
export struct ConflictReportSheet {
  @Prop visible: boolean = false;
  @Prop details: ConflictDetailItem[] = [];
  @Prop isDark: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** true = 用全量模板 (含草稿课名 + 重叠区间 + 时长); false = Android 同源 4 占位模板 */
  @Prop useFullTemplate: boolean = false;
  onSaveAnyway?: () => void;
  onGoBack?: () => void;
  onDismiss?: () => void;

  private lineOf(item: ConflictDetailItem): string {
    return formatDetail(item, this.useFullTemplate
      ? this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.cmp_conflict_line_full'))
      : this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.conflict_detail_line')));
  }

  /** 正文单段 — kt:95 details.joinToString("\n"): 逐行明细拼一个 Text, 行距由 lineHeight 承担 */
  private messageText(): string {
    const lines: string[] = [];
    for (const item of this.details) {
      lines.push(this.lineOf(item));
    }
    return lines.join('\n');
  }

  private fireSaveAnyway(): void {
    const cb: (() => void) | undefined = this.onSaveAnyway;
    if (cb !== null && cb !== undefined) {
      cb();
    }
  }

  private fireGoBack(): void {
    const cb: (() => void) | undefined = this.onGoBack;
    if (cb !== null && cb !== undefined) {
      cb();
    }
  }

  private fireDismiss(): void {
    const cb: (() => void) | undefined = this.onDismiss;
    if (cb !== null && cb !== undefined) {
      cb();
    }
  }

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  @Builder
  Actions() {
    // kt:104-109 DialogActionButtons: confirm=仍然保存(destructive), dismiss=返回修改
    DialogActionButtons({
      confirmText: this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.conflict_detail_save_anyway')),
      onConfirm: (): void => { this.fireSaveAnyway(); },
      dismissText: this.getUIContext().getHostContext()!.resourceManager.getStringSync($r('app.string.conflict_detail_go_back')),
      onDismiss: (): void => { this.fireGoBack(); },
      destructive: true,
      isDark: this.isDark
    })
      .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.visible) {
        Blank()
      } else {
        // 全屏遮罩 — glass Black@0.2|0.48 / classic M3 scrim 0.6;
        // 点击 = onDismissRequest → answer(null) (kt:112)
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
          .onClick((): void => { this.fireDismiss(); })
        if (this.glass()) {
          Column() {
            Column() {
              Text($r('app.string.conflict_detail_title'))
                .fontSize(dialogTitleFontSize(true))
                .lineHeight(dialogTitleLineHeight(true))
                .fontWeight(dialogTitleWeight(true))
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .margin({ bottom: dialogTitleGap(true) })
              Scroll() {
                Text(this.messageText())
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%')
              }
                .align(Alignment.TopStart)
                .constraintSize({ maxHeight: 300 })
            }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(dialogContentPadding(true))
            this.Actions()
          }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
            .margin({ left: 24, right: 24 })
            .onClick((): void => {})
        } else {
          Column() {
            Text($r('app.string.conflict_detail_title'))
              .fontSize(dialogTitleFontSize(false))
              .lineHeight(dialogTitleLineHeight(false))
              .fontWeight(dialogTitleWeight(false))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: 16 })
            Scroll() {
              Text(this.messageText())
                .fontSize(14)
                .lineHeight(20)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
            }
              .align(Alignment.TopStart)
              .constraintSize({ maxHeight: 300 })
            Blank().height(16)
            this.Actions()
          }
            .width('84%')
            .borderRadius(SleepyShapes.extraLarge)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .padding(24)
            .onClick((): void => {})
        }
      }
    }
      .width('100%')
      .height('100%')
  }
}
