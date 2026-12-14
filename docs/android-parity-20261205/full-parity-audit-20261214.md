
## 2026-12-14 收尾轮：AddCoursePage 100001 根因修复 + 运行时端到端验收

### 根因（推翻此前 window API 假设）
`AddCoursePage.aboutToAppear` 首个 `await`（window.getLastWindow）之后才调用 `router.getParams()`。
router.getParams 依赖当前路由栈顶 UI context，await 恢复点后调用抛
`100001 Internal error. UI execution context not found.`，被外层 catch 写入 errorMessage
→ 页面顶部红字。日志堆栈 ts:1406:59 正是 getParams 行（此前误判为 window 行）。
inner try/catch 包 window 无效，因为抛点根本在 catch 块之外。

### 修复（4 文件，同口径）
- AddCoursePage / DailyAgendaPage / HolidaySettingsPage / WidgetEditPage：
  `getContext(this)` 与 `router.getParams()` 提前到首个 await 之前同步捕获，
  后续全部使用捕获的 pageContext。
- 全仓扫描确认其余页面无「await 后 getParams」同类缺陷。

### 契约测试修正（getter→方法迁移遗留）
- display-hydration-parity H7/H8：断言改为 `displayTable()` / `renderTimeJson()` 方法形态。
- widget-appearance-v110-parity 两测试：`isWideGridFamily()` 等带括号；
  opacityBaseline 断言改 pageContext。
- check-jw-widget-parity.mjs:106 同步加括号。

### Previewer pipe 输入协议（本轮逆向，官方 web 端 main.js 实证）
- 文本输入：`KeyPress` args 顶层
  `{isInputMethod:false, keyCode, keyAction:0|1, keyString, pressedCodes:[code]}`。
  字母键直接入字；中文 IME 合成路径 previewer 未实现（isInputMethod:true 静默无效）。
- 滚动：`PointEvent` args
  `{x,y,duration:0,button:-1,action:5/6/7,axisValues:[0,±600,0,0],sourceType:1,sourceTool:7}`。
  button 必须 -1（BUTTON_NONE），action 5=AXIS_BEGIN 6=UPDATE 7=END。

### 运行时端到端验收（全部 pipe 驱动，无 GUI 操控）
空态 → 手动创建第一张课表 → EditTablePage 保存 → NoCourseState →
ImportSheet → 手动添加课程 → AddCoursePage 无红字完整渲染（35 节点）→
键入课程名 → 滚动 → 创建课程 → SchedulePage 周视图「周一 1 门」→
今日页「12月14日 周一 第1周 · 1-2节 08:00-09:40」。
子页巡检：我的 8 子页 + 课表管理 5 子页全部渲染正常。
全程日志 100001 计数 = 0。截图 74 张存 /tmp/emu/evidence/。

