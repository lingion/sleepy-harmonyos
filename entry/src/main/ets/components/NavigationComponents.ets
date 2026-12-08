/**
 * NavigationComponents — re-export barrel
 *
 * This file has been split into separate component files:
 *   - PillNavigationBar.ets  (112 lines from PillNavigationBar.kt)
 *   - SegmentedSwitcher.ets  (86 lines from SegmentedSwitcher.kt)
 *   - DateTimePickers.ets    (188 lines from DateTimePickers.kt)
 *
 * Re-exports for backward compatibility.
 */

export { PillNavigationBar } from './PillNavigationBar';
export { SegmentedSwitcher } from './SegmentedSwitcher';
export { DatePickerField, TimePickerField } from './DateTimePickers';
export { NavItem } from './PillNavigationBar';
export { SinglePageTabContent } from './TabPage';
export { DialogActionButtons } from './DialogActionButtons';
export { NavIconMotionKey } from './NavIconMotion';
export { NavDockSpec } from './PillNavigationBar';