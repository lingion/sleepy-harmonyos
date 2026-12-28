/**
 * UndoManager — 撤回 / 取消撤回的快照栈管理器(进程内单例)
 *
 * 1:1 翻译自 Android `data/undo/UndoManager.kt` (135 lines)。
 *
 * ── Android → 鸿蒙 对照表 ─────────────────────────────────────
 *   Kotlin object UndoManager        → ArkTS class UndoManager(全静态成员)
 *   data class UndoSnapshot          → class UndoSnapshot(本文件内)
 *   mutableStateOf<List<UndoSnapshot>>→ private static undoStack / redoStack
 *                                      + AppStorage.setOrCreate 广播(见下)
 *   @Volatile batchDepth / batchCaptured / restoring / maxDepth
 *                                    → private static 同名字段
 *   val hasSnapshot / hasRedoSnapshot→ static get hasSnapshot / hasRedoSnapshot
 *   fun beginBatch() / endBatch()    → static beginBatch() / endBatch()
 *   fun capture(...)                  → static capture(...)
 *   fun poll()                        → static poll()
 *   fun recordRedo(snap)              → static recordRedo(snap)
 *   fun pollRedo()                    → static pollRedo()
 *   fun reinsertForRedoSymmetry(snap) → static reinsertForRedoSymmetry(snap)
 *   fun applyMaxDepth(v)              → static applyMaxDepth(v)
 *   fun clear()                       → static clear()
 *   private fun List<UndoSnapshot>.trimmed()
 *                                    → private static trimmed(stack)
 *
 * ── 响应式差异(重要)─────────────────────────────────────────────
 * Android 用 Compose 的 `mutableStateOf` 让 UI 自动订阅栈变化, 撤回/重做按钮
 * 随栈有无条目显隐(用户 2026-09-03 提的需求)。
 * 鸿蒙没有 Compose 的状态订阅, 用 AppStorage 当「变更通知 + 值载体」: 写入即广播,
 * 订阅方用 `@StorageProp` 接。这套模式仓库里已有先例
 * (utils/AppPrefs.ets 的 STORAGE_KEY_COURSE_COLOR_MODE 系列、
 *  utils/CourseColorUtil.ets 的 STORAGE_KEY_COURSE_HUE_VERSION)。
 *
 * ── 历史教训(从 Android 注释一并译过来, 不要丢)──────────────────
 * v7.10.16w 撤回锚定修复(用户 2026-09-10 报「复制课表后追加导入, 撤回把整个
 * 副本撤没了」): 批内首拍原本只在「槽为空」时生效 — 上一动作(如复制课表)留下的
 * 旧快照会被本批误当成动作起点, 撤回跳过本动作直接回到更早, 副本被连根拔。
 * 现在 beginBatch 时把旧动作锚点过期: 本动作首拍必落到「本动作开始前」的库态。
 * 每个用户动作的撤回点 = 该动作自己开始前 — 动作链上不跳步。
 *
 * [restoring] 抑制恢复动作自身的捕获, 防止 undo 生成新的 undo。
 *
 * 2026-09-21 用户令: redo — 撤回后可「取消撤回」; 任何新写动作清空 redo,
 * 历史不分支。undo/redo 两栈独立有值: 撤回把栈顶搬到 redo 栈, 取消撤回反向搬运。
 *
 * 2026-10-27 多步化: slot/redoSlot 改 undoStack/redoStack(末元素=栈顶),
 * 深度 maxDepth 控制裁剪; 其余规则(批首拍锚定、restoring 抑制、新写清空 redo、
 * 恢复不生成新步)原样保留。
 *
 * 多步语义: 连点撤回逐步回退; App 进程被杀两栈即失效(不落盘)。
 */

import reminderAgentManager from '@ohos.reminderAgentManager';
import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { CourseEntity, TimeTableEntity } from './ScheduleData';
import { PeriodTableEntity } from './PeriodTableData';
import { PrefsMirror } from '../utils/PrefsMirror';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';

/**
 * AppStorage 广播键 — 撤回栈状态。
 *
 * 课表页的 `@StorageProp` 订阅这两个键, 栈一变按钮显隐立刻跟着变
 * (对齐 Android Compose `mutableStateOf` 的自动订阅)。
 */
export const STORAGE_KEY_UNDO_CAN_UNDO: string = 'sleepy_undo_can_undo';
export const STORAGE_KEY_UNDO_CAN_REDO: string = 'sleepy_undo_can_redo';

