# Sleepy for HarmonyOS v1.1.3

> Two more academic systems are supported, a new Card Text settings page lets you size and place course names, and importing can now overwrite your current timetable instead of always creating a new one.

## What's New

### Two more academic systems, and a settings page for card text

Academic import now supports schools running Ellucian Banner or Stud.IP. A new **Card Text** settings page lets you set the font size, maximum lines, and vertical and horizontal position for the course name and the secondary info line on course cards, with a live preview on real course cards. The Period Header settings page gained font-size and width sliders of its own, and both settings pages now preview at the grid's real column widths, row heights and course colors instead of an approximation.

## Improvements and Fixes

### Academic import

- Chaoxing's student-side import falls back to the student endpoint when the staff endpoint answers a logged-in student with "access denied".
- Jinzhi import fills in period times and shows the actual teacher for weeks taught by a substitute; the school list has a per-school entry that fetches a schedule and shows its course and period-time counts without saving anything, for troubleshooting.
- An import draft now remembers which timetable it was heading to, so resuming it later adds to that timetable instead of creating a new one. A draft that fails to save the first time can be retried, and a draft you delete is not written back by a later autosave.
- Importing can now overwrite your current timetable instead of always creating a new one (off by default). Overwriting removes only that timetable's own courses, keeps its colors and reminder setting, and bundles the removal with the import so one undo restores everything, including the first-period alarm the removed courses had in the system calendar.
- Table import (CSV and HTML) recognizes a header row without a teacher column, semicolon and full-width separators, and a column with the course's own start and end time.
- The AI-recognition import (pasting a schedule as text) has a rewritten prompt, accepts PDF, HTML, Excel, CSV, ICS files and pasted text (not only screenshots), and flags a course row that is missing a weekday or period instead of silently placing it on Monday period 1.

### Backup, export and sharing

- Backup and restore now cover today's widget appearance and the wide grid widget's period-column side.
- A timetable bound to its own bell schedule now exports and shares using the times currently in effect, instead of outdated ones.
- Exporting to JSON or ICS and importing it back keeps the term start date, week count, notes, short names and course grouping.
- Restoring a backup lists which modules it skipped, and tells apart three kinds of read failure: not a backup, created by a newer version, or a damaged file.

### Schedule and courses

- The add-course and edit-course pages ask you to confirm before leaving if you have unsaved changes.
- A period table with a seasonal override now only merges the rows you actually changed, instead of freezing that season's times as the year-round base.

### Settings and appearance

- Title, section-header, card-title, setting-row and description text now share a consistent font size, weight and color across pages, and the theme switcher takes a full row.

### Reminders and calendar

- When the system has not granted this app permission to post scheduled reminders, the Reminders page says so and explains that before-class reminders, the daily summary and the first-period alarm will not ring. Adding your schedule to the system calendar, through the same calendar import used from the Export page, can only replace before-class and first-period reminders; the daily summary and tomorrow's forecast have no alternative in this version.

## Known Limitations

- The daily summary and tomorrow's forecast will not ring on their own in this version unless the system has granted the app permission to post scheduled reminders, as explained above; the system calendar option only replaces before-class and first-period reminders, not the daily summary or tomorrow's forecast.
- Widgets, notifications and academic logins have not been verified on a physical HarmonyOS device.
- Ellucian Banner, Stud.IP and the Chaoxing fallback endpoint have not been verified with real accounts.

## Verification

- Tests: 1,376 Node tests passed, 0 failed.
- Build: versionName 1.1.3, versionCode 10105
- Signed app package: 7,930,872 bytes, SHA-256 `d78d70fb7450d00e11f7c498b00b71ce5ce7900933400a235a45abf3317b17dc`
- Signed HAP: 21,137,042 bytes, SHA-256 `f66153f3d7a0e5b76e4190b41a38e0f9e4ea9e714d3c891b39f119c58ad4546c`

---

# Sleepy for HarmonyOS v1.1.3

