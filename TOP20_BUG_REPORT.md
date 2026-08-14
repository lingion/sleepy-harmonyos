# Sleepy 全项目 Top 20 Bug 汇总报告

> 生成时间：2026-07-30 | Agent 99/100  
> 数据来源：交互控件审计报告 + 代码量对比报告 + 导入导出审计 + 构建日志  
> 项目路径：`/Users/lingion_k/Desktop/harmonyos/Sleepy`

---

## 🔴 P0 — 严重 Bug（数据丢失 / 功能完全不可用）

### #1 — JwImportPage 教务导入丢弃节次时间配置（数据静默丢失）

- **文件**：`pages/imports/JwImportPage.ets` 行 389-393
- **严重程度**：🔴 P0 — 用户数据丢失
- **描述**：`performImport()` 新建课表时仅写入 `name`/`startDate`/`isDefault`，完全丢弃了用户在配置弹窗中手工填写的节次时间表（`configTimeJson`）和 `maxNode`。课表回退到硬编码默认值 `DEFAULT_TIME_JSON`。用户花时间填写的信息白填。
- **修复方向**：将 `configTimeJson` 写入 `TimeTableEntity.timeJson`，将 `maxNode` 写入 `nodesPerDay`。

### #2 — AddCoursePage 时段编辑 UI 反应完全失效（@State 响应式断线）

- **文件**：`pages/AddCoursePage.ets` 行 953, 966, 867-881, 888-898, 997-1031
- **严重程度**：🔴 P0 — UI 操作无效
- **描述**：`MeetingBlockDraft` 是普通 class（非 `@Observed`），其属性 `mode`、`startNode`、`step`、`days` 被直接修改时 ArkTS 的 `@State` 无法追踪。用户在 ModePicker / MultiDayPicker / ByNode / ByClock 上的所有操作**不会触发 UI 重新渲染**。时段编辑功能形同虚设。
- **影响范围**：ModePicker(按节次/按时间切换)、MultiDayPicker(天选择)、ByNode NumberStepper、ByClock TimeField — 共 4 组控件全部受影响。
- **修复方向**：将 `MeetingBlockDraft` 改为 `@Observed class`，或对 `meetingBlocks` 数组使用整体替换（如 `[...this.meetingBlocks]`）触发刷新。

### #3 — AddCoursePage 颜色选择器 Canvas 完全不重绘（功能 100% 失效）

- **文件**：`pages/AddCoursePage.ets` 行 1207, 1260
- **严重程度**：🔴 P0 — 控件完全不可用
- **描述**：色板（SVPanel + HueSlider）使用 `Canvas.onReady()` 仅绘制一次。当用户拖动色相滑块改变 `hue` 后，Canvas 不会调用 `invalidate()` 重绘，永远显示初始颜色。颜色选择器完全无效。
- **修复方向**：使用 `@Watch('hue')` 监听 hue 变化并调用 Canvas 的 `invalidate()`；或改用声明式组件替代 Canvas。

### #4 — CourseTableView.ets 功能缺失 78.6%（对比 Android 端严重缩水）

- **文件**：`components/CourseTableView.ets`（169 行 vs Android 791 行，-78.6%）
- **严重程度**：🔴 P0 — 大量功能缺失
- **描述**：ArkTS 端课表视图代码量仅为 Android 端的 21.4%。Android 端 791 行中的课程网格渲染、事件处理、动画、边界情况处理等大部分逻辑未移植。`FullWeekView` 和 `CardsGridView` 均存在功能空洞。
- **修复方向**：逐功能对比 Android 端补全缺失的逻辑。

### #5 — WidgetBitmapRenderers.ets 功能缺失 76%（小组件渲染严重缩水）

- **文件**：`widgets/WidgetBitmapRenderers.ets`（96 行 vs Android 400 行，-76%）
- **严重程度**：🔴 P0 — 小组件功能严重缺漏
- **描述**：桌面小组件的位图渲染逻辑仅 96 行，而 Android 端有 400 行。小组件在 HarmonyOS 端的课程文字排版、颜色渲染、多卡片布局等方面严重不完整。
- **修复方向**：补全 Today/WeekList/TwoDay 三种 Widget 卡片的完整渲染逻辑。

---

## 🟠 P1 — 高优先级 Bug（核心功能部分不可用）

### #6 — 主题色切换完全无运行时效果（全局配色系统断线）

- **文件**：`pages/MinePage.ets` 行 142-145, 378
- **严重程度**：🟠 P1 — 核心设置无效
- **描述**：用户切换主题色 dot 后仅调用 `AppPrefs.setThemeKey()` 持久化，**没有任何代码重新加载 UI 配色**。所有页面使用的 `LightScheme` 是编译时静态导入。切换后外观完全不变，需重启应用才能看到效果。
- **修复方向**：实现全局主题上下文（如 AppStorage），切换时通知所有页面重建配色。

