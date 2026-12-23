# Sleepy for HarmonyOS v1.1.0.3

> Home-screen widgets show your timetable and open the app when tapped, web-preview links copy correctly, and the Week view no longer leaves large blank areas.

## What's New

### Update checks go through AppGallery

Check for updates on the About page, and the automatic check at launch, now ask AppGallery. When a newer version is listed, the AppGallery update window opens. If AppGallery cannot be reached, the dialog says so and offers a retry.

## Improvements and Fixes

### Widgets

- Fixed widgets asking you to create a timetable when one already exists. If the data cannot be read, the card keeps its current content and tries again.
- Fixed taps on widgets not opening the app, on all 15 cards.
- Widgets now update after you change courses, switch the current timetable, or change the theme in the app.
- Picking a card in the widget library opens the system add page on that same card.
- Redrew the previous and next arrows in the widget library.

### Sharing, backup and import

- Fixed web-preview links, which failed every time with a copy-failed message.
- Copy buttons across the app now report success and failure separately.
- WebDAV backup works with folder names that contain Chinese characters, and requests time out instead of hanging.
- After restoring a backup, settings apply at once, and holiday swaps and the current timetable match the backup. If an overwrite restore fails partway, the holiday swaps already on the device are kept.
- Academic import brings in only the courses you ticked.
- ICS import no longer drops the last week in time zones with daylight saving.

### Schedule

- Courses in the same period sit side by side in the Week view. The large blank areas and one-character-per-line course names are gone.
- The controls in the Schedule top bar no longer overlap.
- The quick-add capsule appears in the column you long-pressed.
- Dragging a course to another slot changes only the week you are viewing.
- Tapping next week several times quickly no longer jumps back.
- Switching the current timetable on the All timetables page now carries over to the Schedule page.

### Courses and bell schedules

- Renaming a timetable no longer clears its automatic bell schedule settings.
- Moving a timetable to another bell schedule no longer overwrites that bell schedule.
- Single-session edits can be saved in timetables that use a bell schedule.
- Changes to only the middle weeks of a custom week selection are now saved.
- Tapping inside a dialog no longer closes it, and Back closes an open dialog before leaving the page.
- The note field accepts several lines, and the keyboard stays open while you type in a period card.

### Settings, reminders and calendar

- Liquid Glass and the holiday dimming settings stay on after you restart the app.
- Theme color changes and light or dark switches redraw every page at once, and status bar text stays readable.
- The Reminders page tells you when notification permission is denied or a reminder cannot be scheduled.
- First-period alarms follow holiday swaps, and removing one timetable's alarms leaves the others alone.
- Writing to the system calendar no longer creates duplicates after a failed read.
- Import errors, conflict details, period headers and holiday names follow the app language.

## Known Limitations

- If you delete a timetable and then undo it, alarms you had imported for it do not come back. Import them again.
- Widgets, the clipboard, notifications, alarms and academic sign-in have not been checked on a physical HarmonyOS device. Page layouts were checked in the DevEco previewer.
- Widget appearance can vary with the launcher, wallpaper and screen size.
- Opening a web-preview link requires a browser and an internet connection.

## Verification

- Tests: 855 contract tests, 0 failures. ArkTS static checks passed.
- Build: versionName 1.1.0.3, versionCode 10104, release build with a verified AppGallery signature.
- Signed app package: 8,337,884 bytes, SHA-256 `fd48f7eee98a4d694e62a4a7215bca15518580b313feb1909d120c125556186c`
- Signed HAP: 22,187,057 bytes, SHA-256 `b445eb8ae86dc2b32c3ac6b71c8f1630f277bc8907a6d1edf259b946af2da833`

---

# Sleepy for HarmonyOS v1.1.0.3

> 桌面小组件能显示课表、点击能打开应用，网页预览链接可以正常复制，周视图不再有大片空白。

## 新增功能

### 检查更新改走华为应用市场

关于页的「获取更新」和启动时的自动检查，现在都查华为应用市场。有新版本时弹出应用市场的更新窗口；连不上时会说明原因，可以重试。

## 改进与修复

### 小组件

- 修复已有课表时小组件仍提示先创建课表。读不到数据时，卡片保留原来的内容并重试。
- 修复点击小组件打不开应用，15 张卡片都已处理。
- 在应用里改课程、切换当前课表或换主题后，小组件会跟着更新。
- 在小组件库选中一张卡片，系统添加页会定位到同一张。
- 重画小组件库的左右翻页箭头。

### 分享、备份与导入

- 修复网页预览链接每次都提示复制失败。
- 应用内各处复制按钮分别提示成功和失败。
- WebDAV 备份支持中文目录名，请求超时会结束，不再一直等待。
- 恢复备份后设置立即生效，调休和当前课表与备份一致。覆盖恢复中途失败时，本机原有的调休安排会保留。
- 教务导入只导入勾选的课程。
- 在有夏令时的时区导入 ICS，不再少最后一周。

### 课表页

- 周视图里同一时段的课并排显示，去掉大片空白和一字一行的课名。
- 课表页顶栏的控件不再重叠。
- 长按空白格时，加课胶囊出现在长按的那一列。
- 拖动课程到别的格子，只改当前这一周。
- 连续快速点下一周，不会跳回。
- 在「所有课表」页切换当前课表后，课表页跟着换。

### 课程与作息表

- 改课表名称不再清空自动作息配置。
- 课表换绑作息表时，不再覆盖目标作息表。
- 绑定了作息表的课表，单次课修改可以保存。
- 自选周只改中间几周时也能保存。
- 点弹窗里的内容不会误关弹窗；按返回键先关弹窗，再退出页面。
- 备注可以输入多行，在时段卡里打字时键盘不会收起。

### 设置、提醒与日历

- 液态玻璃外观和节假日灰显设置，重启应用后保持不变。
- 换主题色或切换深浅色后，各页面立即重绘，状态栏文字看得清。
- 通知权限被拒或提醒排程失败时，提醒页会给出提示。
- 第一节课闹钟跟随调休；撤销一张课表的闹钟，不影响其他课表。
- 读取系统日历失败后再写入，不会产生重复日程。
- 导入报错、冲突明细、节次表头和节日名跟随应用语言。

## 已知限制

- 删除课表后再撤销，之前为它导入的闹钟不会恢复，需要重新导入。
- 小组件、剪贴板、通知、闹钟和教务登录尚未在鸿蒙真机上验证；页面布局在 DevEco 预览器里检查过。
- 小组件的显示效果可能因桌面、壁纸和屏幕尺寸而不同。
- 打开网页预览链接需要浏览器和网络连接。

## 验证

- 测试：855 项契约测试，0 失败；ArkTS 静态检查通过。
- 构建：versionName 1.1.0.3，versionCode 10104，正式版，应用市场签名校验通过。
- 签名 App 包：8,337,884 字节，SHA-256 `fd48f7eee98a4d694e62a4a7215bca15518580b313feb1909d120c125556186c`
- 签名 HAP：22,187,057 字节，SHA-256 `b445eb8ae86dc2b32c3ac6b71c8f1630f277bc8907a6d1edf259b946af2da833`
