/**
 * FIXED 窗口核心 — Android FixedWindowCore.kt 1:1 (设计文稿 widget-redesign-2026-09 §3)。
 *
 * 默认不滚动 = 固定窗口: 在 availH 预算内选一段连续渲染行(行原子), 窗外课程以
 * 「+N」胶囊提示。锚点规则:
 * - TIME_WINDOW(今天): 进行中行(真实分钟 start<=now<end)优先; 无进行中 → 最近将来行;
 *   全部结束且分钟全可解析 → ALL_DONE 公共闸(§3.0, fits/overflow 之上统一判)。
 * - HEAD(过去/未来日/导航态): 自首行贪心。
 * 页脚 best-effort(评审 #1/#2): 先无页脚贪心; 有隐藏才预留页脚重算;
 * 预留后 0 行 → 丢页脚保 1 行, 永不出现「纯页脚 0 行」。
 *
 * 鸿蒙行模型: 今日卡平铺行(每课一行), 与卡面 CourseList 现有渲染一致;
 * Android 的冲突 lane 堆叠行模型不引入(卡面本来不堆叠)。窗口语义逐条 1:1。
 */

/** 页脚行高 — 「+N 节待上 · 截至 HH:mm」单行 (WeekList 等页脚档用; Today 填满档传 0) */
export const FOOTER_H_DP: number = 20;

export enum WindowMode { TIME_WINDOW = 0, HEAD = 1 }
export enum WindowStatus { NONE = 0, ALL_DONE = 1 }

/** 一个候选渲染行: 行内课程 id + 高(vp) + 真实分钟(-1 = 不可解析, Android null 同义) */
export class WindowEntry {
  ids: number[] = [];
  heightVp: number = 0;
  startMin: number = -1;
  endMin: number = -1;
}

export class WindowResult {
  visible: WindowEntry[] = [];
  footer: boolean = false;
  /** 窗尾之后被隐藏的课程数(锚前已下课行不计) */
  hiddenAheadCourses: number = 0;
  status: WindowStatus = WindowStatus.NONE;
}

/** "HH:mm" → 当天分钟(0..1439); 非法 → -1 (ScheduleWidget.parseClockMinute 同款, 禁 regex 字面量) */
function clockMinutes(clock: string): number {
  const parts = clock.trim().split(':');
  if (parts.length !== 2) return -1;
  const h = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10);
  if (isNaN(h) || isNaN(m)) return -1;
  if (h < 0 || h > 23 || m < 0 || m > 59) return -1;
  return h * 60 + m;
}

/** 课的真实起止分钟 — "HH:mm-HH:mm"; 任一端不可解析或 end<=start → null */
export function parseClockRange(range: string): number[] | null {
  const sep = range.lastIndexOf('-');
  if (sep < 0) return null;
  const s = clockMinutes(range.substring(0, sep));
  const e = clockMinutes(range.substring(sep + 1));
  if (s < 0 || e < 0 || e <= s) return null;
  return [s, e];
}

/** 课程卡数据卡面侧形状 — 只取窗口计算要用的字段 (WidgetCards CourseCardData 同形) */
export class WinCourseInput {
  id: number = 0;
  timeStr: string = '';
  /** 窗口锚点分钟专用真实时间 — Android courseStartEndMin 走 effectiveCourseTime,
   *  与 displayMode 无关; timeStr 是显示文本 (node 档 = "3-4节"), 不可当分钟解析。
   *  空 = 回退 timeStr (旧行为, 仅 time 档等价)。 */
  windowTimeStr: string = '';
}

/** 平铺行模型 entries — 每课一行, 分钟 = 该课 timeStr 真实分钟; 全不可解析 → -1 */
export function entriesOfCourses(courses: WinCourseInput[], rowHeightVp: number): WindowEntry[] {
  const out: WindowEntry[] = [];
  for (const c of courses) {
    const e = new WindowEntry();
    e.ids = [c.id];
    e.heightVp = rowHeightVp;
    const mins = parseClockRange(c.windowTimeStr !== '' ? c.windowTimeStr : c.timeStr);
    if (mins !== null) {
      e.startMin = mins[0];
      e.endMin = mins[1];
    }
    out.push(e);
  }
  return out;
}

