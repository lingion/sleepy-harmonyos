<h1 align="center">Sleepy · 轻课表</h1>

<p align="center">
  A clean, Material You schedule/timetable app, ported to HarmonyOS NEXT with ArkTS + ArkUI.<br>
  Sleepy 课程表的鸿蒙版 — 与 Android 版同源对齐 · 教务直连 · 桌面卡片 · 6 语言
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-HarmonyOS%20NEXT-0A59F7?style=flat-square" alt="HarmonyOS NEXT">
  <img src="https://img.shields.io/badge/lang-ArkTS-ff7b00?style=flat-square" alt="ArkTS">
  <img src="https://img.shields.io/badge/UI-ArkUI-0A59F7?style=flat-square" alt="ArkUI">
  <img src="https://img.shields.io/badge/license-GPL--3.0-blue?style=flat-square" alt="License">
  <img src="https://img.shields.io/badge/SDK-6.0.1%2821%29-green?style=flat-square" alt="SDK">
</p>

<p align="center">
  <a href="README.md">中文</a> · <a href="https://github.com/lingion/sleepy">Android 版</a> · <a href="https://github.com/lingion/sleepy/wiki">Wiki 手册</a> · <a href="#构建--安装">构建安装</a> · <a href="#与-android-版的平台差异如实">平台差异</a> · <a href="#社区">社区</a>
</p>

---

> **Keywords (SEO):** HarmonyOS schedule app, 鸿蒙 课程表, 鸿蒙课表, ArkTS timetable, university schedule, NEXT, home screen widget, 服务卡片, 教务直连, 教务导入, 强智教务, 正方教务, 金智教务, 开源课表, 离线课表, 无广告课表, 大学课表, 高校课表, WakeUp 替代, 课程格子 替代, 超级课程表 替代, class timetable, course schedule

---

## 概要

