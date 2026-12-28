# 安卓 v1.1.3 对照报告 — 网格卡片文字与节次栏可调字号/行数/位置/宽度

本报告对照的安卓基线为标签 v1.1.3（提交 6def7b58d）。主体改动对应安卓 PR #576
「网格卡片文字与左侧节次栏可调字号、行数、位置和宽度」。验证情况：由线上 CI 验证。

## 一、逐条对照

对照范围：安卓 PR #576 涉及的全部文件（含网格卡片文字、节次栏宽度字号、按实际绘制字号求
列宽的修复、设置页预览与网格同尺寸四部分），以及 `c4fb6cdc..v1.1.3` 区间内其余提交（见
第二节）。

| 安卓行为 | 本端实现位置 | 状态 |
| --- | --- | --- |
| `GridCardTextSpec`/`GridTextSpec` 数据模型, 默认值=改动前固定外观 | `utils/GridCardTextSpec.ets` | 已一致 |
| `grid_name_*`/`grid_sub_*` 八键读写, 范围/默认值/越界收口 | `utils/GridCardTextSpec.ets` getGridCardText/setGridCardText | 已一致, 见 `grid-appearance-prefs.test.mjs` |
| `period_header_font_scale`/`width_scale` 读写 (0.7~1.5, 默认 1) | `utils/PeriodHeaderFormatter.ets` | 已一致 |
| 八键一次写入只广播一次版本号 | `GridCardTextSpec.ets` setGridCardText → `STORAGE_KEY_GRID_CARD_TEXT_VERSION` | 已一致 |
| 备份/恢复/跨端迁移: 新增键的类型声明 | `utils/MigrationPackage.ets` ANDROID_PREF_TYPE_LINES | 已一致 |
| 备份/恢复: 恢复后重新发布, 订阅者立即刷新 | `utils/GridCardTextSpec.ets` publishGridCardTextPrefs + `pages/BackupPage.ets`/`entryability/EntryAbility.ets` | 已补齐 |
| `PeriodHeaderColumnSizing.solve`(列宽/字号取舍, 46dp 下限/0.55 下限字号/0.35 宽度上限) | `utils/PeriodHeaderGeometry.ets` solvePeriodHeaderSize | 已一致, 见 `period-header-column-sizing.test.mjs` |
| `PeriodHeaderColumnSizing.maxTextScale`(行高可放大上限, 三行/legacy 两套口径) | `PeriodHeaderGeometry.ets` maxHeaderTextScale | 已一致 |
| `GridMetrics.gridHeaderColumn`(字号/宽度滑杆汇合, 三行按实际字号重新实测列宽) | `components/CourseTableView.ets` headerColumnSize/headerColumnFont, 与 `utils/PeriodHeaderGeometry.ets` resolveHeaderColumnBaseFont/resolveHeaderColumnWidthDp 共用 | 已一致 |
| legacy 两行渲染 `textSize = scale * textScale` | `CourseTableView.ets` legacyInk/legacyHideScale/LegacyHead | 已一致 |
| `GridCardTextLayout.subMaxHeight/tops/align` | `utils/GridCardTextLayout.ets` | 已一致, 见 `grid-card-text-layout.test.mjs` |
| `GridCardTextLayout.left`(按实际笔画范围连续定位水平位置) | `utils/GridCardTextLayout.ets` left() + `components/GridCardTextView.ets` | 平台差异: ArkUI 的文字测量接口测不出多行文字换行后每一行各自的笔画范围, 只能测整串文字的宽度; 本端用测得的整串宽度(含换行后最宽一行)近似笔画范围。默认居中位置(0.5)与安卓外观完全一致, 用户只有在文字块内有大片空白的换行文本、且把水平滑杆拖到非默认位置时, 才会看到文本块边界与安卓实际笔画边界之间亚像素级的差异 |
| `GridCardText` composable(课程名/副信息共用渲染, 字号叠乘 scale, maxLines 用设置值) | `components/GridCardTextView.ets` | 已一致(普通卡片与冲突簇卡片共用) |
| 普通课程卡 (`CourseOverlayCard`) 消费 `GridCardTextSpec` | `CourseTableView.ets` cardNameLines/cardSubLines/CourseOverlayCard | 已一致 |
| 冲突簇卡片消费同一份 `GridCardTextSpec` | `ConflictCards.ets` ConflictCourseCardView | 已一致 |
| `GridTextSettingsScreen`(字号/行数/位置四条滑杆×两段文字, 预览, 恢复默认) | `pages/GridTextSettingsPage.ets` | 已一致: 预览卡片的底色/文字色取自真实课程卡的取色规则, 尺寸(行高/间隙/日列宽/缩放/圆角)取自真实网格当前设置; 日列宽会随节次栏的样式/布局/字号/宽度等设置变化 |
| `PeriodHeaderSettingsScreen` 新增字号/宽度两条滑杆与「恢复默认字号和栏宽」 | `pages/PeriodHeaderSettingsPage.ets` | 已一致: 拖动两个滑杆时, 5 个样式预览卡的列宽与字号会跟着与真实网格相同的求解结果变化 |
| 「卡片文字」入口排在「节次表头」之前 | `pages/ScheduleDisplayPage.ets` | 已一致 |
| 六种语言文案 (`grid_text_*`/`appearance_header_width`/`appearance_header_size_note`/`appearance_reset_defaults`/`appearance_reset_header_size`) | `resources/{base,zh_CN,zh_TW,en_US,es_ES,ja_JP}/element/string.json` | 已一致 |
| 安卓单元测试移植: `PeriodHeaderColumnSizingTest`/`GridCardTextLayoutTest`/`GridAppearancePrefsTest` | `tools/harmony/period-header-column-sizing.test.mjs`/`grid-card-text-layout.test.mjs`/`grid-appearance-prefs.test.mjs` | 已补齐 |
| 安卓单元测试移植: `PeriodHeaderLayoutModelTest`/`PeriodHeaderTextFitTest` | `tools/harmony/period-header-parity.test.mjs` | 已补齐 |

