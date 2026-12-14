# Sleepy for HarmonyOS v1.1.0

> The HarmonyOS port catches up to the Android v1.1.0 feature line: per-widget appearance, encrypted web previews, safer course editing, and a fuller academic-import pipeline.

## What's New

### Per-widget appearance controls

All 15 widget variants now take their own background opacity and color. The default follows the app theme; the widget editor offers preset colors and a custom palette with up to 12 saved colors, and the live preview sits above the controls. Today and Two-Day widgets can switch between course bars and color markers and toggle the remaining-course capsule. Ported from Android v1.1.0, which carries forward contributor @PE884818's Today-widget opacity work (upstream PR #505, extended to all variants in #510).

### Encrypted timetable web previews

The share sheet and the export page can create a web-preview link. Timetable data is compressed and encrypted with AES-128-GCM before it goes into the link, so the URL carries an encoded token rather than readable timetable text. Open it in a browser to view the shared timetable.

### Restore automatic group colors

If a course has a custom group color, the course editor can reset it to the automatic palette. The change applies when you save; leaving without saving discards the draft.

### Xiaoai course-table export

The export page can hand the current timetable to Xiaoai Course Table through a deep link, including period times. When Xiaoai is not installed, the page says so instead of failing silently.

### Academic-import diagnostics

When an import fails or returns zero courses, the import flow shows a report dialog with an error classification, a copyable report, a QQ-group shortcut, and a full diagnostic package export (page frames, storage, links, network replay) saved as a ZIP for troubleshooting.

### Import into a chosen timetable

Academic imports and updates can target an existing timetable. The preview uses that table's own term dates and period times, and the update diff is computed from the same preview. Import drafts survive leaving the flow and resume at the step you left.

## Improvements and Fixes

- Week navigation: gesture-based week changes sync the selected week after the transition settles; arrows use a 300 ms ease without the old edge stretch. A cross-week drag keeps the card under your finger, and a cancelled page turn returns the floating card to its origin.
- Long-press course menus measure their full width before expanding; in the rightmost visible column the edit and delete actions stack vertically instead of clipping.
- Settings text no longer goes missing. Hundreds of string keys were referenced but undefined at runtime across the six languages; every referenced key now resolves, including reminder previews and widget labels. English and Spanish school-location counts use proper plurals.
- Switches in settings, reminders, display options, and the course editor flip visually the moment you tap them, and the Mine page summaries refresh when you return to the tab.
- Opening the course editor no longer shows an internal-error banner; route parameters are read before the first async call.
- Creating a timetable and leaving without saving removes the temporary table and restores your previous default. Saving is guarded against double taps.
- Course-group replacement, single-occurrence edits, and draft saves are atomic now: a failed write rolls back rather than leaving half-applied data.
- The Mine page groups entries under Appearance & Display, Reminders & Schedule, General & Data, and About, each with a status summary. Schedule Display uses collapsible sections, and subpages share consistent top bars and scrolling.
- Holiday settings match the Android layout: year data-source card, transfer-mapping accordions, date management, and orphan cleanup.
- Material-style date and time pickers, filled text fields, range sliders, and dialog shells follow the Android geometry.
- WakeUp share links keep period times, week count, and source metadata. ICS export anchors the term Monday, aligns UNTIL weekdays, and merges same-course events.
- The home page no longer shows an update banner; update notices follow the Android placement on the Mine and About path.
- Opening an existing period table shows an "Edit period table" title; the About page drops its duplicated "Version information" heading; the widget editor preview stays above its controls.

## Known Limitations

- Widget appearance has not been verified on a physical-device matrix covering different wallpapers, launchers, and screen sizes. Actual rendering can vary by launcher.
- Opening a web-preview link requires a browser and an internet connection.

## Verification

- Contract tests: 582 pass / 0 fail (`node --test tools/harmony/*.test.mjs`). ArkTS static check clean; 162 literal resource keys resolve in all 6 locales; 27 Android routes map to 26 registered pages; 27 academic fetch JS templates are byte-identical to Android.
- Build: versionName 1.1.0, versionCode 10100. The HAP is signed with the AGC release certificate and release profile.
- Asset: `entry-default-signed.hap`, 31,446,028 bytes, SHA-256 `71629fcb2868c231477abc7473b530edabf2ce393a8b7a0d1314af945fa89563`.
- Ported baseline: Android v1.1.0 (upstream contributors @PE884818 and @jim139129). No external PRs were merged in this repository for this release.

---

# Sleepy for HarmonyOS v1.1.0

> 鸿蒙版追平 Android v1.1.0 功能线：小组件独立外观、加密网页预览、更稳的课程编辑，以及更完整的教务导入链路。

