<p align="center">
  <img src="docs/logo.png" width="120">
</p>

<h1 align="center">Sleepy · 轻课表 HarmonyOS</h1>

<p align="center">
  Sleepy is a free, ad-free, open-source university timetable app. This repository provides the native HarmonyOS version, built with ArkTS + ArkUI on StageModel, with local-first timetable storage.<br>
  Sleepy 轻课表是一款免费、无广告的开源大学生课程表。本仓库提供独立发布的 HarmonyOS 原生版，课表本地优先保存，支持课程管理、教务导入与桌面卡片。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-HarmonyOS%20NEXT-0A59F7?style=flat-square" alt="HarmonyOS NEXT">
  <img src="https://img.shields.io/badge/lang-ArkTS-ff7b00?style=flat-square" alt="ArkTS">
  <img src="https://img.shields.io/badge/UI-ArkUI-0A59F7?style=flat-square" alt="ArkUI">
  <a href="https://github.com/lingion/sleepy-harmonyos/releases"><img src="https://img.shields.io/badge/version-1.1.3-success?style=flat-square" alt="Version"></a>
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=flat-square" alt="License">
  <img src="https://img.shields.io/badge/SDK-6.0.1%2821%29-green?style=flat-square" alt="SDK">
  <img src="https://img.shields.io/badge/QQ群-1063407652-12B7F5?style=flat-square&logo=tencentqq&logoColor=white" alt="QQ 群">
</p>

<p align="center">
  <a href="https://sleepy.is-my.app/">中文官网</a> · <a href="https://sleepy.is-my.app/en/">English website</a> · <a href="https://sleepy.is-my.app/preview">在线体验</a> · <a href="https://github.com/lingion/sleepy">Android 版</a> · <a href="https://github.com/lingion/sleepy-ios">iOS 版</a>
</p>

---

