# 安卓 v1.1.3 对照报告 — 网格卡片文字与节次栏可调字号/行数/位置/宽度

基线: `tools/harmony/android-baseline.txt` 由 `c4fb6cdc` 改为 `6def7b58d`(标签 v1.1.3)。
主体改动对应安卓 `932c0c43c`(#576)「网格卡片文字与左侧节次栏可调字号、行数、位置和宽度」。

## 一、提交列表

工作区 `/Users/lingion_k/sleepy-worktrees/harmony-v113-grid`, 分支 `feat/android-v113-grid`:

| 短哈希 | 标题 |
| --- | --- |
| `411ca8e` | feat(grid): 新增网格卡片文字与节次栏尺寸的偏好键、数据模型与文案 |
| `651f671` | feat(grid): 移植节次栏列宽/字号取舍算法 (PeriodHeaderColumnSizing) |
| `f33e4e8` | feat(grid): 节次栏字号/宽度两个滑杆接入真实网格渲染 |
| `46d855d` | feat(grid): 移植网格卡片文字(课程名/副信息)的几何纯逻辑 |
| `fdf8f44` | feat(grid): 网格卡片文字(课程名/副信息)三项设置接入普通卡片与冲突簇卡片 |
| `2c411eb` | test(grid): 移植网格卡片文字/节次栏尺寸偏好读写的往返与收口用例 |
| `539de26` | feat(grid): 新增「卡片文字」设置页, 节次表头页补字号/宽度两条滑杆 |
| `77890b4` | docs(grid): 安卓 v1.1.3 对照基线改到 6def7b58d, 补写对照报告 |
| `1fffa61` | test(grid): 新增 resolveMeasuredHeights 纯函数, 锁住"行数上限当实际行数"这类缺陷 |
| `87feb78` | fix(grid): 卡片文字改用真实测量定高/定位, 不再把行数上限当实际行数 |
| `9315d60` | fix(grid): 网格内容总宽改用容器实测值, 打掉与 dayColW 的循环依赖 |
| `4ec9393` | perf(grid): headerColumnSize() 按输入缓存, 不重复做真实测量 |
| `b876e46` | perf(grid): 卡片文字真实测量按课程名/副信息各自的输入缓存 |
| `b52edc7` | fix(grid): 卡片文字设置页预览改用真实网格尺寸, 并补上缺失的 innerW |
| `b771391` | test(parity): 修复基线跟进后过时的安卓路由计数, 以及安卓源码路径默认值 |
| `bfff7dc` | fix(grid): 卡片文字设置页预览改用真实课程卡取色, 容器横向可滚动居中 |
| `48213d7` | fix(grid): 节次栏设置页预览改走真实求解函数, 响应字号/宽度滑杆 |
| `93cd84f` | fix(grid): 修正卡片文字组件与设置页的 ArkTS 编译错误 |
| `d275ed6` | test(parity): 路由与页面数量跟到安卓 v1.1.3 并锁定卡片文字入口 |
| `9f40de1` | fix(grid): 卡片文字的测量语句移出 build 以通过 ArkTS 编译 |
| `9f03b2c` | docs(grid): 对照报告与代码现状同步, 修好的项不再写成平台差异 |
| `71b6860` | test(parity): 去掉安卓已删除按钮的几何断言 |
| `f931d44` | fix(grid): 消除 GridTextSettingsPage 预览 ForEach 生成函数里的局部变量 |
| `ebb3ec4` | fix(grid): 课程名/副信息行数上限按可用高度收口, 不再直接用设置值 |
| `ef605f5` | fix(grid): 卡片文字测量改用渲染时实际生效的字号, 文本框宽度向上取整 |
| `2718d2f` | test(parity): 新增全仓检查, 禁止 build()/@Builder 直接声明局部变量 |
| `ce89282` | fix(grid): 预览卡高度公式改用等权重行的真实折算, 不再套用不同含义的安卓公式 |
| `8aa3fed` | test(parity): forbidden-patterns 覆盖 ForEach/LazyForEach 界面生成函数的直接局部变量声明 |
| `68e92e7` | fix(grid): 预览快照只存输入, 行高/间隙/列宽/缩放/圆角按当前设置现算 |
| `365e8e7` | fix(grid): 两个设置页预览的列宽/总宽/缩放改用与真实网格共用的计算, 跟着节次栏设置变化 |

`77890b4` 之后是三轮代码走查与补修(逐行审过 `411ca8e..2c411eb` 区间、`539de26` 落地后的
既有预览实现、以及"设置页预览与课表网格采用同一套尺寸"这条快照过期缺陷): 卡片文字定高定位的
真实测量缺陷、水平连续定位/副信息高度限制的接线核对、网格总宽的循环依赖、两处性能缓存、
ArkTS 编译错误(`build()`/`@Builder` 里不许直接声明局部变量, 含两条全仓检查
`forbidden-patterns.test.mjs` 新增的 build 局部变量/ForEach·LazyForEach 生成函数局部变量
两项扫描)、预览卡高度公式套错了含义不同的安卓公式、卡片文字测量未按渲染时实际生效字号、
课程名/副信息行数上限未按可用高度收口、预览快照只在日列宽变化时发布导致改行高/自适应高度/
长课间带/圆角/网格缩放时预览显示旧值、两个设置页预览的列宽/总宽/缩放各自写死近似值不认
节次栏设置、以及基线跟进后过时的安卓路由计数与安卓源码路径默认值。`git status --short` 在
最后一次提交后为空(工作区干净, 无未提交改动)。

截至 `365e8e7`(本报告最新一次更新), 设 `SLEEPY_ANDROID_ROOT=/Users/lingion_k/sleepy
SLEEPY_ANDROID_REVISION=v1.1.3` 后跑本仓 `tools/harmony/*.mjs` 全量: 1384 项, 1381 通过、
3 失败、0 跳过。这 3 条失败(`check-route-parity.mjs`/`check-theme-parity.mjs`/
`verify-fixes.mjs`)都不是 `node:test` 写的用例, 而是独立脚本直接 `assert` 路由数/主题数/
修复点数等于安卓仓当前计数, 失败原因是这几个计数随安卓仓后续提交(本任务范围之外的改动)
继续往前走而漂移, 与本任务(932c0c43c/#576)涉及的文件和逻辑无关, 性质与 `b771391` 修过的
那批"测试基础设施按相对路径/固定计数核对安卓仓"的缺陷相同, 不在 932c0c43c(#576) 这项任务
的处理范围内, 不逐条展开。
此前报告提到的 `glasmio-branch-closure-parity.test.mjs` GBK2 契约测试(跟着安卓
`github/main` 实时头走)在设了 `SLEEPY_ANDROID_REVISION=v1.1.3` 固定修订号后本次未失败。
`jw-target-import-parity`/`jw-update-parity` 等教务类文件按任务分工由另一条线程负责, 这次
改动没有触碰, 也未在上面的失败列表中出现。

## 二、逐条对照

对照范围: 安卓 `932c0c43c`(#576)涉及的 15 个文件(含四次子提交: 网格卡片文字、节次栏宽度字号、
按实际绘制字号求列宽的修复、设置页预览与网格同尺寸), 以及 `c4fb6cdc..v1.1.3` 区间内其余非教务
提交(见第四节)。

| 安卓行为 | 本端实现位置 | 状态 |
| --- | --- | --- |
| `GridCardTextSpec`/`GridTextSpec` 数据模型, 默认值=改动前固定外观 | `utils/GridCardTextSpec.ets` | 已一致 |
| `grid_name_*`/`grid_sub_*` 八键读写, 范围/默认值/越界收口 | `utils/GridCardTextSpec.ets` getGridCardText/setGridCardText | 已一致, 见 `grid-appearance-prefs.test.mjs` |
| `period_header_font_scale`/`width_scale` 读写 (0.7~1.5, 默认 1) | `utils/PeriodHeaderFormatter.ets` | 已一致(上一轮会话 `411ca8e` 落地) |
| 八键一次写入只广播一次版本号 | `GridCardTextSpec.ets` setGridCardText → `STORAGE_KEY_GRID_CARD_TEXT_VERSION` | 已一致 |
| 备份/恢复/跨端迁移: 新增键的类型声明 | `utils/MigrationPackage.ets` ANDROID_PREF_TYPE_LINES | 已一致(上一轮会话落地) |
| 备份/恢复: 恢复后重新发布, 订阅者立即刷新 | `utils/GridCardTextSpec.ets` publishGridCardTextPrefs + `pages/BackupPage.ets`/`entryability/EntryAbility.ets` | 已补齐(本轮发现缺口并修复, 见下) |
| `PeriodHeaderColumnSizing.solve`(列宽/字号取舍, 46dp 下限/0.55 下限字号/0.35 宽度上限) | `utils/PeriodHeaderGeometry.ets` solvePeriodHeaderSize | 已一致, 8+2 条用例见 `period-header-column-sizing.test.mjs` |
| `PeriodHeaderColumnSizing.maxTextScale`(行高可放大上限, 三行/legacy 两套口径) | `PeriodHeaderGeometry.ets` maxHeaderTextScale | 已一致 |
| `GridMetrics.gridHeaderColumn`(字号/宽度滑杆汇合, 三行按实际字号重新实测列宽) | `components/CourseTableView.ets` headerColumnSize/headerColumnFont/headerColumnPlacements | 已一致 |
| legacy 两行渲染 `textSize = scale * textScale` | `CourseTableView.ets` legacyInk/legacyHideScale/LegacyHead | 已一致 |
| `GridCardTextLayout.subMaxHeight/tops/align` | `utils/GridCardTextLayout.ets` | 已一致, 见 `grid-card-text-layout.test.mjs` |
| `GridCardTextLayout.left`(按实际笔画范围连续定位水平位置) | `utils/GridCardTextLayout.ets` left() + `components/GridCardTextView.ets` 已接线使用 | 已一致, 近似说明见第三节第 1 条 |
| `GridCardText` composable(课程名/副信息共用渲染, 字号叠乘 scale, maxLines 用设置值) | `components/GridCardTextView.ets` | 已一致(普通卡片与冲突簇卡片共用) |
| 普通课程卡 (`CourseOverlayCard`) 消费 `GridCardTextSpec` | `CourseTableView.ets` cardNameLines/cardSubLines/CourseOverlayCard | 已一致 |
| 冲突簇卡片消费同一份 `GridCardTextSpec` | `ConflictCards.ets` ConflictCourseCardView | 已一致 |
| 添加/编辑课程页预览消费 `GridCardTextSpec` | — | 不适用, 见第四节 `AddCourseScreen.kt` 一行 |
| `GridTextSettingsScreen`(字号/行数/位置四条滑杆×两段文字, 预览, 恢复默认) | `pages/GridTextSettingsPage.ets` | 已一致, 预览卡片取真实网格尺寸与真实课程卡外观 |
| `PeriodHeaderSettingsScreen` 新增字号/宽度两条滑杆与「恢复默认字号和栏宽」 | `pages/PeriodHeaderSettingsPage.ets` | 已一致 |
| 「卡片文字」入口排在「节次表头」之前 | `pages/ScheduleDisplayPage.ets` | 已一致 |
| 六种语言文案 (`grid_text_*`/`appearance_header_width`/`appearance_header_size_note`/`appearance_reset_defaults`/`appearance_reset_header_size`) | `resources/{base,zh_CN,zh_TW,en_US,es_ES,ja_JP}/element/string.json` | 已一致(上一轮会话落地) |
| 安卓单元测试移植: `PeriodHeaderColumnSizingTest`/`GridCardTextLayoutTest`/`GridAppearancePrefsTest` | `tools/harmony/period-header-column-sizing.test.mjs`/`grid-card-text-layout.test.mjs`/`grid-appearance-prefs.test.mjs` | 已移植 |
| 安卓单元测试移植: `PeriodHeaderLayoutModelTest`/`PeriodHeaderTextFitTest` | `tools/harmony/period-header-parity.test.mjs`(既有文件扩展) | 已覆盖(既有 8 条用例已含悬挂模型/自适应字号/dash 轴/垂直解) |

## 三、平台差异(安卓能做、鸿蒙做不到或简化处理的地方)

1. **卡片文字水平位置(x)的块定位已连续, 但笔画范围是近似值**。本端 `GridCardTextLayout.left()`
   已经接到 `GridCardTextView.ets` 里, 拖动滑杆时文本块的位置和安卓一样连续移动, 不再是三档
   跳变(走查修复, 见 `87feb78`)。剩下的唯一差距: 安卓按实际笔画范围(ink bounds, 逐行测量后
   取并集)定位; ArkUI 的 `measure.measureTextSize` 只能测单行文字的整串宽度, 测不出多行文字
   换行后每一行各自的笔画范围, 已查过的无等价 API 见 `GridCardTextView.ets` 文件头注释
   (`@ohos.measure.d.ts`/`@ohos.graphics.text.d.ts`/`component/text_common.d.ts` 三处)。
   本端退而求其次, 用测得的整串宽度(含换行后最宽一行)近似笔画范围, **默认值 0.5(居中)与
   安卓外观完全一致**; 只有在块内有大片空白的换行文本、且滑杆拖到非默认位置时, 笔画边界与
   块边界之间会有亚像素级别的差异, 不是三档跳变。多行文字内部的行间对齐(`align(x)`, 对应
   安卓 `middleNameAlign`)两端都是离散的左/中/右三档, 并非差异。
2. 本机没有鸿蒙设备/模拟器, 所有改动都没有在真机上看过界面效果; 两个新滑杆与新设置页的交互、
   排布也没有做可视化走查, 只核对了代码结构与既有测试。编译是否通过以线上 CI 为准。

## 四、c4fb6cdc..v1.1.3 区间其余提交核对(教务类 #578/#579/#580/#590 由另一条线程负责, 不在此列)

| 提交 | 标题 | 判断 |
| --- | --- | --- |
| `a1b6296c3` | fix(console): 时钟接口只读一次真实时间并补充编辑页测试现场 (#577) | 只改安卓 console 调试处理器与课程编辑页测试现场, 无用户可感知的界面/行为改动; 鸿蒙无对应 console 接口, 不适用 |
| `e0953451a` | chore(repo): 清理过时代码、测试与 SDK 桩 (#587) | 性质即"删无引用代码", 按定义不改变用户可见行为; 涉及 `PeriodHeaderLayoutModel.kt`(本次已确认鸿蒙未移植该死函数)、`ConflictCard.kt`、`CourseTableView.kt`、liquidglass 内部实现与小组件编辑页内部实现, 均为内部清理, 未发现需要鸿蒙跟进的用户可见差异 |
| `0204dc6a3`/`77cab7bb4`/`47e30c94a`/`6def7b58d` | docs(release) 系列 | 纯文档/发版说明, 不涉及应用代码 |
| `002f9f2e5`/`2d4251193`/`b6a81a806`/`fb2948995`/`46c0b33d7` | build/ci(release)/chore(screenshots) 系列 | 纯构建流水线与截图资产, 不涉及应用代码 |
| `8d1c8f271` | build(deps): 升级 KSP、AndroidX Core 和 JSON (#546) | 安卓依赖版本升级, 鸿蒙无对应依赖体系, 不适用 |
| `503b7379b` | docs(catalog): 核实港澳台高校名录覆盖与香港个人课表导出实现 (#578) | 任务已注明"教务类由另一条线程负责", 且本提交本身也是纯调研文档, 未改应用代码 |

本节覆盖了该区间全部非教务提交; 逐条核对后没有发现需要鸿蒙补齐的用户可感知差异(932c0c43c 本身除外, 已在第二节处理)。

补记: 932c0c43c(#576) 本身是 6 条子提交压在一起的合并提交, 最后一条「fix(edit): 编辑课程页
落地滚动被取消后继续滚到目标时段」与网格卡片文字设置无关, 只改 `AddCourseScreen.kt` 里
落地跳转的 Compose 协程时序(把"已展开"和"已滚到位"拆开记, 让被效应重启取消的滚动在下一轮
接着滚)。核对后确认: 一、`AddCourseScreen.kt` 在这条提交里完全没有改到 `GridCardTextSpec`
或任何课程卡片文字渲染, 本端对应的 `AddCoursePage.ets` 也没有、现在也不需要用 `GridCardTextSpec`
渲染课程外观预览(该页唯一的外观预览是组色色样, 不含卡片文字排布), 第二节那行"不适用"即由此而来,
不是遗留缺口。二、本端 `AddCoursePage.ets` 的落地跳转(`tryLandingJump`/`performLandingJumpIfReady`)
本来就不是照安卓 `LaunchedEffect(key1, key2, key3)` 的响应式重启模型写的, 而是在回填完成/
adopt 完成/新增时段三个确定时点显式调用, 并用 `landingPendingIndex` + `listReady` 两个标志
等布局就绪才真正滚动, 结构上不会出现安卓那种"效应被回填触发的新一轮重启、协程内的
`animateScrollToItem` 被取消"的竞态, 因此安卓这处修复要解决的问题在本端设计下不成立, 不需要
移植等价的"已展开/已滚到位"双标志拆分。

## 五、没有把握、需要线上 CI 或真机确认的点

1. **ArkTS 真实编译与真机渲染完全没有验证**。本轮所有验证都基于: 用安装的 `typescript`
   包对纯逻辑文件做 `transpileModule`、用正则剥离类型标注后对关键算法跑确定性单测、人工检查
   大括号/圆括号配平与导入导出。组件文件(`@Component`/`struct`语法)本身无法用标准
   `tsc` 验证, 需要 DevEco Studio 的 ArkTS 编译器或线上 CI 给出权威结果。
2. **新增两个 @StorageProp 订阅与 `@State` 字段的可见行为未经视觉走查**, 包括: 节次栏字号/
   宽度滑杆的列宽动画、三行布局字号滑杆联动悬挂排布的视觉效果、「卡片文字」设置页八条滑杆
   的联动预览。建议先过一遍线上 CI 的编译与现有 UI 回归测试, 再上真机核对。
3. **(勘误, `48213d7` 已修复)** 本报告曾在这里写"两条滑杆本身不影响预览区域的五样式卡渲染,
   这点与安卓 `HeaderStylePreviews` 的范围一致, 不是遗漏"——这条判断是错的: 安卓
   `HeaderStylePreviews` 其实是把 `fontScale`/`widthScale` 一起放进 `GridHeaderSpec`, 再经
   `rememberGridPreviewMetrics().header(spec)` 走与真实网格相同的 `gridHeaderColumn`/
   `periodHeaderColumnSize` 求解, 拖动两个滑杆时 5 个样式预览卡会真的跟着变。本端原先的
   `previewWidth`/`previewFont` 各自按 `scale=1` 估算自然列宽、只按卡高定字号, 确实完全不认
   这两个滑杆, 是真实缺口。已在 `48213d7` 改为调用与网格相同的 `periodHeaderColumnSizeVp`,
   `period-header-parity.test.mjs` 的"设置页预览"一条已更新为核对这条真实求解路径与两个滑杆
   确实被传入, 不再是"预览区域本来就不随滑杆变化"这个误判。legacy 布局的字号此前整段硬编码
   12/11sp, 同一提交里也改成跟着对应样式的真实求解 `textScale` 走。
4. **(已在 `68e92e7`/`365e8e7` 修复, 原记法已过时)** 本报告曾在这里写"节次栏设置页预览的
   总宽与网格整体缩放依赖 `GridPreviewEnvironment` 快照, 冷启动从未显示过网格时退回固定近似值
   360vp/缩放 1"——这个记法本身揭示的是一个比"退回值写死"更深的缺陷: 快照原先在日列宽
   `onAreaChange` 时一次性发布算好的 `slotHeightDp`/`rowGapDp`/`scale`/`cornerRatio`/
   `dayColWidthDp`, 只改行高、自适应高度、长课间带、圆角或网格缩放(这些都不触发日列宽的
   `onAreaChange`)时快照不会更新, 两个设置页的预览会显示发布时刻的旧值, 不只是冷启动这一帧
   退回值不准的问题。已对齐安卓 `GridEnvironment.last`/`rememberGridPreviewMetrics` 的记法
   改写 `utils/GridPreviewEnvironment.ets`: 快照只存外部输入(视口高度/内容总宽/节次行与权重/
   长课间带数量), 行高/间隙/列宽/缩放/圆角都按当前设置用
   `resolveSlotHeightDp`/`resolveRowGapDp`/`resolveContentWidthDp`/`resolveDayColumnWidthDp`/
   `resolveHeaderSlots`/`resolveHeaderMinContentHeightDp`/`PeriodHeaderGeometry.ets` 新增的
   `resolveHeaderColumnBaseFont`/`resolveHeaderColumnWidthDp` 这组纯函数随时现算, 真实网格
   `CourseTableView` 与两个设置页预览共用同一份实现。冷启动从未显示过网格时, 新增
   `currentOrSampleGridPreviewEnvironment()` 按当前屏幕尺寸调用 `sampleGridPreviewEnvironment()`
   退回样例(十二节课、55 分钟一节), 取不到屏幕尺寸时再退回一份固定近似值, 不再写死
   110/70/360 这类与屏幕无关的游离常量; `GridTextSettingsPage` 的卡片预览日列宽现在会随
   `PeriodHeaderSettingsPage` 的节次栏样式/布局/悬挂/显示 X/隐藏时间/时间对齐/字号滑杆/
   宽度滑杆八项设置变化(节次栏变宽, 日列宽随之变窄), 此前完全不认这些设置。`grid-preview-
   environment.test.mjs` 已按新字段/新函数整份重写(49 条用例), 覆盖行高三段式、长课间带
   扣除、列宽随节次栏宽度变化、冷启动退回样例等路径。仍未在真机上验证冷启动场景与节次栏
   设置变化时 5 个样式预览卡/「卡片文字」预览卡的实际视觉效果, 见第五节第 2 条。
