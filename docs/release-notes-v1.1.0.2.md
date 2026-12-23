# Sleepy for HarmonyOS v1.1.0.2

> Fixes home-screen widgets not refreshing after an upgrade, plus the Mine page counts, and time and date fields that did not respond to taps.

## What's New

### Privacy-policy prompt on first launch

The first time you open Sleepy after installing or updating to this version, a dialog shows a short privacy notice. Read the Privacy Policy opens the full text in your browser. Agree continues into the app; Disagree and exit closes it.

Until you agree, the app does not start the AppGallery Connect SDK, check for updates, schedule course reminders, ask for notification permission, update the pre-class live card, or open timetable files and links sent from other apps. After you agree these start right away, and anything sent to the app in the meantime opens then. The choice is saved per policy version, so a revised policy asks again.

## Improvements and Fixes

- Fixed home-screen widgets showing a blank card after upgrading. The card itself read its text through the rendering service's context, which is empty there, so every draw threw and the card stayed blank. The text is now prepared by the widget process and handed to the card, so the card draws again.
- Fixed the widget edit button not opening the editor for the card you tapped. The card now carries its own instance id, so the editor opens for that card.
- Fixed the Schedules, Courses and Bell schedules counts on the Mine page, which stayed at 0. They now show the real numbers, and on wide screens they refresh when you switch to the Mine tab from the side bar. The About row shows the version number instead of a bare "v".
- Fixed the time fields in the bell schedule editor's Manual mode, which did nothing when tapped, so period times could not be filled in. They now open the time picker.
- Fixed the weekday buttons in Add Course not showing as selected after you tap them. The buttons now update as soon as you tap one.
- Applied the same fix to the time fields in Add Course, Schedule Display and Auto mode; the date fields in timetable editing, import, academic import and Holiday settings; the Today summary time and Tomorrow preview time in Reminders; and the configuration confirmation dialog in academic import.
- Fixed the bell schedule edit page not responding to taps after you added a bell schedule.
- Fixed a crash when turning off the short break in the bell schedule editor's Auto mode.
- Added the missing Cancel label to the reminder time dialog in all six languages.
- Changed the app name under the icon to "Sleepy 课程表", matching the AppGallery listing.
- Changed the author on the About page to the developer's real name in all six languages.
- Declared the app's data handling in a privacy manifest (`AppScope/pac.json5`), which ships inside the package. The previous submission was rejected because the privacy labels said the app collects no personal data, while it does collect location. The manifest now lists location, calendar and schedule, education and account information, user identifiers, text content, the pasteboard, app information, and device and network type, each with its purpose, and AppGallery Connect can generate the privacy labels from it.
- Changed the app icon to a 1024×1024 layered icon with separate background and foreground layers.

## Known Limitations

- Creating a web-preview link still shows a copy-failed message on a device. Other share and export formats can be used instead.
- Home-screen widgets can keep asking you to create a timetable when one already exists, and tapping a widget may not open the app.
- The Week view leaves large blank areas and breaks lines in the wrong places, and the controls in the Schedule top bar can overlap.
- Update checks read the Android project's releases, so an update notice in the app can point to a package that does not install on HarmonyOS. Use AppGallery to update.
- The fixes and the privacy prompt in this release were checked with contract tests and a signed release build. They have not been run on a physical HarmonyOS device on this machine; the AppGallery review run is the first device execution.
- Widget appearance has not been verified on a physical-device matrix covering different wallpapers, launchers, and screen sizes. Actual rendering can vary by launcher.
- Opening a web-preview link requires a browser and an internet connection.

## Verification

- Contract tests: 601 pass / 0 fail (`node --test tools/harmony/*.test.mjs`). ArkTS static check clean; 162 literal resource keys resolve in all 6 locales; 27 Android routes map to 26 registered pages; 27 academic fetch JS templates are byte-identical to Android.
- Build: release build, versionName 1.1.0.2, versionCode 10103. The HAP is signed with the AGC release certificate and release profile.
- Asset: `entry-default-signed.hap`, 21,617,836 bytes, SHA-256 `13c38c7917c0faeb5135f437596391d0770302339dcdc8cbd2864b5979857b16`.
- Asset: `Sleepy-default-signed.app`, 8,130,808 bytes, SHA-256 `416b9701e4a9f223f0f9298494b45707a87e41ece2a5dc3cb2c850552ceef607`; the bundled `pac.json` is 1,265 bytes and lists 6 data types with 12 data items.
- Ported baseline: Android v1.1.0, unchanged. No external PRs were merged in this repository for this release.

---

# Sleepy for HarmonyOS v1.1.0.2