> [!IMPORTANT]
> **安装渠道**：Sleepy HarmonyOS 版已在华为应用市场（AppGallery）上架（v1.1.0.3，覆盖**全球 199 个国家/地区**）。v1.1.3 的安装包已发布在 [GitHub Release v1.1.3](https://github.com/lingion/sleepy-harmonyos/releases/tag/v1.1.3)，应用市场的上架情况以应用市场页面为准；可下载已签名 `.hap` 侧载，或源码构建安装，见下方[构建 & 安装](#构建--安装)。包名 `com.lingion.sleepy`，要求 HarmonyOS NEXT（SDK 6.0.1(21) 起，phone / tablet / 2in1）。

> **同属一个产品**：本仓库是 Sleepy 的 HarmonyOS 原生实现。Android 原生版在独立仓库 [lingion/sleepy](https://github.com/lingion/sleepy) 维护（Kotlin + Jetpack Compose），iOS 原生版在 [lingion/sleepy-ios](https://github.com/lingion/sleepy-ios)（Swift + SwiftUI + WidgetKit），网页版在 [lingion/sleepy-web](https://github.com/lingion/sleepy-web)。跨平台迁移可选择双方版本支持的 WakeUp JSON / ICS 等交换格式，并核对导入结果；本仓版本号跟随 Android 线上最新发布对齐。

---

## 截图一览

<p align="center">
  <img src="docs/screenshots/01-schedule-grid.png" width="240">
  <img src="docs/screenshots/02-today.png" width="240">
  <img src="docs/screenshots/03-management.png" width="240">
</p>

<p align="center">
  <img src="docs/screenshots/04-mine.png" width="240">
  <img src="docs/screenshots/05-mine-floating-dock.png" width="240">
  <img src="docs/screenshots/06-add-course.png" width="240">
</p>

<p align="center">
  <img src="docs/screenshots/07-school-select.png" width="240">
  <img src="docs/screenshots/08-import-preview.png" width="240">
  <img src="docs/screenshots/09-color-picker.png" width="240">
</p>

<p align="center">
  <img src="docs/screenshots/10-appearance.png" width="240">
</p>

<p align="center">
  <sub>HarmonyOS NEXT · DevEco Previewer 实拍 · 1280×2832 · com.lingion.sleepy v1.1.0（网格课表 / 今日 / 课表管理 / 我的 / 悬浮底栏 / 手动加课 / 学校选择 / 导入预览 / 取色器 / 外观与主题）</sub>
</p>

---

## 概要

| 项 | 值 |
|---|---|
| 包名 | `com.lingion.sleepy` |
| SDK | `6.0.1(21)`，StageModel，ArkTS 严格模式 |
| 设备 | phone · tablet · 2in1 |
| 语言 | zh-CN · zh-TW · en · ja · es |
| 当前版本 | 1.1.3 (10105)，跟随 Android 线上最新 |
| 许可 | GPL-3.0，与 Android / iOS 版相同 |

课表以本地优先方式保存在设备上的 relationalStore 数据库，日常查看与编辑可离线使用，无需注册账号。教务导入会访问学校站点，节假日数据与更新检查需要联网；唯一的第三方运行时依赖是华为 AGConnect 基础库（`@hw-agconnect/hmcore`），用户同意隐私政策后才初始化；未集成分析或崩溃上报 SDK。

---

## 三视图

课表页提供周视图和网格视图，顶部 SegmentedSwitcher 切换；今日课程在底部「今日」标签页。

| 视图 | 说明 |
|---|---|
| **周视图**（按天归组的课程列表） | 横向时间轴，展示整周课程 |
| **网格视图**（时间网格 · 课程色块） | 经典课程表布局，冲突课程叠层轮换 |
| **今日**（底部 Tab） | 只看今天有哪些课 |

特性：

- 左/右滑周切换器，实时算周次
- 课程按「起止周 + 单双周 + 起止节」自动过滤当前周
- 点击课程卡片弹出详情底部弹窗
- 网格晚间无课自动收起，双指捏合缩放行高，午晚餐时段自动出分隔带
- 长按拖到屏幕左右缘出预览条，驻留翻页（EdgePeek）

---

## 多课表管理

可同时管理多张独立课表，每张表拥有自己的节次时间表、开学日期和最大周数。作息表（节次时间表）独立管理，可被多张课表共用。

「我的」顶部统计卡可进入全部课表或课程清单；课程清单把同一课程的地点和上课安排归组展示，便于查看一门课在不同星期、节次、周次的全部安排。

---

## 节次配置

「我的 → 作息表」管理多套作息表：手动模式逐节设置起止时间，节次头部信息可自定义；自动模式按每节时长、总节数、首节时间和大小课间模板自动推算全部时间。查看每套作息表被多少课表绑定，也可复制一份再编辑。

---

## 教务系统导入

入口在「课表管理」→「导入课表」。教务协议解析层 `jw/` 与 Android 端同一套注册器逐文件移植，167 个源文件注册 182 个协议类型（协议常量共 185 个），由 105 个解析器类实现：

| 协议族 | 说明 |
|---|---|
| 金智 | `wisedu` JSON API 直连 |
| 强智 | `qz` / `qz_old` / `qz_crazy` / `qz_br` / `qz_with_node` 等变体 |
| 正方 | `zf` / `zf_1` / `zf_new` 变体 |
| URP | `urp` / `urp_new` |
| 青果/乘方 | CF（`cf`）教务，HTML 内嵌课表数据解析 |
| 单校定制 | 北京大学、北京航空航天大学、重庆大学、东南大学、浙江大学、湖南科技大学、东北大学、西南交通大学、燕山大学等 |

学校目录与 Android 端同源，收录近 2900 所学校（350+ 已验证支持抓取）；已收录学校直接选择，不在目录的学校可在搜索框输入教务 URL 尝试按协议识别。导入凭据只在设备上使用，不落第三方。

入口还有：粘贴任意格式文本自动识别、`.json` / `.ics` / `.csv` / `.html` 文件导入、在 QQ / 邮件里「分享/打开」课表直接推导入页、学校定位找同城学校（点击定位时才申请位置权限，坐标不保存、不发送第三方）、让 AI 转换任意形式的课表（一键复制提示词，把图片、PDF、HTML、CSV、ICS 等课表交给任意 AI 助手转成 Sleepy 原生格式后粘贴导入）。所有导入路径都先生成预览，确认后才写入。

---

## 手动添加课程

入口在底栏「课表管理」→「添加课程」。

字段：课名 · 别名 · 教师 · 教室 · 备注 · 星期 · 起止节 · 起止周 · 单双周类型 · 课程色。同一课程可加多个上课时段，每时段独立配置；可把周次设置应用到所有时段。保存前校验输入，与已有课程冲突时弹对话框列出冲突详情，返回修改则不写入。

---

## 冲突课程和撤回

同一时间有多门课程时，网格视图以冲突簇呈现，右上角计数徽章，不会静默丢失；点簇卡弹出择课浮层，可轮换可择定，择定持久化。手动添加或编辑课程遇到冲突时，提示会列出重叠的课程和周次，确认后才保存。

课表数据修改支持撤回/重做一体胶囊（顶栏）。

---

## 课程通知 & 提醒

入口在「我的」→「提醒」。总开关默认关闭，开启时请求通知代理权限。

| 子功能 | 触发时机 | 内容（动态生成） |
|---|---|---|
| **每日摘要** | 每天指定时间 | 今日节数、第一节课的课名、时间与教室；没课推「今天没有课」 |
| **明日摘要** | 单独设置每天提醒时间 | 提前查看明天的课程安排 |
| **每节课前提醒** | 每节课前 N 分钟 | 下节课的课名、时间与教室 |
| **上课自动勿扰** | 上课期间 | 上课时段内触发的提醒不排程（等效静音，见对齐边界说明） |

- 课前分钟数自由输入（1–999），提醒内容动态查询当天课表，页面提供当前课表的动态内容预览
- 节假日放假日当天，每日摘要与明日摘要一并拦截，调休补班日按映射后的课程推送
- 课前实况通知走双通道：设备与签名具备实况窗（LiveViewKit）权益时以实况窗呈现，否则自动降级为持续通知（原地刷新、到点撤除）
- 第 1 节课闹钟提醒为实验能力：鸿蒙系统日历无闹钟 API，改由 `reminderAgentManager` 排按星期重复的本地闹钟实现

---

## 导出课表与备份

入口在「我的」→「导出课表」。四种格式 + 小爱课程表一键导入：

| 格式 | 用途 |
|---|---|
| WakeUp JSON | 供 WakeUp / Sleepy 各端导入 |
| 分享文本 | 直接分享课表内容 |
| ICS | 导入系统日历、Apple Calendar 等日历应用 |
| Sleepy 原生（sleepy-v1） | 跨设备迁移 / 备份 |
| 小爱课程表 | 本地生成小爱预置数据后拉起小爱 App 预览导入（未安装时提示） |

导出页可直接把课程添加到系统日历（`calendarManager`）：选范围、应用调休映射、设置日历提醒，预览确认后写入。

「通用设置 → 数据迁移」把全部课表、作息表、偏好和卡片配置打包为 `.sleepybackup`，恢复时选合并导入或覆盖导入；另支持 WebDAV 云备份，目录探测与建目录走 HMS rcp 协议栈。

---

## 桌面卡片（5 类 · 15 个变体）

服务卡片通过单个 `FormExtensionAbility` 注册，卡片点击直接深链到对应课程详情。

| 卡片 | 尺寸 | 用途 |
|---|---|---|
| **Today** | 4×4、2×2、2×4 | 今日课程列表 |
| **TwoDay** | 4×4、2×2、2×4 | 今天 + 明天双栏 |
| **WeekGrid** | 4×4、2×2、2×4×2 | 完整时间网格 + 课程块 |
| **WeekList** | 4×4、2×2、2×4 | 本周课程统计 + 名称缩略 |
| **WeekView** | 4×4、2×2 | 纯色网格缩略周课表 |

逐卡可配置：绑定某张课表或跟随当前表、课程原名或别名、竖排课名、分隔线开关、深浅色跟随系统。上课下课边界触发刷新，跨过节次边界卡片内容自动更新；配色与 app 主题实时同步。

---

## 课表管理与通用设置

「我的 → 所有课表」集中管理课表；「通用设置」收敛全局行为与外观以外的开关。

### 节假日与调休

「通用设置 → 节假日调休设置」按教学周管理放假日段：切换年份、刷新法定节假日数据，设置节假日灰显、周末灰显、补班日豁免，可添加、编辑、删除自定义日期段。学校调休按当前课表设日期映射：放假日指定采用哪天的课程，补班日取源日课程；映射影响课表页、今日页、提醒、日历导入、灰显预览和全部卡片，删课表时映射一并清除。

### 深色模式与自定义主题

浅色 / 深色 / 跟随系统三种模式（「我的」→「外观与主题」），每套含 Light/Dark 配色。

- **自定义主题编辑器**：随机生成、从主色派生、或逐一设主交互色、次级强调、第三强调、表面中性色，实时预览，支持保存、重命名、删除
- **课表显示设置**：课程块缩放圆角、冲突样式（叠层/折角/侧栏）、节次表头三样式、文字显示与悬挂偏移

---

## 与 Android 版对齐边界

以 Android 为行为真源。以下差异全部有代码注释或移植台账在案：

### 平台能力差异

- 课前实况通知双通道：具备 LiveViewKit 实况窗权益时走实况窗，否则降级为持续通知；Android 的 OPPO `FluidOutputStream` 流体云链路无对应物
- 上课自动勿扰为等效实现：鸿蒙没有面向三方应用的系统级勿扰开关，落在上课区间内的提醒直接不排程；Android 是「响铃被静音、通知仍出现」，鸿蒙是「该条提醒不出现」
- 第 1 节课闹钟由 `reminderAgentManager` 按星期重复排程；Android 写入系统日历由日历触发（鸿蒙日历无闹钟 API）
- 语言切换重启后生效（SDK 无运行时热切换语义）
- 冲突择课浮层关闭无退出动画；更新横幅只在「关于」页展示（首页仅「我的」导航项出徽标点）
- 通知由 `reminderAgentManager` 排程时预计算，启动/回前台重排；Android 用 AlarmManager 运行时回调，鸿蒙代理通知无触发回调

### 明确不移植的 Android 专属能力

- console 调试台完整 UI（DebugGate 解锁链已移植：60 秒内连点版本号 7 次输入口令解锁调试态）
- OPPO 流体云、厂商授权链路
- AlarmManager 精确提醒与 BootReceiver（由 reminderAgentManager 排程 + 启动对账替代）

---

## 关于

入口在「我的」→「关于」，集中展示版本、作者与开源信息。

| 区块 | 内容 |
|---|---|
| **版本信息** | 版本号 + 构建号（当前 1.1.3 / 10105），手动「获取更新」入口 |
| **作者** | Lingion，点击跳 GitHub 主页 |
| **开源地址** | github.com/lingion/sleepy-harmonyos，点击可跳转 |
| **开源声明** | GPL-3.0 协议说明与教务协议研究的参考范围 |

关于页提供手动更新检查；检查会访问更新服务，检查到新版本时先展示完整更新说明。

---

## 技术栈

```
language        = ArkTS（严格模式）
ui              = ArkUI 声明式 + ArkTS 服务卡片
runtime         = StageModel (modelVersion 5.0.0)
sdk             = 最低与目标 6.0.1(21)，编译需 6.1.0(23) 及以上（线上为 6.1.0.818）
storage         = relationalStore + preferences
widgets         = form_provider / FormExtensionAbility
notifications   = reminderAgentManager
calendar        = calendarManager
network         = rcp (HMS RemoteCommunicationKit, WebDAV PROPFIND/MKCOL)
webview         = ArkWeb（教务登录）
i18n            = 六语言目录（base 与 zh_CN / zh_TW / en_US / ja_JP / es_ES）
third_party     = @hw-agconnect/hmcore（华为 AGConnect 基础库）
```

## 项目结构

```
Sleepy/                                      # 仓库根目录
├── AppScope/                                # 应用级配置 (app.json5 / 应用图标)
├── entry/src/main/
│   ├── ets/
│   │   ├── entryability/                    # EntryAbility 入口（冷启动语言应用、外部分享深链）
│   │   ├── pages/                           # 35 个页面文件 · 26 个注册路由（MainPage 三页签壳层 + 全部设置页）
│   │   │   └── imports/                     # 教务导入域（导入页 / WebView 登录 / 学校选择 / 分享承接）
│   │   ├── components/                      # 41 个共享组件（CourseTableView / 各编辑器 / QuickAddCapsule）
│   │   ├── jw/                              # 167 个教务协议文件（注册器 + 105 个解析器 + 支持层）
│   │   ├── console/                         # DebugGate 调试解锁链
│   │   ├── widgets/                         # ScheduleWidget + 5 类 15 变体卡片 + 提醒排程 + 勿扰调度
│   │   ├── utils/                           # 39 个工具（AppPrefs / HolidayGrey / WeekDisplayResolver…）
│   │   ├── parser/                          # 七格式识别 + 四格式导出 + sleepy-v1
│   │   ├── database/                        # relationalStore 数据库与 DAO
│   │   ├── model/                           # 数据模型
│   │   └── theme/                           # 主题预设 / 自定义主题 / 色板
│   ├── resources/
│   │   ├── base/                            # 默认资源（简体中文）
│   │   ├── en_US es_ES ja_JP zh_CN zh_TW/   # 五个语言目录
│   │   └── rawfile/                         # 学校目录与城市边界数据
│   └── module.json5                         # 权限 / 卡片注册 / 外部分享深链
├── bom.json5                                # 版本对齐清单（模块账目与源码统计）
├── hvigorfile.ts + hvigorw                  # 构建脚本与 wrapper
└── LICENSE                                  # GPL-3.0
```

---

## 构建 & 安装

### 前置

安装带 HarmonyOS SDK 6.1.0(23) 或更高版本的 DevEco Studio（含内置 Node.js）；底栏的系统玻璃接口从该版本开始提供，低版本 SDK 无法编译。真机安装需要 `hdc`（DevEco 自带）。

### 编译

```bash
git clone https://github.com/lingion/sleepy-harmonyos.git
cd sleepy-harmonyos

./hvigorw assembleHap
```

首次构建需要联网拉取 hvigor 与工具链。产物在 `entry/build/default/outputs/default/` 下的 `.hap`。

上架 AppGallery 需要 `.app` 包（release 签名）：

```bash
./hvigorw assembleApp --mode project -p product=default -p buildMode=release
```

产物在 `build/outputs/default/` 下。发布签名材料（AGC 发布证书 + Profile）不入库，需在 AppGallery Connect 自行生成后配置到 `build-profile.json5` 的 `signingConfigs`。

### 安装

在 DevEco Studio 里 File → Project Structure → Signing Configs 勾选 Automatically generate certificate 做本地调试签名，然后：

```bash
hdc app install entry/build/default/outputs/default/entry-default-unsigned.hap
```

也可以直接安装 [GitHub Release](https://github.com/lingion/sleepy-harmonyos/releases/tag/v1.1.3) 附带的已签名 `sleepy-harmonyos-v1.1.3-signed.hap`。

---

## 社区

Bug 反馈和新学校适配请提交到 [Issues](https://github.com/lingion/sleepy-harmonyos/issues)；鸿蒙端问题优先发这里，教务协议与学校目录问题也可以发到 [Android 版 Issues](https://github.com/lingion/sleepy/issues)。

想聊天、提建议、第一时间了解新版本，可以加入 QQ 交流群（与 Android / iOS 版同群）：

**QQ 群：`1063407652`**（在 QQ 中搜索群号 → 申请加入）

不方便加群也没关系，[Discussions](https://github.com/lingion/sleepy-harmonyos/discussions) 里同样会认真回复。

---

## 文档

- **[中文官网](https://sleepy.is-my.app/) / [English website](https://sleepy.is-my.app/en/)** — 产品介绍、学校目录与各平台入口
- **[在线体验](https://sleepy.is-my.app/preview)** — 浏览器中体验网页版课表
- **[Android 版](https://github.com/lingion/sleepy)** / **[iOS 版](https://github.com/lingion/sleepy-ios)** — 行为真源与 App Store 渠道

---

## 许可证

[GPL-3.0](LICENSE)

Sleepy 使用 GPL-3.0 发布。教务导入适配、协议研究和课表格式工作参考了多个开源项目，项目名称、许可证和参考范围见 Android 版应用内「我的 → 关于 → 开源声明」。

---

<p align="center">
  <sub>构建无壳，自由自在。</sub>
</p>
