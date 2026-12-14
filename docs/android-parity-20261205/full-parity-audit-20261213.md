# Sleepy HarmonyOS 全页面对齐审计 — 2026-12-13

## 基线与环境

- Android 唯一真源：`git -C /Users/lingion_k/sleepy show github/main:<path>`，SHA `2821323d292312fcbd23bc7bc92b42345a6e66dd`。
- Harmony 目标仓库：`master` @ `c31dd1f65`，全部改动保留在工作树，未提交、未推送。
- 文案权威真值：`/tmp/parity/android_faithful.json`（AAPT2 语义解码，6 语言，base 为中文 default）。
- 设备事实：这台桌面 Previewer 已连接（pages/MainPage）；按用户要求全程未做 GUI 操控，运行时像素级验收未执行。

## 一、JwImport 报告弹窗与排查全量包（本轮主域）

### 1. JwImportPage.ets（2042 行扩至约 2650 行）

- 新状态字段：`reportDialogSchool`、`reportDiagnosticsExpanded`、`dumpProgress`（@State）；`lastCaptureResult`、`lastDiagnosticSnapshot`、`diagnosticCollector`、`webViewAlive`、`statusTimer`、`dumpStepsDone`、`lastSessionId`（private）。`statusMsg` 加 `@Watch` 4 秒自动清除，对齐 Android Snackbar 语义（kt:1559-1565）。
- `finishOrReport(school)`（kt:302-311）：touchRecentJwSchool 后，unverified 学校弹报告弹窗，supported 学校 completeImport + importFinished + 1.5 秒返回。三条成功路径统一收口：performImport（kt:1066）、confirmTableUpdate（kt:362-365，加 isApplying 防重入与 finally）、finishTargetTableImport（kt:352-357）。异常文案统一 `jw_parse_failed`，删除鸿蒙自造的 `pg_import_failed_hm`。performImport 对组合作息不兼容弹 `jw_combo_schedule_skipped` toast（kt:1067-1071）。
- captureAndParse：开头构造 `FrameCaptureResult(['(top)'], html, [], OK)` 并经 collector 生成 captureSuccessfulDiagnosticSnapshot（四段 JS 与 cookies）；0 课结果改判 EMPTY_SEMESTER，成功回填 courseCount（kt:1130-1202）。
- 报告弹窗（kt:1356-1470）：glass/classic 双分支壳；confirm 槽 DialogActionButtons 三键（done / join_qq / copy）。ReportDialogContent：hint 与 TextButton 切换（min40 r20 h24v8）、导出钮（enabled 取决于 dumpProgress 为空）、进度（labelSmall + Progress）、报告正文 Scroll max220 surfaceVariant 卡 padding12 bodySmall。closeReportDialog 清弹窗后 completeImport 并返回。copyReportText 只写剪贴板。launchQqGroupJoin 不复制群号，按 mqqapi show_pslcard、show_pslg、qm.qq.com 网页三级回退（startAbility viewData），全败提示 `jw_import_report_qq_manual`。reportText 由 JwImportReport.build(school, 课程数, versionName, versionCode, fullDate) 生成。
- 错误弹窗替换旧红条（kt:1476-1556）：双分支壳 + DialogActionButtons（confirm 为 `jw_err_dismiss` 只关弹窗不退页；third 为 `jw_diag_export_btn` 触发 exportDiagnosticDump）。ErrorDialogContent：msg max320 滚动 + 进度卡（surfaceContainerHigh r12 shadow6 padding16：labelLarge 步骤、titleSmall 阶段、Progress、labelMedium 百分比）。
- exportDiagnosticDump（kt:369-548）：防重入；无抓取记录提示 `jw_diag_export_failed('无抓取记录')`。快照走单段 ZipAssembly；live 走九段管线 DomInventory → Storage → Links → NetworkSnapshot → NetworkReplay(30000) → ResourceReplay(16000) → Cookies → ZipAssembly → SaveShare，宣布再执行（enterDumpStage 先置进度）。saveAndShareDump 用 DocumentViewPicker.save + fileIo 写 ArrayBuffer + systemShare（utd 为 ZIP_ARCHIVE）；成功 `jw_diag_export_saved`，失败 `jw_diag_export_failed`。
- JwWebViewLoginScreen 调用点补五回调：onCaptureFailed、registerDiagnosticCollector、onDiagnosticResult、onWebViewReady、onWebViewDisposed。ImportSheet 调用点补 isApplying 与 onExportDiagnostics。

