# Sleepy 全项目代码行数统计 + Android 对比分析报告

**生成时间**: 2026-07-30
**HarmonyOS 项目**: `/Users/lingion_k/Desktop/harmonyos/Sleepy`
**Android 原版**: `/Users/lingion_k/Desktop/sleepy`
**构建验证**: ✅ BUILD SUCCESSFUL (hvigor v6.21.1)

---

## 一、总体对比

| 指标 | HarmonyOS (.ets) | Android (.kt) | 差异 |
|------|-----------------|---------------|------|
| 源文件数 | 66 | 70 | -4 |
| 总代码行数 | 17,723 | 17,397 | +326 (1.9%) |
| 平均行/文件 | 268.5 | 248.5 | +20 |

> ⚠️ 总量接近但分布不均衡：HarmonyOS 在解析器/数据模型层代码更多，UI 组件层明显不足。

---

## 二、🔴 高风险文件（代码量严重不足 / 功能缺失）

### 2.1 🚨 关键风险 — WidgetBitmapRenderers

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 96 行 (STUB) | 400 行 | **76%** |

**风险描述**: 三个渲染函数全部为 `throw new Error('not supported')` 空实现。
Android 版本包含完整的 Canvas 绘制代码（~300行），包括课程卡片绘制、颜色方案、文本截断等。
HarmonyOS 用 Form ArkUI 渲染替代，但缺失 PreviewActivity 对应的 bitmap 导出能力。

**影响**: 小组件预览/分享截图功能不可用。

---

### 2.2 🚨 关键风险 — CourseTableView

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 169 行 | 791 行 | **78.6%** |

**风险描述**: 课表主视图严重简化。Android 版本包含复杂的时间网格布局、课程冲突重叠渲染（`BoxWithConstraints` + `offset`）、周视图自由滚动、拖拽编辑引导等。HarmonyOS 仅实现了基础的 Grid 布局。

**影响**: 课表视图交互体验降级，不支持高级布局。

---

### 2.3 🚨 关键风险 — ImportSheet

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 260 行 | 894 行 | **70.9%** |

**风险描述**: Android 版本集成了 `ModalBottomSheet`、`AnimatedVisibility`、文件选择器（`ActivityResultContracts`）、QR码导入、JSON 预览编辑、逐课程确认对话框、debug 模式导入等完整流程。HarmonyOS 版本功能大幅简化。

**影响**: 导入体验不完整，缺失 QR 码导入、逐课确认等高级功能。

---

### 2.4 🔴 高风险 — MainPage vs MainActivity

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 87 行 | 435 行 | **80%** |

**风险描述**: HarmonyOS MainPage 仅是一个简单的 4-tab 容器。Android MainActivity 包含：
- Deep link 路由（小组件点击课程 → 直接进入编辑）
- 9 个 OverlayScreen 路由管理（AddCourse/AllTables/EditTable/ThemeColor/MoreSettings/Export/Reminder/About）
- `BackHandler` 返回栈管理
- `pendingImportText` 外部导入自动弹窗
- `LocaleHelper` 语言环境注入
- `SplashScreen` 集成
- 新建课表 discard 回滚逻辑

**影响**: HarmonyOS 的 OverlayScreen 通过各自页面内的 `router.pushUrl` 实现，但缺失统一的返回栈管理和 deep link 能力。

---

### 2.5 🔴 高风险 — 缺失 ReminderScreen

| HarmonyOS | Android |
|-----------|---------|
| ❌ 不存在 | 572 行 |

**风险描述**: 独立的课程提醒详细设置页面完全缺失。Android 包含：
- 提醒列表（按课表分组）
- 每门课独立提醒开关
- 自定义提醒时间
- 提醒类型选择（每日/课前）
- 通知预览

**影响**: 用户无法精细控制每门课的提醒设置。

---

### 2.6 🔴 高风险 — 缺失独立 ExportScreen

| HarmonyOS | Android |
|-----------|---------|
| ❌ 不存在 (内嵌于 MinePage) | 325 行 |

**风险描述**: Android 版本有独立的图标化导出页面，支持 WakeUp JSON + ICS 日历 + 图片导出 + 分享。HarmonyOS 的导出功能内嵌在 MinePage 中仅有简单文本框+复制。

---

### 2.7 🔴 高风险 — 缺失独立 MoreSettingsScreen

| HarmonyOS | Android |
|-----------|---------|
| ❌ 不存在 (内嵌于 MinePage) | 333 行 |

**风险描述**: "更多设置"在 HarmonyOS 中已集成到 MinePage.ets 的 @Builder MoreSettingsView 中（约90行），但与 Android 独立页面（333行）相比功能有差距。

---

### 2.8 🔴 高风险 — CourseDetailSheet

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 74 行 | 165 行 | **55.2%** |

**风险描述**: Android 使用 `ModalBottomSheet` + `rememberModalBottomSheetState` + 结构化卡片头部。HarmonyOS 使用简单 Stack overlay，缺少删除按钮、周次可视化展示等。

