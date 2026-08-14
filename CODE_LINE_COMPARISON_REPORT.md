# Sleepy 全项目代码量对比报告
# 生成时间: 2026-07-30 | Agent 87/100
# 对比范围: ArkTS (HarmonyOS) vs Kotlin (Android)

## ========== 概况 ==========
- 精确同名文件对比: 36 个
- ArkTS 独有文件: 29 个（含命名差异的页面文件）
- Android 独有文件: 34 个（含命名差异的页面文件）
- 行数差 >30% 的文件: 23 个

---

## 🔴 功能缺失高风险 (ArkTS 代码量 < Android 30%以上) — 9 个文件

| 文件 | ArkTS行 | Android行 | 差异% | 风险等级 |
|------|---------|-----------|-------|---------|
| components/CourseTableView.ets | 169 | 791 | -78.6% | 🔴 严重 |
| widgets/WidgetBitmapRenderers.ets | 96 | 400 | -76.0% | 🔴 严重 |
| components/ImportSheet.ets | 260 | 894 | -70.9% | 🔴 严重 |
| components/DateTimePickers.ets | 62 | 188 | -67.0% | 🔴 严重 |
| components/CourseDetailSheet.ets | 70 | 165 | -57.6% | 🔴 严重 |
| components/PillNavigationBar.ets | 57 | 111 | -48.6% | 🔴 中等 |
| theme/Theme.ets | 225 | 429 | -47.6% | 🔴 中等 |
| widgets/CourseNotificationScheduler.ets | 221 | 419 | -47.3% | 🔴 中等 |
| components/SegmentedSwitcher.ets | 48 | 86 | -44.2% | 🔴 中等 |

这些文件在 ArkTS 端代码量大幅减少，可能缺失了 Android 端的重要功能逻辑。

---

## 🟡 ArkTS 偏多 (>30% 多于 Android) — 14 个文件

| 文件 | ArkTS行 | Android行 | 差异% | 备注 |
|------|---------|-----------|-------|------|
| jw/JwCourse.ets | 131 | 22 | +495.5% | 实体定义扩展 |
| model/ScheduleRepository.ets | 362 | 130 | +178.5% | 仓储逻辑扩展 |
| widgets/WidgetTableResolver.ets | 73 | 33 | +121.2% | |
| jw/JwUrpParser.ets | 331 | 151 | +119.2% | 解析器扩展 |
| jw/JwSchoolInfo.ets | 68 | 32 | +112.5% | |
| jw/JwWiseduParser.ets | 183 | 113 | +61.9% | |
| jw/JwNewZfParser.ets | 511 | 316 | +61.7% | |
| parser/ScheduleExporter.ets | 250 | 156 | +60.3% | |
| jw/JwProtocol.ets | 98 | 66 | +48.5% | |
| parser/ScheduleParser.ets | 1089 | 737 | +47.8% | |
| utils/DateUtils.ets | 121 | 83 | +45.8% | |
| jw/JwQzParser.ets | 178 | 127 | +40.2% | |
| jw/JwNewUrpParser.ets | 267 | 193 | +38.3% | |
| jw/JwQzCrazyParser.ets | 19 | 14 | +35.7% | |

---

## 📁 命名差异文件（需手动对应）

以下文件因命名不同未自动匹配，可能造成行数差异漏报：

| ArkTS 文件 | Android 文件 | ArkTS行 | Android行 | 差异% |
|------------|-------------|---------|-----------|-------|
| pages/SchedulePage.ets | ScheduleScreen.kt | 672 | 425 | +58.1% |
| pages/TodayPage.ets | TodayScreen.kt | 299 | 277 | +7.9% |
| pages/MinePage.ets | MineScreen.kt | 551 | 288 | +91.3% |
| pages/AddCoursePage.ets | AddCourseScreen.kt | 1475 | 1255 | +17.5% |
| pages/EditTablePage.ets | EditTableScreen.kt | 474 | 369 | +28.5% |
| pages/AllTablesPage.ets | AllTablesScreen.kt | 205 | 160 | +28.1% |
| pages/ManagementPage.ets | ManagementPage.kt | 222 | 188 | +18.1% |
| pages/MainPage.ets | MainActivity.kt | 87 | 435 | -80.0% ⚠️ |
| database/SleepyDatabase.ets | AppDatabase.kt | 422 | 40 | +955.0% |
| widgets/ScheduleWidget.ets | WidgetContent.kt | 483 | 884 | -45.4% ⚠️ |
| widgets/WidgetCards.ets | WidgetContent.kt (部分) | 809 | - | 需拆分 |
| model/ScheduleData.ets | CourseEntity.kt等 | 606 | - | 需拆分 |
| pages/imports/JwImportPage.ets | JwImportActivity.kt | 519 | 314 | +65.3% |
