import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';

// 证据链: Android 真源 worktree /tmp/parity/android-main @ b356e2349 (v1.1.0 应用源码):
//   ExportScreen.kt (792L) / BackupScreen.kt (516L) / WebDavBackupControls.kt (423L) /
//   CourseListScreen.kt (207L) / SettingsLayout.kt:539-558 (settingsSection) /
//   SettingsCards.kt:65-80 (SectionHeader) / TimeTableEntity.kt:89-94 (hydratedWith) /
//   ScheduleViewModel.kt:373-383 (selectedTableId 偏好优先) /
//   GlassButtons.kt:222-247 (GlassButton 默认 contentPaddingFor(MinHeight)) /
//   GlasmioChromeBridge.kt:458-503 (SleepyGlassActionButton shape=Buttons.shape=large16,
//   contentPadding=ButtonDefaults.ContentPadding=h24v8)。
// M3 bytecode (material3-android 1.5.0-rc01 classes.jar javap, /tmp/m3check):
//   ButtonDefaults.MinHeight 非 precision = 40; contentPaddingFor(40) → SmallContentPadding
//   = h16 + SmallVerticalPadding(非 precision=10); ButtonDefaults.shape = CornerFull(胶囊);
//   AlertDialog: DialogPadding 24 / TitlePadding bottom16 / TextPadding bottom24 /
//   headlineSmall 24/32 (precision 分支才 copy 20/26) / shape 28 / container SurfaceContainerHigh /
//   按钮 FlowRow spacedBy(8,8) 右对齐; TextFieldDefaults.MinHeight 56。
// 红绿: DEEP_PAGES_A_ROOT 指向 git show HEAD 导出树时红, 工作树绿。

const root = process.env.DEEP_PAGES_A_ROOT ?? new URL('../../', import.meta.url).pathname;
const read = (p) => readFileSync(join(root, p), 'utf8');

const exp = read('entry/src/main/ets/pages/ExportPage.ets');
const backup = read('entry/src/main/ets/pages/BackupPage.ets');
const course = read('entry/src/main/ets/pages/CourseListPage.ets');

// 截取函数体/Builder 体: 起于签名, 止于第一个两空格缩进的 "}"(struct 成员收尾)
const fn = (src, sig) => {
  const m = src.match(new RegExp(sig.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '[\\s\\S]*?\\n  \\}'));
  assert.ok(m && m[0].length > 0, `未找到 ${sig}`);
  return m[0];
};
// 顶层函数(0 缩进收尾)
const fn0 = (src, sig) => {
  const m = src.match(new RegExp(sig.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '[\\s\\S]*?\\n\\}'));
  assert.ok(m && m[0].length > 0, `未找到 ${sig}`);
  return m[0];
};

// ═══════════ ExportPage ↔ ExportScreen.kt ═══════════