---

### 2.9 🟡 中等风险 — DateTimePickers

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 62 行 | 188 行 | **67%** |

**风险描述**: Android 版本包含 Material3 DatePicker + TimePicker 完整封装，支持日期范围选择、时间选择器、回调链。HarmonyOS 版本较基础。

---

### 2.10 🟡 中等风险 — Theme.ets

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 225 行 | 429 行 | **47.6%** |

Android 有更完善的 Material3 主题系统封装（Typography、Shapes、多色板）。

---

### 2.11 🟡 中等风险 — CourseNotificationScheduler

| HarmonyOS | Android | 缺失率 |
|-----------|---------|--------|
| 223 行 | 419 行 | **46.8%** |

Android 版本有更完善的 WorkManager 调度、FluidCloud 联动、错误重试等。

---

### 2.12 🟡 缺失 LocaleHelper

| HarmonyOS | Android |
|-----------|---------|
| ❌ 不存在 | 70 行 |

Android 的 `LocaleHelper.wrapDefault()` 实现 Context 级别的语言切换，HarmonyOS 缺国际化的底层支持。

---

### 2.13 🟡 缺失 FluidCloudService

| HarmonyOS | Android |
|-----------|---------|
| ❌ 不存在 | 73 行 |

Android 的灵动岛/Fluid Cloud 通知服务。

---

## 三、✅ 代码充足 / 优于此版本的文件

| 文件 | HarmonyOS | Android | 评价 |
|------|-----------|---------|------|
| ScheduleParser.ets | 1,089 | 737 | ✅ 更完善（+48%） |
| JwNewZfParser.ets | 511 | 316 | ✅ 更完善 |
| JwUrpParser.ets | 331 | 151 | ✅ 更完善 |
| ScheduleRepository.ets | 362 | 130 | ✅ 更完善（含DAOs） |
| SleepyDatabase.ets | 422 | 40 | ✅ RDB vs Room |
| MinePage.ets | 553 | 288 | ✅ 集成更多功能 |
| AddCoursePage.ets | 1,475 | 1,255 | ✅ 代码更丰富 |
| ScheduleData.ets | 606 | 130 | ✅ 数据模型更完整 |

---

## 四、完整文件行数对照表

### Pages / Screens
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| AddCoursePage | 1,475 | AddCourseScreen | 1,255 | +220 |
| SchedulePage | 682 | ScheduleScreen | 425 | +20* |
| MinePage | 553 | MineScreen | 288 | +265 |
| EditTablePage | 474 | EditTableScreen | 369 | +105 |
| JwImportPage | 519 | JwImportActivity | 314 | +205 |
| SchoolSelectScreen | 483 | SchoolSelectScreen | 522 | -39 |
| JwWebViewLoginScreen | 403 | JwWebViewLoginScreen | 471 | -68 |
| TodayPage | 299 | TodayScreen | 277 | +22 |
| ManagementPage | 222 | ManagementPage | 188 | +34 |
| AllTablesPage | 205 | AllTablesScreen | 160 | +45 |
| **MainPage** | **87** | **MainActivity** | **435** | **-348 🔴** |
| — | — | **ReminderScreen** | 572 | **-572 🔴** |
| — | — | MoreSettingsScreen | 333 | 已内嵌 |
| — | — | ExportScreen | 325 | 已内嵌 |
| — | — | AboutScreen | 235 | 已内嵌 |
| — | — | ThemeColorScreen | 267 | 已内嵌 |

*SchedulePage + ScheduleViewModel (237) = 662

### Components
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| SmartPeriodEditor | 343 | SmartPeriodEditor | 445 | -102 |
| TimeSlotEditor | 297 | TimeSlotEditor | 252 | +45 |
| ImportSheet | 260 | ImportSheet | 894 | **-634 🔴** |
| **CourseTableView** | **169** | CourseTableView | **791** | **-622 🔴** |
| CourseDetailSheet | 74 | CourseDetailSheet | 165 | **-91 🔴** |
| DateTimePickers | 62 | DateTimePickers | 188 | **-126 🟡** |
| PillNavigationBar | 57 | PillNavigationBar | 111 | -54 |
| SegmentedSwitcher | 48 | SegmentedSwitcher | 86 | -38 |
| NavigationComponents | 15 | — | — | 新增 |

