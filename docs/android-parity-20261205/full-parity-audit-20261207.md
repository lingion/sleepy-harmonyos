# Sleepy HarmonyOS 全页面对齐审计 — 2026-12-07

## 真源与范围

- Android 真源：`/Users/lingion_k/sleepy` @ `7eacabfde103b15f88a03a60e5d51a284afa7787`。
- Harmony 仓库：`/Users/lingion_k/Desktop/harmonyos/Sleepy`。
- 路由真源：`SleepyRoutes.kt` 与 `SleepyNavigator.kt`。

## 路由层结论

Android 声明 27 条路由，其中 `License` 是兼容旧栈的历史路由，现指向 `AboutScreen`；Harmony 已移除独立 `LicensePage`，由 About 页承载开源声明，语义一致。

Android `Main`、`AddTable`、`AddCourseEntry`、`AddCourse`、`AllTables`、`CreateTable`、`CreatePeriodTable`、`CourseList`、`EditTable`、`Appearance`、`PeriodHeaderSettings`、`ScheduleDisplay`、`Backup`、`TableHoliday`、`General`、`Holiday`、`Export`、`TableReminder`、`Reminder`、`About`、`WidgetManagement`、`WidgetSettings`、`WidgetGallery`、`WidgetEdit`、`PeriodTables`、`PeriodEdit` 均有 Harmony 独立路由或主内嵌页承接，无缺失路由。

`CreateTable`、`AddCourseEntry`、`CreatePeriodTable`、`TableHoliday` 通过参数复用编辑或导入页，`Main` 的四个 Tab 在 `MainPage` 内嵌。

## 本轮已修

| 差异 | Android 证据 | Harmony 修复 |
|---|---|---|
| `updateNoticeVisible` 未声明导致编译失败 | `SleepyNavHost.kt:162,616,957,976` | `MainPage.ets` 增加 `@StorageProp('sleepy_update_notice_visible')` |
| 底栏 Mine 更新点被硬编码关闭 | `SleepyNavHost.kt:616`：`badge = updateNoticeVisible && it == Tab.Mine` | `orderedNavItems()` 只对固定 Mine 项设置真实 badge |
| 宽屏 Rail Mine 点被硬编码关闭 | `SleepyNavHost.kt:694,719,743` | `railPlain(3)` 和 `railCapsule(3)` 使用真实状态 |
| `MineGroup` 尾随 Builder 不合法导致构建失败 | Android 设置分组直接组合 Surface/Column | 移除伪 Builder 包装，改为显式 Column 分组 |

## 当前验证

```bash
node check-arkts.mjs
node --test tools/harmony/feature-parity.test.mjs
node tools/harmony/check-jw-widget-parity.mjs
./hvigorw assembleHap --mode module -p product=default
```

四项全部通过。构建产物为 `entry-default-unsigned.hap`，因当前 `build-profile.json5` 无签名配置，仅可作为 Previewer 与编译验证，不是上架产物。

## AGConnect 与设备

- `/Users/lingion_k/Downloads/agconnect-services.json` 原始 SHA-256：`36e690dc4ba90d6d4254cb294fcdef7efc6599384a74ce320ae57bd358455100`。
- 工程 rawfile 原始 SHA-256：`36e690dc4ba90d6d4254cb294fcdef7efc6599384a74ce320ae57bd358455100`，与 Downloads 原始文件逐字节一致。
- 语义字段核对：`project_id=101653523866025040`，`app_id=6917623653930997912`，`client_id=2098860641849709120`，`package_name=com.lingion.sleepy`。
- `EntryAbility.onCreate` 已调用 `initialize(this.context, AGConnectConfig.load(this.context))`，初始化失败降级日志。
- `.gitignore` 已补 `*.pem`、`/material/` 与 rawfile AGConnect 配置，防止把本机签名与云服务凭据误入库。

DevEco Previewer 实际运行中：`Previewer` PID `45881`，DevEco 日志记录 `00:37:28 preview complete`。独立 `hdc list targets` 不能代表 DevEco Previewer；此前本地误杀 hdc 守护进程导致 IDE 设备通道短暂重启，IDE 已重新接管。