### #7 — 深色模式切换不传播到其他页面（全局暗色失效）

- **文件**：`pages/MinePage.ets` 行 128-131, 360-361
- **严重程度**：🟠 P1 — 全局设置局部生效
- **描述**：`darkMode` state 仅影响 MinePage 自身，SchedulePage/TodayPage 各自独立初始化 `isDark`，切换后其他 tab 不受影响。需重启应用才能全局生效。
- **修复方向**：通过全局状态管理（AppStorage 或 Provider）传播深色模式。

### #8 — TodayPage 数据不自动刷新（返回后显示过期数据）

- **文件**：`pages/TodayPage.ets` 行 24-44
- **严重程度**：🟠 P1 — 数据显示错误
- **描述**：TodayPage 仅在 `aboutToAppear` 加载一次数据，没有像 SchedulePage 那样注册 `observeCourses` / `observeAllTables` 实时观察者。从 AddCoursePage 添加/编辑课程返回后 TodayPage 不刷新，仍显示旧数据。
- **修复方向**：参照 SchedulePage 添加 `observeCourses` 数据库观察者。

### #9 — ImportSheet.ets 功能缺失 70.9%（导入功能缩水）

- **文件**：`components/ImportSheet.ets`（260 行 vs Android 894 行，-70.9%）
- **严重程度**：🟠 P1 — 核心导入功能不完整
- **描述**：文本/文件导入流程代码不足 Android 端的 1/3。Android 端含大量解析选项、格式检测、错误恢复、预览编辑等功能，ArkTS 端大量缺失。
- **修复方向**：逐项补全导入解析和交互逻辑。

### #10 — DateTimePickers.ets 功能缺失 67%（时间选择器缩水）

- **文件**：`components/DateTimePickers.ets`（62 行 vs Android 188 行，-67%）
- **严重程度**：🟠 P1 — 时间日期选择功能不完整
- **描述**：日期时间选择器组件仅 62 行，Android 端 188 行包含多种选择器模式、验证逻辑、格式化等。且含 1 个未使用的 import（`SleepyTypography`）。
- **修复方向**：补全 DatePickerField / TimePickerField 的完整交互逻辑。

---

## 🟡 P2 — 中等 Bug（死代码 / 局部功能受损）

### #11 — SchedulePage.addEmptyCourse() 完整实现但零调用（死函数）

- **文件**：`pages/SchedulePage.ets` 行 215-239
- **严重程度**：🟡 P2 — 死代码
- **描述**：该方法完整实现了"快速添加空课程"（生成 UUID → 创建 CourseEntity → 插入数据库），但整个 UI 中无任何按钮调用它。所有课程添加走 AddCoursePage 路由。25 行代码永久沉睡。
- **修复方向**：清理死代码，或为 EmptyState 的"手动创建"按钮接通此方法。

### #12 — SchedulePage.openCourse() 死函数

- **文件**：`pages/SchedulePage.ets` 行 242-249
- **严重程度**：🟡 P2 — 死代码
- **描述**：`openCourse()` 方法定义但永不被调用。课程打开逻辑已被 `openCourseDialog()` 替代，旧方法成为死代码。
- **修复方向**：删除死函数。

### #13 — CourseDetailSheet 永远亮色模式（isDark 属性未传入）

- **文件**：`pages/SchedulePage.ets` 行 329-340
- **严重程度**：🟡 P2 — 主题不一致
- **描述**：`CourseDetailSheet` 声明了 `@Prop isDark: boolean`，但 SchedulePage 创建它时未传入此参数。课程详情弹窗在暗色模式下仍显示为亮色主题。
- **修复方向**：传入 `isDark: this.isDark`。

### #14 — EditTablePage.pendingNewTableId 永不被触发（死代码路径）

- **文件**：`pages/EditTablePage.ets` 行 36, 146-151
- **严重程度**：🟡 P2 — 死代码路径
- **描述**：`aboutToAppear` 读取 `params['pendingNewTableId']`，但无任何调用方传递此参数。ManagementPage 的 `onCreateRequested` 只传 `{tableId}`。返回箭头中"丢弃新建表"逻辑永远不会执行。且 `deleteTable` 在 onClick 中未被 await（行 149），存在竞态风险。
- **修复方向**：删除死代码或接通调用方。

### #15 — EditTablePage 节次输入 @State 响应式可能失效

- **文件**：`pages/EditTablePage.ets` 行 244, 253
- **严重程度**：🟡 P2 — 局部 UI 可能不刷新
- **描述**：`timeRows[i].start = v` 直接修改数组元素的对象属性。由于 `timeRows` 是 `@State` 数组但数组元素是普通对象，属性赋值可能不触发 UI 重新渲染。
- **修复方向**：改用整体替换，如 `this.timeRows = [...this.timeRows]` 或使用 @Observed class。

### #16 — 导入审计：TimeSlotEditor 引用了不存在的导出符号