### 2. JwWebViewLoginScreen.ets

- JwDiagnosticCollector 接口增 exportJsNetworkText()，实现为 ring 反转 join。
- `__sleepyNetworkBridge.onNetworkRecord` 经 registerJavaScriptProxy 注入（kt:994 / 2578-2589 兼容钩子）；recordJsNetwork 空白丢弃、512KiB 截断、ring 容量 500（新记录在头）；resetDiagnosticSession 清空 ring。
- exportNetlogText / exportConsoleText 重写为 kt 格式：头三行（# Session / # Total / # Format）+ 空行 + 时间序行。netlog 行 `+ms METHOD status mime[ MAIN][ REDIRECT] url` 加请求头行（status 小于 0 记 unknown，mime 空记 -；响应头 ArkWeb 不可得，已注释说明）。console 行 `+ms LEVEL source: msg`。
- consoleLevelName 顶层函数映射 ArkWeb MessageLevel（Debug=0 / Error=1 / Info=2 / Log=3 / Warn=4）。

### 3. ImportSheet.ets

- onErrorChanged 改为清空状态，去掉 promptAction.showDialog；build() 挂 ErrorDialog @Builder 双分支壳（glass 单键 ImportGlassAction inset16；classic 84% 宽 / 28 圆角 / headline24 / TextButton min40 r20 尾对齐），scrim 点击清 errorMsg。
- 新 @Prop isApplying；diagnostics 导出钮 enabled(!loading && !isApplying)（kt:1641）。

### 4. JwCaptureDump.ets 编译修复

- `entry['cache'] = {}` 违反 arkts-no-untyped-obj-literals，改为先建 `const cache: Record<string,Object> = {}` 再赋值。此为唯一编译错误，修复后构建通过。

### 5. 资源

- `jw_combo_schedule_skipped` 插入 6 语言 string.json，值取 Android values*/strings.xml 原文。python json.dumps 重写统一了文件格式（diff 行数大但键值语义不变，转义完好）。

### 6. 契约测试

- 新增 `tools/harmony/jw-report-dump-parity.test.mjs`（RD1-RD18）：ts.transpileModule + vm 真跑 JwCaptureDump / FrameCaptureResult / MigrationZip；buildZip 产物 zipRead 回读逐文件断言（23 entries、cookie 全值脱敏、HAR、INDEX 文案、选中帧 0- 前缀）。
- 红绿验证：红树 `/tmp/parity/redcheck-jwreport`（git show HEAD 导出）1/18 绿；工作树 18/18 绿。
- jw-diag-mapper-parity 第 10 用例窗口 400 → 1400 行并补 EMPTY_SEMESTER 断言。
- kt 真源要点：DumpStage 与 percent 在 DiagDumpProgress.kt；redactCookies 对所有 cookie 值一律脱敏；REDACTED_KEYS 共 22 键。

## 二、残留项收口（residual_sweep）

### 1. AboutPage debug 解锁 — 确凿缺陷，已最小修复

- 工作树本就存在 `entry/src/main/ets/console/DebugGate.ets`（UnlockTapCounter 7 击 / 60000ms 窗口、arm 60 秒、口令 sleepy.is-my.app、3 次失败退避 8s×2^n 封顶 60s），此前「平台差异」结论失效。
- 核心缺陷：DebugUnlockDialog @Builder 全文件零调用点，7 击后弹窗永不显示。修复仅动 AboutPage.ets 四处：build() Stack 补 `this.DebugUnlockDialog()`；debugError 由 cancel 资源哨兵改为 `Resource | null = null`；弹窗容器改为遮罩/面板兄弟层 Stack（对齐 CopyNameDialog 惯例，避免面板点击冒泡 dismiss）；aboutToAppear 回填 `debugActive = DebugGate.isReleaseUnlocked`（对齐 Android DebugGate.status.collectAsState 进程态投影）。
- Android 无「剩余次数 toast」（registerTap 静默计数），故无补。debug_unlock_* 10 键 6 语言全齐。
- 平台差异如实记录：Android 弹窗打开先 ConsoleBootstrap.armForUnlock 启本地调试服务；鸿蒙只校验口令与 arm 窗口，属有意简化。

