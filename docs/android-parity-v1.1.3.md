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

加上本篇报告与基线文件改动所在的那次提交(docs(grid): 安卓 v1.1.3 对照基线改到 6def7b58d,
补写对照报告), `git status --short` 在最后一次提交后为空(工作区干净, 无未提交改动)。

基线从 `c4fb6cdc` 改到 `6def7b58d` 前后, 本仓 `tools/harmony/*.test.mjs` 全量结果完全一致:
1150 项, 1137 通过、12 失败、1 跳过。失败清单逐条比对两次运行完全相同(`feature-parity`、
`jw-target-import-parity`、`jw-update-parity`、`schedule-header-spacing-parity`、
`widget-boundary-family-parity`、`widget-configure-route-parity`、
`widget-week-preview-sample-parity`、ICS 导出扩展字段、GBK2 chrome 几何, 以及三条六语言
文案断言), 说明这 12 项失败与本次基线跨越的提交区间(含 932c0c43c)无关, 是与网格卡片文字/
节次栏这个任务范围正交的既有问题(教务类 jw-target-import/jw-update 已注明由另一条线程负责;
其余为 widget、ICS、通用设置文案等不在本次改动文件列表内的子系统), 不在本轮处理范围, 也
不是基线切换暴露出的新回归。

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
| `GridCardTextLayout.left`(按实际笔画范围连续定位水平位置) | `utils/GridCardTextLayout.ets` left() 已移植但渲染层未使用 | 平台差异, 见第三节 |
| `GridCardText` composable(课程名/副信息共用渲染, 字号叠乘 scale, maxLines 用设置值) | `components/GridCardTextView.ets` | 已一致(普通卡片与冲突簇卡片共用) |
| 普通课程卡 (`CourseOverlayCard`) 消费 `GridCardTextSpec` | `CourseTableView.ets` cardNameLines/cardSubLines/CourseOverlayCard | 已一致 |
| 冲突簇卡片消费同一份 `GridCardTextSpec` | `ConflictCards.ets` ConflictCourseCardView | 已一致 |
| 添加/编辑课程页预览消费 `GridCardTextSpec` | — | 不适用, 见第四节 `AddCourseScreen.kt` 一行 |
| `GridTextSettingsScreen`(字号/行数/位置四条滑杆×两段文字, 预览, 恢复默认) | `pages/GridTextSettingsPage.ets` | 已一致, 预览卡片尺寸简化见第三节 |
| `PeriodHeaderSettingsScreen` 新增字号/宽度两条滑杆与「恢复默认字号和栏宽」 | `pages/PeriodHeaderSettingsPage.ets` | 已一致 |
| 「卡片文字」入口排在「节次表头」之前 | `pages/ScheduleDisplayPage.ets` | 已一致 |
| 六种语言文案 (`grid_text_*`/`appearance_header_width`/`appearance_header_size_note`/`appearance_reset_defaults`/`appearance_reset_header_size`) | `resources/{base,zh_CN,zh_TW,en_US,es_ES,ja_JP}/element/string.json` | 已一致(上一轮会话落地) |
| 安卓单元测试移植: `PeriodHeaderColumnSizingTest`/`GridCardTextLayoutTest`/`GridAppearancePrefsTest` | `tools/harmony/period-header-column-sizing.test.mjs`/`grid-card-text-layout.test.mjs`/`grid-appearance-prefs.test.mjs` | 已移植 |
| 安卓单元测试移植: `PeriodHeaderLayoutModelTest`/`PeriodHeaderTextFitTest` | `tools/harmony/period-header-parity.test.mjs`(既有文件扩展) | 已覆盖(既有 8 条用例已含悬挂模型/自适应字号/dash 轴/垂直解) |

## 三、平台差异(安卓能做、鸿蒙做不到或简化处理的地方)

1. **卡片文字水平位置(x)不是连续滑动**。安卓按实际笔画范围(ink bounds, 逐行测量后取并集)连续
   定位文本在卡片内的水平位置; ArkUI 的 `measure.measureTextSize` 只能测单行文字的整串宽度,
   测不出多行文字换行后每一行各自的笔画范围, 没有等价 API。本端 `GridCardTextLayout.align(x)`
   按安卓同款阈值退化成三档文字对齐(`x<0.25` 左、`x>0.75` 右、其余居中), **默认值 0.5(居中)
   与安卓外观完全一致**; 用户把滑杆拖到非默认位置时, 水平位置按三档跳变而不是连续滑动。
   `left()` 函数本身已经 1:1 移植且有测试覆盖, 只是渲染层暂未使用(需要真实设备上逐行测量
   API 才能用上, 留作后续若鸿蒙补齐该能力再接入)。
2. **「卡片文字」设置页的预览卡片尺寸是固定的代表性值**, 不像安卓 `rememberGridPreviewMetrics`
   那样与真实网格的日列宽、行高逐帧同源。字号/行数/位置三项设置在预览里的效果不受影响,
   只是预览卡片本身的宽高比例未必等于用户当前网格的实际卡片比例。
3. 本机没有鸿蒙设备/模拟器, 所有改动都没有在真机上看过界面效果; 两个新滑杆与新设置页的交互、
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
3. "设置页预览: 同一宽度/字号函数..." 等既有测试仅核对了 `PeriodHeaderSettingsPage.ets`
   既有预览逻辑未被破坏, 没有新增对新两条滑杆预览数值的断言(两条滑杆本身不影响预览区域的
   五样式卡渲染, 预览区域本来就不随字号/宽度滑杆变化, 这点与安卓 `HeaderStylePreviews` 的
   范围一致, 不是遗漏)。