## 发布签名

当前仓库只有 OpenHarmony 调试材料：`material/debug.p12`、`material/debug_profile.p7b`、根/子 CA，另有根目录 `3.pem`。未发现发布级 `.p12`、`.p7b` 或正式签名配置；根目录 `3.pem` 是 OpenHarmony Application Profile Debug 证书，不能当作上架签名。

`build-profile.json5` 没有 `signingConfigs`，`assembleHap` 产出 unsigned HAP。上架前必须在 AGC 取正式发布证书与 Profile，配置签名后重新构建并用 `hnpkgtool` 或 DevEco 校验签名身份。当前版本 `10069 / 1.0.69` 与 Android 最新 tag `v1.0.69` 一致。

## 2026-12-07 复核

Android `7eacabfde` 为唯一真源。已确认手动加课走 `pages/imports/AddTablePage`；色相条为连续渐变；导出页有小爱入口；课表工具栏按 Android 触控尺寸分支处理；假期按钮、编辑页返回行为、今日底部补偿、我的页三组设置和 About 调试解锁均已修复。

九条门禁全部通过：ArkTS 检查、六语言资源键、27 条路由闭合 26 页、72 个媒体资源与 62 个纯 SVG、feature parity、教务与 15 个小组件、27 个教务 fetch 模板逐字一致、专项修复验证和 HAP 构建。

2026-12-08 新增主题排版门禁。Android 19 个排版 token 与 Harmony 完全一致，重点修正 `labelSmall`、`bodyLarge`、`titleMedium`、`displaySmall` 行高/字号，以及管理页入口标题、副标题和当前课表卡文字的显式行高。所有静态源码检查必须在最终构建前重新执行。

Previewer PID 74383 仍加载 22:02:05 的 `modules.abc`，最新 HAP 是 22:50:55。必须由 DevEco 触发 Previewer 刷新后才能看到最新构建。Previewer 只能静态验证入口，不能替代深层页面交互验收；本机无正式发布证书和 Profile，当前 unsigned HAP 不能上架。

## 2026-12-08 最终复核
- Android HEAD：`7eacabfde103b15f88a03a60e5d51a284afa7787`；Harmony HEAD：`7af5ebdcf3599bfdc1a49ef7a8a3edb31c6074d4`，保留全部未提交变更。
- 新增 `check-theme-parity`：Android 15 个 Material 排版 token 加 4 个 Sleepy 自定义 token，共 19 项与鸿蒙逐项一致；修正 `labelSmall`、`bodyLarge`、`titleMedium`、`displaySmall`，补齐 `displayLarge`、`displayMedium`、`headlineLarge`。管理页入口标题、副标题和当前课表卡文字补显式行高。
- 全部 10 条源码门禁通过：ArkTS、六语言资源键、feature parity、27 条 Android 路由闭合 26 页、图标资源、27 个教务 fetch 模板、教务与小组件、专项修复、19 项排版、验证脚本。
- 当前源码 `assembleHap` 成功，产物 `entry-default-unsigned.hap`，SHA-256 `958e1077a02016867d32bad7b4a8ac1282b805d56497ecd1aff1d85bf7441b07`，26841349 字节。构建警告无签名配置。
- AGConnect：Downloads 与工程 rawfile 文件 SHA-256 均为 `36e690dc4ba90d6d4254cb294fcdef7efc6599384a74ce320ae57bd358455100`；project_id `101653523866025040`，app_id `6917623653930997912`，client_id `2098860641849709120`，package_name `com.lingion.sleepy`。EntryAbility 已接入 `AGConnectConfig.load`。
- Previewer PID `24199` 监听 `127.0.0.1:40004`，加载 `/pages/MainPage`，日志在 `2026-12-08 01:12:11` COMPILE_SUCCEED，`01:12:14` preview complete / FINISHED。Previewer 渲染日志记录 1080x2340 有效帧。桌面截图仅拍到 macOS 启动画面，因此不能替代视觉复核。
- 上架边界：当前 unsigned HAP 不能提交市场；必须有 AGC 发布证书与 Profile、配置签名后重新构建并验证签名。深层交互与真实设备验收也未完成。