> 修复升级后桌面小组件显示空白，以及「我的」页统计一直显示 0、时间和日期字段点了没反应的问题。

## 新增功能

### 首次启动的隐私政策提示

安装或更新到本版本后第一次打开 Sleepy，会弹出一段简短的隐私提示。点「阅读《隐私政策》」在浏览器里看全文，点「同意」进入应用，点「不同意并退出」关闭应用。

同意之前，应用不会启动 AppGallery Connect SDK、不检查更新、不安排课程提醒、不申请通知权限、不更新课前实况卡片，也不会打开其他应用发来的课表文件和链接。同意之后这些会立即开始，期间收到的内容也在此时打开。选择按政策版本保存，政策修订后会再问一次。

## 改进与修复

- 修复升级后桌面小组件显示空白卡片：卡片自己通过渲染服务的上下文读取文案，而那里没有上下文，每次绘制都抛异常，卡片因此一直空白。现在文案由小组件进程准备好再交给卡片，卡片可以正常绘制。
- 修复点卡片上的编辑按钮打不开对应那张卡片的编辑页：卡片现在带上自己的实例编号，编辑页会打开你点的那一张。
- 修复「我的」页「课表数」「课程数」「作息表数」一直显示 0：现在显示真实数字，宽屏下从侧栏切到「我的」时也会刷新。「关于」行不再只显示一个「v」，会带上版本号。
- 修复作息表编辑页手动模式下时间字段点了没反应、无法填写节次时间的问题，现在会弹出时间选择器。
- 修复添加课表时点星期按钮（周二、周三等）后按钮不显示为选中：现在点一下立刻更新。
- 同一处修复还用在这些位置：添加课程、课表显示和自动模式里的时间字段；编辑课表、导入、教务导入和假期设置里的日期字段；提醒页的「今日摘要时间」和「明日预告时间」；教务导入的配置确认弹窗。
- 修复新增作息表后，作息表编辑页整页点不动的问题。
- 修复作息表自动模式下关闭小课间会闪退的问题。
- 补上提醒时间弹窗里缺失的「取消」文案，六种语言都有。
- 图标下方显示的应用名改为「Sleepy 课程表」，与 AppGallery 上架名称一致。
- 关于页的作者改为开发者实名，六种语言一致。
- 新增隐私清单 `AppScope/pac.json5` 并随包发布：上一版审核不通过，原因是隐私标签勾选了「不收集个人信息」，但应用实际会收集位置信息。清单现在声明了位置信息、日历与日程、教育信息、账号信息、用户标识符、文字信息、剪切板、应用信息、设备与网络类型及各自的使用目的，AppGallery Connect 可据此生成隐私标签。
- 应用图标换成 1024×1024 的分层图标，背景和前景分开。

## 已知限制

- 在设备上生成网页预览链接仍会提示复制失败，可以先用其他分享和导出方式。
- 已有课表时，桌面小组件可能一直提示先创建课表，点击小组件也可能打不开应用。
- 周视图有大片空白和不该出现的换行，课表页顶栏的控件会挤在一起。
- 检查更新读取的是 Android 版的发布信息，应用内的更新提示可能指向鸿蒙装不上的安装包。更新请到华为应用市场。
- 本版本的修复和隐私政策提示通过了契约测试和签名的 release 构建，本机没有真机可跑，首次设备端运行即华为应用市场的审核测试。
- 小组件外观尚未完成覆盖不同壁纸、启动器和屏幕尺寸的真机矩阵验收，实际显示效果可能因启动器而异。
- 打开网页预览链接需要浏览器和网络连接。

## 验证

- 契约测试：601 通过 / 0 失败（`node --test tools/harmony/*.test.mjs`）。ArkTS 静态检查通过；162 个字面量资源键在 6 种语言全部解析；27 条 Android 路由映射到 26 个注册页面；27 个教务抓取 JS 模板与 Android 逐字一致。
- 构建：release 构建，versionName 1.1.0.2，versionCode 10103。HAP 使用 AGC 发布证书与发布 Profile 签名。
- 资产：`entry-default-signed.hap`，21,617,836 字节，SHA-256 `13c38c7917c0faeb5135f437596391d0770302339dcdc8cbd2864b5979857b16`。
- 资产：`Sleepy-default-signed.app`，8,130,808 字节，SHA-256 `416b9701e4a9f223f0f9298494b45707a87e41ece2a5dc3cb2c850552ceef607`；包内 `pac.json` 1,265 字节，声明 6 类数据类型共 12 个数据项。
- 移植基线：Android v1.1.0，未变。本仓库本版本没有合入外部 PR。
