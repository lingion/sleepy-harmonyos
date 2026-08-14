# Sleepy 鸿蒙移植 — 代码对齐 Android 计划

## 现状(已验证,非报告二手)
- **能编译**: `hvigorw assembleHap` → BUILD SUCCESSFUL(仅 deprecated 警告)
- 工程 65 .ets / 17195 行,对应 Android 全模块(10页面+4widget+6教务解析+数据+主题)
- git 零提交(全 untracked)
- 旧报告(TOP20_BUG_REPORT.md, 2026-07-30)**大部分已过时**:颜色选择器(P0#3)、时段响应式(P0#2)、主题/暗色全局传播(P1#6/7)、TodayPage观察者(P1#8)、导入配置(P0#1)、import修正(P1#16) — **逐一核实均已修复**。`WidgetBitmapRenderers.ets`(P0#5)已不存在。

## 真实缺口 = 代码量对齐(用户选定方向)
按 Android 源 vs 鸿蒙现状的行数缺口 + 功能空洞,分三批:

### 第 0 批:打地桩(最先做)
- [0.1] git 首次提交:把当前可编译状态固化为基线(`build/` `node_modules/` `oh_modules/` `.idea/` `*.p12` 加入 .gitignore)
- 验证:`git log` 有 1 commit;`git clean -nd` 无误删

### 第 1 批:P0 功能空洞补全(核心可见功能)
- [1.1] **CourseTableView.ets** 168→~700 行(缺 80%)
  - CardsGridView 补:今日高亮(primaryContainer)、课程数 chip、dateStr 日期显示、`displayMode=time` 时间标签、教师·教室 meta、BoxWithConstraints→ArkTS 按比例算列宽
  - FullWeekView 补:WeekStrip(7天摘要卡 132dp+课程数chip+mini-list)、DetailPanel/DetailDayCard/LessonRow 完整详情面板
  - 核对 pickCourseColor HSL 黄金角分配(ScheduleData.ets)与 Android 一致
- [1.2] **ImportSheet.ets** 256→~700 行(缺 72%)
  - 补文本/文件导入的格式检测、解析选项、错误恢复、预览编辑(Android ImportSheet.kt 911 行)
- 验证:每文件改完 → `hvigorw assembleHap` 编译通过 → 进入下一步

### 第 2 批:P1 设置子页面(缺口最大的整页缺失)
Android 端 MineScreen 拆出的独立子页,鸿蒙 MinePage 是单页堆叠,缺:
- [2.1] **ThemeColorScreen** 自定义配色页(269行)
- [2.2] **ReminderScreen** 提醒设置页(579行)— 含每日提醒/课前提醒/时间选择
- [2.3] **ExportScreen** 导出页(325行)— JSON/ICS 格式 + 复制/分享
- [2.4] **AboutScreen** 关于页(366行)— 含更新日志/版本信息
- [2.5] **MoreSettingsScreen** 更多设置(228行)— 显示模式/可见天数/日期开关
- 接入:MinePage 各入口 → router.pushUrl / Navigation 导航
- 验证:逐页编译 + Navigation 能跳转返回

### 第 3 批:补全收尾
- [3.1] DateTimePickers.ets 62→150 行(补多模式选择器)
- [3.2] 清理根目录陈旧报告 md(AGENT_200_*.md 等,git 已记录可删)
- [3.3] 全量编译 + 装机验证(模拟器/真机)

## 每批验收标准
- 编译:`DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk ./hvigorw assembleHap` → BUILD SUCCESSFUL
- git:每完成一个文件=一个提交,可回滚
- 终验:装机后能 ① 显示课表网格含今日高亮 ② 文本导入课表 ③ 切主题/暗色即时生效 ④ 4个widget正常

## 执行顺序
0 → 1.1 → 编译 → 1.2 → 编译 → 2.1~2.5(各编译) → 3 → 终验