test('E1 分区结构 = settingsSection(sharing first → calendar_assistants), 课表 7 项/作息 2 项顺序锁定 (kt:245-455)', () => {
  // kt:286 settingsSection(sharing) 在前, :396 calendar_assistants 在后;
  // SettingsLayout.kt:539-550 SettingsSection padding(top = first?0:12), 标题 bottom8。
  const section = fn(exp, '@Builder TimetableSection()');
  assert.match(section, /Column\(\{ space: SettingsLayout\.cardGap \}\)/);
  assert.match(section, /SettingsSection\(\{\s*title: \$r\('app\.string\.settings_export_sharing'\),\s*first: true/);
  assert.match(section, /SettingsSection\(\{\s*title: \$r\('app\.string\.settings_export_calendar_assistants'\)/);
  // 旧手写 sectionSpacing+headerGap 双层 Column 禁止回潮(分区总距 24+8 与 Android 12+8 不符)
  assert.doesNotMatch(section, /sectionSpacing/);
  assert.doesNotMatch(section, /SettingsSectionTitle/);

  const sharing = fn(exp, '@Builder SharingGroup()');
  const order = ['export_web_link_title', 'settings_export_native_file_title',
    'export_share_title', 'export_json_title'];
  let last = -1;
  for (const key of order) {
    const idx = sharing.indexOf(key);
    assert.ok(idx > last, `sharing 顺序错位: ${key}`);
    last = idx;
  }
  const icons = ['link', 'star', 'share', 'code'];
  let lastIcon = -1;
  for (const ic of icons) {
    const idx = sharing.indexOf(`this.ExportItem('${ic}'`);
    assert.ok(idx > lastIcon, `sharing 图标顺序错位: ${ic}`);
    lastIcon = idx;
  }

  const cal = fn(exp, '@Builder CalendarAssistantsGroup()');
  const calOrder = ['calendar_import_title', 'export_ics_title', 'export_xiaoai_title'];
  last = -1;
  for (const key of calOrder) {
    const idx = cal.indexOf(key);
    assert.ok(idx > last, `calendar_assistants 顺序错位: ${key}`);
    last = idx;
  }
  // kt:400-403 副标题 loadedCourses==null 且非当前表 → calendar_import_loading
  assert.match(cal, /calendar_import_loading/);

  const period = fn(exp, '@Builder PeriodTableSection()');
  // kt:248/:266 作息表模式无分区标题, 仅 Star native + Code json 两项
  assert.doesNotMatch(period, /SettingsSection/);
  const pIdx = period.indexOf('period_table_share_native_title');
  const jIdx = period.indexOf('period_table_share_json_title');
  assert.ok(pIdx >= 0 && jIdx > pIdx);
  assert.match(period, /this\.doExportPeriodNativeFile\(\)/);
  assert.match(period, /this\.doExportPeriodJson\(\)/);
});

test('E2 ExportItem = headingStyle600 + v14 + leading 44 medium12 Icon24 (kt:583-629)', () => {
  const item = fn(exp, '@Builder ExportItem(');
  // kt:625 标题 SettingsLayout.headingStyle = titleSmall14 + SemiBold(600)
  assert.match(item, /titleFontWeight: SettingsLayout\.headingStyle\.fontWeight/);
  // kt:606 padding(horizontal16, vertical14); 无右侧箭头(leading 自绘)
  assert.match(item, /verticalPadding: 14/);
  assert.match(item, /showDisclosure: 0/);
  const leading = fn(exp, '@Builder ExportLeading(');
  // kt:610-621 Box 44×44 clip(medium12) primaryContainer, Icon 默认 24 tint onPrimaryContainer
  assert.match(leading, /\.width\(44\)\.height\(44\)\.borderRadius\(SleepyShapes\.medium\)/);
  assert.match(leading, /backgroundColor\(colors\(this\.isDark\)\.primaryContainer\)/);
  const iconSizes = leading.match(/\.width\(24\)\.height\(24\)\.fillColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/g) ?? [];
  assert.equal(iconSizes.length, 6, '六个图标全部 24dp');
  // 旧 20dp 图标禁止回潮
  assert.doesNotMatch(leading, /\.width\(20\)\.height\(20\)/);
});

test('E3 InfoCard = primaryContainer large16 padding20, 标题16Bold + ExpandMore24 + 副标题14 gap4 (kt:191-241)', () => {
  const card = fn(exp, '@Builder InfoCard()');
  assert.match(card, /\.padding\(20\)\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(card, /backgroundColor\(colors\(this\.isDark\)\.primaryContainer\)/);
  assert.match(card, /\.fontSize\(16\)\.fontWeight\(FontWeight\.Bold\)/);
  assert.match(card, /ic_expand_more'\)\)\.width\(24\)\.height\(24\)/);
  assert.match(card, /\.margin\(\{ top: 4 \}\)/);
  // 副标题由经典卡片与液态玻璃行共用
  assert.match(card, /this\.infoSubtitle\(\)/);
  assert.match(fn(exp, '@Builder GlassInfoRow()'), /this\.infoSubtitle\(\)/);
  const subtitle = fn(exp, 'private infoSubtitle()');
  assert.match(subtitle, /export_course_count/);
  assert.match(subtitle, /export_start_date/);
  assert.match(subtitle, /period_tables_title/);
  assert.match(subtitle, /period_table_nodes_count/);
  assert.match(card, /this\.showTablePicker = true/);
});

test('E4 TablePicker = MaterialAlertDialog 壳28 + padding24 + 标题24/32 bottom16 + 列表 max360 spacedBy2 (kt:461-517)', () => {
  const dlg = fn(exp, '@Builder TablePickerDialog()');
  // matchMaterialLayout=true → MaterialAlertDialog: shape28, container SurfaceContainerHigh,
  // DialogPadding24, 标题 headlineSmall24/32, TitlePadding bottom16, titleContentColor=onSurface
  assert.match(dlg, /\.fontSize\(24\)\.lineHeight\(32\)/);
  assert.match(dlg, /export_pick_table'\)\)\.fontSize\(24\)/);
  assert.match(dlg, /\.padding\(\{ bottom: 16 \}\)/);
  assert.match(dlg, /\.padding\(24\)\.borderRadius\(28\)\.backgroundColor\(colors\(this\.isDark\)\.surfaceContainerHigh\)/);
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  // 旧 20/Medium 标题与 surface 底色禁止回潮
  assert.doesNotMatch(dlg, /fontSize\(20\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(dlg, /constraintSize\(\{ maxHeight: 360 \}\)/);
  assert.match(dlg, /Column\(\{ space: 2 \}\)/);
  // kt:490-496 分隔线仅当有作息表: 0.5dp outlineVariant, vertical padding8
  assert.match(dlg, /\.height\(0\.5\)\.backgroundColor\(colors\(this\.isDark\)\.outlineVariant\)/);
  assert.match(dlg, /\.margin\(\{ top: 8, bottom: 8 \}\)/);
  // kt:481 当前默认表徽标; kt:503 作息副标题 period_tables_title
  assert.match(dlg, /export_current_table_badge/);
  assert.match(dlg, /this\.PickerRow\(\{ title: pt\.name, subtitle: \$r\('app\.string\.period_tables_title'\)/);

  const row = fn(exp, '@Builder PickerRow(');
  // kt:530-565 clip(small8), 选中 primaryContainer/未选 surfaceContainer, v10 h8,
  // 标题 bodyMedium+Medium maxLines2, 副标题 labelSmall11, 选中 Check18 primary
  assert.match(row, /\.padding\(\{ top: 10, bottom: 10, left: 8, right: 8 \}\)/);
  assert.match(row, /\.borderRadius\(SleepyShapes\.small\)/);
  assert.match(row, /backgroundColor\(\$\$\.selected \? colors\(this\.isDark\)\.primaryContainer : colors\(this\.isDark\)\.surfaceContainer\)/);
  assert.match(row, /\.fontSize\(14\)\.fontWeight\(FontWeight\.Medium\)/);
  assert.match(row, /\.maxLines\(2\)/);
  assert.match(row, /\.fontSize\(11\)/);
  assert.match(row, /ic_check'\)\)\.width\(18\)\.height\(18\)/);
});

test('E5 hydratedTable: 全部课表导出与分享入口用水合表, 原生 P 区块保留基准时间', () => {
  const hydrated = fn(exp, 'private hydratedTable()');
  // TimeTableEntity.kt:89-94 copy(nodesPerDay, timeJson=effectiveTimeJson(date), smartConfigJson)
  assert.match(hydrated, /nodesPerDay: period\.nodesPerDay/);
  assert.match(hydrated, /timeJson: period\.effectiveTimeJson\(\)/);
  assert.match(hydrated, /smartConfigJson: period\.smartConfigJson/);
  assert.match(hydrated, /new TimeTableEntity\(\{/);
  const link = fn(exp, 'private async doShareWebLink()');
  assert.match(link, /const table: TimeTableEntity \| null = this\.hydratedTable\(\)/);
  assert.match(link, /this\.currentBoundPeriodExport\(\)/);
  // kt:519-525 CalendarImportDialog(table = hydratedTable)
  assert.match(exp, /if \(this\.showCalendarImport && this\.hydratedTable\(\) !== null\)/);
  assert.match(exp, /table: this\.hydratedTable\(\) as TimeTableEntity/);
  // 绑定作息表改动后课表兼容列不回写, 任何导出入口读原始表都会带出过期时间
  for (const sig of ['private async doExportNativeFile()', 'private async doShareNativeText()',
    'private async doExportWakeUpFile()', 'private async doExportIcsFile()',
    'private async launchXiaoaiImport()']) {
    assert.match(fn(exp, sig), /const table: TimeTableEntity \| null = this\.hydratedTable\(\)/);
    assert.doesNotMatch(fn(exp, sig), /this\.currentTable\(\)/);
  }
  // 小爱不能再让基准作息覆盖水合后的当季时间
  assert.match(fn(exp, 'private async launchXiaoaiImport()'), /buildXiaoaiPresetData\(table, this\.courses, null\)/);
  assert.match(fn(exp, 'private async doExportNativeFile()'), /this\.currentBoundPeriodExport\(\)/);
  // 课表页的分享面板同样传水合表
  const schedule = read('entry/src/main/ets/pages/SchedulePage.ets');
  assert.match(schedule, /ShareScheduleSheet\(\{\s*table: this\.displayTable\(\) \?\? null,/);
});

test('E6 文件名/落盘/分享 = stamp yyyyMMdd_HHmmss + exportAndShare 落盘后分享 (kt:257/:274/:332/:385/:428/:631-670)', () => {
  assert.match(exp, /return `\$\{y\}\$\{mo\}\$\{da\}_\$\{h\}\$\{mi\}\$\{s\}`;/);
  for (const [sig, ext] of [['private async doExportNativeFile()', '.sleepy'],
    ['private async doExportWakeUpFile()', '.json'],
    ['private async doExportIcsFile()', '.ics'],
    ['private async doExportPeriodNativeFile()', '.sleepy'],
    ['private async doExportPeriodJson()', '.json']]) {
    const body = fn(exp, sig);
    assert.match(body, /exportStamp\(\)/);
    assert.ok(body.includes(`${ext}\``), `${sig} 扩展名 ${ext}`);
    assert.match(body, /this\.saveExportFile\(/);
  }
  // kt:637-670 exportAndShare = 写文件 + ACTION_SEND + toast export_saved_to;
  // 鸿蒙 picker 落盘 → export_saved_to → systemShare uri 分享, 失败回退文本分享
  const save = fn(exp, 'private async saveExportFile(');
  assert.match(save, /export_saved_to/);
  assert.match(save, /this\.shareSavedFile\(uris\[0\], fileName, content\)/);
  assert.match(save, /export_failed/);
  const share = fn(exp, 'private async shareSavedFile(');
  assert.match(share, /uri: uri/);
  assert.match(share, /UniformDataType\.ICS/);
  assert.match(share, /getUniformDataTypeByFilenameExtension\('\.json'\)/);
  assert.match(share, /this\.copyExportText\(content\)/);
  // kt:248-264 作息原生项是 exportAndShare(写文件+分享), 不是只分享文本
  assert.doesNotMatch(exp, /doSharePeriodText/);
});

test('E7 日历权限拒绝静默 + 小爱错误映射 (kt:153-164/:746-792)', () => {
  const perm = fn(exp, 'private async openCalendarImport()');
  // kt:157-164 拒绝 → 停留本页, 无任何 toast
  assert.doesNotMatch(perm, /showToast/);
  assert.doesNotMatch(perm, /pg_calendar_perm_denied_hm/);
  assert.match(perm, /requestPermissionsFromUser/);
  assert.match(perm, /this\.showCalendarImport = true/);

  const xiaoai = fn(exp, 'private async launchXiaoaiImport()');
  assert.match(xiaoai, /export_xiaoai_empty/);
  assert.match(xiaoai, /export_xiaoai_launched/);
  assert.match(xiaoai, /export_xiaoai_not_installed/);
  // kt:778-781 SecurityException → export_failed; build 失败才走 xiaoaiErrorMessage
  assert.match(xiaoai, /this\.toastResource\(\$r\('app\.string\.export_failed'\)\)/);
  assert.match(xiaoai, /this\.xiaoaiErrorMessage\(buildError as Object\)/);
  assert.match(xiaoai, /ohos\.want\.action\.viewData/);
  const msg = fn(exp, 'private xiaoaiErrorMessage(');
  assert.match(msg, /export_xiaoai_missing_period_time/);
  assert.match(msg, /export_xiaoai_invalid/);
});

test('E8 空态/页边距/初始选表 (kt:112/:173-188, ScheduleViewModel.kt:373-383)', () => {
  // kt:173 空态 = 课表与作息表都不存在
  assert.match(exp, /this\.tables\.length === 0 && this\.periodTables\.length === 0/);
  assert.match(exp, /export_no_table/);
  // kt:180-188 LazyColumn h16 top+16 bottom+16 spacedBy12
  assert.match(exp, /Column\(\{ space: 12 \}\)/);
  assert.match(exp, /\.padding\(\{ left: 16, right: 16, top: 16, bottom: 16 \}\)/);
  // kt:112 effectiveId 跟随 state.selectedTableId; VM:373-383 偏好表优先 → 默认表 → 首表
  const appear = fn(exp, 'async aboutToAppear()');
  assert.match(appear, /AppPrefs\.getCurrentTableId\(\)/);
  assert.match(appear, /pref \?\? def \?\? this\.tables\[0\]/);
});

// ═══════════ BackupPage ↔ BackupScreen.kt + WebDavBackupControls.kt ═══════════

test('B1 页面结构 = migration_sub → 双行卡(create/restore) → WebDav 卡, cardGap12 页边距16 (kt:299-410)', () => {
  const bodyMatch = backup.match(/@Builder\s*\n  PageBody\(\) \{[\s\S]*?\n  \}/);
  assert.ok(bodyMatch && bodyMatch[0].length > 0, '未找到 PageBody');
  const body = bodyMatch[0];
  assert.match(body, /Column\(\{ space: SettingsLayout\.cardGap \}\)/);
  assert.match(body, /settings_migration_sub/);
  const createIdx = body.indexOf('settings_backup_create');
  const restoreIdx = body.indexOf('settings_backup_restore');
  const webdavIdx = body.indexOf('webdav_section_title');
  assert.ok(createIdx >= 0 && restoreIdx > createIdx && webdavIdx > restoreIdx);
  assert.match(body, /settings_migration_export_sub/);
  assert.match(body, /settings_migration_import_sub/);
  assert.match(body, /webdav_configured_sub/);
  assert.match(body, /webdav_section_sub/);
  // kt:345/:378 ActionRow busy alpha0.5 + 点击守卫
  const row = fn(backup, '@Builder ActionRow(');
  assert.match(row, /\.opacity\(this\.busy \? 0\.5 : 1\)/);
  assert.match(row, /if \(this\.busy\) return;/);
  assert.match(row, /ic_chevron_right'\)\)\s*\.width\(24\)\.height\(24\)/);
});

test('B2 WebDAV 上传按钮 = SleepyGlassActionButton min40 large16 h24v8 + busy Progress18+gap8+working (kt:150-159)', () => {
  // kt:150-156 SleepyGlassActionButton — busy 时 Progress18 + gap8 + working, 非 busy 才 upload
  assert.match(backup, /kt:150-156 SleepyGlassActionButton/);
  // Material 分支专属断言 — Glasmio 分支 (kt WebDavBackupControls.kt:72-105) 走行式 SettingsListRow,
  // 2026-12-13 双分支后从 "} else {" 起截取, 避免误吞 Glasmio 行集。
  const elseAt = backup.indexOf('this.ActionRow($r(\'app.string.settings_backup_create\')');
  const card = backup.slice(elseAt).match(/if \(this\.webdavConfigured\) \{[\s\S]*?\.onClick\(\(\): void => \{ this\.loadRemoteBackups\(\); \}\);/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /LoadingProgress\(\)\.width\(18\)\.height\(18\)\.color\(colors\(this\.isDark\)\.onPrimary\)/);
  assert.match(card, /Row\(\{ space: 8 \}\)/);
  assert.match(card, /webdav_working/);
  assert.match(card, /webdav_upload/);
  // busy 分支里不再显示 upload 文本(旧双文本形态禁止回潮)
  const busyBranch = card.match(/if \(this\.busy\) \{[\s\S]*?\} else \{/)?.[0] ?? '';
  assert.ok(busyBranch.length > 0);
  assert.doesNotMatch(busyBranch, /webdav_upload/);
  assert.match(card, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(card, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(card, /\.borderRadius\(16\)/);
  assert.match(card, /\.enabled\(!this\.busy && !this\.passwordNeedsReentry\)/);
  // kt:157-159 TextButton restore 同 enabled
  assert.match(card, /webdav_restore/);
  // kt:143-149 passwordNeedsReentry 红字
  assert.match(card, /webdav_password_reentry_notice/);
});

test('B3 口令三态 + 失败只写弹窗红字 (kt:211-241, WebDavBackupControls.kt:320-330)', () => {
  const save = fn(backup, 'private async testAndSaveWebDav()');
  // passwordForTest: 输入非空→输入; hasStoredPassword→已存口令; 否则 ""
  assert.match(save, /const passwordForTest: string = this\.webdavPassword\.length > 0/);
  assert.match(save, /hasStored \? \(saved as SavedWebDavSettings\)\.password : ''/);
  // passwordToSave: 输入非空→输入; hasStoredPassword→null(保留); 否则 ""(删除)
  assert.match(save, /const passwordToSave: string \| null = this\.webdavPassword\.length > 0/);
  assert.match(save, /hasStored \? null : ''/);
  assert.match(save, /this\.client\.testConnection\(config, passwordForTest\)/);
  assert.match(save, /webdav_config_saved/);
  // kt:225-238 失败只写 webDavDialogError(弹窗内红字), 不弹 toast
  const catchBlock = save.match(/\} catch \(e\) \{[\s\S]*?\} finally \{/)?.[0] ?? '';
  assert.ok(catchBlock.length > 0);
  assert.match(catchBlock, /this\.errorMessage = BackupPage\.webdavErrorText/);
  assert.doesNotMatch(catchBlock, /showToast/);
});

test('B4 上传文件名带毫秒, 本地导出无毫秒 (kt:201/:250)', () => {
  assert.match(backup, /function backupStampMillis\(\): string/);
  assert.match(backup, /return `\$\{backupStamp\(\)\}-\$\{msStr\}`;/);
  const upload = fn(backup, 'private async uploadToWebDav()');
  assert.match(upload, /sleepy-backup-\$\{backupStampMillis\(\)\}\$\{BACKUP_SUFFIX\}/);
  assert.match(upload, /webdav_upload_done/);
  const local = fn(backup, 'private async exportLocal()');
  assert.match(local, /sleepy-backup-\$\{backupStamp\(\)\}\$\{BACKUP_SUFFIX\}/);
  assert.match(local, /settings_migration_export_ok/);
  assert.match(local, /settings_migration_export_fail/);
});

test('B5 runImport: busy 守卫 + finally 清 pendingImportBytes (kt:122-150)', () => {
  const run = fn(backup, 'private async runImport(');
  assert.match(run, /if \(this\.busy\) return;/);
  assert.match(run, /settings_migration_import_done/);
  assert.match(run, /settings_migration_import_fail/);
  assert.match(run, /WidgetUpdater\.refreshAll\(\)/);
  // kt:145-148 finally — 成功失败都清
  const finallyBlock = run.match(/\} finally \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(finallyBlock.length > 0);
  assert.match(finallyBlock, /this\.pendingImportBytes = new Uint8Array\(0\)/);
  assert.match(finallyBlock, /this\.busy = false/);
  // 成功分支里不再单独清(旧形态)
  const tryBlock = run.match(/try \{[\s\S]*?\} catch/)?.[0] ?? '';
  assert.doesNotMatch(tryBlock, /pendingImportBytes = new Uint8Array\(0\)/);
});

test('B6 webdav_error_* 8 键映射 + generic 兜底 (kt:95-113)', () => {
  const map = fn(backup, 'private static webdavErrorText(');
  for (const key of ['webdav_error_configuration', 'webdav_error_https', 'webdav_error_authentication',
    'webdav_error_forbidden', 'webdav_error_http_status', 'webdav_error_too_large',
    'webdav_error_response', 'webdav_error_network', 'webdav_error_generic']) {
    assert.match(map, new RegExp(key));
  }
  assert.match(map, /getStringByNameSync\('webdav_error_http_status', e\.statusCode\)/);
});

test('B7 forgetWebDav: busy 守卫 + try/catch + 成功关设置弹窗 (kt:436-453)', () => {
  const forget = fn(backup, 'private async forgetWebDav()');
  assert.match(forget, /if \(this\.busy\) return;/);
  assert.match(forget, /this\.busy = true/);
  assert.match(forget, /BackupCredentialStore\.clear/);
  assert.match(forget, /webdav_config_forgotten/);
  assert.match(forget, /this\.showWebDavSettings = false/);
  assert.match(forget, /BackupPage\.webdavErrorText\(e, getContext\(this\)\)/);
  assert.match(forget, /this\.busy = false/);
});

test('B8 导入确认弹窗 = 取消/覆盖/合并靠右可换行 (M3 AlertDialogFlowRow), 取消清 bytes, M3 标题24 bottom16 文本 bottom24 (kt:465-515)', () => {
  const dlg = fn(backup, '@Builder ImportConfirmDialog()');
  assert.match(dlg, /settings_migration_import_dialog_title/);
  assert.match(dlg, /settings_migration_import_dialog_text/);
  assert.match(dlg, /\.fontSize\(24\)\.lineHeight\(32\)/);
  assert.match(dlg, /\.padding\(\{ bottom: 16 \}\)/);
  assert.match(dlg, /\.padding\(\{ bottom: 24 \}\)/);
  const cancelIdx = dlg.indexOf("app.string.cancel'");
  const overIdx = dlg.indexOf('settings_migration_import_overwrite');
  const mergeIdx = dlg.indexOf('settings_migration_import_merge');
  assert.ok(cancelIdx >= 0 && overIdx > cancelIdx && mergeIdx > overIdx, '按钮序: 取消 → 覆盖 → 合并');
  assert.match(dlg, /this\.runImport\(BackupImportMode\.OVERWRITE\)/);
  assert.match(dlg, /this\.runImport\(BackupImportMode\.MERGE\)/);
  // 取消/点外部都清 pendingImportBytes (kt:467/:508)
  const clears = dlg.match(/this\.dismissImport\(\)/g) ?? [];
  assert.match(fn(backup, 'private dismissImport()'), /this\.pendingImportBytes = new Uint8Array\(0\)/);
  assert.ok(clears.length >= 2);
  // M3 壳: 28 + surfaceContainerHigh + scrim 0.6 + DialogPadding24 + 按钮 spacedBy8
  assert.match(dlg, /\.padding\(24\)/);
  assert.match(dlg, /\.borderRadius\(28\)/);
  assert.match(dlg, /surfaceContainerHigh/);
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(dlg, /space: \{ main: LengthMetrics\.vp\(8\), cross: LengthMetrics\.vp\(8\) \}/);
  // GlassTextButton 默认 h16v10 min40 胶囊
  assert.match(dlg, /\.padding\(\{ left: 16, right: 16, top: 10, bottom: 10 \}\)/);
  assert.match(dlg, /\.borderRadius\(20\)/);
});

test('B9 WebDav 设置弹窗 = 四字段 h56 medium12 + 可见性切换 + busy Progress18 + 移除配置 (kt:192-365)', () => {
  const dlg = fn(backup, '@Builder WebDavSettingsDialog()');
  for (const key of ['webdav_server_url', 'webdav_directory', 'webdav_directory_hint',
    'webdav_username', 'webdav_password', 'webdav_password_keep_hint', 'webdav_password_optional_hint',
    'webdav_privacy_notice', 'webdav_directory_create_notice', 'webdav_forget_configuration',
    'webdav_test_and_save', 'webdav_testing']) {
    assert.match(dlg, new RegExp(key));
  }
  // TextFieldDefaults.MinHeight 56, fieldShape medium12, fieldColors 底色 surfaceContainerHighest
  const fields = dlg.match(/\.height\(56\)/g) ?? [];
  assert.equal(fields.length, 4, '四个输入框 h56');
  assert.match(dlg, /borderRadius\(SleepyShapes\.medium\)/);
  assert.match(dlg, /surfaceContainerHighest/);
  // kt:225 KeyboardType.Uri → InputType.URL; 口令可见性切换 + 原生眼睛关闭
  assert.match(dlg, /\.type\(InputType\.URL\)/);
  assert.match(dlg, /\.showPasswordIcon\(false\)/);
  assert.match(dlg, /ic_visibility_off/);
  assert.match(dlg, /webdav_password_hide/);
  assert.match(dlg, /webdav_password_show/);
  // kt:213 heightIn(max520) verticalScroll spacedBy12
  assert.match(dlg, /constraintSize\(\{ maxHeight: 520 \}\)/);
  assert.match(dlg, /Column\(\{ space: 12 \}\)/);
  // kt:334-341 confirm busy → Progress18 + gap8 + webdav_testing (filled Button)
  assert.match(dlg, /LoadingProgress\(\)\.width\(18\)\.height\(18\)\.color\(colors\(this\.isDark\)\.onPrimary\)/);
  assert.match(dlg, /backgroundColor\(colors\(this\.isDark\)\.primary\)/);
  // kt:210 busy 时点外部不关
  assert.match(dlg, /if \(!this\.busy\) \{\s*this\.showWebDavSettings = false;/);
  // kt:311-313 移除配置 TextButton error 色 enabled=!busy
  assert.match(dlg, /fontColor\(colors\(this\.isDark\)\.error\)/);
  assert.match(dlg, /\.enabled\(!this\.busy\)/);
});

test('B10 上传确认/移除确认/远端列表弹窗结构与几何 (kt:167-189/:349-364/:368-423)', () => {
  const up = fn(backup, '@Builder WebDavUploadConfirmDialog()');
  assert.match(up, /webdav_upload_confirm_title/);
  assert.match(up, /webdav_upload_confirm_target/);
  assert.match(up, /webdav_privacy_notice/);
  assert.match(up, /webdav_confirm_upload/);
  // kt:177 text Column spacedBy12[target, privacy(bodySmall12)]
  assert.match(up, /Column\(\{ space: 12 \}\)/);
  assert.match(up, /\.fontSize\(12\)\.fontColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  // confirm = GlassButton 默认 h16v10 min40 胶囊(旧 h24v8 r16 禁止回潮)
  assert.match(up, /\.padding\(\{ left: 16, right: 16, top: 10, bottom: 10 \}\)/);
  assert.match(up, /\.borderRadius\(20\)/);
  assert.doesNotMatch(up, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  // settings null 自动关闭 (kt:412-427)
  assert.match(backup, /if \(this\.webdavConfigured\) \{\s*this\.WebDavUploadConfirmDialog\(\);/);

  const forget = fn(backup, '@Builder WebDavForgetConfirmDialog()');
  assert.match(forget, /webdav_forget_title/);
  assert.match(forget, /webdav_forget_warning/);
  assert.match(forget, /webdav_forget_configuration/);
  assert.match(forget, /fontColor\(colors\(this\.isDark\)\.error\)/);
  assert.match(forget, /this\.forgetWebDav\(\)/);

  const remote = fn(backup, '@Builder RemoteBackupDialog()');
  assert.match(remote, /webdav_remote_title/);
  assert.match(remote, /webdav_remote_empty/);
  assert.match(remote, /webdav_remote_file_detail/);
  assert.match(remote, /webdav_date_unknown/);
  assert.match(remote, /constraintSize\(\{ maxHeight: 400 \}\)/);
  // kt:384-390 TextButton(shape=small8) 内 Column spacedBy4[fileName, detail(bodySmall)]
  assert.match(remote, /Column\(\{ space: 4 \}\)/);
  assert.match(remote, /\.borderRadius\(SleepyShapes\.small\)/);
  assert.match(remote, /\.padding\(\{ top: 8, bottom: 8, left: 12, right: 12 \}\)/);
  assert.match(remote, /if \(!this\.busy\) \{\s*this\.downloadRemoteBackup\(backup\);/);
  // formatBackupSize: B / %.1f KB / %.1f MB (kt:419-423)
  const size = fn0(backup, 'function formatBackupSize(');
  assert.match(size, /sizeBytes < 1024/);
  assert.match(size, /sizeBytes < 1024 \* 1024/);
  assert.match(size, /toFixed\(1\)/);
});

// ═══════════ CourseListPage ↔ CourseListScreen.kt ═══════════

test('C1 分组 = courseName.ifBlank{groupId} + CASE_INSENSITIVE_ORDER 逐字符排序 (kt:204-207)', () => {
  const group = fn(course, 'private static groupCourses(');
  assert.match(group, /c\.courseName\.trim\(\)\.length > 0 \? c\.courseName : c\.groupId/);
  assert.match(group, /CourseListPage\.caseInsensitiveCompare\(a\.name, b\.name\)/);
  // 旧整串 toLowerCase 比较禁止回潮(土耳其 i 等 locale 陷阱)
  assert.doesNotMatch(group, /a\.name\.toLowerCase\(\)/);
  const cmp = fn(course, 'private static caseInsensitiveCompare(');
  // Java 算法: 先 toUpperCase 比较, 相等再 toLowerCase 比较
  assert.match(cmp, /toUpperCase\(\)/);
  assert.match(cmp, /toLowerCase\(\)/);
  assert.match(cmp, /a\.length - b\.length|a\.length < b\.length/);
});

test('C2 共享教师教室判定 = 全行 trim 后与首行相等 (kt:199-201)', () => {
  assert.match(course, /get sharedTeacherAndRoom\(\): boolean/);
  assert.match(course, /row\.teacher\.trim\(\) === first\.teacher\.trim\(\) && row\.room\.trim\(\) === first\.room\.trim\(\)/);
});

test('C3 GroupCard = glass26/classic large16 + surfaceContainer padding16 spacedBy8, 标题 titleMedium16/24 SemiBold600 (kt:96-130, :101)', () => {
  const card = fn(course, '@Builder GroupCard(');
  assert.match(card, /Column\(\{ space: 8 \}\)/);
  assert.match(card, /\.padding\(16\)/);
  // kt:101 clip(glass FlClashGlassShape(26) / classic shapes.large)
  assert.match(card, /\.borderRadius\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? 26 : 16\)/);
  assert.match(card, /backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\)/);
  assert.match(card, /\.fontSize\(16\)\.lineHeight\(24\)\.fontWeight\(600\)/);
  assert.match(card, /course_detail_title/);
  assert.match(card, /course_list_arrangements/);
  assert.match(card, /\.fontSize\(11\)/);
  // kt:119 安排列 spacedBy(shared?2:8); 每条 Column spacedBy2, 非共享内联 TeacherAndRoom start16
  assert.match(card, /Column\(\{ space: group\.sharedTeacherAndRoom \? 2 : 8 \}\)/);
  assert.match(card, /Column\(\{ space: 2 \}\)/);
  assert.match(card, /\.padding\(\{ left: 16 \}\)/);
  // 只读页: 无点击编辑/删除入口
  assert.doesNotMatch(card, /onClick/);
  assert.doesNotMatch(card, /ic_delete/);
});

test('C4 MetaRow/ArrangementRow = Person/LocationOn 14 gap6 bodySmall12; Class 12 gap4 day·week (kt:133-193)', () => {
  const meta = fn(course, '@Builder MetaRow(');
  assert.match(meta, /\.width\(14\)\.height\(14\)\.fillColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  assert.match(meta, /\.fontSize\(12\)\.lineHeight\(16\)/);
  assert.match(meta, /\.margin\(\{ left: 6 \}\)/);
  const arr = fn(course, '@Builder ArrangementRow(');
  assert.match(arr, /ic_class'\)\)\s*\.width\(12\)\.height\(12\)/);
  assert.match(arr, /\.margin\(\{ left: 4 \}\)/);
  assert.match(arr, /\.fontSize\(12\)\.fontColor\(colors\(this\.isDark\)\.onSurfaceVariant\)/);
  assert.match(arr, /this\.dayLabel\(row\.day\)\} · \$\{this\.weekLabel\(row\)\}/);
  const tr = fn(course, '@Builder TeacherAndRoom(');
  assert.match(tr, /row\.teacher\.trim\(\)\.length > 0/);
  assert.match(tr, /row\.room\.trim\(\)\.length > 0/);
  assert.match(tr, /ic_person/);
  assert.match(tr, /ic_location_on/);
  // kt:163-172 shortNodeString: ownTime → 起止时间, 否则 course_period_range
  const node = fn(course, 'private nodeLabel(');
  assert.match(node, /course\.ownTime && course\.startTime\.length > 0 && course\.endTime\.length > 0/);
  assert.match(node, /course_period_range/);
  assert.match(node, /course\.startNode \+ course\.step - 1/);
  // kt:165-175 day 越界 → day_short_1
  const day = fn(course, 'private dayLabel(');
  assert.match(day, /if \(day < 1 \|\| day > 7\)/);
  assert.match(day, /day_short_/);
});

test('C5 空态 bodyLarge16/24 + 列表 h16 top8 bottom24 spacedBy12 + 无副标题行 (kt:64-90)', () => {
  const body = fn(course, '@Builder PageBody()');
  assert.match(body, /course_list_empty'\)\)\.fontSize\(16\)\.lineHeight\(24\)/);
  assert.match(body, /Column\(\{ space: 12 \}\)/);
  assert.match(body, /\.padding\(\{ left: 16, right: 16, top: 8, bottom: 24 \}\)/);
  // kt:87-90 用户定令: course_list_subtitle 键保留但 UI 不渲染
  assert.doesNotMatch(body, /course_list_subtitle/);
  // 选表口径: 偏好优先 → 默认表 → 首表 (ScheduleViewModel.kt:373-383)
  const reload = fn(course, 'private async reload()');
  assert.match(reload, /AppPrefs\.getCurrentTableId\(\)/);
  assert.match(reload, /t\.isDefault/);
});