// ─── 撤回深度偏好 ────────────────────────────────────────────
//
// 键名与 Android `AppPrefs.KEY_UNDO_DEPTH` 完全一致('undo_depth'), 偏好文件同名
// ('sleepy_prefs'), 两端偏好数据互通。
//
// 说明: 撤回深度的读写放在本文件而不是 utils/AppPrefs.ets —— 后者正由别的
// 改动占用, 且本模块必须自包含(UndoManager 是撤回栈的唯一真源)。
// utils/AppPrefs.ets 里应补上薄包装(见交付报告「接入点说明」), 语义完全一致:
// 同一个 preferences 文件、同一个 key, 两边读写互相可见。
const UNDO_PREFS_FILE: string = 'sleepy_prefs';
const UNDO_PREFS_KEY: string = 'undo_depth';

/**
 * 读撤回深度 — -1 无限 / 0 关闭撤回 / N 保留 N 步。
 * 对齐 Android `AppPrefs.getUndoDepth(ctx)`: 默认 `UndoManager.DEFAULT_MAX_DEPTH`(5)。
 *
 * 读失败或类型不对 → 回落默认 5(不抛异常, 撤回是增值功能)。
 */
export function getUndoDepth(context: Context): number {
  try {
    const prefs = preferences.getPreferencesSync(context, { name: UNDO_PREFS_FILE });
    const raw = PrefsMirror.resolve<number>(UNDO_PREFS_FILE, UNDO_PREFS_KEY,
      prefs.getSync(UNDO_PREFS_KEY, UndoManager.DEFAULT_MAX_DEPTH as preferences.ValueType) as number,
      UndoManager.DEFAULT_MAX_DEPTH);
    const value = raw as number;
    if (typeof value !== 'number' || isNaN(value)) {
      return UndoManager.DEFAULT_MAX_DEPTH;
    }
    return value;
  } catch (e) {
    console.error(`[UndoManager] getUndoDepth failed: ${e instanceof Error ? e.message : String(e)}`);
    return UndoManager.DEFAULT_MAX_DEPTH;
  }
}

/**
 * 写撤回深度 — 对齐 Android `AppPrefs.setUndoDepth(ctx, v)`。
 * 写失败只记日志: 撤回是增值功能, 偏好写不进去不该影响正常使用。
 */
export function setUndoDepth(context: Context, v: number): void {
  PrefsMirror.set(UNDO_PREFS_FILE, UNDO_PREFS_KEY, v);
  try {
    const prefs = preferences.getPreferencesSync(context, { name: UNDO_PREFS_FILE });
    prefs.putSync(UNDO_PREFS_KEY, v);
    prefs.flush();
  } catch (e) {
    console.error(`[UndoManager] setUndoDepth failed: ${e instanceof Error ? e.message : String(e)}`);
  }
}

/** 一张课表存在数据库之外的部分: 调休安排与日历第一节闹钟 */
export class TableSideData {
  tableId: number = 0;
  transfers: HolidayTransferEntry[] = [];
  alarms: reminderAgentManager.ReminderRequest[] = [];
  /** 只换闹钟: 调休安排不动, 撤回时也不会盖掉之后的改动 */
  alarmsOnly: boolean = false;

  constructor(tableId: number, transfers: HolidayTransferEntry[],
    alarms: reminderAgentManager.ReminderRequest[]) {
    this.tableId = tableId;
    this.transfers = transfers;
    this.alarms = alarms;
  }
}

/**
 * 改动前的全库快照 — periodTables+tables+courses+默认表 id
 * (issue#40 起含独立时间节次表)。
 *
 * 对齐 Android `data class UndoSnapshot`。
 *
 * 快照必须存「写库前的实体列表」。鸿蒙端实体是 class 实例, 存引用即可
 * (Android 也是存 list 引用); 撤回时整库写回用的就是快照里的这些实体。
 */
export class UndoSnapshot {
  periodTables: PeriodTableEntity[] = [];
  tables: TimeTableEntity[] = [];
  courses: CourseEntity[] = [];
  /** 默认课表 id。null = 无默认表 */
  defaultTableId: number | null = null;
  /** 快照时选中的课表 id。null = 未选 */
  currentTableId: number | null = null;
  /** 应用本快照时要换回去的库外数据, 只记本动作清掉过的课表 */
  sideData: TableSideData[] = [];

  constructor(periodTables: PeriodTableEntity[], tables: TimeTableEntity[],
    courses: CourseEntity[], defaultTableId: number | null, currentTableId: number | null) {
    this.periodTables = periodTables;
    this.tables = tables;
    this.courses = courses;
    this.defaultTableId = defaultTableId;
    this.currentTableId = currentTableId;
  }
}

