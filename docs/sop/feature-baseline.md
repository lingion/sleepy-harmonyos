# Sleepy HarmonyOS 功能基线 — v1.0.68 (首个 Release, 2026-12-01)

> 本文件用户私有,不入库 (对齐 Android 仓 release-sop §1.7a 惯例)。基线真源 = 线上 GitHub Releases (本仓首个,无前置基线)。

## 本版本功能面 (逐条)

- **教务协议**: Android 端已适配教务协议族的鸿蒙移植 (parser 层对齐线上 Android v1.0.68 基线; 6 协议仍在追赶,见 ledger)。
- **课表主界面**: 今日/周视图/全局主题/液态玻璃导航 dock、宽屏双栏、分享长图。
- **课程编辑**: 添加/编辑课程、自定义单周时间、别名、颜色模式 (经典/跟随主题/自定义)、改组色三态管线 (v1.0.68 后 master 增补, commit 3479c3c) 与保存管线 (行级 RowKey diff 保存、预期快照并发校验、草稿过期提示, commit a76d987)。
- **小组件 (Form Kit)**: 5 卡 13 档 — 今日课程 (2x2/2x4/4x4)、最近两天 (2x2/2x4/4x4)、周网格 (2x2 最小档/2x4 宽档双排布/4x4)、本周列表 (2x2 紧凑窗口/2x4/4x4 彩色胶囊)、本周课表 (2x2 紧凑窗口/4x4);FIXED 窗口逐列预算 + 列底「+N」;学期外状态行;compact 三天真实日期窗口 (方向偏好 compact_window_today_first)。
- **提醒与通知**: 课程提醒波次、双波次并档、假期日历联动 (HolidayManager 双级缓存)。
- **假期**: 静态表 + 网络源双级取数,调休换课映射 (HolidayTransferOps),灰置与删除线样式。
- **系统日历**: 课程写日历 (SystemCalendarManager, 调休映射同源)。
- **数据**: 备份/恢复、iCal 导出、深链导入。
- **设置**: 六语言、主题、竖排标点、别名、分隔线、滚动开关、紧凑窗口方向。

## 已知缺口 (不入本版范围)

- WeekGrid 2x4 宽档已移植 (commit b1d99f3): WeekGridWideWidgetCard/WeekGridWideHWidgetCard 双 face, Android WeekGridWideRenderer 竖排 (7 天横排+左节次轨, capacity 时间窗滚当前节) 与横排 (今日起 3 天纵排+顶部节次表头+日期标签列) 双排布, gridDayLanes 泳道引擎同构, 标签侧全局一档设置 + 已放置宽卡即时重推。
- iOS 侧 6 协议与本仓 6 协议落后 Android v1.0.68 (另一条移植线)。

## §12 核对表

- [x] 本版本功能面逐条同步 (上节)
- [x] 已知缺口明示 (上节)
- [x] 基线真源 = 线上 Releases (本仓首个,git tag -l 空 + gh api tags/v1.0.68 = 404 双查重通过)

baseline synced
