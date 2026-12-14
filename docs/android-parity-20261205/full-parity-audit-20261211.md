# Sleepy HarmonyOS ↔ Android 全页面对齐审计（2026-12-11）

基线：Android `github/main` = `61375a64a5e4ae3007e257391144c706760bfa31`（工作树 HEAD 已过时，全部比对走 `git show github/main:`）。
目标：HarmonyOS `master` HEAD `c31dd1f` + 本轮未提交改动。

## 一、"设置凭空消失"的最终根因

上一轮补齐 323 个静态 `$r` 缺键后仍有文案缺失。本轮定位到**第二类缺键**，此前所有门禁都看不见：

键名不是写在 `getStringByNameSync('key')` 调用点，而是**作为函数参数/变量传进去**。

```typescript
// pages/ReminderPage.ets:366,374
return buildDailyPreviewText(p.today, 'reminder_preview_today_date');
return buildDailyPreviewText(p.tomorrow, 'reminder_preview_tomorrow_date');
```

```typescript
// widgets/ReminderPreview.ets:261
const dateLabel: string = rm.getStringByNameSync(dateLabelRes, shortDateSlash(day.date), localizedDay(dow));
```

这两个键在鸿蒙 6 个 `string.json` 里**完全不存在**。`getStringByNameSync` 运行时抛异常，
`buildDailyPreviewText` 的调用链没有 try/catch 兜底时整块预览文本变空，
提醒页的今日/明日摘要直接消失。`check-resource-keys.mjs` 的正则只匹配
`getString(?:ByName)?Sync\(\s*'key'` 这种直接字面量，扫不到变量入参，所以历次门禁全绿。

**已修**：6 语言补齐 `reminder_preview_today_date` / `reminder_preview_tomorrow_date`
（值取自 Android 运行时真值 `今日 %1$s（%2$s）` / `明日 %1$s（%2$s）` 等）。

**已加门禁**：`tools/harmony/check-key-closure.mjs`（反向闭包）。做法：

1. 从 `github/main` 的 `app/src/main/res/values*/**/*.xml` 收集 Android 全部资源键名
   （`<string>` / `<string-array>` / `<plurals>` 的 `name` 属性）。键名是 ASCII 标识符，
   不涉及 AAPT2 值转义语义，直接解析属性安全。
2. 扫鸿蒙全部 `.ets` 里的**所有键形状字面量**（`'` 或 `"` 包裹、小写开头、含下划线）。
3. 任何字面量只要等于一个 Android 资源键名，就必须在鸿蒙资源里存在；
   且 string 类型要求 6 语言目录齐全（缺一个语言 → 该语言运行时抛异常，同样表现为文案消失）。
4. 前缀拼接（`'day_short_' + n`）放行：前缀能命中真实键即可。

红绿验证：把 `reminder_preview_today_date` 从 base 删掉后门禁输出
`FAIL: 1 Android-key reference(s) missing from harmony resources`（退出码 1），修回后 PASS。
这一类缺陷从此封死。当前 695 个键形状字面量全部闭包通过。

## 二、文案值对齐（用 AAPT2 运行时真值，禁止裸读 XML）

真值源：`/tmp/parity/android_faithful.json`（AAPT2 语义解码：实体、`\n`/`\t`/`\_`/`\ ` 转义、
连续空白折叠、引号剥离全部还原）。裸读 XML 会因转义差异虚报几百条差异。

本轮修改（6 语言共 73 个值 + 2 个新键 × 6 = 85 次写入）：

- **同键值逐字校验**：`base/zh_CN/zh_TW/en_US/es_ES/ja_JP` 与 Android 同名键，
  差异数 **0**（含 `%1$s` 占位符位置、全角括号、破折号、双空格）。
- **鸿蒙独有键按 Android 原文对齐**：23 个鸿蒙独有键在 Android 有唯一同文案孪生键，
  其非中文语言值此前是自造翻译。全部改回 Android 对应键的原值。
  例：`cmp_save_occurrence` ← `occurrence_save`（ja `今回の授業を保存`）、
  `cmp_processing` ← `occurrence_busy`（en `Saving…`）、
  `pg_preview_no_data_future` ← `reminder_before_class_preview_dynamic_no_course`、
  `pg_auto_short` ← `label_from`（en `From` / es `Desde` / ja `開始`）。
- **主题预设名回到 Android 同名键**：`ThemePresets` 的 default 预设原先用自造键
  `utl_theme_preset_default`（值 `默认淡紫` / `Default lilac`），
  改为 Android 真键 `theme_name_default`（值 `淡紫` / `Lilac` / `Lila` / `ライラック`），
  并删除自造键的 6 语言条目。
- **复数**：6 个 `plural.json` 与 Android `plurals` 逐档一致
  （`school_location_city`、`school_location_city_compact`，en/es 有 one+other）。

## 三、逐页核对结论（源码级）