export class UndoManager {
  /** 出厂默认撤回深度: 保留最近 5 步; 供设置页与启动兜底引用。 */
  static readonly DEFAULT_MAX_DEPTH: number = 5;

  // 撤回栈(末元素 = 栈顶 = 最近一步)
  private static undoStack: UndoSnapshot[] = [];
  // 取消撤回栈(末元素 = 栈顶)
  private static redoStack: UndoSnapshot[] = [];
  // 批嵌套深度
  private static batchDepth: number = 0;
  // 本批首拍是否已落: 批内多次 capture 只保第一次 — 但锚定的是本批开始前(非旧快照)
  private static batchCaptured: boolean = false;
  // 恢复进行中 — 抑制恢复动作自身的捕获, 防止 undo 生成新的 undo
  // ( ArkTS: 私有字段不能与同名 get/set 存取器对共存 — 备份字段用 restoringValue)
  private static restoringValue: boolean = false;

  /**
   * 撤回深度上限: -1 无限、0 禁用捕获、正数 N 保留最近 N 步。
   * 公开可读可写, 走 [applyMaxDepth] 立即生效。
   */
  private static maxDepthValue: number = UndoManager.DEFAULT_MAX_DEPTH;

  /** 撤回栈非空(有可撤回的操作) */
  static get hasSnapshot(): boolean { return UndoManager.undoStack.length > 0; }

  /** 取消撤回栈非空(有可取消的撤回) */
  static get hasRedoSnapshot(): boolean { return UndoManager.redoStack.length > 0; }

  /** 当前深度上限 */
  static get maxDepth(): number { return UndoManager.maxDepthValue; }

  static set maxDepth(v: number) { UndoManager.maxDepthValue = v; }

  /** 恢复进行中标志 — 仓储层在 applySnapshot 前后置位 */
  static get restoring(): boolean { return UndoManager.restoringValue; }

  static set restoring(v: boolean) {
    UndoManager.restoringValue = v;
    UndoManager.broadcast();
  }

  /**
   * 复合动作(如导入=建表+插课+设默认)开始。
   *
   * 批边界 = 新用户动作开始 — 旧动作的快照对新动作是过期锚点, 立即作废。
   * 若真要嵌套批(当前无此用法), 内层 begin 不清 batchCaptured(只在 0→1 清)。
   */
  static beginBatch(): void {
    UndoManager.batchDepth++;
    if (UndoManager.batchDepth === 1) UndoManager.batchCaptured = false;
    UndoManager.broadcast();
  }

  /** 复合动作结束 — 批内已落的快照继续留在撤回栈里, 可整步回退。 */
  static endBatch(): void {
    UndoManager.batchDepth = UndoManager.batchDepth > 0 ? UndoManager.batchDepth - 1 : 0;
    UndoManager.broadcast();
  }

  /**
   * 写库前拍快照 — 对齐 Android `capture(tables, courses, defaultTableId, periodTables, currentTableId)`。
   */
  static capture(tables: TimeTableEntity[], courses: CourseEntity[],
    defaultTableId: number | null, periodTables: PeriodTableEntity[], currentTableId: number | null): void {
    if (UndoManager.restoringValue || UndoManager.maxDepthValue === 0) return;
    // 新用户动作 = 历史从 redo 分叉 — redo 立即作废(标准 undo/redo 语义)。
    // restore 期间捕获本就被抑制, 这里只管非 restore 的正常写路径。
    UndoManager.redoStack = [];
    if (UndoManager.batchDepth > 0) {
      // 批内已有本动作快照 — 保动作链起点
      if (UndoManager.batchCaptured) { UndoManager.broadcast(); return; }
      UndoManager.batchCaptured = true;
    }
    const snap: UndoSnapshot = new UndoSnapshot(periodTables, tables, courses, defaultTableId,
      currentTableId);
    UndoManager.undoStack = UndoManager.trimmed(UndoManager.undoStack.concat([snap]));
    UndoManager.broadcast();
  }

  /** 把本次动作清掉的库外数据挂到栈顶快照上; 同一课表只留最早那份 */
  static attachSideData(entries: TableSideData[]): void {
    if (UndoManager.restoringValue || UndoManager.undoStack.length === 0) return;
    const top: UndoSnapshot = UndoManager.undoStack[UndoManager.undoStack.length - 1];
    for (const entry of entries) {
      if (!top.sideData.some((e: TableSideData): boolean => e.tableId === entry.tableId)) {
        top.sideData.push(entry);
      }
    }
  }

