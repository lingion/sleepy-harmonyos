# Sleepy HarmonyOS ↔ Android 全量对齐审计 — 2026-12-12

基线：Android `github/main` = `b356e2349`（Sleepy v1.1.0，含 #510 小组件外观、#533 末列菜单竖排/预览置顶、#534 发版）。
收口时远端又前进一提交 `d9386b204`（#537，仅改 ACKNOWLEDGEMENTS.md / legacy-credits.json / release-notes / 生成脚本，零 app 源码改动）；
应用内开源致谢入口是官网 `https://sleepy.is-my.app/licenses/`（AboutPage.ets:750 与 Android AboutScreen.kt:668 同 URL），鸿蒙无需随动。
全部门禁已对 `d9386b204` 重跑通过（路由/主题/图标/教务 JS/15 卡片变体）。
此前审计基线 `61375a64a` 已过时；本轮把 v1.1.0 全部增量（31 个主源文件 + 6 语言 14 新键 + liquid-glass 运行时 1 文件）逐项移植并锁契约。

## 一、本轮修复

### 1. HAP 编译错误清零（上轮遗留 3 ERROR）
- `CalendarImportDialog.ets:585`：删除 `ControlSize.LARGE`（SDK 枚举只有 SMALL/NORMAL，几何由既有 padding+minHeight 56 表达）。
- `ImportSheet.ets:1327`：`DatePickerField` 的 `value: $confirmedStartDate` 改为 `value + onValueChange` 回调（目标参数是 @Prop，禁 $ 引用）。
- 修复后 `hvigorw assembleHap` BUILD SUCCESSFUL。

### 2. 小组件外观体系（Android #510，19 条对齐点）
- 新建 `widgets/TodayWidgetAppearance.ets`（数据类 + Core 纯函数 + Store，键名与 Android SharedPreferences 一致：`widget_today_appearance` 域、`course_marker_$id`、`remaining_capsule_$id`、`bg_color_$id`、`custom_bg_colors`）。
- 新建 `widgets/WidgetAppearancePreview.ets`（loadToday/loadTwoDay/loadOtherPreview + 样例课）。
- `WidgetEditPage.ets` 517→1214 行：外观分区（透明度滑条幽灵基线、背景底色预设五色 + 自定义色板 12 上限、课程小色标/剩余课程胶囊双开关、恢复默认、取色器）；分区顺序不变量 WideGrid→Appearance→Schedule→Alias→Compact→Scroll（预览置顶，Android WidgetEditScreen.kt:35-44）。
- 三 setter 语义照抄 WidgetEditViewModel.kt:108-146（addCustomColor opacity==0→85；remove 当前色→null 落库）。
- 渲染层：resolveTodayScheme 自定义底色 blend（深 0.92/0.72/0.88/0.16、浅 0.86/0.62/0.78/0.10）、drawCourse marker 3vp 色标条、Today/TwoDay 冲突栏竖分隔线、WeekList 胶囊恒 153/255 不走 marker、WeekGrid 课程块恒 200/120、bottomBarWideFits v110 签名、TwoDay showCapsule=false 收 footer、TodayDateNavStore hasNavigation(today)、onRemoveForm 清外观 Store。
- WideGrid 预览 observe 增订 appearance 域 + frames 非空才替换。
- 14 新键 ×6 语言（值 = AAPT2 解码真值，`/tmp/parity/v110-strings-delta.json`）。

### 3. 末列课程长按菜单竖排（Android #533）
- `FloatDragGeometry.ets`：`floatMenuStackedEdge`（课程所在列 = 可见列排序末列）、`FLOAT_POPUP_OFFSET=36`、`floatStackedPopupFrame`（骨架高 = 卡高 + 2×36）。
- `FloatDragLayer.ets`：竖排双胶囊（调整挂顶/删除挂底）、popupRow/Edit/Delete 三槽命中登记（并集包围盒会误判竖排间隔，逐槽 any 命中）、横排 visibility 切换。

### 4. GlassSlider 手势逻辑（Android GlassGestureOwnership/GlassSlider/GlassControlMotion v110 增量）
- 新建 `utils/SliderGestureOwnership.ets`：tickOf/downValue/24dp 把手判定/亚步累积/DragMapping/pointerEchoTolerance/motionSyncDecision（ignore/preserve/accept 三态，分支顺序与 Kotlin 一致）。
- 平台差异：Glasmio 光学运行时与 selectionClick 触觉鸿蒙无等价物，不移植。

### 5. 更新镜像回退 changelog（Android UpdateInfo.kt v110 核心 9 行）
- `utils/UpdateNotifier.ets` 新增 `parseMirrorPage`/`htmlToMarkdown`（含 li 内 `<p>` 解包、decodeEntities 七项同序、`\n{3,}` 收敛）/`mirrorPageForceFlag`。
- `AboutPage.fetchFromMirrorPage` 改为从页面 markdown-body 提取 changelog（空回退 EMBEDDED_CHANGELOG），forceUpdate 由页面 FORCE_FLAG 判定（对齐 UpdateManager.kt:67）。

### 6. ColorPickerDialog titleRes 参数化
- 鸿蒙两处消费点均用默认 course_color 与 Android 一致；widget 自定义标题走新键 `widget_background_color_custom`。

### 7. 滑杆消费端收口（主代理波）
- `IntRangeSlider` 从 AddCoursePage 页内私有实现提升为共享导出组件 `components/IntRangeSlider.ets`（Android ui/component/IntRangeSlider.kt 本就是公共组件）。
- `OccurrenceEditorSheet.NodeRowInner` 标准域从单头 Slider 改为双头 IntRangeSlider + 幽灵基线（initialStart/initialEnd = 打开弹层原始区间，Android OccurrenceEditor.kt:192-205）。
- IntRangeSlider 补 hasTwoStops 闸：max < min+1 时退化静态读数不画轨道（IntRangeSlider.kt:70）。
- `ScheduleDisplayPage` 缩放系 6 个 move/commit 补截断量化 `Math.trunc(v*20)/20`（Android ScheduleDisplayScreen.kt:73/85/97 非玻璃路径 `(it*20).toInt()/20f`，此前鸿蒙无量化）；dp 档 roundToInt 保持。
- 新契约 `tools/harmony/slider-parity-v110.test.mjs`（4 用例）：HEAD 红 0/4，工作树绿 4/4。

## 二、门禁（全部真实执行，2026-12-12 17:27）

```
node check-arkts.mjs                       → EXIT 0（337 个 .ets）
node tools/harmony/check-resource-keys.mjs → PASS 157 keys ×6 locales
node tools/harmony/check-route-parity.mjs  → PASS 27 routes → 26 pages + 7 form pages = 33 @Entry
node tools/harmony/check-theme-parity.mjs  → PASS 19 typography tokens
node tools/harmony/check-icon-parity.mjs   → PASS 71 media / 62 SVG
node tools/harmony/check-jw-widget-parity.mjs → PASS（15 widget variants）
node tools/harmony/audit-fetchjs-diff.mjs  → ALL 27 FETCH JS TEMPLATES IDENTICAL
node --test tools/harmony/*.test.mjs       → # tests 164 / pass 164 / fail 0
git diff --check                           → EXIT 0
./hvigorw assembleHap --mode module -p product=default --no-daemon
                                           → BUILD SUCCESSFUL in 1 min 17 s 892 ms
```

6 语言文案对 AAPT2 真值（android_faithful.json，已更新到 b356e2349）复扫：同键值差异 0；代码引用键缺失 0。

HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`
28,799,854 B · mtime 2026-12-12 17:49 ·
SHA-256 `5c37ab291eb472d6d85d8271a57e0c682352a39cfab12e0425d71f44768cdef4`

## 三、新增契约测试（红绿验证）

| 测试 | 用例 | 红（HEAD 旧树） | 绿（工作树） |
|---|---|---|---|
| float-menu-v110-parity.test.mjs | 16 | 0/16 pass | 16/16 pass |
| widget-appearance-v110-parity.test.mjs | 29 | 1/29 pass（唯一 pass 为自检哨） | 29/29 pass |
| slider-parity-v110.test.mjs | 4 | 0/4 pass | 4/4 pass |

## 四、诚实边界

- 源码级对齐 + 契约测试 + HAP 构建通过；运行时像素级/逐屏交互验收未做（Previewer 禁 GUI 操控）。
- 不宣称「1 到 100 级页面 1:1 已全部验收」。
- 上架阻塞：`build-profile.json5` 无 signingConfigs，仅能出 unsigned HAP；发布证书 + 含 bundle-info 的 Profile 需在 AGC 生成（app_id 6917623653930997912 / com.lingion.sleepy）。
- 平台差异（非降级）：Glasmio 光学、BigText 通知、fontScale 档位、testTag、位图渲染器（鸿蒙以卡片组件 + LocalStorage 注入替代）、Today/TwoDay compact 字号按窗内冲突行全局判定（Android 逐行传值）。
- 工作树 109 项未提交改动全部保留，未 reset/stash/commit/push。

## 五、续轮收口（2026-12-12 20:15，Holiday 重写 + 三域代理合流 + 取色器三调用点统一）

### 1. HolidaySettingsPage 全面重写（1486→约1160行，1:1 HolidaySettingsScreen.kt）
- 删除 Android 本页不存在的整块：灰显设置区（属 ScheduleDisplayGroups，鸿蒙对位 ScheduleDisplayPage.HolidayContent 已存在）、提醒五开关（属 ReminderScreen）、pg_rules_note 尾注、外置 makeup SectionHeader、静态表兜底、'empty' 状态分支、死 Builder/readPrefs。
- 6 个死键从 6 语言删除：pg_holiday_display_section/pg_grey_note/pg_rules_note/pg_preview_title/pg_preview_no_table/pg_preview_no_courses_week。
- 几何逐行对齐：年份卡 headingStyle+h16、数据源卡刷新 48dp Stack 恒占位、调休说明卡 SingleChoiceDropdown Material 形态（min56/titleMedium16/secondaryContainer/r28/h24v16）、映射卡 AccordionHeader h16v8 min48+chevron48、TransferRow ArrowForward18+Blank10+Medium 下拉、未映射='—'、日期管理行编辑钮 48 盒、孤儿卡/已删除区块/GroupHeaderCard 全 token、cardRadius() 液态玻璃 26 分支、弹窗标题 24/32+M3 默认按钮（min40/r20/h24v8）、afterRangeChange 只 scheduleAll、pickDate 1900-2100。
- ArkUI Button 无 .lineHeight，3 处已删（Text 才有）。
- 新契约 holiday-settings-parity.test.mjs 16 用例：红树 1/16，工作树 16/16。

### 2. 三域子代理合流（deep_pages_a/b/c，全部 FINAL_ANSWER）
- a（Export/Backup/CourseList）23 用例红6→绿23；缺键 export_share_chooser 主代理落库 6 语言。
- b（PeriodTables/PeriodTableEdit/CustomThemeEditor/CopyNameDialog）26 用例红2→绿26。
- c（Reminder/DailyAgenda）22 用例红2→绿22；6 缺键主代理落库 6 语言。

### 3. 取色器公共组件三调用点统一（ColorPickerDialog.kt:58-152 + M3 rc01 字节码实证）
- javap AlertDialogKt/AlertDialogDefaults 实证：标题=headlineSmall(24/32)（非 titleLarge22）、TitlePadding=bottom16、DialogPadding=24 四边、TextPadding=水平24（非 precision-pointer）、containerColor=surfaceContainerHigh、shape=28。
- AddCoursePage.ColorPickerDialog：旧壳 surface/92%/r28/20边距/66scrim/标题22 → surfaceContainerHigh/84%/extraLarge/壳padding24/99scrim/headlineSmall token/标题底16/Column space12/预览行 labelLarge token+垂直居中/去逐件 margin；SVPanel 补 clip(true)+SleepyShapes.large。
- CustomThemeEditorPage.ColorPickerDialog：标题 22→headlineSmall token，边距改壳 padding24+标题底16（其余 b 代理已对齐）。
- WidgetEditPage.AppearanceColorPickerDialog：同 AddCourse 全套修正 + AppearanceHueSlider 去 margin top12 + SV clip(true)；import 补 SleepyShapes/SleepyTypography。
- 契约：deep-pages-b CT6 更新 + 新增 AC-CP1/AC-CP2/WE-CP1/WE-CP2（红树 4/4 红，工作树绿）；float-menu-v110 标题锚点随 token 化更新。

### 4. 门禁（全部真实执行，2026-12-12 20:15）

```
node check-arkts.mjs                       → EXIT 0
node tools/harmony/check-resource-keys.mjs → PASS 161 keys ×6 locales
node --test tools/harmony/*.test.mjs       → # tests 263 / pass 263 / fail 0
check-route-parity / check-icon-parity / check-theme-parity
check-jw-widget-parity / audit-fetchjs-diff → 全部 EXIT 0
git diff --check                           → EXIT 0
./hvigorw assembleHap --mode module -p product=default
                                           → BUILD SUCCESSFUL in 11 s 805 ms
                                             （CompileArkTS 真实重编 10.8s，非 UP-TO-DATE）
```

HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`
28,962,650 B · mtime 2026-12-12 20:15:21 ·
SHA-256 `3fc0f1205780cb2b49a77a3556c51a377bf10c49efeb0a412e7e86c374b255e0`

### 5. 诚实边界（不变）
- 源码级对齐 + 263 契约测试 + HAP 构建通过；运行时像素级/逐屏交互验收未做（禁 GUI 操控）。
- 不宣称「1 到 100 级页面 1:1 已全部验收」。
- 上架阻塞：无 signingConfigs，仅 unsigned HAP；发布证书 + 含 bundle-info 的 Profile 需在 AGC 生成。
- 工作树 120 项未提交改动全部保留，未 reset/stash/commit/push。

## 第六节 · 续轮收口（2026-12-12 21:52）AddCoursePage 时段编辑器全量对齐

真源：`/tmp/parity/android-main`（符号链接 → android-v110-reference @ b356e2349），
逐行对照 `AddCourseScreen.kt:1407-2442`。

### 1. MeetingBlockEditor 展开区（kt:1508-1653）
- 展开区包成显式 `Column({space:12})`，删除旧平铺 `margin top10` 的间距猜测。
- 节次滑杆 / 周次滑杆补 `Modifier.padding(top=4)` 等价 `.margin({top:4})`（kt:1547/1583）。
- SegmentedSwitcher 补 `containerHighest: true`（kt:1604 containerColor=surfaceContainerHighest）+ `.width('100%')`，删外置 margin。
- 卡圆角改 `meetingCardRadius()`：LiquidGlass 26 / 其余 SleepyShapes.large（kt:1462）。
- 页面补 `@StorageProp dockTheme` 与 DockThemeSelector import。

### 2. IrregularOptionsSection（kt:1774-1940）
- 非常规时间 Row 补 `.alignItems(VerticalAlign.Center)`。
- 卡圆角 LiquidGlass 12 / 其余 medium（kt:1776）。
- 时长 NumberField 已由 SleepyFilledTextField numeric 承接（前轮）。

### 3. SwitchRow（kt:1407-1438）
- 文本列改 `Column({space:2})` + token bodyMedium14/labelSmall11 + `.padding({right:12})`；
  Row 补 Blank() SpaceBetween 语义 + 垂直居中；删外置 `.margin({top:12})`（间距归父 Column space12）。

### 4. MultiDayPicker / MultiWeekPicker（kt:2357-2442）
- 色块字体全部 token 化：格 labelLarge14 Medium（旧周格 12sp 错误）；周摘要 labelMedium12 token。
- 色块圆角 LiquidGlass 12 / 其余 medium（旧硬编码 12 恰同值，但语义补齐）。
- 周行改 `Row({space:6})`，删逐格 margin right；尾行空格改 repeat Spacer(weight1)（spacerSlots），
  与 Compose `repeat(7-row.size){Spacer(weight1f)}` 的间距结构逐一同构。
- 删两个选择器的外置 `.margin({top:10})` 与周摘要 margin bottom8（改 Column space8）。

### 5. 契约测试（红绿复验）
- `add-course-parity.test.mjs` 追加 AC12-AC16（时段卡头/展开区/非常规栏/SwitchRow/双选择器）。
- 红树 `/tmp/parity/redcheck-ac`（git show HEAD 导出）：16/16 全红。
- 工作树：16/16 全绿。

### 6. 门禁（全部真实执行，2026-12-12 21:52）

```
node check-arkts.mjs（全量）               → EXIT 0
node tools/harmony/check-resource-keys.mjs → PASS 161 keys ×6 locales
node --test tools/harmony/*.test.mjs       → # tests 279 / pass 279 / fail 0
check-route-parity / check-icon-parity / check-theme-parity
check-jw-widget-parity / audit-fetchjs-diff → 全部 EXIT 0
git diff --check                           → EXIT 0
./hvigorw assembleHap --mode module -p product=default
                                           → BUILD SUCCESSFUL in 8 s 998 ms
                                             （CompileArkTS 真实重编 8.2s，ERROR 0）
```

HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`
29,037,129 B · mtime 2026-12-12 21:52 ·
SHA-256 `53a261cf2589dbc98cd0f35c8afebfd7089588b22647363e37104d87f54ac90e`

### 7. 诚实边界（不变）
- 源码级对齐 + 279 契约测试 + HAP 构建通过；运行时像素级/逐屏交互验收未做（禁 GUI 操控）。
- 上架阻塞依旧：无 signingConfigs，仅 unsigned HAP；发布证书 + Profile 需 AGC 生成。
- 未 reset/stash/commit/push，工作树全部保留。

---

## 第九节（2026-12-13 续）：弹层三件套 / 详情置顶同帧通道 / 展示层水合 / 时钟漂移修复

Android 真源：`/tmp/parity/android-main` @ `b356e2349`（v1.1.0）。四路并行（occurrence_sheet_fix / share_sheet_nodestr_fix / display_hydration_fix / 主代理详情域），全部红绿验证。

### 1. OccurrenceEditorSheet（子代理 occurrence_sheet_fix）
- 壳对齐 M3 ModalBottomSheet：scrim 0.32（#52000000）/ surfaceContainerLow / 顶角 28 / DragHandle 32×4@0.4 v22。
- 内容 padding 16 + Column space 12，逐项 margin 清零（kt spacedBy(12)）。
- 五字段（node/step/start/end/room）换共享 SleepyFilledTextField（浮动标签 min56 medium12，fieldEnabled=!busy）。
- DateRow r16 + labelMedium12 + bodyLarge 值 + space12；Checkbox 文本 bodyLarge16。
- 菜单/保存按钮双分支（dockTheme）：liquid_glass→DialogActionButtons；classic→tonal 全宽（adjust=secondaryContainer / delete=errorContainer / save=primary），min40+large16+h24v8+labelLarge14 Medium（GlasmioChromeBridge.kt:458-499 Material 分支）。
- 删除/冲突确认改 M3 AlertDialog：padding24 / headlineSmall24-32 / bodyMedium 正文 max300 滚动 / DialogActionButtons（dismiss=conflict_detail_go_back，destructive）。
- conflictLines 去 slice(0,6)（kt joinToString 不截断）；cmp_date_out_of_semester→occurrence_invalid_date 两处。
- 契约：occurrence-sheet-parity.test.mjs 12 用例，红树 12 红→工作树 12 绿。

### 2. ShareScheduleSheet + nodeString 默认键 + EdgePeek（子代理 share_sheet_nodestr_fix）
- 壳三件套同上；修复点击层序 bug（原全屏透明关闭层盖住条目，重构 scrim 先渲染 + 内容 Block）。
- 标题 titleMedium16 SemiBold(600)；ExportItem 图标 24 / headingStyle(14/20/600) / bodySmall / descriptionGap4（ExportScreen.kt:583-629 同口径）。
- ScheduleData.nodeString() 默认键 course_node_format（第%1$s节，参数 "start-end" 字符串）；shortNodeString() 默认键 course_period_range（%1$d-%2$d节）——与 CourseEntity.kt:152-171 逐字对齐，8 个无参调用点（详情/今日/单次课/小组件）全部自动切换。显式传参路径保留（全仓 0 消费点）。
- EdgePeek 注释更新为已接线事实（FloatDragLayer:35-37/813-831）；周标签 Medium→600（kt:119 SemiBold）。
- 契约：share-sheet-parity.test.mjs 12 用例，红树 11 红→工作树 12 绿。

### 3. CourseDetailSheet + 置顶同帧通道（主代理）
- conflictCluster：sameDay 先逐课 normalizeNode(timeJson) 再 findClusters（kt:96-99，ownTime 占位节点不制造假簇）。
- DefaultTopPicker 行：min48 + padding(v8) + space8 + 整行 onClick；Radio radioStyle（selected primary / unselected onSurfaceVariant）+ HitTestMode.None（kt onClick=null）。
- 编辑按钮 height(48)→constraintSize minHeight48，删多余 margin top4（kt heightIn min）。
- 同帧换层通道：AppPrefs.setConflictDefaultTop 写入即广播 STORAGE_KEY_CONFLICT_TOP_VERSION；putConflictDefaultTop 额外广播 TOP_LAST 簇键。CourseTableView @StorageProp+@Watch onConflictTopBroadcast：清同簇 rotationSteps（kt rotationSteps - clusterKey）+ 置顶缓存失效 + rotationVersion++。conflictClustersFor 读版本号强制重算。等价 Android ScheduleScreen:565-572 onDefaultTopChanged 三步。
- SchedulePage.detailCourses：JSON 深拷贝→copyCourse（JSON 丢原型，normalizeNode 会崩；kt data class copy 方法齐全）。
- 契约：course-detail-sheet-parity.test.mjs 10 用例，红树 8 红→工作树 10 绿。

### 4. 展示层水合 + 显示净化（子代理 display_hydration_fix）
- TimeTableUtils.sanitizeTimeJsonForDisplay：1:1 翻译 kt:766-781（只 trim 合法钟点首尾空白，非法原样，坏 JSON 回落，64 条缓存）。
- SchedulePage：@State effectiveTable + refreshEffectiveTable（repo.effectivePeriodTable → 三字段替换，竞态守卫）；displayTable / renderTimeJson getter；详情/单次课/网格/归一化/周显示/拖课落库全部切水合口径；分享保持原始表（kt 同口径）。
- TodayPage：按展示日期水合（effectiveTimeJson(ymd)，最近有课日跳转后重解析）+ sanitize；hydratedTimeJson 供诊断读未净化值。
- 契约：display-hydration-parity.test.mjs 9 用例（含 vm 真跑 sanitize 函数），红树 9 红→工作树 9 绿。

### 5. 时钟漂移修复（主代理）
- widget-reminder-domain-parity "buildSlots via coursesForDate" 昨天绿今天红：buildSlots 内 windowDates(new Date()) 与测试注入 nowMs 双时钟。修复：窗口锚 = new Date(nowMs)（与调用方时钟同源），today 参数仅供测试注入，生产路径不传。13/13 绿。

### 6. 门禁（2026-12-13 00:29 真实运行）
```
node check-arkts.mjs                       → EXIT 0
node tools/harmony/check-resource-keys.mjs → PASS 161 keys ×6 locales
node --test tools/harmony/*.test.mjs       → # tests 327 / pass 327 / fail 0
check-route-parity   → PASS 27 routes → 26 pages（33 @Entry）
check-icon-parity    → PASS 71 media / 62 SVG / 18 custom icons
check-theme-parity   → PASS 19 typography tokens
check-jw-widget-parity → PASS（目录/协议/9 fetch/15 widget variants）
audit-fetchjs-diff   → ALL 27 FETCH JS TEMPLATES IDENTICAL
git diff --check     → EXIT 0
./hvigorw assembleHap --mode module -p product=default
                     → BUILD SUCCESSFUL in 46 s 975 ms（CompileArkTS 45.9s，ERROR 0）
```

HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`
29,110,857 B · mtime 2026-12-13 00:29 ·
SHA-256 `c2d85ae8180b7d6c3f84b8519aa35db595f3d0f3036e8a78130136bbb1f6e393`

### 7. 诚实边界（不变）
- 源码级对齐 + 327 契约测试 + HAP 构建通过；运行时像素级/逐屏交互验收未做（禁 GUI 操控）。
- 上架阻塞依旧：无 signingConfigs，仅 unsigned HAP；发布证书 + Profile 需 AGC 生成（app_id 6917623653930997912 / com.lingion.sleepy）。
- 未 reset/stash/commit/push，工作树全部保留。

## 十一、续轮收口（2026-12-13 01:35，选课接线 + Android main 前进 5 提交对齐）

### 0. 基线前进
Android `github/main` 已从 b356e2349（v1.1.0 tag）前进到 `2821323d2`（+5 提交：d9386b204/bbe1725b6/a6f39071d 致谢文档、fe93a0060 设置细节、2821323d2 开关手势）。全部比对与门禁真源已切到 2821323d2。

### 1. 冲突选课接线（主代理，CourseTableView.ets）
- `openPickerFor` 存 `pickerClusterKey`；挂载 `ConflictCoursePickerSheet` 补传 `topOverrideId: pickerTopOverride()` + `rotationStep: pickerRotationStep()`（kt ConflictCard:486-495 基准序/轮换序组件内推导）。
- 新增 `handlePickerFromBadge(target)`：N≥3「换来看」会话轮换，`target<=0` 清轮换回基准，否则 `rotationSteps.set(key,target)`，`rotationVersion++`；不落盘（kt CourseTableView:1207-1209 → ScheduleScreen:452-455）。两节簇回落 `handlePickerPick` 仍持久化。
- 契约 course-detail-sheet-parity 新增 CD11-CD13：红树 11 红 → 工作树 13/13 绿。

### 2. Android fe93a0060 三处设置细节（settings_detail_536 代理）
- WidgetSettingsPage：settings_widget_separator 行补 `showTopSeparator: false`（kt:175）。ReminderPage 该项 HEAD 已对齐，锁定防回归。
- BackupPage RemoteBackupDialog：`remoteBackupDialogRadius()` = liquid_glass 26 / 其余 extraLarge28（kt webDavDialogShape:422-424）。
- 契约 settings-detail-parity-536.test.mjs 14 用例：红树 3 红（S2/S4/S5 真缺口）→ 工作树 14 绿。

### 3. Android fe93a0060 Dock 加厚（主代理，PillNavigationBar.ets）
- `NavDockSpec.capsuleHeight` 64→70；thumb 56×52@y6 → 56×56@y7、r28（kt:108/437-450）。
- home-tab-parity 新增 dock70 断言；HEAD 红树含 64/52/y6 实证可红。
- FlClashDockPhysics.BAR_HEIGHT 62→70 属 Glasmio LiquidGlassNavigationBar 分支，鸿蒙无该运行时（既有平台差异记录），不移植。

### 4. Android 2821323d2 开关手势（glass_switch_gesture_parity 代理）
- 鸿蒙全部开关为 ArkUI 原生 Toggle(Switch)（11 用点，无手势劫持），原生行为即 #535 要回归的经典语义（纵向让位滚动/轻点翻转）。平台原生等价，无漏实现。
- 契约 glass-switch-gesture-parity.test.mjs 11 用例锁 Android 新契约 + 鸿蒙现状；旧 kt 红树 5 红验证断言可红。

### 5. 更新日志与资源（主代理）
- EMBEDDED_CHANGELOG 重建为 github/main docs/release-notes-v1.1.0.md 原文 80 行（含 d9386b204 PE884818 致谢修订）；UC9 真源改 `git show github/main:`。11/11 绿。
- 死键清理：cmp_picker_layer_hint / cmp_conflict_sheet_sub / cmp_downloading_pct（Android 无此键、ets 无消费点）6 语言删除；select_time（Android values*:769 有）6 语言回填原文，原生 TimePickerDialog 无 title 字段属平台差异，键入库保对称。

### 6. 门禁（2026-12-13 01:34 真实运行）
```
node check-arkts.mjs                       → EXIT 0
node tools/harmony/check-resource-keys.mjs → PASS 161 keys ×6 locales
node tools/harmony/check-key-closure.mjs   → PASS 711 literals（Android 2821323d2 键域）
node --test tools/harmony/*.test.mjs       → # tests 411 / pass 411 / fail 0
check-route-parity   → PASS 27 routes → 26 pages（33 @Entry）
check-theme-parity   → PASS 19 typography tokens
check-icon-parity    → PASS 71 media / 62 SVG / 18 custom icons
check-jw-widget-parity → PASS（Android 2821323d2）
audit-fetchjs-diff   → ALL 27 FETCH JS TEMPLATES IDENTICAL（Android 2821323d2）
git diff --check     → EXIT 0
./hvigorw assembleHap --mode module -p product=default
                     → BUILD SUCCESSFUL in 17 s 239 ms（CompileArkTS 15.4s，ERROR 0）
```

HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`
29,155,926 B · mtime 2026-12-13 01:34 ·
SHA-256 `61945886a4fee07f79d4518306f803ee7461d963b5aa19edb1f9ea047bb1d163`

### 7. 诚实边界（不变）
- 源码级对齐 + 411 契约测试 + HAP 构建通过；运行时像素级/逐屏交互验收未做（禁 GUI 操控）。
- 上架阻塞依旧：无 signingConfigs，仅 unsigned HAP；发布证书 + Profile 需 AGC 生成（app_id 6917623653930997912 / com.lingion.sleepy）。
- 未 reset/stash/commit/push，工作树全部保留。

## 十二、续轮收口（2026-12-13 01:49，冲突域长按通道全接线）

### 1. chooseOccurrence 语义修正（ConflictCards.ets）
- 旧实现 Mark/flap/徽标长按直接回调顶课（longPressOfId/badgeLongPress），与 kt 不符。kt:522-524 chooseOccurrence = pickingOccurrence=true 弹选课层；kt:830/847/872/939/984 五处命中区长按全部走它。
- 新出口 `onChooseOccurrence?: () => void`（仅 onCourseLongClick 接线时生效，kt null 时整个通道不存在）+ `chooseOccurrencePress()` 统一手势；真卡长按仍走 onCourseLongClick(course)（kt:700/747/772）。删 courseOfId/longPressOfId/badgeLongPress 死代码。
- C8 契约重写为双出口断言，17/17 绿。

### 2. 宿主接线（CourseTableView.ets + SchedulePage.ets）
- CardsGridView 新增 `onCourseLongClick` 入口；`pickerOccurrenceMode` 状态 + `openOccurrencePickerFor`；handlePickerPick/handlePickerFromBadge 均先走 occurrence 分支（kt:1003-1006 优先于 N≥3 轮换分流），点选反查层代表成员课实体交长按通道，不置顶不轮换。
- ConflictClusterCard 挂载补 onCourseLongClick/onChooseOccurrence；SchedulePage Cards 与 Full 两视图各接 `openFloatOccurrence(course, week, false, false)`（kt:413/438 occurrenceEditDirect=false，库中原行 resolve）。
- FullWeekView 补 onCourseLongClick：LessonRow（kt:2493 noRippleCombinedClickable）与 mini-list 课名（kt:2131，同时补上 Android 有而鸿蒙缺的 onClick）都挂 500ms LongPressGesture。
- 契约 CD14-CD16：红树 14 红 → 工作树 16/16 绿。

### 3. 门禁（2026-12-13 01:49 真实运行）
```
node check-arkts.mjs                       → EXIT 0
check-resource-keys / check-key-closure    → PASS（161 keys / 711 literals）
node --test tools/harmony/*.test.mjs       → # tests 414 / pass 414 / fail 0
git diff --check                           → EXIT 0
./hvigorw assembleHap                      → BUILD SUCCESSFUL in 10 s 201 ms（ERROR 0）
```
HAP：29,170,470 B · mtime 2026-12-13 01:49 ·
SHA-256 `7a3a14a51bee20e6a96bfbce2f728aa5a9c4cf4d6a32527ba67df38285d1c0c8`

### 4. 诚实边界（不变）
源码级 + 414 契约 + HAP 构建通过；运行时逐屏验收未做（禁 GUI 操控）；上架缺 AGC 发布签名；未 commit/push。

### 5. floatAware 浮起通道（第十二节追加，01:54）
- kt:1212 簇真卡长按 floatAware → liftCourse 浮起拖拽（非直接开编辑器）。鸿蒙补 `onCourseLift` 出口（CardsGridView）→ SchedulePage `clusterLift`（仅当前页）→ FloatDragLayer `onLiftChannelReady` 注册 + `liftExternal(course)` 按课实体几何浮起（kt:677-702 整格口径）；未接线/非当前页回落编辑器路径（kt !floatAware 分支）。
- CD17 契约：红树 15 红 → 工作树 17/17；全量 415/415。
- HAP 重建：29,179,485 B · mtime 01:54 · SHA-256 `6f9cea8ffc5af09fb7aa98a382f4e99aea4627ff2f6581e3010d200a52b5e670`（BUILD SUCCESSFUL 9.7s，ERROR 0）。

## 十三、课表提醒域收口（2026-12-13 02:28，TableReminder 入口疑云核实 + 双分支补齐）

### 1. 旧 handoff「TableReminderPage 死路由」结论核实
- Android `ReminderScreen.kt:249` 的 `onOpenTableReminder` 形参**全文件仅出现 1 次（声明处），无消费点**——它是死参数；`SleepyNavHost.kt:457-463` 的 TableReminder 路由是遗留目的地，与鸿蒙「注册但无 UI 入口」一致，**无需补入口**。
- 真正的 UI 入口是 `ReminderScreen.kt:635` 的 `TableReminderCard`（SettingsCard 折叠卡内嵌 TableReminderContent），鸿蒙 ReminderPage 已有同构卡。TR-K1/TR-K2 契约锁定。

### 2. 本轮修复（全部红绿验证）
1. **TableReminderContent 双分支**（ReminderPage + TableReminderPage 同构，kt:171-273）：
   - Glasmio（dockTheme==liquid_glass）→ SettingsGroupedList 行集（embedded 恒画分隔线 / 独立页 index>0）+ SettingsFooter（subtitle/master_off）；空态 SettingsGroupedContent(h16 v12)。
   - classic → 副标题 bodyMedium 在顶 + 空态纯文本（删多余 v8 padding）+ 独立圆角行（liquid_glass 26 / 其余 16）+ spacedBy(cardGap)。
   - 行 Role.Switch + toggleableState + showDisclosure=false + Switch hitTest None（onCheckedChange=null 等价）+ pending 拦截。
2. **SettingsCard/SettingsFlatCard 圆角分支**（SettingsCards.kt:123 isLiquidGlass→FlClashGlassShape(26f)）：dockTheme==liquid_glass→26，否则 16；Glasmio 分支 AccordionContent 是裸 Column（内容 padding 0），Material 分支保留 h16/top8/bottom16。accordion 无障碍文案改用资源键（原英文字面量）。
3. **SubDivider Glasmio 分支不画线**（ReminderScreen.kt:1503 `if (isGlasmioSettings) return`）。
4. **observeReminderTables 新增**（Repo.kt:114）：observeAll().map(scope 折入)，TableReminderPage 数据源从 observeAllTables+本地 effectiveEnabled 判定改为它——旧本地判定 selected 回退链缺「持久化选中表」环节，与写入口径打架，已删。
5. **提醒域 selectedId 口径统一**（Repo.kt:118-119）：getReminderTables/setTableReminderEnabled 从 WidgetTableResolver 启发式改为 `getCurrentTableIdWithoutContext()`（= Android AppPrefs.getCurrentTableId）。
6. **setTableReminderEnabled 事务化**（Repo.kt:311-326 db.withTransaction）：读-判-冻结-写整体 runInTransaction，DAO 返回值 >0 才算 changed；失败回滚不留半冻结状态。
7. SettingsLayout/SettingsCards 头注释更新：isGlasmioSettings 分支不再「整体省略」，结构/几何差异按 dockTheme 翻译（玻璃材质本身仍是平台差异）。

### 3. 新契约 `table-reminder-inline-parity.test.mjs`（15 用例）
- TR-K1..K4 锁 Android 真源（内嵌卡/死参数/双分支/isGlasmioSettings 口径）；TR-H1..H11 锁鸿蒙对位。
- 红绿：红树 /tmp/parity/redcheck-table-reminder（git show HEAD 导出）10 红 → 工作树 15/15 绿。
- table-reminder-parity.test.mjs 观察流断言同步改为 observeReminderTables。

### 4. 门禁（2026-12-13 02:28 真实运行）
```
node check-arkts.mjs                       → EXIT 0
check-resource-keys                        → PASS 161 keys ×6 locales
check-route-parity                         → PASS 27 routes → 26 pages + 7 form pages
check-theme-parity                         → PASS 19 tokens
check-icon-parity                          → PASS 71 media / 62 SVG
check-jw-widget-parity                     → PASS 15 variants
audit-fetchjs-diff                         → ALL 27 JS IDENTICAL
check-key-closure                          → PASS 711 literals / 1613 string + 8 strarray + 2 plural
node --test tools/harmony/*.test.mjs       → # tests 430 / pass 430 / fail 0
git diff --check                           → EXIT 0
./hvigorw assembleHap                      → BUILD SUCCESSFUL in 27s137ms（ERROR 0）
```
HAP：29,208,898 B · mtime 2026-12-13 02:28 ·
SHA-256 `4caaae9a493770ae78d038beb6c601649159e705ad716353a4e565f1d2991ae5`

### 5. 诚实边界（不变）
源码级 + 430 契约 + HAP 构建通过；运行时逐屏验收未做（禁 GUI 操控）；上架缺 AGC 发布签名；未 commit/push。

## 十四、ReminderPage 卡壳/开关行/时间行 Glasmio 双分支收口（2026-12-13 03:13）

Android 真源：`git -C ~/sleepy show github/main`（`2821323d2`），ReminderScreen.kt 逐行核对。

### 1. 已落盘差异修复（全部有 kt 行号证据）
1. **ReminderCard 卡壳双分支**（kt:1466-1480）：Glasmio → `SettingsGroupedList { SettingsGroupedContent { content } }`（默认 16 内缩）；Material → clip(liquidGlass?26:large) + surfaceContainer + padding16。旧实现六张卡恒 `padding(16).borderRadius(16)`，缺 Glasmio 分组容器形态与 26 圆角分支。落地为 `@Component ReminderCardShell + @BuilderParam` 尾随闭包——ArkTS `arkts-no-standalone-this` 禁止 @Builder 方法参数收含 this 的 lambda（实测 444 编译错），组件承载与 SettingsGroupedList 同法。总开关/课前/每日/假期/DND/可靠性 6 卡全部经它。
2. **IconBox 双分支**（kt:1481-1502）：Glasmio = 裸 Icon 23dp tint primary 无底板；Material = Box 36 clip(small) primaryContainer + Icon 20 onPrimaryContainer。旧实现恒 Material 形态。
3. **SwitchRow/假期卡头行标题字重分支**（SettingsLayout.kt:79-86）：Material = titleSmall(14/20)+SemiBold(600)；Glasmio = labelLarge+Medium(500)。旧实现恒 600。
4. **ReminderToggleRow 双分支**（kt:1382-1462）：Glasmio → SettingsListRow(trailing Switch、整行 onClick 翻转、showDisclosure=false、showTopSeparator 透传、hasLeadingInset=true)；Material → Row v8 + itemStyle 标题 + bodySmall 副标题(空串不渲染) + Switch。旧实现走 SettingToggleRow（min52 + 分隔线恒画），Glasmio 分支缺失且 Material 行高/分隔线口径错。DND 行 showTopSeparator=false 透传（kt:1180-1207）。
5. **ReminderTimeRow 双分支**（kt:1347-1375）：Glasmio → SettingsListRow(detail=time, showDisclosure=false, onClick)；Material → Row v12 + label itemStyle + time bodyLarge16 Medium primary。每日/明日时间行改走它。
6. **可靠性卡标题**（kt:1516）：titleSmall 14/20 + Medium(500)，补 lineHeight token。
7. **假期规则卡层级修正**：Android 假期卡在 if(masterEnabled) 之外（kt:1090 item 与 master 块平级）、DND 在内；重构中发现鸿蒙旧结构把假期卡误包进 master 块，已按 Android 拆开。
8. 死代码清理：ReminderPage 不再 import SettingToggleRow；ToggleRow 委托 ReminderToggleRow。

### 2. 上轮已落盘本轮锁定（防回退）
- SettingsFlatCard tabWidth：Material (w+32)*n+8（kt:259）/ Glasmio (w+28)*n（kt:187）；controlHeight minimum liquidGlass?48:44（kt:262-265）；死常量 SEGMENTED_SWITCHER_HEIGHT 已删。
- SegmentedSwitcher thumb r12（kt:220 restingShape，非全圆角）、容器 r14、高 44。
- 流体云字段 Select Medium 档（56/16/28 胶囊/h24v16）；分裂/attention/假期高级按钮 min40+h24v8 档（javap MinHeight=40 实证，48 高是错误基线）。

### 3. 新契约 `reminder-ui-parity.test.mjs`（14 用例）
- RU-K1..K5 锁 Android 真源（ReminderCard/IconBox/ToggleRow/TimeRow/headingStyle/tabWidth/restingShape）。
- RU-H1..H9 锁鸿蒙对位（Shell 双分支/6 卡全覆盖/无裸 r16 卡壳/IconBox 双分支/行集参数/时间行/字重分支/FlatCard 公式/死常量不回潮）。
- 红绿：红树 /tmp/parity/redcheck-reminder-ui（git show HEAD 导出 ReminderPage/SettingsCards/SegmentedSwitcher）→ 6 pass 8 fail；工作树 14/14 绿。
- 既有测试同步：deep-pages-c RC3/RC7/RC12 区块截取适配 Shell 形态（行为断言不变）；settings-detail-536 S1 改锁 ReminderToggleRow 尾参 false。

### 4. 门禁（2026-12-13 03:13 真实运行，日志 final-gates-20261213-reminder-ui-verified.txt）
```
node check-arkts.mjs                       → EXIT 0
check-resource-keys                        → PASS 161 keys ×6 locales
check-route-parity                         → PASS 26 pages + 7 form pages
check-theme-parity                         → PASS 19 tokens
check-icon-parity                          → PASS 71 media / 62 SVG
check-jw-widget-parity                     → PASS 15 variants
check-key-closure                          → PASS 711 literals
audit-fetchjs-diff                         → ALL 27 JS IDENTICAL
node --test tools/harmony/*.test.mjs       → # tests 444 / pass 444 / fail 0
git diff --check                           → EXIT 0
./hvigorw clean assembleHap                → BUILD SUCCESSFUL in 1min19s473ms
```
HAP：29,316,641 B · mtime 2026-12-13 03:13:20 ·
SHA-256 `ede6f3c774af9cbdfc202454668120e64d2d50923148a15d24c1f9864394a542`

### 5. 诚实边界（不变）
源码级 + 444 契约 + clean HAP 构建通过；运行时逐屏验收未做（禁 GUI 操控）；上架缺 AGC 发布签名（build-profile.json5 无 signingConfigs）；未 commit/push。


## 第十六节（2026-12-13 04:38 续）— ScheduleDisplay 收口 + 设置域 Glasmio 双分支落底

### 1. ScheduleDisplayPage 四组包壳（本轮主修）
- WeekContent / GridContent / ConflictContent / HolidayContent 全部改经
  `DisplayGroupShell({ richContent: true })`（Android DisplaySettingsGroup，Groups kt:44-70）。
  Glasmio → SettingsGroupedList + SettingsGroupedContent(h20 v16)；
  Material → Surface(large16, surfaceContainer) + Column padding16 spacedBy12。
- WEEK/GRID/CONFLICT 内层 `Column({space:8})` = Android ScheduleDisplayContent
  （Screen kt:68 spacedBy8）；HOLIDAY 无内层列（Groups kt:381-414）。
- ConflictContent/HolidayContent 上一轮脚本残留的多余闭合层已剥除。
- 三处 SegmentedSwitcher 补 `containerHighest: true`（网格副信息 Groups kt:307-317、
  灰显样式 kt:400-410、冲突三档 Screen kt:121-131）；最近忙碌日 trigger 分段保持默认
  surfaceContainer（Android 无覆写，实证）。
- 晚间时间字段改共享 `TimePickerField({value, label:'', width:150})`（Groups kt:352-356），
  删除手搓 Text 字段与 openEveningTimePicker；`TimePickerField.resolvedLabel()` 改为
  原样透传 label（kt Text(label) 空串=真空标签），不再错误回退 course_field_week。
- 页底 padding bottom=32 → `SettingsLayout.sectionGap`(24)（Screen kt:200
  Spacing.lg + navExtra，子页 navExtra=0）。
- 页面根补 `@Provide settingsMaterialOptionRowInset=0 / settingsRowsAlreadyInset=false`
  （SettingsLayout.kt:59/61 CompositionLocal 根默认值）。

### 2. 设置域共享件 Glasmio 双分支落底（SettingsLayout.ets / SettingsCards.ets）
- `SettingsGroupedList`：圆角双分支 liquid_glass→26（GlasmioGroupedList 固定 26，
  字节码实证）/ Material→large16。
- `SettingsGroupedContent`：`@Provide('settingsRowsAlreadyInset') true`
  （LocalSettingsRowsAlreadyInset provides true，kt:326）。
- `SettingsPreferenceEntry`：新增 Glasmio 分支（kt:452-530）——
  外壳 Row h(alreadyInset?0:16)；leading Box(h4)+Spacer12；内层行
  minH(hasDescription||content?68:52)、v(12/8)、行内顶边分隔线、trailing 前 Spacer12；
  disclosure Box(width8, minH22) 内 chevron 22 tint tertiaryContent(0.72)。
  Material 分支保持委托 SettingsListRow 不变。
- `SettingsSectionTitle`：Glasmio → GlasmioSectionTitle 几何
  （height39 / h16 / bottom9 / BottomStart / bodyLarge16 字重590 / secondaryContent，
  IosLists.kt:241 字节码实证）；Material 保持 h16+bottom8。
- `SettingsFooter`：Glasmio alreadyInset → top8 bottom6 + footnote12/16；
  Glasmio 非 inset → GlasmioGroupedTableFooter(h16 top8 bottom6, 13/18)；
  Material 保持 h16 v8 descriptionStyle。
- `SettingsCard`：Glasmio → SettingsGroupedList{PreferenceEntry(trailing chevron.up/down 22,
  sep=false) + 裸 Column content}（kt:91-119）；Material 保持 AccordionHeader+cardInset 内缩。
- `SettingsFlatCard`：Glasmio → GroupedList(allowOverflow)+PreferenceEntry(content=选项集)
  （kt:170-243：Switcher min48 Highest / 单选行 h4 v10 separator@0.65 + accent Check20）；
  Material 分支 Choices 补 containerHighest（kt:270 surfaceContainerHighest）。
- `DisplayModeOption` / `SettingToggleRow`：各补 Glasmio PreferenceEntry 分支
  （kt:328-341 / 388-406：选中 accent 标题 + checkmark17 / trailing Switch + 整行翻转
  Role.Switch toggleableState）；Material 分支原样。
- 消费 `settingsRowsAlreadyInset` 的 5 个页面（TableReminder/Reminder/WidgetSettings/
  CustomThemeEditor/WidgetEdit）根部补 `@Provide false`。
- ArkUI 限制记录：if 分支内属性链必须直挂组件声明，FlatCard Glasmio 分支外包一层
  Column 承载 onAreaChange（hvigor 10505001 实证后修复）。

### 3. 新契约测试 schedule-display-parity.test.mjs（13 用例）
红绿已验：红树 /tmp/parity/redcheck-schedule-display（git show HEAD 单文件）6/13 绿；
工作树 13/13 绿。SD-K1..K3 从 git show github/main 抽 kt 断言；SD-H1..H10 锁实现。
既有 TR-H9 断言随 SettingsCard/FlatCard 双分支重构同步更新（Glasmio 26 圆角改由
GroupedList 承载）；check-theme-parity trigger 断言放宽为字面 14 或 itemStyle token 同义。

### 4. 门禁（2026-12-13 04:38 真实运行）
```
node check-arkts.mjs                       → EXIT 0
check-resource-keys                        → PASS 161 keys ×6 locales
check-route-parity                         → PASS 26 pages + 7 form pages
check-theme-parity                         → PASS 19 tokens
check-icon-parity                          → PASS 71 media / 62 SVG
check-jw-widget-parity                     → PASS 15 variants
check-key-closure                          → PASS 711 literals
audit-fetchjs-diff                         → ALL 27 JS IDENTICAL
node --test tools/harmony/*.test.mjs       → # tests 465 / pass 465 / fail 0
git diff --check                           → EXIT 0
./hvigorw clean assembleHap                → BUILD SUCCESSFUL in 1min30s582ms
```
HAP（04:44 追加 settingsSection 标题落点修正后 clean 重建）：29,540,452 B · mtime 2026-12-13 04:44 ·
SHA-256 `22ec9d20abdba7e19fd0af97c3274d9ebfe3e5b7da1cda7b3a08158e61d08cc7`

### 6. 追加修正（04:44）— settingsSection 标题落点
Android `settingsSection(...)` 的标题走 `SettingsSectionTitle`（Glasmio 39 几何），
不是裸 `SectionHeader`。AppearancePage 4 处 / GeneralSettingsPage 2 处 /
ScheduleDisplayPage 2 处已换 `SettingsSectionTitle`；MinePage/HolidaySettingsPage
的 SectionHeader 是 Android 真源同名直调（MineScreen kt:379 / Holiday kt:489），保留。
GS-H2 断言同步。465/465 + clean assembleHap 1min25s498ms 复验通过。

### 5. 诚实边界（不变）
源码级 + 465 契约 + clean HAP 构建通过；运行时逐屏验收未做（禁 GUI 操控）；
上架缺 AGC 发布签名（build-profile.json5 无 signingConfigs）；未 commit/push。


## 十七、SettingsListRow Glasmio 委托 + ExportItem 双分支 (2026-12-13 08:30)

Android 真源 `github/main = 2821323d2`。本轮把设置域最后两处恒 Material 的组件补齐 Glasmio 分支。

### 17.1 SettingsListRow (SettingsLayout.kt:333-392)
- 旧实现恒渲染 Material 几何 (顶部分隔线 + minRowHeight52 + v12 + disclosure20@inactive)。
- 新实现 `dockTheme === liquid_glass` 时整体委托 `SettingsPreferenceEntry`：
  - trailing 条件 = `hasDetail() || hasTrailing || disclosureVisible()` (kt:359)；
  - 组合行尾 `SettingsRowGlassTrailing` = Row(space16) { detail→itemStyle secondaryContent; trailing; disclosure→Box(w8,minH22)+chevron22 tertiary0.72 } (kt:361-381)；
  - 不传 titleFontWeight / verticalPadding (kt 签名无此二参，Glasmio 行高由 Entry minH68/52 + v12/8 决定)。
- ArkTS 限制：@Builder 方法参数收不了含 this 的 lambda → 组合行尾用 @Component + @BuilderParam 承载。

### 17.2 SettingsPreferenceEntry 箭头归位 (kt:452-530)
- 核实 Android Entry Glasmio 本体**没有** showDisclosure/chevron 渲染；箭头只存在于 SettingsListRow 的组合 trailing。
- 删除 Entry 的 showDisclosure 字段、disclosureVisible()、箭头块；Material 委托也不再传 showDisclosure (kt:521-530 不传)。
- 全仓 5 处对 Entry 的 showDisclosure 传参同步删除 (SettingsCards×3 / SettingsLayout×1 / ScheduleDisplayPage×1)。

### 17.3 ExportItem 三处双分支 (ExportScreen.kt:583-629)
- ExportPage / ShareScheduleSheet / PeriodTableShareSheet 的 ExportItem 补 Glasmio 分支：
  `SettingsPreferenceEntry(title, description, leading=裸 Icon 23 tint accent, onClick, showTopSeparator)`。
  accent = MaterialTheme.colorScheme.primary (GlasmioChromeBridge.kt:110 实证)。
- Material 分支原样保留 (44 底板 medium12 + headingStyle600 + v14)；既有 E2/SS5-SS7/PS5-PS7 断言改为分支内收口，不放宽。
- 两个分享弹窗自带 `@Provide('settingsRowsAlreadyInset') false` + `@StorageProp dockTheme`，宿主链不依赖页面。

### 17.4 @Consume 宿主链闭包
- SettingsPreferenceEntry 消费 settingsRowsAlreadyInset；SettingsListRow 委托后全部 8 个调用点宿主页都必须有根 Provide。
- 新增根 Provide (rowsAlreadyInset=false)：ExportPage / WidgetManagementPage / AppearancePage / GeneralSettingsPage / PeriodHeaderSettingsPage / SchedulePage / PeriodTableEditPage / imports 三页 (AddTable/JwImport/ExternalImport，覆盖 ImportSheet 宿主链)。
- 既有 6 页 (Reminder/TableReminder/WidgetSettings/WidgetEdit/CustomThemeEditor/ScheduleDisplay) 补 materialOptionRowInset=0 根 Provide (kt:61 根默认)。
- SettingsFlatCard 补 @Provide materialOptionRowInset=0 (kt 无 CompositionLocal 覆写，Material 单选行内缩继承根 0)。

### 17.5 契约测试
- 新增 `tools/harmony/settings-list-row-parity.test.mjs` 10 用例 (SLR-K1..K3 真源 + SLR-H1..H7 对位)。
- 红绿：红树 /tmp/parity/redcheck-slr (git show HEAD 导出 19 文件) 3/10 → 工作树 10/10。
- 既有断言更新：SS5/SS6、PS5、SD-H8 (Entry 无箭头，箭头几何断言迁到 SettingsRowGlassTrailing)。

### 17.6 门禁 (final-gates-20261213-settings-list-row-verified.txt)
- 8 门禁全绿 + 475/475 测试 + git diff --check 干净 + clean assembleHap BUILD SUCCESSFUL 2min27s。
- HAP 29,598,289 B · SHA-256 26254efe902143ed4a7584eeedfa5150a10410442ef7fd7ca6c5577f08758baf。
- 运行时像素级验收未做 (Previewer 禁操控)；上架仍缺 AGC 发布签名。

## 十八、Glasmio 分支闭包收口: 7 处恒 Material 消费点补双分支 (2026-12-13 09:10)

方法: `git grep -ln isGlasmioSettings github/main` 得 20 个 kt 消费文件, 对照鸿蒙
`DOCK_THEME_LIQUID_GLASS` 覆盖, 找出 7 处鸿蒙恒 Material 而 Android 有 Glasmio 分支的缺口,
逐处按 `git show github/main:` (2821323d2) 全段核对后落盘。

### 18.1 共享 chrome 组件 (SettingsCards.ets 新增, kt GlasmioChromeBridge.kt:315-399 / AccordionControls.kt:175-207)
- `GlasmioPlainDisclosureButton`: 48 盒 + chevron.up/down 20, tint onSurfaceVariant (禁用 0.38)。
- `GlasmioPlainInfoButton`: 44 盒 + info.circle(ic_info 同构) 22, tint primary (禁用 0.38)。
- `GlasmioIsolatedIconButton`: 默认 44 盒 (GlassDimensions.iconButtonSize 字节码实证) + 20 图标,
  tint onSurfaceVariant, boxSize/iconSize/tint 可覆写。平台差异: 无玻璃背板宿主, 用盒承载几何。
- `AccordionHeaderRow`: Row(space8) + min48 + contentPadding 可覆写; 内容 weight1;
  行尾 Glasmio=PlainDisclosure / Material=48 盒 ExpandMore24 rotate; 整行可点 + 行尾独立可点。
- ArkTS 教训: `accessibilityText` 只收 string|Resource, ResourceStr 联合类型编译报错,
  chrome 组件 contentDesc 与 About 行尾 desc 参数一律用 Resource。

### 18.2 G ImportSheet.ets (最大一处, kt:350/389-576/830-995/1000-1180)
- Glasmio 方法组 `ImportMethodsGrouped`: Column(cardGap){ GroupedList{ existing(sep=!first)/jw/
  paste(trailing=PlainDisclosure48, showDisclosure=0)/展开区 GroupedContent(h20 v16){TextArea160+
  解析按钮48}/ai/manual/file, leading 全部 Icon24 primary } + no_table_hint(h16 descriptionStyle) }。
- Glasmio 格式组 `SupportedFormatsGrouped`: 标题在组外 h16 bottom8 labelLarge Medium secondary;
  6 行 SettingsListRow(name, subtitle, trailing=PlainInfo44 primary, sep=index>0, 无 onClick)。
- Material 方法列修正: 旧实现误用 SettingsListRow(设置行形态)。真源是裸列 + ImportMethodRow:
  Row clip medium12 + padding v14 h4 + 40 盒 primaryContainer medium12 + Icon20 onPrimaryContainer +
  label bodyLarge Medium start14 + subtitle bodySmall; classic 无行尾箭头。
- 粘贴行 = AccordionHeaderRow(h4 v8) + 展开区 padding(start56 top4 bottom8 end4) spacedBy8。
- Material 格式卡修正: clip large16 + surfaceContainer + padding14, 标题在卡内 headingStyle bottom8;
  行 = 新组件 ImportFormatRow, 逐式移植 kt FormatRow 的 rememberTextMeasurer 三档排布
  (regular=(maxWidth-bullet-48-24)*.45 权重.9/1.1; compact=名宽实测+desc weight1; stack=Column space2;
  desc 最小宽上限 fontSize*4; 行 v3; 行尾 IconButton48+Info20 onSurfaceVariant)。
- Spacer(20) 两分支共用; 页面 padding h20 top8 bottom24 不变。

### 18.3 D BackupPage.ets (kt BackupScreen.kt:322-340 + WebDavBackupControls.kt:72-105)
- Glasmio 双行卡 = GroupedList{ create(sep=false)+restore }, enabled=!busy。
- Glasmio WebDav 卡 = GroupedList{ 配置行(subtitle=configured?configured_sub:section_sub, sep=false) +
  configured 时 [reentry 红字行(titleColor=error, 无箭头)] + upload 行(busy?working:upload,
  trailing=busy?Progress18:null, 无箭头) + restore 行(无箭头) }。
- Material 分支原样保留 (B1/B2 契约锁 ActionRow/按钮几何)。补根 Provide rowsAlreadyInset=false。

### 18.4 C AboutPage.ets (kt AboutScreen.kt:629-712)
- 新组件 AboutInfoCard 双分支: Glasmio=GroupedList{GroupedContent(h20 v16)} / Material=large16+padding20。
  8 张卡(版本/更新/自动检查/反馈/QQ/作者/源码/隐私)全部换壳, 卡内点击移到内容 Row。
- 行尾按钮 AboutTrailingButton 双分支: glasmio=IsolatedIcon(tint primary, 默认 44/20;
  外链三卡覆写 48) / Material=IconButton48+Icon20 primary。
- 许可行补 glass 分支 = AboutExternalLinkCard 形态(ic_description24 primary + primary 下划线 detail +
  Isolated48); 非 glass 保持 headingStyle/bodySmall + OpenInNew20 onSurfaceVariant。
- 卡内标题字重 headingStyle 双分支: glass labelLarge Medium(500) / classic titleSmall SemiBold(600)。

### 18.5 B CustomThemeEditorPage.ets (kt:172-232/412-490)
- Glasmio 三动作区 = Column(cardGap){ GroupedList{ seed(sep=false)/random/manual(expanded) } +
  manualExpanded 时 GroupedList{ 4 RoleRow(primary sep=false) } }。
- GlassActionEntry: leading Icon22 primary; manual 行 trailing chevron17 tertiary + showDisclosure=0,
  seed/random showDisclosure=-1(默认箭头)。GlassRoleRow: trailing 32 圆色块, showDisclosure=0。
- Material 分支原样保留 (CT4 契约锁 AccordionHeader/RoleRow 几何)。

### 18.6 A PeriodTablesPage.ets (kt:134-160)
- Glasmio 每行独立 GroupedList{ SettingsListRow(name, bound_count, onClick=openEdit,
  trailing=Row(space8){Isolated(Edit)+Isolated(ContentCopy)}, sep=false, disclosure=0) }。
- Material 48 盒行原样保留 (PT2 锁)。补 dockTheme + 根 Provide。

### 18.7 E PeriodHeaderSettingsPage.ets (kt:110-152)
- showX/hideTime/hanging 块换 DisplayGroupShell 同构壳(与 ScheduleDisplayPage 副本一致):
  Glasmio=GroupedList / Material=large16+padding16+space12。
- hanging 文本+滑杆包 SettingsGroupedContent(h=glass?16:0, v=glass?12:4, space=cardGap)。

### 18.8 F WidgetEditPage.ets (kt WidgetEditAppearanceSection.kt:263/345/361)
- 外观组三条 HorizontalDivider(opacity 后/marker 前/capsule 前)全部加 `dockTheme !== liquid_glass` 守卫;
  Glasmio 分隔由 SettingToggleRow→Entry 行内 glasmioGroupedListSeparator 承载,
  marker/capsule 的 showTopSeparator 改 false(此前 true 会在 Glasmio 下双重分隔)。
- 补 dockTheme @StorageProp。

### 18.9 契约与门禁
- 新增 `tools/harmony/glasmio-branch-closure-parity.test.mjs` 13 用例(GBK1-2 真源锚 + GBH0 chrome +
  GBG1-3/GBD1/GBC1-2/GBB1/GBA1/GBE1/GBF1)。红绿: 红树 /tmp/parity/redcheck-glasmio
  (git show HEAD 导出 7 文件) 3/13 → 工作树 13/13。
- deep-pages-a B2 / deep-pages-b CT4 断言随双分支收口到 Material 分支内(整文件 regex 误吞 Glasmio 行集)。
- 8 门禁全绿 + 488/488 测试 + git diff --check 干净 + clean assembleHap BUILD SUCCESSFUL 1min19s。
- HAP 29,943,720 B · SHA-256 ca0ac924cfb8042dc773750ad0a5cb879bb563b54dc1625030257e5468c17530
  (final-gates-20261213-glasmio-verified.txt)。
- 运行时像素级验收未做 (Previewer 禁操控)；上架仍缺 AGC 发布签名。