/**
 * 选窗。不变量 (Android FixedWindowCoreTest 逐条锁死, 此处逐条对应):
 * 1 rows 空 → 空结果(空态分支归调用方);
 * 2 ALL_DONE: 今天 + 分钟全可解析 + max(end) < now → 无课程行;
 * 3 锚点行必在可视段(超高也保留, 渲染侧底裁);
 * 4 贪心按行序连续段, 行原子;
 * 5 页脚 best-effort, 0 行回退。
 * nowMin < 0 = null (HEAD 模式语义); footerH <= 0 = 填满档 (Today 底部条在预算外)。
 */
export function window(entries: WindowEntry[], availH: number, mode: WindowMode,
  nowMin: number, gapVp: number, footerH: number): WindowResult {
  if (entries.length === 0) {
    const empty = new WindowResult();
    return empty;
  }

  let anchorIdx = 0;
  if (mode === WindowMode.TIME_WINDOW && nowMin >= 0) {
    let allParsed = true;
    let maxEnd = -1;
    for (const e of entries) {
      if (e.endMin < 0) { allParsed = false; break; }
      if (e.endMin > maxEnd) { maxEnd = e.endMin; }
    }
    if (allParsed && maxEnd < nowMin) {
      const done = new WindowResult();
      done.status = WindowStatus.ALL_DONE;
      return done;
    }
    let inProgress = -1;
    for (let i = 0; i < entries.length; i++) {
      const e = entries[i];
      if (e.startMin >= 0 && e.endMin >= 0 && e.startMin <= nowMin && nowMin < e.endMin) {
        inProgress = i;
        break;
      }
    }
    if (inProgress >= 0) {
      anchorIdx = inProgress;
    } else {
      let best = -1;
      let bestStart = -1;
      for (let i = 0; i < entries.length; i++) {
        const e = entries[i];
        if (e.startMin > nowMin && (best < 0 || e.startMin < bestStart)) {
          best = i;
          bestStart = e.startMin;
        }
      }
      anchorIdx = best >= 0 ? best : 0;
    }
  }

  const tail: WindowEntry[] = entries.slice(anchorIdx);
  const full = greedy(tail, availH, gapVp, true);
  if (full.length === tail.length) {
    const r = new WindowResult();
    r.visible = full;
    return r;
  }

  // 填满档 (footerH<=0): 底部条高已在预算外恒扣, 隐藏课只点亮「+N」胶囊
  if (footerH <= 0) {
    const r = new WindowResult();
    r.visible = full;
    r.footer = true;
    r.hiddenAheadCourses = hiddenCourses(entries, anchorIdx + full.length);
    return r;
  }

  const withFooter = greedy(tail, availH - footerH, gapVp, false);
  const r = new WindowResult();
  if (withFooter.length === 0) {
    r.visible = full;
    r.footer = false;
  } else {
    r.visible = withFooter;
    r.footer = true;
  }
  r.hiddenAheadCourses = hiddenCourses(entries, anchorIdx + r.visible.length);
  return r;
}

function hiddenCourses(entries: WindowEntry[], fromIndex: number): number {
  let n = 0;
  for (let i = fromIndex; i < entries.length; i++) {
    n += entries[i].ids.length;
  }
  return n;
}

/** 连续段贪心; forceFirst=true 时首行无条件保留(锚行超高底裁语义) */
function greedy(tail: WindowEntry[], budget: number, gapVp: number, forceFirst: boolean): WindowEntry[] {
  if (tail.length === 0) return [];
  if (!forceFirst && tail[0].heightVp > budget + 0.01) return [];
  const out: WindowEntry[] = [];
  let used = 0;
  for (const e of tail) {
    const add = out.length === 0 ? e.heightVp : gapVp + e.heightVp;
    if (out.length === 0 || used + add <= budget + 0.01) {
      out.push(e);
      used += add;
    } else {
      break;
    }
  }
  return out;
}
