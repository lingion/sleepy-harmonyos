/**
 * 首页顶栏布局方案 — 安卓 ScheduleToolbarLayout.kt 与 ScheduleScreen.TopBar 宽度公式的纯函数移植。
 *
 * 三槽(左: 切换课表、撤销胶囊、保留缩放; 中: 上一周、周标签、下一周; 右: 加课、分享)在同一行,
 * 宽度不够时依次收边距、收侧槽间距、缩小侧槽、把中槽换成紧凑胶囊, 最后整行等比缩小。
 * 不依赖界面运行时, 便于在 Node 测试里穷举宽度与状态组合。
 */

/** 顶栏量测输入, 长度单位均为 vp */
export interface ScheduleToolbarMetrics {
  /** 顶栏整行可用宽 */
  width: number;
  /** 单个动作钮占位: 液态玻璃 36, 其余 48 */
  actionSize: number;
  /** 撤销胶囊是否占位 */
  hasHistory: boolean;
  /** 双指缩放尚未确认时, 左槽多一个确认钮 */
  scaleUncommitted: boolean;
  /** 完整周标签宽, 已含左右各 14 内边距 */
  labelWidth: number;
  /** 紧凑周序号宽 */
  groupedLabelWidth: number;
}

/** 顶栏方案: 档位参数加上三槽的最终位置, 界面只读不再自行推算 */
export interface ScheduleToolbarPlan {
  grouped: boolean;
  inset: number;
  gap: number;
  sideGap: number;
  sideScale: number;
  fit: number;
  startWidth: number;
  centerWidth: number;
  endWidth: number;
  startX: number;
  centerX: number;
  endX: number;
  startY: number;
  centerY: number;
  endY: number;
  height: number;
}

interface ToolbarStep {
  inset: number;
  gap: number;
  sideGap: number;
  sideScale: number;
}

/** 顶栏上下留白 (安卓 padding vertical 6) */
export const TOOLBAR_VERTICAL_PADDING: number = 6;
/** 紧凑箭头与撤销胶囊每一半的边长 */
export const TOOLBAR_GROUPED_ARROW: number = 32;

const TOOLBAR_STEPS: ToolbarStep[] = [
  { inset: 12, gap: 8, sideGap: 8, sideScale: 1 },
  { inset: 8, gap: 4, sideGap: 4, sideScale: 1 },
  { inset: 4, gap: 0, sideGap: 0, sideScale: 1 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 1 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 0.95 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 0.9 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 0.85 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 0.8 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 0.75 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 0.7 },
  { inset: 0, gap: 0, sideGap: 0, sideScale: 2 / 3 }
];

/** 左槽宽: 切换课表钮, 加上撤销胶囊(两半各 32 与 1 宽中缝), 加上缩放确认钮 */
export function toolbarStartWidth(m: ScheduleToolbarMetrics, sideGap: number, sideScale: number): number {
  const history: number = m.hasHistory ? 2 * TOOLBAR_GROUPED_ARROW + 1 + sideGap : 0;
  const keep: number = m.scaleUncommitted ? m.actionSize + sideGap : 0;
  return (m.actionSize + history + keep) * sideScale;
}

/** 右槽宽: 加课钮与分享钮 */
export function toolbarEndWidth(m: ScheduleToolbarMetrics, sideGap: number, sideScale: number): number {
  return (2 * m.actionSize + sideGap) * sideScale;
}

/** 中槽宽: 完整形态为两个箭头、两段 8 间距与周标签; 紧凑形态为两个 32 箭头、两条 1 宽竖线与周序号 */
export function toolbarCenterWidth(m: ScheduleToolbarMetrics, grouped: boolean): number {
  if (grouped) {
    return 2 * TOOLBAR_GROUPED_ARROW + 2 + m.groupedLabelWidth;
  }
  return 2 * m.actionSize + 2 * 8 + m.labelWidth;
}

function toolbarSideWidth(m: ScheduleToolbarMetrics, step: ToolbarStep): number {
  return Math.max(
    toolbarStartWidth(m, step.sideGap, step.sideScale),
    toolbarEndWidth(m, step.sideGap, step.sideScale));
}

/** 按当前量测给出顶栏方案 */
export function resolveScheduleToolbarPlan(m: ScheduleToolbarMetrics): ScheduleToolbarPlan {
  let grouped: boolean = true;
  let step: ToolbarStep = TOOLBAR_STEPS[TOOLBAR_STEPS.length - 1];
  for (let i = 0; i < TOOLBAR_STEPS.length; i++) {
    const candidate: ToolbarStep = TOOLBAR_STEPS[i];
    const available: number = m.width - 2 * (candidate.inset + candidate.gap + toolbarSideWidth(m, candidate));
    if (toolbarCenterWidth(m, false) + 2 <= available) {
      step = candidate;
      grouped = false;
      break;
    }
  }
  const startWidth: number = toolbarStartWidth(m, step.sideGap, step.sideScale);
  const endWidth: number = toolbarEndWidth(m, step.sideGap, step.sideScale);
  const centerWidth: number = toolbarCenterWidth(m, grouped);
  const required: number = centerWidth + 2 * Math.max(startWidth, endWidth) + 2 * step.gap + 2;
  const fit: number = Math.min(1, Math.max(0, m.width - 2 * step.inset) / required);
  const sideHeight: number = m.actionSize * step.sideScale * fit;
  const centerHeight: number = (grouped ? TOOLBAR_GROUPED_ARROW : m.actionSize) * fit;
  const height: number = Math.max(sideHeight, centerHeight);
  return {
    grouped: grouped,
    inset: step.inset,
    gap: step.gap,
    sideGap: step.sideGap,
    sideScale: step.sideScale,
    fit: fit,
    startWidth: startWidth,
    centerWidth: centerWidth,
    endWidth: endWidth,
    startX: step.inset,
    centerX: (m.width - centerWidth * fit) / 2,
    endX: m.width - step.inset - endWidth * fit,
    startY: TOOLBAR_VERTICAL_PADDING + (height - sideHeight) / 2,
    centerY: TOOLBAR_VERTICAL_PADDING + (height - centerHeight) / 2,
    endY: TOOLBAR_VERTICAL_PADDING + (height - sideHeight) / 2,
    height: height + 2 * TOOLBAR_VERTICAL_PADDING
  };
}