- **文件**：`components/TimeSlotEditor.ets`
- **严重程度**：🟡 P2 — 潜在编译/运行时错误
- **描述**：`TimeSlotEditor.ets` 导入了 `TimeSlotRow`（from `utils/TimeTableUtils`）和 `SmartPeriodEditor`（from `components/SmartPeriodEditor`），但目标文件并未导出这些符号。`TimeTableUtils` 导出列表不含 `TimeSlotRow`（该类型实际在 `model/ScheduleData.ets` 中）。`SmartPeriodEditor.ets` 只导出了 `smartConfigToRows`。
- **修复方向**：修正 import 源或添加缺失的 export。

### #17 — JwWebViewLoginScreen.onBackPress() 永不触发（死方法）

- **文件**：`pages/imports/JwWebViewLoginScreen.ets` 行 403-405
- **严重程度**：🟡 P2 — 死代码
- **描述**：`onBackPress()` 定义在 `@Component` 上（非 `@Entry`），系统返回事件不会路由到此方法。当前返回完全依赖顶栏按钮和父组件。
- **修复方向**：删除冗余方法或将逻辑合并到顶栏按钮回调。

### #18 — 全局 57 处未使用的 import（代码膨胀）

- **范围**：16 个文件
- **严重程度**：🟡 P2 — 代码卫生
- **描述**：import_audit.py 检测到 57 个未被使用的导入项，分布在 16 个文件中。Widget 相关文件和 FormAbility 文件尤其严重（`WidgetBitmapRenderers.ets` 含 13 个未使用 import，`ScheduleWidget.ets` 含 6 个等）。增加编译负担和代码维护难度。
- **Top 违规文件**：`WidgetBitmapRenderers.ets`(13)、`CourseNotificationScheduler.ets`(6)、`WeekGridFormAbility.ets`(7)、`ScheduleWidget.ets`(6)
- **修复方向**：逐文件清理未使用的 import。

---

## 🟢 P3 — 低优先级 Bug（体验问题 / 代码异味）

### #19 — MinePage 语言切换完全无效（无 i18n 资源）

- **文件**：`pages/MinePage.ets` 行 310-314
- **严重程度**：🟢 P3 — 功能占位
- **描述**：`AppPrefs.setLanguage()` 保存了语言代码，但应用中所有字符串均为硬编码中文，没有 i18n 资源文件支持运行时切换。语言切换功能纯属摆设。
- **修复方向**：添加 string.json 多语言资源并接入 i18n 框架，或移除此设置项。

### #20 — AddCoursePage 双负号代码异味 + 课前提醒硬编码

- **文件**：`pages/AddCoursePage.ets` 行 999 + `pages/MinePage.ets` 行 302
- **严重程度**：🟢 P3 — 代码异味
- **描述**：
  - `di - -1`（行 999）写为双负号，虽结果正确（= di+1）但极可能是复制粘贴错误，应写为 `di + 1`。
  - 课前提醒分钟数硬编码为 10（`MinePage.ets` 行 50 `beforeClassMins = 10`），MoreSettingsView 仅显示 `${this.beforeClassMins}分钟前` 但无控件可修改。
- **修复方向**：修正双负号为 `di + 1`；为课前提醒添加 TimePicker 或 NumberPicker。

---

## 📊 汇总统计

| 严重等级 | 数量 | 涉及文件 |
|----------|------|----------|
| 🔴 P0 严重 | 5 | JwImportPage, AddCoursePage(2), CourseTableView, WidgetBitmapRenderers |
| 🟠 P1 高优 | 5 | MinePage(2), TodayPage, ImportSheet, DateTimePickers |
| 🟡 P2 中等 | 8 | SchedulePage(3), EditTablePage(2), TimeSlotEditor, JwWebViewLoginScreen, 全局 imports |
| 🟢 P3 低优 | 2 | MinePage, AddCoursePage |

**总计**：20 个 Bug，其中 5 个导致数据丢失或功能完全不可用。

---

## 🔍 附加发现（不计入 Top 20）

- **构建日志**：无编译错误，仅有 worker 队列调度警告（基础设施级别，不影响功能）。
- **循环依赖**：无（import_audit.py DFS 检测结果为 0）。
- **@Component/@Entry 导出**：16 个 "MISSING_EXPORT" 为审计脚本误报 — HarmonyOS 的 @Component/@Entry struct 由构建系统隐式导出，非正则可检测。
- **MinePage "关于 Sleepy"**（行 154）：点击仅弹 Toast "v1.0.0"，无实际关于页面。

---

> **数据来源**：
> - `/交互控件审计报告.md` — Agent 审计，50 文件逐控件扫描
> - `/CODE_LINE_COMPARISON_REPORT.md` — Agent 87，36 个同名文件对比
> - `/audit_imports.js` + `/import_audit.py` — 导入导出自动化审计
> - `/.hvigor/outputs/build-logs/build.log` — 构建日志分析