这是 [Sleepy](https://github.com/lingion/sleepy) 的鸿蒙版。课表、今日、我的三个主页签和全部二三四级页面都照着 Android 版逐一移植，教务协议、提醒排程、桌面卡片、导入导出、调休映射、主题系统同源，289 个 ArkTS 源文件约十万行。

课表数据全部存本地，日常查看和编辑离线可用。教务导入会访问学校站点，节假日数据与更新检查需要联网；工程零第三方依赖，`oh-package.json5` 里唯一的依赖是仓库自带的版本对齐清单，未集成任何分析或崩溃上报 SDK。

| 项 | 值 |
|---|---|
| 包名 | `com.lingion.sleepy` |
| SDK | `6.0.1(21)`，StageModel，ArkTS 严格模式 |
| 设备 | phone · tablet · 2in1 |
| 语言 | zh-CN · zh-TW · en · ja · es |
| 当前版本 | 1.0.23 (1000023) |
| 许可 | GPL-3.0，与 Android 版相同 |

功能导航：[三主页签](#三主页签) · [教务导入](#教务导入) · [课程编辑与冲突](#课程编辑与冲突) · [提醒](#课程通知--提醒) · [桌面卡片](#桌面卡片) · [导入导出](#导入导出) · [节假日与调休](#节假日与调休) · [备份与 WebDAV](#备份与-webdav) · [主题外观](#主题外观) · [语言切换](#语言切换) · [平台差异](#与-android-版的平台差异如实) · [构建安装](#构建--安装)

## 三主页签

底栏三个页签加卡片拉起，对应 Android 的三入口结构。

**课表页** 周视图与网格视图顶部切换，左右滑或 Swiper 换周，实时算周次。课程按起止周、单双周、起止节自动过滤当前周。同一时间多门课走冲突簇渲染，点簇卡弹出择课浮层，可轮换可择定持久化；网格晚间无课自动收起，捏合缩放行高，午晚餐时段自动出分隔带。顶栏撤回/重做一体胶囊。EdgePeek 边缘翻页：长按拖到屏幕左右缘出预览条，驻留 50 毫秒翻页。

**今日页** 当天课程列表，区分无课、学期未开始、学期已结束三种状态。开「没课时显示最近有课的一天」后，今天空则自动跳到最近有课的那天，课表页同步跳周。

**我的页** 顶部统计卡进全部课表与课程清单。课程清单把同一门课在不同星期、节次、周次的全部安排归组展示。

课表可建多张，分别设名称、开学日期、最大周数并绑定作息表；作息表独立管理可共用，手动逐节设置或按每节时长、总节数、首节时间、大小课间模板自动推算。「我的」还有外观、导出、备份、提醒、通用设置、节假日、小组件管理入口，下方二三四级页面共 32 个页面文件。

## 教务导入

入口在「课表管理」→「导入课表」。协议解析层 `jw/` 有 149 个源文件，与 Android 端同一套注册器和解析器逐文件移植，协议族与学校目录同源。已收录学校直接选择；不在目录的学校可以在搜索框直接输入教务 URL，按 URL 识别协议后拉起应用内 WebView 登录并抓取课表，先预览确认再导入。

支持的外部导入入口：

| 入口 | 流程 |
|---|---|
| **教务直连** | 选学校或输入教务 URL → WebView 登录 → 自动抓取 → 预览 → 导入 |
| **粘贴文本** | 粘贴任意格式文本 → 自动识别格式 → 预览 → 导入 |
| **从文件导入** | 选择 `.json` / `.ics` / `.csv` / `.html` 文件 → 预览 → 导入 |
| **分享拉起** | 在 QQ、邮件等应用里「分享/打开」课表文本或文件 → 直接推导入页 |

导入草稿在流程中途退出时保留，之后从课表管理继续。学校选择支持搜索、手输 URL，还有定位找同城学校（点击定位时才申请位置信息，坐标不保存）。导入冲突预览提供替换当前表、导入新课表、仅追加不冲突课程、合并新课表、连冲突一起追加五种处理方式。

## 课程编辑与冲突

同一课程可加多个上课时段，每时段独立设教师、教室、备注、星期、起止节、周次和单双周类型。支持原名加可选别名、整组配色和每时段配色，周视图、网格和每张卡片可分别决定用不用别名。保存前校验输入：与已有课程冲突时弹对话框列出冲突详情，返回修改则不写入。

课程内容预览与保存相关的对话框统一走系统 `promptAction`，不另造弹窗。

## 课程通知 & 提醒

入口在「我的」→「提醒」。master toggle 默认关闭，开启时向系统申请通知代理权限。三类提醒：

| 子功能 | 触发时机 | 内容 |
|---|---|---|
| **每日摘要** | 每天指定时间 | 「今天有 3 次课，首课 高等数学 08:00 · 教学楼A101」；没课就「今天没有课」 |
| **明日预告** | 单独设定时间 | 「明天有 N 次课」或「明天没有课」，提前一天看次日安排 |
| **课前提醒** | 每节课前 N 分钟 | 「下节课 高等数学 08:00 教学楼A101」 |

- 分钟数自由输入（1–999），课前提醒走 `reminderAgentManager` 代理通知，通知 id 分三段管理：每日摘要、明日预告、课前段各自独立，与日历闹钟互不干扰
- 开「上课自动勿扰」并授予勿扰访问权限后，上课期间系统进入勿扰，下课恢复
- 节假日放假日当天，每日摘要与明日预告一并拦截，调休补班日按映射后的课程推送
- 排程在启动与回前台时重新对账，重启后提醒自动恢复
- 第 1 节课闹钟提醒为实验能力，写入系统日历后由系统日历触发

## 桌面卡片

服务卡片 4 类：**Today**（今日课程）、**TwoDay**（今天加明天双栏）、**WeekGrid**（时间网格加课程块）、**WeekList**（七日课程统计）。四类共用一个 `FormExtensionAbility` 注册，卡片点击直接深链到对应课程详情或对应页面。

逐卡可配置：绑定某张课表或跟随当前表、课程原名或别名、竖排课名、竖排标点替换、分隔线开关、深浅色跟随系统。上课下课边界触发刷新，跨过节次边界卡片内容自动更新；「没课时显示最近有课的一天」打开后卡片内容日同步切换。配色与 app 主题实时同步。

## 导入导出

`parser/` 五个文件承载全部格式进出。导入识别七种格式：

| 格式 | 识别特征 |
|---|---|
| **WakeUp 分享文本** | 以 `【来自WakeUp课程表】` 开头 |
| **WakeUp JSON** | Sleepy / WakeUp 导出的 `.json` |
| **ICS 日历** | 标准 iCalendar，可从学校教务处导出 |
| **CSV 文件** | 含表头的 `.csv` |
| **HTML 表格** | `<table>` 形式，识别表头后逐行解析 |
| **纯文本** | 一行一课，制表符分隔 |
| **sleepy-v1** | Sleepy 原生纯文本格式，带 `chk` 完整性字段 |

所有导入路径都先生成预览，确认后才写入。导出支持 WakeUp 兼容 JSON、分享文本、ICS、sleepy-v1 四种，可直接添加到系统日历（`calendarManager`），选范围、应用调休映射、设置日历提醒，预览确认后写入。

## 节假日与调休

「通用设置 → 节假日调休设置」里切换年份、刷新法定节假日数据，设置节假日灰显、周末灰显、补班日豁免，也能添加、编辑、删除自定义日期段。灰显样式可选降透明度或删除线。

学校调休按当前课表设日期映射：放假日指定采用哪天的课程，补班日取源日课程。映射影响课表页、今日页、提醒推送、日历导入、灰显预览和全部卡片；删课表时映射一并清除。

## 备份与 WebDAV

「通用设置 → 数据迁移」把全部课表、作息表、偏好和卡片配置打包为 `.sleepybackup`（上限 100MB），恢复时选合并导入或覆盖导入。另有 WebDAV 云备份（与 Android 端 `WebDavClient.kt` 同源）：配好服务器、目录、账号后可上传下载备份，目录探测与建目录走 HMS rcp 协议栈，字段口径与 Android 一致。

## 主题外观

主题预设加自定义主题编辑器：可随机生成、从主色派生、或逐一设主交互色、次级强调、第三强调、表面中性色，实时预览，支持保存、重命名、删除。深浅模式可跟随系统或强制。周视图与网格的课程块缩放圆角、冲突样式（叠层/折角/侧栏）、节次表头三样式、文字显示与悬挂偏移都在「我的 → 外观与主题」调。主题变更同步刷新全部卡片。

## 语言切换

简中、繁中、英、日、西五种语言（六个资源目录，base 975 条、五个语言目录各 961 条文案，另有星期名等字符串数组）。设置页语言行切换即写偏好，提示重启后生效——ArkTS SDK 没有运行时热切换语义，这是平台限制；不选则跟随系统语言。

## 与 Android 版的平台差异（如实）

以 Android 为真源，以下差异全部有代码注释或台账在案：

- 桌面卡片 4 类。Android 有 5 类，其中 WeekView 纯色网格缩略卡在鸿蒙端未单独成卡
- 课前实况卡降级为持续通知形态（Android `FluidOutputStream` 实况在鸿蒙无对应物）
- 周视图行高滑杆用数字步进器（鸿蒙无 RangeSlider 控件形态）
- 快捷加课用底部弹层 QuickAddSheet，替代 Android 预填加课页的形态，功能等价
- 语言切换需重启生效（SDK 无热切换语义）
- 冲突择课浮层关闭无退出动画，横幅出现时整页内容下压一条横幅高度
- 通知由 `reminderAgentManager` 排程时预计算，启动/回前台重排（Android 用 AlarmManager 运行时回调，鸿蒙代理通知无触发回调）

---

## 技术栈

```
language        = ArkTS（严格模式：显式类型、禁 any/解构）
ui              = ArkUI 声明式 + 服务卡片（ArkTS 卡片）
runtime         = StageModel
build           = hvigor (modelVersion 5.0.0) + hvigorw wrapper
sdk             = 6.0.1(21)，编译用 6.0.1.112
system_api      = relationalStore / preferences / reminderAgentManager /
                  calendarManager / form_provider / form_extension_ability /
                  webview / rcp (HMS RemoteCommunicationKit) / i18n
third_party     = 零（oh-package 唯一依赖是仓内版本对齐清单 bom.json5）
```

## 项目结构

```
Sleepy/                                      # 仓库根目录
├── AppScope/                                # 应用级配置 (app.json5 / 应用图标)
├── entry/src/main/
│   ├── ets/
│   │   ├── entryability/                    # EntryAbility 入口 (3 文件, 冷启动语言应用、外部分享深链)
│   │   ├── pages/                           # 32 个页面文件 (MainPage 三页签壳层 + 全部设置页)
│   │   │   └── imports/                     # 教务导入域 4 文件 (导入页/WebView 登录/学校选择/外部分享承接)
│   │   ├── components/                      # 29 个共享组件 (CourseTableView / 各编辑器 / 卡片组件)
│   │   ├── jw/                              # 149 个教务协议文件 (注册器 + 105 个解析器 + 支持层)
│   │   ├── widgets/                         # 20 个文件 (ScheduleWidget + 4 类卡片 + 提醒排程 + 勿扰调度)
│   │   ├── utils/                           # 30 个工具 (AppPrefs / HolidayGrey / WeekDisplayResolver / 系统日历…)
│   │   ├── parser/                          # 5 个文件 (七格式识别 + 四格式导出 + sleepy-v1)
│   │   ├── database/                        # 6 个文件 (relationalStore 数据库与 DAO)
│   │   ├── model/                           # 9 个数据模型
│   │   └── theme/                           # 6 个主题文件 (预设 / 自定义主题 / 色板)
│   ├── resources/
│   │   ├── base/                            # 默认资源 (简体中文, string.json 975 条)
│   │   ├── en_US es_ES ja_JP zh_CN zh_TW/   # 五个语言目录 (各 961 条 + 星期名数组)
│   │   └── rawfile/                         # 打包资源
│   └── module.json5                         # 模块清单: 权限 / 卡片注册 / 外部分享深链
├── bom.json5                                # 版本对齐清单 (模块/页面/组件账目与源码统计)
├── PLAN_code_alignment.md                   # 移植对齐计划 (分批任务与验收标准)
├── build-profile.json5                      # 工程配置 (产品/模块/SDK)
├── oh-package.json5                         # 包清单 (依赖仅 bom)
├── hvigorfile.ts + hvigorw                  # 构建脚本与 wrapper
├── material/                                # 本地签名材料 (gitignore, 不入库)
└── LICENSE                                  # GPL-3.0
```

## 构建 & 安装

### 前置

- DevEco Studio 6（含 SDK 6.0.1(21) 与内置 Node.js），或命令行 hvigor 环境
- 一台 HarmonyOS NEXT 真机（API 21 起）与 `hdc`（DevEco 自带）

### 编译

Linux / macOS：

```bash
git clone https://github.com/lingion/sleepy-harmonyos.git
cd sleepy-harmonyos

./hvigorw assembleHap
```

首次构建需要联网拉取 hvigor 与工具链。产物在 `entry/build/default/outputs/default/` 下的 `.hap`。

### 安装

```bash
hdc app install entry/build/default/outputs/default/entry-default-unsigned.hap
```

签名：在 DevEco Studio 里 File → Project Structure → Signing Configs 勾选 Automatically generate certificate 做本地调试签名；本仓 `material/` 的调试证书仅本机使用，不入库。

## 与 Android 版的关系

Android 版仓库 [lingion/sleepy](https://github.com/lingion/sleepy) 是行为真源，鸿蒙版按文件对齐移植，对齐范围与验收口径见 [PLAN_code_alignment.md](PLAN_code_alignment.md)。功能取舍原则：能用 ArkUI 原生控件实现就用原生控件，不自绘 WebView、不自建对话框与滚动容器轮子。

## 社区

Bug 反馈和学校适配请开 [Issues](https://github.com/lingion/sleepy-harmonyos/issues)；鸿蒙端问题优先发这里，教务协议与学校目录问题也可以发到 [Android 版 Issues](https://github.com/lingion/sleepy/issues)。

即时聊天 QQ 群：`1063407652`（QQ 搜索群号 → 申请加入），与 Android 版同一个群。

## License

[GPL-3.0](LICENSE)

与 Android 版相同，以 GPL-3.0 发布。教务协议研究参考过的开源项目名单见 Android 版应用内「我的」→「关于」→「开源声明」。

---

<p align="center">
  <sub>构建无壳，自由自在。</sub>
</p>