### 2. PeriodTableEditPage 校验文案 — 已对齐，零改动

- Android PeriodTableEditScreen.kt:300-302 走 validatePeriodRows().errorMessage() 写入 error state，L290-292 内联 Text 渲染，非 toast。鸿蒙 PeriodTableEditPage.ets:424-427 与 L772-775 同构。
- period_validation_* 6 键与 edit_table_validation_error 均 6 语言全齐且逐值与 Android 原文一致；edit_table_validation_error 的真实消费方是 EditTablePage.ets:256。

## 三、门禁真实输出（2026-12-13 最终态，全部实跑）

```
node check-arkts.mjs（全量）                 → EXIT 0
node tools/harmony/check-resource-keys.mjs   → PASS 162 literal keys, 6 locales
node --test tools/harmony/*.test.mjs         → # tests 582 / pass 582 / fail 0
check-route-parity   → PASS：2821323d2 路由 → 26 页 + 7 form 页覆盖 33 @Entry
check-icon-parity    → PASS：71 media / 62 SVG / 18 Android 自定义图标
check-theme-parity   → PASS：19 typography tokens + management/Today 度量
check-jw-widget-parity → PASS：目录 / 协议常量 / 9 fetch case / 桥接 envelope / 15 widget variant
audit-fetchjs-diff   → ALL 27 FETCH JS TEMPLATES IDENTICAL
git diff --check     → 0
./hvigorw assembleHap --mode module -p product=default → BUILD SUCCESSFUL in 1 min 13 s
```

最终 HAP（含 AboutPage 修复后重建）：

- 路径：`entry/build/default/outputs/default/entry-default-unsigned.hap`
- 大小：31,077,010 字节，mtime 2026-12-13 16:57
- SHA-256：`21582748c0d1397c78f6d19aff4583d30605a191a7e423bcde08d4bb9e02b68f`

## 四、平台差异清单（如实记录，均已在代码头注释或本文档说明）

1. QQ/TIM 直拉分支无安装检测 API，走三级 URI 回退。
2. dump 落盘走 DocumentViewPicker，非 Android 静默 MediaStore。
3. 4-downloads 段无实体字节（ArkWeb 下载体不可回放）。
4. netlog 无响应头与部分 status（ArkWeb 不可得）。
5. AboutPage debug 解锁不启动本地调试服务（ConsoleBootstrap 无鸿蒙等价物）。
6. 日历弹窗 mode toggle 切年网格而非手输模式；月翻页为箭头逐月，无 Pager 手势。

## 五、结论与上架状态

- 源码级逐页对齐 + 582 项契约测试 + 全部静态门禁 + HAP 构建通过。
- 运行时像素级验收未执行（Previewer 禁 GUI 操控），因此不宣称 1 到 100 级页面 1:1 已全部验收。
- 上架阻塞：build-profile.json5 无 signingConfigs，产物为 unsigned HAP。需要用户在 AGC 生成发布证书与 Profile（app_id 6917623653930997912，包名 com.lingion.sleepy）。
- 本轮未 commit、未 push；上传 GitHub 需用户新的明确批准。

## 2026-12-13 深夜续：Previewer 运行时白屏根因修复（三类 ArkTS 运行时缺陷）

### 缺陷 1：@Provide 祖先重名 → 页面子树渲染为空
- 现象：ReminderPage / WidgetSettingsPage / ScheduleDisplayPage 进页白屏。
- 日志实锤：`duplicate @Provide property settingsMaterialOptionRowInset ... @Provide override not allowed`。
- 根因：页面根 @Provide 与内嵌 SettingsCard/SettingsFlatCard/SettingsGroupedList/SettingsGroupedContent 的同名 @Provide 冲突。
- 修复：全部 32 处 @Provide 改 `@Provide({allowOverride: 'key'})`（API 11+ 官方允许覆写机制，语义=最近祖先覆写 CompositionLocal）。23 个文件。
- 门禁同步：check-jw-widget-parity / schedule-display-parity / settings-list-row-parity 断言更新为 allowOverride 形态。