| 域 | 判定 | 依据 |
|---|---|---|
| 路由闭包 | 一致 | `check-route-parity`：Android 27 路由 → 26 注册页 + 7 form 页，覆盖全部 33 个 `@Entry` |
| 图标 | 一致 | `check-icon-parity`：72 引用媒体全解析，62 个 SVG 纯矢量，Android 自定义图标 18 个全覆盖；仅 16 个 PNG（launcher + 15 widget 预览，与 Android 同源） |
| 教务抓取 JS | 逐字一致 | `audit-fetchjs-diff`：27 个模板 `IDENTICAL` |
| 学校目录/协议/9 fetch case/15 widget variant | 一致 | `check-jw-widget-parity` |
| 排版 token | 一致 | `check-theme-parity`：19 token + management 度量 + TodayPage 文本/布局 |
| 我的页分组 | 一致 | `settings_group_appearance_display` / `schedule_reminders` / `general_data`，行序 Palette→ViewWeek / Notifications→DateRange→Widgets / Tune→SaveAlt + 独立 About，与 `MineScreen.kt:162-238` 同构；箭头恒显 |
| 底栏 | 一致 | Material 分支 80/24/12，指示器与 badge（仅 Mine，受 `updateNoticeVisible`）对齐 `SleepyNavHost.kt:616` |
| 数据层事务 | 已修 | `pendingNewTable` 回滚、课组替换、单次课拆行、撤回恢复全部单事务；插入失败回滚 |
| 关于页更新横幅 | 一致 | 仅在「关于」页，条件 `updateNoticeVisible && updateAvailable != null`，与 `AboutScreen.kt:286-315` 同构；首页无横幅 |
| 空态背景 | 一致 | 课表空态为 `surfaceContainer` 实色卡 + 圆角，无半透明黑底；`#00000040` 只用于弹层遮罩（Android `AlertDialog` scrim 等价） |

### 平台差异（保留，非缺陷，逐条核实过）

1. **内嵌更新日志**：`UpdateChangelogDialog.ets` 的 `EMBEDDED_CHANGELOG` 是 GitHub Release 正文快照。
   Android 无内嵌兜底（网络失败显示空 changelog）。用户报的「首页更新横幅」实际来自这份快照 + 旧构建渲染，
   现行代码路径只在关于页触发。
2. **语言名与课程分类关键词硬编码**：`简体中文/繁體中文/日本語` 与
   `英语/军事/高数/思政` 等关键词在 Android 同样是 Kotlin 字面量
   （`GeneralSettingsScreen.kt:48`、`shiguang` 脚本、`WeekGridPreviewActivity.kt:135`），不判差异。
3. **教务内部错误文案**：`BackupCredentialStore` / `JwWebViewLoginScreen` 的部分内部串在 Android
   也是 Kotlin 字面量（`ImportedPeriodTableDraft.kt:20`、`JwWebViewLoginScreen.kt:262,270,2955,2968`），逐条对齐。
4. **TimePickerDialog 标题**：Android `AlertDialog(title = R.string.select_time)`；
   OpenHarmony `TimePickerDialogOptions`（SDK 6.0.1(21) 实测）字段集只有
   `useMilitaryTime/disappearTextStyle/textStyle/acceptButtonStyle/cancelButtonStyle/
   selectedTextStyle/maskRect/alignment/offset/shadow/onAccept/onCancel/onChange/onEnterSelectedArea/backgroundColor`，
   没有 title。系统弹窗无标题是平台约束。`new_course`、`agenda_more`、`select_time`、
   `notif_date_title`、`update_downloading`、`timeslot_*`（拖拽排序，Android `reorderEnabled` 三处调用均未开启）
   等 Android 键属于无对应渲染点的死文案，按平台差异保留，未伪造入口。
5. **签名**：`build-profile.json5` 无 `signingConfigs`，全盘无含 `bundle-info` 的 profile，
   只能产 unsigned HAP。上架发布证书 + Profile 需在 AGC 生成。

## 四、门禁（本轮最后真实运行）

```
node check-arkts.mjs                          → exit 0
node tools/harmony/check-key-closure.mjs      → PASS 695 key-shaped literals, 1596 string + 8 strarray + 2 plural
node tools/harmony/check-resource-keys.mjs    → PASS 153 literal keys, 6 locales
node --test tools/harmony/*.test.mjs          → # tests 73 / pass 73 / fail 0
node tools/harmony/check-route-parity.mjs     → PASS 27 routes → 26 pages
node tools/harmony/check-theme-parity.mjs     → PASS 19 typography tokens
node tools/harmony/check-jw-widget-parity.mjs → PASS catalogs/protocols/9 fetch cases/15 variants
node tools/harmony/check-icon-parity.mjs      → PASS 72 media, 62 SVG vector-only
node tools/harmony/audit-fetchjs-diff.mjs     → ALL 27 FETCH JS TEMPLATES IDENTICAL
node tools/harmony/verify-fixes.mjs           → ALL FIX VERIFICATIONS PASS
```

## 五、验收边界（不虚报）

已完成：源码逐页核对 + 10 条自动化门禁 + HAP 构建通过。
未完成：**设备端逐屏逐交互的像素级验收**。Previewer 引擎此前 `ENGINE_CRASH`，
且本轮按要求不操控桌面（不截图、不点击），所以运行时视觉一致性没有证据。
"一级到一百级页面 1:1 复刻"目前只能声明到**源码与契约层**，运行时层待验。