添加/编辑课程页（`AddCoursePage.ets`）不消费 `GridCardTextSpec`：安卓对应的 `AddCourseScreen.kt`
同样没有改到课程卡片文字渲染，该页唯一的外观预览是组色色样，不含卡片文字排布，两端在这一点
上本就没有需要对照的行为。

## 二、c4fb6cdc..v1.1.3 区间其余提交核对

| 提交 | 标题 | 判断 |
| --- | --- | --- |
| `a1b6296c3` | fix(console): 时钟接口只读一次真实时间并补充编辑页测试现场 (#577) | 只改安卓 console 调试处理器与课程编辑页测试现场, 无用户可感知的界面/行为改动; 鸿蒙无对应 console 接口, 不适用 |
| `e0953451a` | chore(repo): 清理过时代码、测试与 SDK 桩 (#587) | 性质即"删无引用代码", 不改变用户可见行为; 涉及 `PeriodHeaderLayoutModel.kt`(鸿蒙未移植该函数)、`ConflictCard.kt`、`CourseTableView.kt`、liquidglass 内部实现与小组件编辑页内部实现, 均为内部清理, 没有需要鸿蒙补齐的用户可见差异 |
| `928444397` | feat(jw): 新增 Ellucian Banner（美/加高校）教务适配器 (#579) | 已移植: `jw/JwBannerParser.ets` 解析 Banner 课表, 补上 McGill/Saint Mary's 候选学校, 见 `jw-banner-parser.test.mjs` |
| `be71f0305` | feat(jw): 新增 Stud.IP（德语区高校）教务适配器 (#580) | 已移植: `jw/JwStudIpParser.ets` 解析 Stud.IP 课表, 补上 Hannover/Oldenburg 候选学校, 见 `jw-studip-parser.test.mjs`/`jw-studip-fetch.test.mjs` |
| `43e56822c` | fix(jw): 修复超星学生端导入 (#590) | 已移植: 超星综合教务取课表接口对学生账号缺失或拒绝时, 改走学生端路径 queryKbForXsd + sdpkkbList 取参数与课表, 见 `jw-chaoxing-fetch.test.mjs` |
| `43e56822c` | fix(jw): 修复玻璃主题教务网页被状态栏遮挡 (#590) | 平台差异: 鸿蒙端主窗口从未进入全屏/沉浸式布局, 教务网页视口本身就止于状态栏下沿, 不存在安卓那个"网页被状态栏遮挡"的问题, 没有对应代码要改; 用户看到的区别是鸿蒙端教务网页从一开始就不会被状态栏遮挡, 补了一条回归测试锁定这一事实, 见 `jw-webview-statusbar.test.mjs` |
| `503b7379b` | docs(catalog): 核实港澳台高校名录覆盖与香港个人课表导出实现 (#578) | 纯调研文档, 不涉及应用代码 |
| `0204dc6a3`/`77cab7bb4`/`47e30c94a`/`6def7b58d` | docs(release) 系列 | 纯文档/发版说明, 不涉及应用代码 |
| `002f9f2e5`/`2d4251193`/`b6a81a806`/`fb2948995`/`46c0b33d7` | build/ci(release)/chore(screenshots) 系列 | 纯构建流水线与截图资产, 不涉及应用代码 |
| `8d1c8f271` | build(deps): 升级 KSP、AndroidX Core 和 JSON (#546) | 安卓依赖版本升级, 鸿蒙无对应依赖体系, 不适用 |

本节覆盖了该区间全部提交；逐条核对后，除上表列出的四项教务适配器/修复已移植、一项为平台
差异外，没有发现其余需要鸿蒙补齐的用户可感知差异。

## 三、没有把握、需要线上 CI 确认的点

1. ArkTS 真实编译与真机渲染未经验证, 以线上 CI 的编译结果为准。
2. 节次栏「卡片文字」设置页新增滑杆与五个样式预览卡的联动效果未经真机视觉走查, 只核对了
   代码结构与自动化测试。