> 新支持两套教务系统；新增「卡片文字」设置页，可调课程名的字号与位置；导入现在可以覆盖当前课表，不必每次都新建。

## 新增功能

### 新支持两套教务系统，新增卡片文字设置页

教务导入现在支持使用 Ellucian Banner 或 Stud.IP 的学校。新增「卡片文字」设置页，可以分别设置课程名和副信息行的字号、最多显示行数，以及上下、左右位置，并在真实课程卡上实时预览。节次表头设置页也新增了字号和宽度两个滑杆；两处设置页的预览都改用网格真实的列宽、行高和课程配色，不再是近似效果。

## 改进与修复

### 教务导入

- 超星的学生端导入在教务端把已登录的学生判定为「无权限访问」时，改走学生自己的接口。
- 金智导入补全了节次时间，某几周由代课老师上课时会显示实际任课老师；选校列表里每所学校新增一个排错入口，只抓取课表并显示课程与节次时间条数，不写入任何数据。
- 导入草稿现在会记住原本要导入到的课表，续做时直接并入该课表，不会变成新建课表。草稿首次保存失败可以重试；被删除的草稿不会被之后的自动保存又写回来。
- 导入时新增「覆盖当前课表」选项（默认关闭），不必每次都新建课表。覆盖只删除目标课表自己的课程，保留它的颜色和提醒设置；删除和导入在同一步完成，撤销一次即可连同被删课程在系统日历里的第一节课闹钟一起恢复。
- 表格导入（CSV、HTML）现在能识别没有教师列的表头、分号和全角分隔符，以及课程自带起止时间的列。
- AI 识别导入（把课表粘贴为文字）的提示词重写过，现在接受 PDF、HTML、Excel、CSV、ICS 文件和直接粘贴的文字，不再只认截图；缺少星期或节次的课程行会被提示，不再悄悄落到周一第 1 节。

### 备份、导出与分享

- 备份与恢复现在包含今日小组件外观和大尺寸周视图小组件的节次列位置。
- 绑定了独立作息表的课表，导出和分享现在使用当前生效的节次时间，不再是过时的时间。
- 导出为 JSON 或 ICS 后再导入，会保留学期起始日、总周数、备注、简称和课程分组。
- 恢复备份后会列出被忽略的模块；读取失败时会说明是哪一类：不是备份文件、来自更新的版本，还是文件已损坏。

### 课表与课程

- 加课页和编辑课页在有未保存的改动时，点返回会先弹出确认框。
- 带季节版本的节次表现在只会把你实际改过的行并入基准时间，不再把当季生效的时间固化成全年基准。

### 设置与外观

- 各页面的大标题、分组标题、卡片标题、设置项正文与说明文字统一了字号、字重与颜色，主题切换栏改为独占一整行。

### 提醒与日历

- 系统没有允许本应用发送定时提醒时，提醒页会说明原因，并提示课前提醒、每日摘要和第 1 节闹钟都不会响；把课表写入系统日历（走导出页里同一个日历导入功能）只能替代课前提醒和第 1 节闹钟，每日摘要和明日预告本版本没有替代方式。

## 已知限制

- 本版本中，每日摘要和明日预告在系统没有允许本应用发送定时提醒时不会由应用自己响起，原因见上文；写入系统日历只能替代课前提醒和第 1 节闹钟，不能替代每日摘要或明日预告。
- 小组件、通知、教务登录尚未在鸿蒙真机上验证。
- Ellucian Banner、Stud.IP 与超星的备用接口尚未用真实账号验证过。

## 验证

- 测试：1376 项 Node 测试全部通过。
- 构建：versionName 1.1.3，versionCode 10105
- 签名 App 包：7,930,872 字节，SHA-256 `d78d70fb7450d00e11f7c498b00b71ce5ce7900933400a235a45abf3317b17dc`
- 签名 HAP：21,137,042 字节，SHA-256 `f66153f3d7a0e5b76e4190b41a38e0f9e4ea9e714d3c891b39f119c58ad4546c`