### 缺陷 2：@BuilderParam 内联组件 lambda → class constructor cannot called without 'new'
- 现象：小组件页「全局外观」卡内容不渲染（两行开关消失）。
- 根因：`content: (): void => { SettingToggleRow({...}); ... }` 内联组件调用在转译后丢失 new。
- 修复：一律改 `@Builder` 方法包装。落盘 4 处：WidgetSettingsPage.AppearanceCardContent、SettingsLayout.GlassTrailing、两个 ShareSheet 的 ExportGlassLeading。
- 契约测试同步：SLR-H1/SLR-H5/PS5/SS5 改为断言 @Builder 包装形态 + 视觉契约在包装方法内。

### 缺陷 3：裸方法引用传 @BuilderParam → this 丢失 → Cannot read property length of undefined
- 现象：WidgetManagementPage 进页整页空白（SleepySubpageScaffold update func 抛错）。
- 根因：`content: this.Body` / `actions: this.TopBarActions` 裸引用转译为 paramsGenerator_ 普通函数，this 未绑定。
- 修复：WidgetManagementPage 与 WidgetEditPage 改 `(): void => { this.Body(); }` 包装。全仓扫描无其余裸引用（DialogActionButtons 的 content: 是颜色字符串 prop，非 BuilderParam）。

### 缺陷 4：formProvider.getPublishedRunningFormInfos mock 返回非数组
- 5 个消费点（WidgetManagement/WidgetSettings/Reminder/WidgetUpdater/WidgetWidePreview×2）加 `Array.isArray(raw) ? raw : []` 防御。
- ReminderPage 补 formInfo 导入；RC1/widget-settings-feedback 契约同步。

### 行为对齐：管理页「添加课程」无课表入口
- Android SleepyNavHost.kt:1168 `openAddCourseEntry(selectedTableId ?: 0L)` 无入口拦截；鸿蒙原 toast 拦截为凭空多加。
- 修复：ManagementPage.openManualAdd 无课表也进 AddTablePage(addingCourses=true, targetTableId=0)，页内 canImport=false + 提示行（ImportSheet 已有）。运行时验证：无课表点「添加课程」进入添加课程页，6 导入方式+格式列表完整渲染。

### 运行时验收（Previewer CLI，pipe+WS 协议，无 GUI 操控）
- 双主题（Material Design + 液态玻璃）复测提醒/小组件/课表设置三页全部非空，日志 0 条 duplicate @Provide / class constructor / update func 错误。
- 巡页 26 张组件树+截图（/tmp/emu/evidence/tour2/）：首页空态/今日/课表空态/课表管理/我的 8 子页/添加课表/添加课程/所有课表/所有作息表/导出空态/小组件管理空态/小组件画廊 5 族+今日多尺寸展开/外观全项。
- 空态对照 Android 真源：AllTablesScreen/PeriodTablesScreen 无 isEmpty 分支（空列表+新建钮）、ExportScreen:173 export_no_table、WidgetManagementScreen:78 empty_v2+画廊钮——鸿蒙一致。
- 提醒页 masterEnabled=false 隐藏子卡 = Android ReminderScreen:638/1192 if(masterEnabled) 一致。

### 最终门禁（全部真实运行）
```
node check-arkts.mjs                              → EXIT 0
node tools/harmony/check-resource-keys.mjs        → PASS 162 keys, 6 locales
node --test tools/harmony/*.test.mjs              → 582/582 pass 0 fail
node tools/harmony/check-route-parity.mjs         → PASS 27 routes → 26 pages + 7 form pages
node tools/harmony/check-theme-parity.mjs         → PASS 19 typography tokens
node tools/harmony/check-jw-widget-parity.mjs     → PASS
node tools/harmony/audit-fetchjs-diff.mjs         → ALL 27 JS IDENTICAL
git diff --check                                  → OK
./hvigorw assembleHap                             → BUILD SUCCESSFUL 1min 2s
HAP: entry-default-unsigned.hap 31,085,037 B  mtime 2026-12-13 22:41
SHA-256: 28ca991b24bfe04499fb0af5068f66460dc1abdcdf7d5c7b34f8cb4d8e654187
```