### 门禁与产物（全部本轮实跑）
- check-arkts.mjs EXIT 0；check-resource-keys PASS 162 keys
- node --test tools/harmony/*.test.mjs：582/582 pass 0 fail
- route/theme/icon/jw-widget parity + audit-fetchjs-diff 全 PASS；git diff --check 通过
- PreviewBuild BUILD SUCCESSFUL 59s；assembleHap BUILD SUCCESSFUL 43s
- unsigned HAP 31,112,921 B（05:31）
- 发布签名 HAP entry-default-signed.hap 31,274,376 B
  SHA-256 bc0f602b78429b3c6f75dfba703ea5e7cfe57d0aa82ce26b7425e28f98b719fe
  hap-sign-tool SHA256withECDSA / sleepy-release.p12+cer+p7b，Sign Hap success
  包内无 MiniDb；agconnect-services.json 在 rawfile（构建期注入，git 已忽略）

### 未完成事项
- AGC 后台提交审核（签名产物已就绪，上传动作待用户执行或明确授权）
- 中文 IME 合成输入为 Previewer 平台限制，真机输入法正常

## 2026-12-14 下午续: 弹窗点击吞噬根因 + 管理页刷新 + 导入落库全链路运行时验收

### 根因 1: HitTestMode.Block 吞掉弹窗全部子节点点击 (68 处 / 21 文件)
- 现象: 导入预览弹窗「确认/取消」、开关、所有弹窗内按钮点击无效; 遮罩(scrim)点击正常。
- 机理: ArkUI `HitTestMode.Block` = 自身可命中、**子节点与兄弟节点都不参与命中测试**。
  弹窗壳 Column 设 Block 后, 壳内 Button/Toggle 的 onClick 全部收不到触摸;
  只有壳外 scrim 的 onClick 生效。之前"确认导入后课程未落库"实为确认键从未被触发。
- 修复: 全仓 68 处弹窗壳 `HitTestMode.Block` → `HitTestMode.Transparent`
  (自身+子节点可点, 兄弟 scrim 仍被壳挡住, 防穿透语义保留)。
  同步更新 5 个契约测试的 Block 断言为 Transparent。
- 运行时验证: 预览弹窗确认键点击 → applyCourseImport 落库 → 自动返回课表管理。

### 根因 2: ManagementPage 一次性快照, 路由返回不刷新
- 现象: 新建/导入课表返回课表管理后, 当前表卡仍显示「暂无课表」。
- 机理: ManagementPage 只在 aboutToAppear 调 getAllTables; tab 组件不随路由返回重建。
  Android 用 viewModel.state 响应式流。
- 修复: ManagementPage 订阅 repo.observeAllTables (仓库已有静态观察者注册表,
  insertTable/deleteTable/setDefault 均 notifyAllTables), aboutToDisappear 退订。
- 运行时验证: 新建空白课表返回 → 当前表卡立即显示表名/周次/课程数。

### 澄清: 「目标课表：新建课表」不是 targetTableId 丢失
- targetTableId 透传正确 (MainPage:437/597 → AddTablePage → ImportSheet @Prop)。
- 显示「新建课表」是因为该表保存时未填名, 落库默认名 = pg_new_table_name =「新建课表」。
  预览副标题 = import_target_table(target.name), 行为与 Android 同口径。

### 附带: SchedulePage.manualAddCourse 顶栏加课对齐
- Android MainActivity Tab.Schedule onManualAdd = navigator.openAddCourse() 直达 AddCourseScreen;
  鸿蒙顶栏 Add 此前走 AddTablePage(addingCourses=true) 是错的, 已改直推 AddCoursePage(当前表)。
  schedule-week-parity 契约同步改写 (NoCourseState 主按钮回调优先 + 次按钮新建流)。

### 运行时全链路 (Previewer pipe, 无 GUI 操控)
建表(保存) → 管理页当前表卡刷新 → 添加课程(addingCourses=true) → 粘贴 sleepy-v1 →
逐组勾选(已选1/共1) → 确认 → 导入预览(目标课表/冲突0/可追加1/两开关) → 确认 →
落库自动返回 → 管理页「1个上课安排」→ 课表页周二 1 门 Physics → 今日页周一无课(正确)。

### 门禁 (本轮全部真实重跑)
```
node check-arkts.mjs                              → EXIT 0
node tools/harmony/check-resource-keys.mjs        → PASS 162 keys
node --test tools/harmony/*.test.mjs              → 582/582 pass 0 fail
check-route-parity / check-theme-parity / check-icon-parity / check-jw-widget-parity → 全 PASS
audit-fetchjs-diff                                → ALL 27 JS TEMPLATES IDENTICAL
git diff --check                                  → OK
./hvigorw assembleHap                             → BUILD SUCCESSFUL 41s
signed HAP: entry-default-signed.hap 31,290,545 B
SHA-256 26b08ae4abbacba7da916ccee15f104405e0d3d99789a923e8e8d41f7adeb466
```

## 2026-12-14 08:00 续 — 深色模式根因修复 + 全主题运行时验收 + 重签

### 根因: Previewer Preferences 原生实现不可用
日志特征 `NativePreferences: GetRealPath: The path can not be relative path` +
`PreferencesJsKit: OnComplete status 27656200`。`getPreferencesSync` 返回的实例
putSync/getSync 均失败 → `setThemeMode('dark')` 写不进, `isDarkMode` 读回默认
system+浅色快照 → isDark 恒 false。选中标记会动(@State themeMode 本地写)但
背景不变, 与用户报告一致。

### 修复: AppPrefs 内存回写缓存 (utils/AppPrefs.ets)
- `memPrefs: Map<string, ValueType>` 进程内镜像。
- `writePref` 先落镜像再尝试原生; `readPref` 原生值等于 fallback 且镜像有键时
  回落镜像; `containsPref` 镜像优先; `clearCurrentTableId`/`clearHolidayTransfers`
  同步清镜像; `getBeforeClassMode` 直读处补镜像回落。
- 真机原生持久化成功时原生值优先, 行为不变; 仅 mock 环境受益。
- 该修复同时救活 Previewer 里所有偏好类交互(语言/提醒/底栏/课表设置等)。

### 运行时验收 (Previewer pipe, PID 94956, 证据 /tmp/emu/evidence/darkfix*+theme2-*+rt-*)
- 深色: 点「深色」→ SleepySubpageScaffold 背景 #FFFEF7FF → #FF141218;
  返回我的/课表页 MainPage 背景 #FF141218、底栏 #FF211F26 (跨页传播成立);
  切回浅色恢复 #FFFEF7FF。证据 darkfix1–5。
- 预设色: 春绿选中卡 #FFB7F397 / 海蓝 #FFD1E4FF / 淡紫 #FFEADDFF,
  未选中卡 surfaceContainer, 互斥正确。证据 theme2-*。
- 底栏: 悬浮 → 756x210 药丸居中 (PillNavigationBar:458); 贴底 → 通栏。
- 界面风格: 液态玻璃 → 指示器 168x96 直出; Material Design 恢复。
- 我的六子页: 提醒(权限诊断四行)/节假日(2026 数据源+映射卡)/小组件(全局外观+高级)/
  通用(语言+高刷+撤回步数)/备份与恢复(三项)/关于(v1.1.0 构建10100) 全部渲染正常。
- 管理四入口: 添加课表(六格式)/添加课程/作息表管理/备份与导出 正常。
- 课表设置: 默认视图三档/显示星期/表头日期/节次时间/最近有课日 正常。
- 教务直连: 选校页 2881 目录 · 357 已支持 · 2524 待验证, 列表+索引+定位+自定义链接正常。

### 门禁 + 产物 (全部本轮真实重跑)
```
node check-arkts.mjs                              → EXIT 0
node tools/harmony/check-resource-keys.mjs        → PASS 162 keys
node --test tools/harmony/*.test.mjs              → 582/582 pass 0 fail
check-route/theme/icon/jw-widget-parity           → 全 PASS (基线 2821323d2)
audit-fetchjs-diff                                → ALL 27 JS TEMPLATES IDENTICAL
git diff --check                                  → OK
./hvigorw assembleHap                             → BUILD SUCCESSFUL 41s675ms
unsigned: 31,131,481 B (08:02)
signed:   entry-default-signed.hap 31,295,878 B
SHA-256 bbdd61cdd1abae810567d64b3611c2c0b68da599583da7bc931243bc7b87651b
```

### 凭证归档
- AGC 三套 API 凭证 + 服务账号私钥已存
  `~/.codex/long-term-memory/credentials/huawei-agc-sleepy.json` (600) 与
  `huawei-sleepy-service-account-private.json` (600, Downloads 原件备份)。
- 发布签名四件套在 repo `material/release/` (gitignored)。
- 上架剩余动作: AGC 后台提交 (API 上传 + 提审), 等用户指令。

## 2026-12-14 08:50 续 — PrefsMirror 统一 + 自定义主题全链路 + 小组件画廊验收

### PrefsMirror 统一 (utils/PrefsMirror.ets 新增)
- 深色修复的内存镜像抽成公共类, 按 preferences 文件名分桶, ValueType 全类型。
- AppPrefs 改走 PrefsMirror(FILE 桶); CustomTheme.ets 的 load/write 接入
  CUSTOM_PREFS_FILE 桶 (原先独立 getPreferencesSync, Previewer 下保存即丢)。
- 真机原生值优先语义不变。

### 自定义主题 UUID mock 兜底 (CustomThemeEditorPage.saveTheme)
- Previewer 的 util.generateRandomUUID 是 mock 返回空串 (ace_strings 实证),
  空 id 被 parseCustomThemes 丢弃 → 保存后网格不出现新主题。
- 空串时回落 `t{Date.now()}_{random}` id; 真机 UUID 正常, 语义不变。
  Android kt:283 同位置用 UUID.randomUUID(), 无此平台问题。

### 运行时验收 (Previewer pipe, 证据 /tmp/emu/evidence/uuid-* + mirror-* + rt-widget*)
- 小组件: 设置页四区(管理入口/全局外观/共享显示/高级) → 管理页空态文案 →
  画廊 5 组(网格/今日/列表/周视图/最近两天) → 今日组展开中/小变体 →
  pin 走 openFormManager, Previewer 无桌面回落 unsupported 提示 (Android 同口径)。
- 自定义主题: 新建卡 → 编辑器(名称/实时预览/三动作) → 选主色取色器弹窗
  (颜色标题+SV面板+Hex+取消/确定) → 取消关闭 → 随机生成 → 保存 →
  网格 7 项「主题 1」落盘并应用(选中卡 primaryContainer) → 点预设卡互斥切换 →
  编辑图标进「编辑主题」 → 删除 → 确认弹窗(回落默认提示) → 确认 →
  网格回 6 项, 主题 1 消失。全链路通过。

### 门禁 + 产物 (全部本轮真实重跑)
```
check-arkts EXIT 0 · resource-keys PASS 162 · 测试 582/582 pass 0 fail
route/theme/icon/jw-widget parity + audit-fetchjs-diff 全 EXIT 0
git diff --check OK · assembleHap BUILD SUCCESSFUL 20s154ms
signed HAP 31,306,013 B (08:52)
SHA-256 1a2dc16664ee4fa1bafc568e42ff5a4ce0ad99f7a56a7b7e3668f3e16a6daa4a
```

## 2026-12-14 续轮：开关视觉刷新全域修复 + 我的页摘要同步

### 根因一：@Builder 按值传参不刷新 Toggle 视觉（运行时实测）
ArkUI @Builder 按值参数在父状态变化后不重建子树；SettingToggleRow 的普通字段
checked 同样不随父重渲染更新。表现为「课表设置/小组件设置全部开关点了不变」。
Android Switch(checked=...) 是重组语义，无此问题。

修复（全部对象字面量引用传参 + 显式 interface，arkts-no-untyped-obj-literals）：
- SettingsCards.SettingToggleRow：checked 改 @Prop，Toggle isOn: $$this.checked（两处）
- ScheduleDisplayPage.ToggleRow/RowSwitch：RowSwitchParams 对象化
- ReminderPage.RowSwitch/ReminderToggleRow/SwitchRow/TableReminderSwitch：
  ReminderRowSwitchParams/ReminderToggleRowParams/ReminderSwitchRowParams/TableSwitchParams
- CalendarImportDialog.ToggleRow：CalendarToggleRowParams（3 调用点）
- AddCoursePage.SwitchRow：AddCourseSwitchRowParams（2 调用点）
- TableReminderPage.TableSwitch：TableSwitchParams
- interface 必须放 @Entry 装饰器之前（装饰器与 struct 之间插声明会报 Decorators are not valid here）

### 根因二：我的页提醒摘要不同步
MinePage 是 @Component：子页返回不触发其 onPageShow；@StorageProp 在 Previewer
跨组件传播不可靠（DBG 实证 AppStorage 已写 true 但子组件不重渲染）。
修复：MainPage.selectTab + onPageShow 双入口 refreshMineReminderSummary()，
mineRefreshVersion 递增 + ForEach key 重建 MinePage（对齐 Android key(targetState)
整组重建 + MineScreen.kt:97-99 重组直读 AppPrefs.isReminderEnabled）。
ReminderPage.onMasterToggle 三处写库走 AppPrefs.setReminderEnabled 静态（内部 Published）。

### 根因三：PrefsMirror 批量脚本断头 import（3 处）
HolidayReminderPolicy/HolidayManager/PeriodHeaderFormatter/CourseNotificationScheduler
的 import { PrefsMirror } 被插进未闭合 import 块中间，node 装载器报 from is not defined。
已全部移到闭合 } from 之后。check-arkts 不查 import 语义，契约测试才暴露。

### 运行时验收（pipe 真实点击，证据 /tmp/emu/evidence/fix*）
- 课表设置「显示视图切换栏」true→false 即时翻转，重进页面 false 持久化
- 小组件设置「统一课程底色」false→true 即时翻转
- 提醒 master ON：子开关组展开，重进保持；我的页摘要 已关闭→已开启
- 提醒 master OFF：我的页摘要 已开启→已关闭（同页签直接点击路径亦通过）

### 门禁（本轮最终真实输出）
node check-arkts.mjs → EXIT 0
node tools/harmony/check-resource-keys.mjs → PASS 162 keys
node --test tools/harmony/*.test.mjs → 582/582 pass 0 fail
route/theme/icon/jw-widget parity + audit-fetchjs-diff → 全 EXIT 0
git diff --check → OK
assembleHap → BUILD SUCCESSFUL 48s
signed HAP 31,377,080 B SHA-256 2026a782b76be48216ac6b020dee030dbae5e71a257b8b6a5e27dccc3af5e3ce

### 契约测试同步（语义升级，非放宽）
GS-B3 接受 $$this.checked 并新增 @Prop 断言；AC15/RU-H3/H4/H6/TR-H4/RC5/RC13/S1
的签名与调用点断言改为 interface 对象字面量形态。