  /** 取走栈顶(末元素=最近一步), 取走即弹; 空栈返回 null。 */
  static poll(): UndoSnapshot | null {
    if (UndoManager.undoStack.length === 0) return null;
    const s: UndoSnapshot = UndoManager.undoStack[UndoManager.undoStack.length - 1];
    UndoManager.undoStack = UndoManager.undoStack.slice(0, UndoManager.undoStack.length - 1);
    UndoManager.broadcast();
    return s;
  }

  /** 撤回执行时: 当前库态(= 被撤回动作的结果)整体压入 redo 栈。 */
  static recordRedo(snap: UndoSnapshot): void {
    UndoManager.redoStack = UndoManager.trimmed(UndoManager.redoStack.concat([snap]));
    UndoManager.broadcast();
  }

  /** 取消撤回时取走 redo 栈顶(取走即弹, 与 poll 同语义)。 */
  static pollRedo(): UndoSnapshot | null {
    if (UndoManager.redoStack.length === 0) return null;
    const s: UndoSnapshot = UndoManager.redoStack[UndoManager.redoStack.length - 1];
    UndoManager.redoStack = UndoManager.redoStack.slice(0, UndoManager.redoStack.length - 1);
    UndoManager.broadcast();
    return s;
  }

  /**
   * redo 成功后重填 undo 栈顶。capture 在 restore 抑制下不会自己压栈 —
   * 但 redo 也是一次「回到过去」的恢复, 用户随后点撤回应能撤掉它。
   * [snap] = redo 前的库态, 直接压回 undo 栈顶(绕过批/抑制逻辑, 栈顶即此值)。
   */
  static reinsertForRedoSymmetry(snap: UndoSnapshot): void {
    UndoManager.undoStack = UndoManager.trimmed(UndoManager.undoStack.concat([snap]));
    UndoManager.broadcast();
  }

  /**
   * 设定深度并立即施加: v 为 0 清空两条栈, v 为正把两条栈裁剪到最近 v 条,
   * v 为 -1 或负数视为无限, 不清不裁。
   */
  static applyMaxDepth(v: number): void {
    UndoManager.maxDepthValue = v;
    if (v === 0) {
      UndoManager.undoStack = [];
      UndoManager.redoStack = [];
    } else if (v > 0) {
      UndoManager.undoStack = UndoManager.trimmed(UndoManager.undoStack);
      UndoManager.redoStack = UndoManager.trimmed(UndoManager.redoStack);
    }
    UndoManager.broadcast();
  }

  /** 清空两条栈。 */
  static clear(): void {
    UndoManager.undoStack = [];
    UndoManager.redoStack = [];
    UndoManager.broadcast();
  }

  /**
   * 按 maxDepth 裁剪: 保留最近 maxDepth 条(末元素=栈顶), 未超限原样返回。
   * 对齐 Android `private fun List<UndoSnapshot>.trimmed()`。
   */
  private static trimmed(stack: UndoSnapshot[]): UndoSnapshot[] {
    if (UndoManager.maxDepthValue > 0 && stack.length > UndoManager.maxDepthValue) {
      return stack.slice(stack.length - UndoManager.maxDepthValue);
    }
    return stack;
  }

  /**
   * 广播栈状态到 AppStorage — 写入即广播, 订阅方(@StorageProp)立刻重渲染。
   * 对齐 Android Compose `mutableStateOf` 的自动订阅语义。
   */
  private static broadcast(): void {
    AppStorage.setOrCreate<boolean>(STORAGE_KEY_UNDO_CAN_UNDO, UndoManager.hasSnapshot);
    AppStorage.setOrCreate<boolean>(STORAGE_KEY_UNDO_CAN_REDO, UndoManager.hasRedoSnapshot);
  }

  /**
   * 冷启动发布撤回栈状态到 AppStorage — 必须在首个页面 build 前调用,
   * 否则课表页的 `@StorageProp` 拿不到初值(键不存在时不与 AppStorage 联动)。
   */
  static publishState(): void {
    UndoManager.broadcast();
  }

  /**
   * 冷启动应用撤回深度偏好 — 对齐 Android `SleepyApp.onCreate` 里的
   * `UndoManager.applyMaxDepth(AppPrefs.getUndoDepth(this))`。
   *
   * 深度 0 → 捕获被抑制(撤回功能关闭); 正数 → 裁剪到最近 N 条; 负数 → 无限。
   */
  static applyDepthFromPrefs(context: Context): void {
    UndoManager.applyMaxDepth(getUndoDepth(context));
  }
}