### 上架阻塞（如实）
- build-profile.json5 无 signingConfigs，只能出 unsigned HAP；发布证书+Profile 需用户在 AGC 生成（app_id 6917623653930997912 / com.lingion.sleepy）。
- 运行时验收覆盖空态+设置域+小组件域双主题；有课表数据态的逐屏像素验收未做（Previewer mock 数据库无法导入真实课表）。

## 2026-12-14 收尾：getStringSync resId 迁移全量完成 + 全门禁绿

### 根因与修法
- Previewer 实测证明 `$r('app.string.X', args)` 内嵌参数不格式化（显示原始 %1$d），`getStringSync(Resource, args)` 重载吞参。唯一可靠路径是 `getStringSync($r('app.string.X').id, args)`。
- 本轮把剩余 61 处带参调用（59 处 $r 内嵌参数 + 2 处 MaterialTimePickerDialog Resource 重载）全部迁移到 resId 形态；用括号配对感知脚本整体搬移参数，杜绝此前盲 regex 丢括号问题。
- 修复迁移遗留的 12 处括号错配（CalendarImportDialog×3、FloatDragLayer×2、AllTablesPage×3、EditTablePage×4、PeriodTableEditPage×1、JwImportPage×3、SmartPeriodEditor×1、ExportPage×1）。
- ExportPage.xiaoaiErrorMessage 返回类型 Resource → ResourceStr，toastResource 对 string 直显、Resource 走 getStringSync。

### 新工具（可复用）
- /tmp/emu/etssyn2.js：用 ets-loader 自带 patched TypeScript（4.9.5）+ ScriptKind.ETS + ets-loader tsconfig compilerOptions 做全量 .ets 语法解析，346 文件 0 错误。这是唯一能离线精确复现 PreviewArkTS 解析器的方法；裸 tsc/手写平衡扫描均被 struct/regex 噪音淹没。

### 门禁（全部真实运行）
- node check-arkts.mjs → EXIT 0
- check-resource-keys → PASS 162 keys × 6 locales
- node --test tools/harmony/*.test.mjs → 582/582 pass 0 fail（5 个断言旧 $r 参数形态的契约测试同步改为 .id 形态）
- check-route-parity / check-theme-parity / check-jw-widget-parity / audit-fetchjs-diff → 全 PASS（基线 Android 2821323d2）
- git diff --check → 0
- PreviewBuild → BUILD SUCCESSFUL 1min43s
- assembleHap → BUILD SUCCESSFUL 1min31s；HAP 31,099,823 B，SHA-256 2e1642e5fead6d71b43bbd15b9c7a65d675e0f2bfd76f4bd4c5e39a5b61e471f（Dec 14 00:52）

### 运行时验收（Previewer pipe 协议，无 GUI 操控）
- 编辑课表页：「12 节课 · 点击展开/收起」「第1节」节次标签、TimeSlotEditor 开始/结束标签全部正确格式化。
- 选择学校页：「目录 2881 · 已支持 357 · 待验证 2524」三参格式化正确。
- 今日页：「12月14日」「第 1 周」正确。
- 关于页：「版本 1.1.0（构建 10100）」%s+%d 混排、「群号 1063407652 · …」正确。
- 课表空态/作息表管理/导出页/管理页四入口均正常渲染；Previewer 日志 0 个 "has error in update func"。
- 证据：/tmp/emu/evidence/fix25-*.json + .jpg（edittable-new/blank/slots、jw-schoolselect、today、periodtables、export、about）。

### 仍未验收/上架阻塞（如实）
- 有课表数据态的像素级验收未做（Previewer mock DB 无真实课程数据）。
- 发布签名仍缺：build-profile.json5 无 signingConfigs，需 AGC 生成发布证书 + Profile（app_id 6917623653930997912 / com.lingion.sleepy）。
