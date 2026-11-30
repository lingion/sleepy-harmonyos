/**
 * SelectionColors — 分段页签与两种 Dock 材质共享的选中色语义
 * 1:1 翻译 ui/component/SelectionColors.kt (20L)
 * Android 消费方: SegmentedSwitcher.kt / liquidglass/LiquidGlassNavigationBar.kt /
 * PillNavigationBar.kt (grep 实测); 鸿蒙端消费方: components/PillNavigationBar.ets。
 */
import { WakeUpColorScheme } from './ColorScheme';

export class SelectionColors {
  selectedContainer: string = '';
  selectedContent: string = '';
  unselectedContent: string = '';
  accent: string = '';
}

/** 光学载体消费同一组 token, 不再染色或派生第二套调色 (SelectionColors.kt:14-20) */
export function selectionColors(scheme: WakeUpColorScheme): SelectionColors {
  const out: SelectionColors = new SelectionColors();
  out.selectedContainer = scheme.secondaryContainer;
  out.selectedContent = scheme.onSecondaryContainer;
  out.unselectedContent = scheme.onSurfaceVariant;
  out.accent = scheme.primary;
  return out;
}