## 新增功能

### 小组件独立外观配置

15 种小组件变体现在都能单独设置背景不透明度和底色。默认跟随应用主题；编辑页提供预设色和最多保存 12 个颜色的自定义色板，实时预览放在控制项上方。今日和双日小组件可以在课程条与颜色标记之间切换，并控制剩余课程胶囊的显隐。移植自 Android v1.1.0，其中今日小组件的不透明度能力源自贡献者 @PE884818（上游 PR #505，#510 扩展到全部变体）。

### 加密课表网页预览

分享弹窗和导出页可以生成网页预览链接。课表数据先压缩、再用 AES-128-GCM 加密后编码进链接，URL 里是编码后的令牌，没有可读的课表文本。用浏览器打开即可预览。

### 恢复课程组色的自动配色

课程设置过自定义组色后，课程编辑页可以把它重置回自动配色。保存时生效；直接离开会丢弃草稿。

### 小爱课程表导出

导出页可以通过深链把当前课表（含节次时间）交给小爱课程表。未安装小爱时会明确提示。

### 教务导入诊断

导入失败或解析出 0 门课时，导入流程会弹出报告对话框：错误分类、可复制的报告文本、QQ 群快捷入口，以及完整诊断包导出（页面帧、存储、链接、网络回放），保存为 ZIP 便于排查。

### 导入到指定课表

教务导入和更新可以选择已有课表作为目标。预览使用目标课表自己的学期日期和节次时间，更新差异也基于同一份预览计算。导入草稿在离开流程后保留，回来时从上次所在步骤继续。

## 改进与修复

- 翻周：手势翻周在切换动画稳定后再同步选中周；箭头翻周使用 300 毫秒缓动，去掉了旧的边界拉伸。跨周拖课时卡片持续跟手，边缘翻页被取消时浮动卡回到原位。
- 课程长按菜单展开前按实际总宽度测量；位于最右侧可见列时，「调整本次」「删除本次」改为上下排列，避免裁切。
- 设置文案缺失修复。此前有数百个字符串键在六种语言里被引用却未定义，运行时直接消失；现在所有被引用的键都能解析，包括提醒预览和小组件标签。英语和西班牙语的学校位置数量使用正确的复数形式。
- 设置、提醒、显示选项和课程编辑里的开关点击后立即翻转显示；回到「我的」页签时摘要会刷新。
- 打开课程编辑页不再出现内部错误红字；路由参数在首个异步调用之前读取。
- 新建课表后未保存直接离开，会删除临时课表并恢复此前的默认课表；保存有防重复点击保护。
- 课程组替换、单次课程编辑和草稿保存改为原子写入：写入失败会回滚，留下半套数据的情况没有了。
- 「我的」页按「外观与显示」「提醒与日程」「通用与数据」「关于」分组，每组带状态摘要；「课表显示」改为分组折叠；各级子页统一顶栏和滚动行为。
- 假期设置页对齐 Android 布局：年份数据源卡、调休映射折叠组、日期管理、孤儿数据清理。
- Material 风格的日期与时间选择器、填充式输入框、区间滑条和对话框壳按 Android 几何实现。
- WakeUp 分享链接保留节次时间、总周数和来源信息；ICS 导出以学期周一为锚点、对齐 UNTIL 星期并合并同课事件。
- 首页不再显示更新横幅；更新提示按 Android 的位置放在「我的」和「关于」链路。
- 打开已有作息表时标题显示「编辑作息表」；关于页去掉重复的「版本信息」标题；小组件编辑预览保持在控制项上方。

## 已知限制

- 小组件外观尚未完成覆盖不同壁纸、启动器和屏幕尺寸的真机矩阵验收，实际显示效果可能因启动器而异。
- 打开网页预览链接需要浏览器和网络连接。

## 验证

- 契约测试：582 通过 / 0 失败（`node --test tools/harmony/*.test.mjs`）。ArkTS 静态检查通过；162 个字面量资源键在 6 种语言全部解析；27 条 Android 路由映射到 26 个注册页面；27 个教务抓取 JS 模板与 Android 逐字一致。
- 构建：versionName 1.1.0，versionCode 10100。HAP 使用 AGC 发布证书与发布 Profile 签名。
- 资产：`entry-default-signed.hap`，31,446,028 字节，SHA-256 `71629fcb2868c231477abc7473b530edabf2ce393a8b7a0d1314af945fa89563`。
- 移植基线：Android v1.1.0（上游贡献者 @PE884818、@jim139129）。本仓库本版本没有合入外部 PR。