### Widgets
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| WidgetCards | 809 | WidgetContent | 884 | -75 |
| WidgetData | 576 | WidgetContent | 884 | 合并 |
| ScheduleWidget | 487 | — | — | 新增 |
| WeekGridFormAbility | 263 | WeekGridWidget+Provider | 592 | -329 |
| TodayFormAbility | 141 | TodayWidget | 75 | +66 |
| WeekListFormAbility | 133 | WeekListWidget | 65 | +68 |
| TwoDayFormAbility | 128 | TwoDayWidget | 73 | +55 |
| **WidgetBitmapRenderers** | **96** | WidgetBitmapRenderers | **400** | **-304 🔴** |
| WidgetUpdater | 105 | WidgetUpdater | 103 | +2 |
| WidgetTableResolver | 73 | WidgetTableResolver | 33 | +40 |
| CourseNotificationScheduler | 223 | CourseNotificationScheduler | 419 | **-196 🟡** |
| TodayWidgetForm | 11 | — | — | 入口 |
| TwoDayWidgetForm | 11 | — | — | 入口 |
| WeekGridWidgetForm | 11 | — | — | 入口 |
| WeekListWidgetForm | 11 | — | — | 入口 |
| — | — | PinWidgetActivity | 43 | 缺 |
| — | — | WidgetRenderActivity | 171 | 缺 |
| — | — | WidgetUpdateWorker | 21 | 缺 |
| — | — | WeekGridPreviewActivity | 194 | 缺 |
| — | — | FluidCloudService | 73 | 缺 |

### Widget Cards
| HarmonyOS (.ets) | 行数 |
|-----------------|------|
| WeekGridCard | 291 |
| TwoDayCard | 198 |
| TodayCard | 194 |
| WeekListCard | 182 |

### JW Parsers
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| JwNewZfParser | 511 | JwNewZfParser | 316 | +195 |
| JwUrpParser | 331 | JwUrpParser | 151 | +180 |
| JwImportViewModel | 286 | JwImportViewModel | 234 | +52 |
| JwNewUrpParser | 267 | JwNewUrpParser | 193 | +74 |
| JwWiseduParser | 183 | JwWiseduParser | 113 | +70 |
| JwQzParser | 178 | JwQzParser | 127 | +51 |
| JwCourse | 131 | JwCourse | 22 | +109 |
| JwProtocol | 98 | JwProtocol | 66 | +32 |
| JwSchoolInfo | 68 | JwSchoolInfo | 32 | +36 |
| JwParser | 30 | JwParser | 27 | +3 |
| JwQzCrazyParser | 19 | JwQzCrazyParser | 14 | +5 |

### Data / Model / DB
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| ScheduleData | 606 | CourseEntity + TimeTableEntity + SmartPeriodConfig | 274 | +332 |
| SleepyDatabase | 422 | AppDatabase | 40 | +382 |
| ScheduleRepository | 362 | ScheduleRepository | 130 | +232 |
| — | — | CourseDao | 62 | 内嵌 |
| — | — | TimeTableDao | 42 | 内嵌 |

### Theme
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| ThemePresets | 471 | ThemePresets | 370 | +101 |
| Theme | 225 | Theme | 429 | **-204 🟡** |
| ColorScheme | 36 | — | — | 新增 |

### Utils
| HarmonyOS (.ets) | 行数 | Android (.kt) | 行数 | 差异 |
|-----------------|------|---------------|------|------|
| PinyinMatcher | 340 | PinyinMatcher | 311 | +29 |
| TimeTableUtils | 227 | TimeTableUtils | 199 | +28 |
| AppPrefs | 136 | AppPrefs | 169 | -33 |
| DateUtils | 125 | DateUtils | 83 | +42 |
| — | — | LocaleHelper | 70 | 缺 |

---

## 五、功能缺失总结

### 🔴 完全缺失的功能模块
1. **ReminderScreen** — 独立的课程提醒详细设置（572行）
2. **LocaleHelper** — Context级别国际化支持（70行）
3. **FluidCloudService** — 灵动岛通知（73行）
4. **PinWidgetActivity** — 小组件固定到桌面（43行）
5. **WidgetRenderActivity** — Bitmap渲染Activity（171行）
6. **WeekGridPreviewActivity** — 周网格预览（194行）

### 🟡 严重简化的功能
7. **WidgetBitmapRenderers** — STUB 实现，3个渲染函数全是 throw
8. **CourseTableView** — 缺失78%代码，布局/交互大幅简化
9. **ImportSheet** — 缺失71%代码，无QR导入、逐课确认
10. **MainPage** — 缺失80%代码，无OverlayScreen路由管理系统

---

## 六、构建验证

✅ **BUILD SUCCESSFUL** — hvigor v6.21.1, 编译通过（缓存命中，无新增错误）
- 输出路径: `entry/build/default/outputs/default/`
- 签名警告: `No signingConfig found for product default` (开发环境可忽略)

---

## 七、建议优先级

### P0 (立即处理)
1. **WidgetBitmapRenderers** — 实现Canvas渲染或确保Form ArkUI完全替代
2. **CourseTableView** — 补全课表网格布局和交互
3. **ImportSheet** — 补全导入流程（QR码、逐课确认）

### P1 (近期)
4. **MainPage** — 实现 OverlayScreen 路由管理、deep link
5. **CourseDetailSheet** — 补全底部弹出详情（删除按钮、周次可视化）
6. **ReminderScreen** — 独立提醒设置页面

### P2 (计划中)
7. **DateTimePickers** — 完善日期时间选择器
8. **Theme** — 补全 Material3 主题系统
9. **LocaleHelper** — 国际化底层支持
10. **FluidCloudService** — 灵动岛通知
