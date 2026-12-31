import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';
import vm from 'node:vm';
import ts from 'typescript';

// 证据链: Android 真源 worktree /tmp/parity/android-main @ b356e2349 (v1.1.0):
//   PeriodTablesScreen.kt (257L) / PeriodTableEditScreen.kt (514L) /
//   CustomThemeEditorScreen.kt (596L) / CopyNameDialog.kt / ColorPickerDialog.kt /
//   AccordionControls.kt / SettingsLayout.kt / GlasmioChromeBridge.kt:458-499 /
//   ScheduleViewModel.kt:172-184 (newPeriodEditorCreation) /
//   PeriodTableDeletion.kt:16-33 (onlyIfUnbound) / TimeSlotEditor.kt:146-150 (encodeMatching)。
// M3 bytecode (material3-android 1.5.0-rc01 classes.jar javap):
//   ButtonDefaults.MinHeight 非 precision-pointer = ButtonSmallTokens 40, ContentPadding h24 v8;
//   TextFieldDefaults.MinHeight 56 / TextFieldPadding 16; AlertDialogDefaults.shape 28,
//   containerColor SurfaceContainerHigh; Surface 默认 color = colorScheme.surface。
// 红绿: DEEP_PAGES_B_ROOT 指向 git show HEAD 导出树时红, 工作树绿。

const root = process.env.DEEP_PAGES_B_ROOT ?? new URL('../../', import.meta.url).pathname;
const read = (p) => readFileSync(join(root, p), 'utf8');
// 共享只读真源 (utils/components 非本域独占) 恒从工作树读, 红树只替换四个独占文件
const repoRoot = new URL('../../', import.meta.url).pathname;
const readShared = (p) => readFileSync(join(repoRoot, p), 'utf8');

const tables = read('entry/src/main/ets/pages/PeriodTablesPage.ets');
const edit = read('entry/src/main/ets/pages/PeriodTableEditPage.ets');
const theme = read('entry/src/main/ets/pages/CustomThemeEditorPage.ets');
const copyName = read('entry/src/main/ets/components/CopyNameDialog.ets');

// ═══════════ PeriodTablesPage ↔ PeriodTablesScreen.kt ═══════════

test('PT1 新建按钮 = SleepyGlassActionButton Material 默认: min40 + h24v8 + large16 + Icon24 + labelLarge (kt:206-219)', () => {
  const btn = tables.match(/\/\/ ── 新建作息表 ──[\s\S]*?this\.createNew\(\); \}\);/)?.[0] ?? '';
  assert.ok(btn.length > 0);
  assert.match(btn, /\.width\(24\)\.height\(24\)/);
  assert.match(btn, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(btn, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(btn, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(btn, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(btn, /\.margin\(\{ top: 12, bottom: 12 \}\)/);
  // 旧 h48 硬高度禁止回潮
  assert.doesNotMatch(btn, /\.height\(48\)/);
});

test('PT2 列表行 = 名称Medium + bound_count副文案 + 编辑/复制48盒, 无删除键 (kt:127-199, v1.0.56 T7)', () => {
  const row = tables.match(/PeriodTableRow\(periodTable: PeriodTableEntity\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(row.length > 0);
  assert.match(row, /app\.string\.period_table_bound_count/);
  assert.match(row, /app\.media\.ic_edit/);
  assert.match(row, /app\.media\.ic_content_copy/);
  assert.match(row, /accessibilityText\(\$r\('app\.string\.edit_table_title'\)\)/);
  assert.match(row, /accessibilityText\(\$r\('app\.string\.period_table_copy'\)\)/);
  assert.doesNotMatch(row, /ic_delete/);
  assert.match(tables, /app\.string\.all_period_tables/);
  assert.match(tables, /app\.string\.period_table_new/);
});

test('PT3 复制确认 = 撞名静默拦截 + newId>0 关弹窗刷新, 成功无提示, 失败必须提示 (kt:236-243)', () => {
  const fn = tables.match(/private async confirmCopy\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /if \(this\.copyNameTaken\(\)\) \{\s*return;\s*\}/);
  assert.match(fn, /if \(newId > 0\)/);
  assert.equal(fn.match(/showToast/g)?.length, 1);
  assert.match(fn, /\} else \{\s*promptAction\.showToast\([^;]*pg_period_copy_failed/);
  assert.doesNotMatch(tables, /pg_period_table_copied/);
  // 复制先命名 (T8): suggestUniqueName 预填 + CopyNameDialog
  assert.match(tables, /suggestUniqueName\(/);
  assert.match(tables, /CopyNameDialog\(\{/);
});

// ═══════════ PeriodTableEditPage ↔ PeriodTableEditScreen.kt ═══════════

test('PE1 标题 isNew→period_tables_title / 编辑→period_table_edit_title; 顶栏 share+copy (kt:170-207)', () => {
  assert.match(edit, /title: this\.isNew \? \$r\('app\.string\.period_tables_title'\) : \$r\('app\.string\.period_table_edit_title'\)/);
  const actions = edit.match(/TopBarActions\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(actions.length > 0);
  assert.match(actions, /app\.media\.ic_share/);
  assert.match(actions, /app\.media\.ic_content_copy/);
  assert.match(actions, /accessibilityText\(\$r\('app\.string\.period_table_share_sheet_title'\)\)/);
  assert.match(actions, /accessibilityText\(\$r\('app\.string\.period_table_copy'\)\)/);
});

test('PE2 新建 = 创建即落库 period_table_new 默认12节 + unsavedNew 标记 (ScheduleViewModel.kt:172-184)', () => {
  const appear = edit.match(/async aboutToAppear\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(appear.length > 0);
  assert.match(appear, /app\.string\.period_table_new/);
  assert.match(appear, /nodesPerDay: 12/);
  assert.match(appear, /timeJson: DEFAULT_TIME_JSON/);
  assert.match(appear, /await this\.repo\.insertPeriodTable\(created\)/);
  assert.match(appear, /this\.unsavedNew = true;/);
});

test('PE3 返回分层 = saving吞掉 / unsavedNew丢弃(onlyIfUnbound守卫) / 普通back (kt:158-168 + PeriodTableDeletion.kt:23-24)', () => {
  assert.match(edit, /private handleBack\(\): void \{\s*if \(this\.saving\) return;\s*router\.back\(\);/);
  const req = edit.match(/private requestBack\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(req, /if \(this\.saving\) return;/);
  assert.match(req, /if \(this\.unsavedNew\) \{\s*this\.finishAndBack\(\);/);
  const fin = edit.match(/private finishAndBack\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(fin, /if \(this\.unsavedNew && this\.repo !== null && this\.periodTableId > 0\)/);
  assert.match(fin, /repo\.boundTableCount\(id\)/);
  assert.match(fin, /if \(bound > 0\) \{\s*return Promise\.resolve\(false\);/);
  const back = edit.match(/onBackPress\(\): boolean \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(back, /if \(this\.saving\) return true;/);
  assert.match(back, /if \(this\.unsavedNew\) \{\s*this\.finishAndBack\(\);\s*return true;/);
});

test('PE4 名称字段 = 浮动标签在字段内 min56 medium12 Highest, 无撞名红框 (kt:222-231 无 isError)', () => {
  const card = edit.match(/\/\/ ── 名称输入框[\s\S]*?backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\);/)?.[0] ?? '';
  assert.ok(card.length > 0);
  assert.match(card, /constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(card, /borderRadius\(SleepyShapes\.medium\)/);
  assert.match(card, /surfaceContainerHighest/);
  assert.match(card, /this\.nameFocused \? colors\(this\.isDark\)\.primary : colors\(this\.isDark\)\.onSurfaceVariant/);
  assert.doesNotMatch(card, /nameTaken/);
  assert.doesNotMatch(card, /\.border\(\{/);
  assert.doesNotMatch(edit, /private nameTaken\(\)/);
});

test('PE5 节次折叠头 = AccordionHeader h16v8 min48 gap8 + ExpandMore24 rotate180 48盒 (AccordionControls.kt:180-206)', () => {
  assert.match(edit, /Row\(\{ space: 8 \}\)[\s\S]*?app\.string\.edit_table_time_slots/);
  assert.match(edit, /app\.media\.ic_expand_more/);
  assert.match(edit, /\.rotate\(\{ angle: this\.timeSlotsExpanded \? 180 : 0 \}\)/);
  assert.match(edit, /\.width\(24\)\.height\(24\)/);
  assert.match(edit, /\.constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(edit, /\.padding\(\{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  assert.match(edit, /pg_period_slots_toggle/);
  assert.doesNotMatch(edit, /ic_chevron_up|ic_chevron_down/);
});

test('PE6 校验错误 = validatePeriodRows → errorMessage 内联红字, 非 toast (kt:287-291; edit_table_validation_error 属 EditTableScreen)', () => {
  const prep = edit.match(/private async prepareSave\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(prep, /const validation = validatePeriodRows\(this\.slotRows\);/);
  assert.match(prep, /this\.error = validation\.errorMessage\(getContext\(this\)\);/);
  assert.match(edit, /if \(this\.error\) \{\s*Text\(this\.error\)/);
  assert.doesNotMatch(edit, /edit_table_validation_error/);
  assert.doesNotMatch(prep, /showToast/);
});

test('PE7 保存两段式 = pendingSave 快照先建, confirmSave 消费快照走 updatePeriodTable + unsavedNew=false (kt:296-311/352-368)', () => {
  const prep = edit.match(/private async prepareSave\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(prep, /this\.pendingSave = new PeriodTableEntity\(\{/);
  assert.ok(prep.indexOf('this.pendingSave = new PeriodTableEntity') < prep.indexOf('this.pendingPreview = previewPeriodTableChange'));
  const confirm = edit.match(/private async confirmSave\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(confirm, /const toSave: PeriodTableEntity \| null = this\.pendingSave;/);
  assert.match(confirm, /await this\.repo\.updatePeriodTable\(toSave\);/);
  assert.match(confirm, /this\.unsavedNew = false;/);
  assert.doesNotMatch(confirm, /insertPeriodTable/);
  assert.doesNotMatch(confirm, /buildTimeJsonFromRows/);
});

test('PE8 保存/删除按钮 = classic min40 h24v8 large16 + glass Glasmio Large50 Capsule (标签 14/20); disabled 0.12/0.38; 删除仅 !unsavedNew (kt:298-357)', () => {
  const saveBlock = edit.match(/\/\/ ── 保存按钮[\s\S]*?\/\/ ── 删除按钮/)?.[0] ?? '';
  assert.ok(saveBlock.length > 0);
  const saveSplit = saveBlock.indexOf('} else {');
  assert.ok(saveSplit > 0, '保存按钮双分支');
  const saveGlass = saveBlock.slice(0, saveSplit);
  const save = saveBlock.slice(saveSplit);
  // classic 分支保留原断言
  assert.match(save, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(save, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(save, /withAlpha\(colors\(this\.isDark\)\.onSurface, 0\.12\)/);
  assert.match(save, /withAlpha\(colors\(this\.isDark\)\.onSurface, 0\.38\)/);
  assert.match(save, /\.enabled\(!this\.saving\)/);
  assert.match(save, /\.borderRadius\(SleepyShapes\.large\)/);
  // glass 分支 = GlasmioProminentActionButton Large (GlasmioChromeBridge.kt:458-499 + LargeHeight=50 字节码)
  assert.match(saveGlass, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.match(saveGlass, /\.type\(ButtonType\.Capsule\)/);
  assert.match(saveGlass, /\.constraintSize\(\{ minHeight: 50 \}\)/);
  assert.match(saveGlass, /\.padding\(\{ left: 20, right: 20 \}\)/);
  assert.match(saveGlass, /Row\(\{ space: 4 \}\)/);
  assert.match(saveGlass, /\.fontSize\(14\)/);
  assert.match(saveGlass, /\.lineHeight\(20\)/);
  assert.match(saveGlass, /\.fontWeight\(510\)/);
  assert.match(saveGlass, /app\.media\.ic_check_rounded/);
  assert.match(saveGlass, /glasmioProminentContainer\(colors\(this\.isDark\)\.primary, this\.isDark\)/);
  assert.match(saveGlass, /withAlpha\(colors\(this\.isDark\)\.onSurface, 0\.12\)/);
  assert.match(saveGlass, /withAlpha\(colors\(this\.isDark\)\.onSurface, 0\.38\)/);
  assert.match(saveGlass, /\.enabled\(!this\.saving\)/);
  const delBlock = edit.match(/\/\/ ── 删除按钮[\s\S]*?\}\.width\('100%'\)\.padding\(\{ left: 16, right: 16, top: 16, bottom: 28 \}\);/)?.[0] ?? '';
  assert.ok(delBlock.length > 0);
  assert.match(edit, /if \(!this\.unsavedNew && !this\.isNew\) \{/);
  const delSplit = delBlock.indexOf('} else {');
  assert.ok(delSplit > 0, '删除按钮双分支');
  const delGlass = delBlock.slice(0, delSplit);
  const del = delBlock.slice(delSplit);
  assert.match(del, /errorContainer/);
  assert.match(del, /\.width\(24\)\.height\(24\)/);
  assert.match(del, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  // glass 删除 = tintColor error 档 (kt:348 tint=colors.error, kt:354-355 deleteTint=Unspecified 继承)
  assert.match(delGlass, /\.type\(ButtonType\.Capsule\)/);
  assert.match(delGlass, /\.constraintSize\(\{ minHeight: 50 \}\)/);
  assert.match(delGlass, /app\.media\.ic_delete_rounded/);
  assert.match(delGlass, /glasmioProminentContainer\(colors\(this\.isDark\)\.error, this\.isDark\)/);
  assert.match(delGlass, /glasmioProminentContent\(colors\(this\.isDark\)\.error\)/);
  // glass 内容继承 prominent 亮度色, 不再用 onErrorContainer 调用 (注释除外)
  assert.doesNotMatch(delGlass, /\.fontColor\(colors\(this\.isDark\)\.onErrorContainer\)/);
  assert.doesNotMatch(delGlass, /\.fillColor\(colors\(this\.isDark\)\.onErrorContainer\)/);
});

test('PE9 预览弹窗 = DialogActionButtons(confirm/cancel) + classic shell28 High + glass 壳 helper/confirm 槽 + 8行截断 + 裸区间插值 (kt:368-437)', () => {
  const dlg = edit.match(/SavePreviewDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /DialogActionButtons\(\{/);
  assert.match(dlg, /app\.string\.period_table_preview_confirm/);
  assert.match(dlg, /app\.string\.period_table_save_preview_title/);
  assert.match(dlg, /app\.string\.period_table_preview_summary/);
  assert.match(dlg, /slice\(0, 8\)/);
  assert.match(dlg, /app\.string\.period_table_preview_more/);
  assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.match(dlg, /surfaceContainerHigh/);
  // scrim 双分支 helper: classic '#99000000', glass withAlpha('#000000', 0.2/0.48)
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.doesNotMatch(dlg, /\.borderRadius\(12\)\s*\.layoutWeight\(1\)/);
  // glass 分支: helper 调用 + actions confirm 槽 (kt:433), text 尾 Spacer12+actions 仅 classic (kt:426)
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(dlg, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(dlg, /fontSize\(dialogTitleFontSize\(true\)\)/);
  assert.match(dlg, /margin\(\{ bottom: dialogTitleGap\(true\) \}\)/);
  assert.match(dlg, /fontSize\(dialogBodyFontSize\(true\)\)/);
  const dlgGlass = dlg.slice(dlg.indexOf('dialogActionsInConfirmSlot'), dlg.indexOf('} else {'));
  assert.match(dlgGlass, /DialogActionButtons\(\{/);
  assert.doesNotMatch(dlgGlass, /(Blank|Row)\(\)\.height\(12\)/);
  // nodesTag: 单节资源, 多节裸 "${first}-${last}" (kt:381-385)
  const tag = edit.match(/function nodesTag\([\s\S]*?\n\}/)?.[0] ?? '';
  assert.match(tag, /course_node_format/);
  assert.match(tag, /return `\$\{changedNodes\[0\]\}-\$\{changedNodes\[changedNodes\.length - 1\]\}`;/);
  assert.doesNotMatch(tag, /section_node_format/);
});

test('PE10 删除弹窗 = DialogActionButtons destructive + body/bound_hint 键 + classic shell28 + glass 壳 helper/confirm 槽 (kt:441-478)', () => {
  const dlg = edit.match(/DeleteConfirmDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /DialogActionButtons\(\{/);
  assert.match(dlg, /destructive: true/);
  assert.match(dlg, /app\.string\.period_table_delete_msg_body/);
  assert.match(dlg, /app\.string\.period_table_delete_bound_hint/);
  assert.match(dlg, /if \(this\.boundCount\(\) > 0\)/);
  assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.doesNotMatch(dlg, /\.backgroundColor\(colors\(this\.isDark\)\.error\)/);
  // glass 分支 (kt:475 confirm 槽 / kt:469 text 尾仅 classic)
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  const dlgGlass = dlg.slice(dlg.indexOf('dialogActionsInConfirmSlot'), dlg.indexOf('} else {'));
  assert.match(dlgGlass, /DialogActionButtons\(\{/);
  assert.match(dlgGlass, /destructive: true/);
  assert.doesNotMatch(dlgGlass, /(Blank|Row)\(\)\.height\(12\)/);
});

test('PE11 复制 = 撞名静默 + onCopied 丢弃未保存源表; 分享传已保存实体 (kt:472-509 + SleepyNavHost.kt:548-551)', () => {
  const fn = edit.match(/private async confirmCopy\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(fn, /if \(this\.copyNameTaken\(\)\) \{\s*return;\s*\}/);
  assert.match(fn, /this\.finishAndBack\(\);/);
  assert.match(fn, /if \(newId <= 0\) \{\s*promptAction\.showToast\([^;]*pg_period_copy_failed/);
  assert.doesNotMatch(fn, /pg_period_table_copied/);
  const share = edit.match(/private shareExportModel\(\): PeriodTableExport \| null \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(share, /if \(pt === null\) \{\s*return null;/);
  assert.match(share, /pt\.name,\s*pt\.nodesPerDay,\s*pt\.timeJson/);
  assert.doesNotMatch(share, /buildTimeJsonFromRows/);
});

test('PE12 encodeMatchingSmartPeriodConfig = resolve + validationError 门 + toJson, 无逐行比对 (TimeSlotEditor.kt:146-150)', () => {
  const fn = edit.match(/private encodeMatchingSmartPeriodConfig\([\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(fn.length > 0);
  assert.match(fn, /const resolved = this\.resolveAutoConfig\(rows, stored\);/);
  assert.match(fn, /if \(resolved\.validationError\(\) !== null\) \{\s*return '';/);
  assert.match(fn, /return resolved\.toJson\(\);/);
  assert.doesNotMatch(fn, /derived\[i\]\.node/);
  // 手动改行重播种: 失败保持旧值 (kt:263-268 resolve ?: smartConfig.value)
  const rows = edit.match(/private onRowsChange\(newRows: TimeSlotRow\[\]\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(rows, /this\.smartConfig = resolved !== null \? resolved : this\.smartConfig;/);
});

test('PE13 预览纯函数 = parseNodes 严格口径: trim/规范化HH:mm/重复节整表空/两侧皆缺不算变/ownTime跳过 (TimeTableUtils.kt:82-98/134-146/1126-1164)', () => {
  // 结构锁: 预览走页内严格解析, 宽松 parseTimeSlotRows (编辑器播种用) 退出预览路径
  const fnSrc = edit.match(/export function previewPeriodTableChange\([\s\S]*?\n\}/)?.[0] ?? '';
  assert.ok(fnSrc.length > 0);
  assert.match(fnSrc, /parsePreviewNodes\(oldTimeJson\)/);
  assert.match(fnSrc, /parsePreviewNodes\(newTimeJson\)/);
  assert.doesNotMatch(fnSrc, /TimeTableUtils\.parseTimeSlotRows/);
  assert.match(edit, /function parsePreviewNodes\(timeJson: string\): PreviewNode\[\]/);
  // UI 兜底 "?" 在展示层 (kt:406-407 change.oldTime ?: "?"), 数据层缺节 = 空串
  const dlg = edit.match(/SavePreviewDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(dlg, /change\.oldTime\.length > 0 \? change\.oldTime : '\?'/);
  assert.match(dlg, /change\.newTime\.length > 0 \? change\.newTime : '\?'/);

  // 行为锁: transpile 真源 @Entry 之前的纯函数段并执行 (feature-parity.test.mjs 同法)
  const head = edit.slice(0, edit.indexOf('@Entry'));
  assert.ok(head.length > 0);
  const js = ts.transpileModule(head, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const exportsObj = {};
  class CourseStub {
    constructor(courseName, startNode, step, ownTime = false, isIrregularTime = false) {
      this.courseName = courseName; this.startNode = startNode; this.step = step;
      this.ownTime = ownTime; this.isIrregularTime = isIrregularTime;
    }
  }
  vm.runInNewContext(js, {
    exports: exportsObj,
    require: (name) => {
      if (name.includes('ScheduleData')) {
        return { CourseEntity: CourseStub, TimeSlotRow: class {}, SmartPeriodConfig: class {}, DEFAULT_TIME_JSON: '[]', TimeTableEntity: class {} };
      }
      if (name.includes('TimeTableUtils')) {
        return {
          TimeTableUtils: { parseTimeSlotRows: () => { throw new Error('宽松 parseTimeSlotRows 不得进预览路径'); } },
          validatePeriodRows: () => ({ kind: 'valid' })
        };
      }
      return {};
    },
    console
  });
  const preview = exportsObj.previewPeriodTableChange;
  assert.equal(typeof preview, 'function');
  const j = (rows) => JSON.stringify(rows);
  const n12 = j([{ node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' }]);

  // 1) 完全相同 → 0 变化
  let p = preview(n12, n12, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.unchangedCount, 1);
  assert.equal(p.changedCourses.length, 0);

  // 2) 乱序数组按 node 解释 (kt:94 sortedBy) → 仍 0 变化
  const shuffled = j([{ node: 2, start: '08:55', end: '09:40' }, { node: 1, start: '08:00', end: '08:45' }]);
  p = preview(n12, shuffled, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.unchangedCount, 1);

  // 3) 旧表钟点带空格 → trim 后规范化 HH:mm (kt:74-77) → 0 变化 (旧宽松实现会误报变化)
  const padded = j([{ node: 1, start: ' 08:00 ', end: ' 08:45 ' }, { node: 2, start: '08:55', end: '09:40' }]);
  p = preview(padded, n12, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.unchangedCount, 1);

  // 4) 单位数小时 "8:00" 非法 → parseNodes 整表空 (kt:88-90 error) → 全部节次视为变化, 该侧时间空串
  const badClock = j([{ node: 1, start: '8:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' }]);
  p = preview(n12, badClock, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.changedCourses.length, 1);
  assert.deepEqual(Array.from(p.changedCourses[0].changedNodes), [1, 2]);
  assert.equal(p.changedCourses[0].newTime, '');
  assert.equal(p.changedCourses[0].oldTime, '08:00-09:40');

  // 5) 重复 node → 整表空 (kt:94 distinct 门)
  const dup = j([{ node: 1, start: '08:00', end: '08:45' }, { node: 1, start: '08:55', end: '09:40' }]);
  p = preview(dup, n12, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.changedCourses.length, 1);
  assert.equal(p.changedCourses[0].oldTime, '');

  // 6) 两侧皆缺该节 → null==null 不算变化 (kt:1135-1141)
  p = preview(n12, n12, [new CourseStub('自习', 5, 1)]);
  assert.equal(p.unchangedCount, 1);

  // 7) 单侧缺节 → 变化且缺侧空串; courseTimeParts 首/末缺任一 → 空 (kt:139-141)
  const only1 = j([{ node: 1, start: '08:00', end: '08:45' }]);
  p = preview(only1, n12, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.changedCourses.length, 1);
  assert.deepEqual(Array.from(p.changedCourses[0].changedNodes), [2]);
  assert.equal(p.changedCourses[0].oldTime, '');
  assert.equal(p.changedCourses[0].newTime, '08:00-09:40');

  // 8) 连堂课只改第 1 节 end → changedNodes=[1] (2026-09-16 逐节对比修复)
  const moved = j([{ node: 1, start: '08:00', end: '08:50' }, { node: 2, start: '08:55', end: '09:40' }]);
  p = preview(n12, moved, [new CourseStub('高数', 1, 2)]);
  assert.deepEqual(Array.from(p.changedCourses[0].changedNodes), [1]);
  assert.equal(p.changedCourses[0].oldTime, '08:00-09:40');
  assert.equal(p.changedCourses[0].newTime, '08:00-09:40');

  // 9) ownTime / isIrregularTime 完全跳过, 不计入 unchanged (kt:1133)
  p = preview(n12, moved, [new CourseStub('自定义', 1, 2, true), new CourseStub('非常规', 1, 2, false, true)]);
  assert.equal(p.unchangedCount, 0);
  assert.equal(p.changedCourses.length, 0);

  // 10) 旧格式无 node 键 → 按数组序号补 1 起 (kt:89, issue#40)
  const legacy = j([{ start: '08:00', end: '08:45' }, { start: '08:55', end: '09:40' }]);
  p = preview(legacy, n12, [new CourseStub('高数', 1, 2)]);
  assert.equal(p.unchangedCount, 1);
});

// ═══════════ CustomThemeEditorPage ↔ CustomThemeEditorScreen.kt ═══════════

test('CT1 草稿默认 = #7C4DFF/#546E7A/#EF6C00 + hue265/chroma8 + 主题N默认名 + createdAt 固定 (kt:100-118)', () => {
  assert.match(theme, /const DEFAULT_PRIMARY: string = '#7C4DFF';/);
  assert.match(theme, /const DEFAULT_SECONDARY: string = '#546E7A';/);
  assert.match(theme, /const DEFAULT_TERTIARY: string = '#EF6C00';/);
  assert.match(theme, /app\.string\.theme_custom_default_name/);
  assert.match(theme, /this\.draftCreatedAt = editing\.createdAt;/);
  const draft = theme.match(/private currentDraft\(\): CustomTheme \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(draft, /createdAt: this\.draftCreatedAt/);
  assert.doesNotMatch(draft, /Date\.now\(\)/);
  assert.match(theme, /title: this\.isEditing \? \$r\('app\.string\.theme_custom_edit'\) : \$r\('app\.string\.theme_new'\)/);
});

test('CT2 命名字段 = 裸 TextField min56 medium12 Highest 浮动标签, 无外层卡 (kt:158-167)', () => {
  const field = theme.match(/\/\/ ── 命名[\s\S]*?backgroundColor\(colors\(this\.isDark\)\.surfaceContainerHighest\);/)?.[0] ?? '';
  assert.ok(field.length > 0);
  assert.match(field, /constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(field, /borderRadius\(SleepyShapes\.medium\)/);
  assert.match(field, /this\.nameFocused \? colors\(this\.isDark\)\.primary : colors\(this\.isDark\)\.onSurfaceVariant/);
  assert.doesNotMatch(field, /\.fontSize\(15\)/);
});

test('CT3 预览分区 = SettingsSectionTitle(theme_editor_preview) + top sectionGap-cardGap; 迷你课表 token 全量 (kt:170-172/503-560)', () => {
  assert.match(theme, /SettingsSectionTitle\(\{ title: \$r\('app\.string\.theme_editor_preview'\) \}\)/);
  assert.match(theme, /\.margin\(\{ top: SECTION_GAP - CARD_GAP \}\)/);
  const pv = theme.match(/PreviewContent\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(pv.length > 0);
  assert.match(pv, /\.width\(10\)\.height\(10\)\.borderRadius\(5\)/);
  assert.match(pv, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(pv, /app\.string\.schedule_week_prefix'\)\.id, 8/);
  assert.match(pv, /SleepyTypography\.labelMedium\.fontSize/);
  assert.match(pv, /SettingsLayout\.cardTitleStyle\.fontSize/);
  assert.match(pv, /SleepyTypography\.labelSmall\.fontSize/);
  assert.match(pv, /SleepyTypography\.bodySmall\.fontSize/);
  assert.match(pv, /Text\('1-2'\)/);
  assert.match(pv, /\.borderRadius\(SleepyShapes\.medium\)/);
});

test('CT4 三动作区 = seed/random/manual 顺序 + manual AccordionHeader + 四角色行序 (kt:175-278)', () => {
  const order = ['theme_editor_from_seed', 'theme_editor_random', 'theme_editor_manual',
    'theme_role_primary', 'theme_role_secondary', 'theme_role_tertiary', 'theme_role_surface'];
  let last = -1;
  for (const key of order) {
    const idx = theme.indexOf(`app.string.${key}'`);
    assert.ok(idx > last, `${key} 顺序必须在上一项之后`);
    last = idx;
  }
  assert.match(theme, /this\.openPicker\(ROLE_SEED_PRIMARY\)/);
  assert.match(theme, /this\.randomizeDraft\(\)/);
  // manual = AccordionHeader 形态 (min48 h16v8 + expand_more24 rotate), 非整卡 onClick
  const manual = theme.match(/\/\/ 手选入口 = AccordionHeader[\s\S]*?backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\);/)?.[0] ?? '';
  assert.ok(manual.length > 0);
  assert.match(manual, /constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(manual, /app\.media\.ic_expand_more/);
  assert.match(manual, /\.rotate\(\{ angle: this\.manualExpanded \? 180 : 0 \}\)/);
  // 角色行 = 32 圆色块 + medium12 + h16v10 (kt:520-540)
  // 2026-12-13 双分支后 Material RoleRow 签名带 showTopSeparator 前置的 GlassRoleRow,
  // 用行首两空格锚定 Material 版 @Builder RoleRow( 而非 GlassRoleRow(
  const role = theme.match(/\n  RoleRow\(title: ResourceStr, desc: ResourceStr, role: string, onClick[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(role, /\.width\(32\)\.height\(32\)\.borderRadius\(16\)/);
  assert.match(role, /\.padding\(\{ left: 16, right: 16, top: 10, bottom: 10 \}\)/);
  assert.match(role, /\.borderRadius\(SleepyShapes\.medium\)/);
});

test('CT5 随机/seed/表面参数逐值 (kt:337-352/569-582); hsvToHex=CustomSchemeDeriver.hsvToColor roundToInt 同口径', () => {
  const rand = theme.match(/private randomizeDraft\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(rand, /hsvToHex\(pHue, 0\.70, 0\.55\)/);
  assert.match(rand, /hsvToHex\(sHue, 0\.40, 0\.50\)/);
  assert.match(rand, /hsvToHex\(tHue, 0\.50, 0\.55\)/);
  assert.match(rand, /4\.0 \+ Math\.random\(\) \* 8\.0/);
  const confirm = theme.match(/private confirmPicker\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(confirm, /hsvToHex\(seedHue \+ 40, 0\.45, 0\.45\)/);
  assert.match(confirm, /hsvToHex\(seedHue - 40, 0\.55, 0\.50\)/);
  assert.match(confirm, /Math\.min\(Math\.max\(this\.draftSurfaceChroma, 4\), 12\)/);
  assert.match(confirm, /this\.draftSurfaceChroma = 8\.0;/);
  // surfacePreviewHex 共享真源: chroma 钳 0-48 /100, V=0.92 (utils/CustomTheme.ets:195-198)
  const util = readShared('entry/src/main/ets/utils/CustomTheme.ets');
  assert.match(util, /export function surfacePreviewHex\(hue: number, chroma: number\): string \{\s*const c: number = Math\.min\(Math\.max\(chroma, 0\), SURFACE_CHROMA_MAX\) \/ 100;\s*return hsvToHex\(hue, c, 0\.92\);/);
  assert.match(theme, /surfacePreviewHex\(this\.draftSurfaceHue, this\.draftSurfaceChroma\)/);
});

test('CT6 取色器 = 主题专用标题 classic titleLarge22/28 底16 + 壳padding24 High28 84% + glass 壳 helper/confirm 槽 + SV200 large16 clip + hue48 幽灵 + DialogActionButtons (ColorPickerDialog.kt:58-152)', () => {
  const dlg = theme.match(/ColorPickerDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /app\.string\.custom_theme_pick_color/);
  assert.match(dlg, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(dlg, /SleepyTypography\.titleLarge\.lineHeight/);
  assert.match(dlg, /\.padding\(\{ bottom: 16 \}\)/);
  assert.match(dlg, /\.padding\(24\)/);
  assert.doesNotMatch(dlg, /\.fontSize\(22\)/);
  assert.match(dlg, /surfaceContainerHigh/);
  assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.match(dlg, /\.width\('84%'\)/);
  // scrim 双分支 helper: classic '#99000000', glass withAlpha('#000000', 0.2/0.48)
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(dlg, /DialogActionButtons\(\{/);
  assert.match(dlg, /Column\(\{ space: 12 \}\)/);
  // glass 分支: helper 调用 + actions confirm 槽 (ColorPickerDialog.kt:148), text 尾仅 classic (kt:145)
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(dlg, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(dlg, /fontSize\(dialogTitleFontSize\(true\)\)/);
  assert.match(dlg, /margin\(\{ bottom: dialogTitleGap\(true\) \}\)/);
  assert.match(dlg, /margin\(\{ left: 24, right: 24 \}\)/);
  const sv = theme.match(/SVPanel\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(sv, /\.height\(200\)/);
  assert.match(sv, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(sv, /\.clip\(true\)/);
  const hue = theme.match(/HueSlider\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(hue, /\.height\(48\)/);
  assert.doesNotMatch(hue, /\.margin\(\{ top: 12 \}\)/);
  assert.match(theme, /this\.pickerHueBaseline = hsv\[0\];/);
  assert.match(theme, /Math\.abs\(this\.pickerHue - this\.pickerHueBaseline\) > 0\.5/);
  assert.match(theme, /rgba\(0, 0, 0, 0\.85\)/);
  assert.match(theme, /rgba\(255, 255, 255, 0\.95\)/);
});

test('CT7 保存/删除按钮 = min40 h24v8 large16; save labelLarge14; delete icon18 labelLarge 仅编辑态 (kt:283-318)', () => {
  const save = theme.match(/Button\(\$r\('app\.string\.save'\)\)[\s\S]*?this\.saveTheme\(\); \}\);/)?.[0] ?? '';
  assert.ok(save.length > 0);
  assert.match(save, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(save, /\.padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.match(save, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(save, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.doesNotMatch(save, /\.height\(56\)/);
  const del = theme.match(/if \(this\.isEditing\) \{[\s\S]*?this\.showDeleteConfirm = true; \}\);/)?.[0] ?? '';
  assert.ok(del.length > 0);
  assert.match(del, /\.width\(18\)\.height\(18\)/);
  assert.match(del, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(del, /\.constraintSize\(\{ minHeight: 40 \}\)/);
  assert.doesNotMatch(del, /\.height\(48\)/);
  assert.doesNotMatch(del, /\.margin\(\{ top: CARD_GAP \}\)/);
});

test('CT8 保存即应用无 toast; 删除仅命中当前主题才刷组件 (AppearanceScreen.kt:385-407)', () => {
  const save = theme.match(/private async saveTheme\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(save, /AppPrefs\.setThemeKey\(`\$\{CUSTOM_KEY_PREFIX\}\$\{id\}`\)/);
  // 刷新桌面卡片不阻断返回; 失败由 refreshWidgets 自己接住
  assert.match(save, /this\.refreshWidgets\(\);/);
  assert.match(theme, /private refreshWidgets\(\): void \{[\s\S]*?WidgetUpdater\.refreshAll\(\)\.catch/);
  assert.doesNotMatch(save, /pg_saved/);
  const del = theme.match(/private async deleteTheme\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(del, /const hitCurrent: boolean = this\.appThemeKey === `\$\{CUSTOM_KEY_PREFIX\}\$\{id\}`;/);
  assert.match(del, /if \(hitCurrent\) \{[\s\S]*?this\.refreshWidgets\(\);/);
  assert.doesNotMatch(del, /pg_deleted/);
});

test('CT9 删除确认 = DialogActionButtons destructive + classic shell28 84% High + glass 壳 helper/confirm 槽 + body 不截断 (kt:359-394)', () => {
  const dlg = theme.match(/DeleteConfirmDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /DialogActionButtons\(\{/);
  assert.match(dlg, /destructive: true/);
  assert.match(dlg, /app\.string\.theme_editor_delete_confirm/);
  assert.match(dlg, /app\.string\.theme_editor_delete_confirm_body/);
  assert.match(dlg, /\.width\('84%'\)/);
  assert.match(dlg, /\.borderRadius\(28\)/);
  assert.doesNotMatch(dlg, /maxLines\(3\)/);
  // glass 分支 (kt:387 confirm 槽 / kt:380 text 尾仅 classic)
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  const dlgGlass = dlg.slice(dlg.indexOf('dialogActionsInConfirmSlot'), dlg.indexOf('} else {'));
  assert.match(dlgGlass, /DialogActionButtons\(\{/);
  assert.match(dlgGlass, /destructive: true/);
  assert.doesNotMatch(dlgGlass, /(Blank|Row)\(\)\.height\(12\)/);
  // 返回分层: picker → delete → exit (kt:96-98/321/361 BackHandler)
  const back = theme.match(/onBackPress\(\): boolean \| void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(back.indexOf('this.pickingRole') < back.indexOf('this.showDeleteConfirm'));
});

// ═══════════ CopyNameDialog ↔ CopyNameDialog.kt ═══════════

test('CN1 命名字段 = 浮动标签在字段内 min56 h16v8 medium12 Highest; isError 标签 error; supportingText 字段下方 (kt:60-75)', () => {
  assert.match(copyName, /constraintSize\(\{ minHeight: 56 \}\)/);
  assert.match(copyName, /\.padding\(\{ left: 16, right: 16, top: 8, bottom: 8 \}\)/);
  assert.match(copyName, /\.borderRadius\(SleepyShapes\.medium\)/);
  assert.match(copyName, /surfaceContainerHighest/);
  assert.match(copyName, /this\.nameTaken\s*\?\s*colors\(this\.isDark\)\.error/);
  assert.match(copyName, /this\.focused \? colors\(this\.isDark\)\.primary : colors\(this\.isDark\)\.onSurfaceVariant/);
  assert.match(copyName, /app\.string\.period_table_name_taken/);
  // 旧字段外标签 (margin left16 bottom4) 禁止回潮
  assert.doesNotMatch(copyName, /margin\(\{ left: 16, bottom: 4 \}\)/);
  assert.match(copyName, /private canConfirm\(\): boolean \{\s*return this\.confirmEnabled && this\.name\.trim\(\) !== '' && !this\.nameTaken;/);
  assert.match(copyName, /confirmEnabled: this\.canConfirm\(\)/);
});

// ═══════════ 取色器公共组件其余两处调用点 ↔ ColorPickerDialog.kt ═══════════
// M3 rc01 字节码实证 (AlertDialogKt/AlertDialogDefaults javap):
//   标题 headlineSmall(24/32) + TitlePadding=bottom16; DialogPadding=24 四边;
//   TextPadding=水平24(非 precision); containerColor=surfaceContainerHigh; shape=28。
// AddCourseScreen/WidgetEditAppearanceSection 均复用同一 ColorPickerDialog,
// 三处壳/标题/SV/色相条几何必须一致。

const addCourse = read('entry/src/main/ets/pages/AddCoursePage.ets');
const widgetEdit = read('entry/src/main/ets/pages/WidgetEditPage.ets');

test('AC-CP1 AddCourse 取色器壳 = classic titleLarge22/28 底16 + padding24 High extraLarge 84% + glass 壳 helper/confirm 槽 + space12 (ColorPickerDialog.kt:58-152)', () => {
  const dlg = addCourse.match(/ColorPickerDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /app\.string\.course_color/);
  assert.match(dlg, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(dlg, /SleepyTypography\.titleLarge\.lineHeight/);
  assert.match(dlg, /\.padding\(\{ bottom: 16 \}\)/);
  assert.match(dlg, /\.padding\(24\)/);
  assert.match(dlg, /surfaceContainerHigh/);
  assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.match(dlg, /\.width\('84%'\)/);
  // scrim 双分支 helper: classic '#99000000', glass withAlpha('#000000', 0.2/0.48)
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(dlg, /Column\(\{ space: 12 \}\)/);
  assert.match(dlg, /DialogActionButtons\(\{/);
  // glass 分支: helper 调用 + actions confirm 槽 (ColorPickerDialog.kt:148)
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(dlg, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(dlg, /fontSize\(dialogTitleFontSize\(true\)\)/);
  assert.match(dlg, /margin\(\{ bottom: dialogTitleGap\(true\) \}\)/);
  // 旧 shell(surface/92%/20边距/66scrim) 与逐件 margin 禁止回潮
  assert.doesNotMatch(dlg, /colors\(this\.isDark\)\.surface\)/);
  assert.doesNotMatch(dlg, /\.width\('92%'\)/);
  assert.doesNotMatch(dlg, /'#66000000'/);
  assert.doesNotMatch(dlg, /\.fontSize\(22\)/);
  assert.doesNotMatch(dlg, /\.margin\(\{ top: 12 \}\)/);
  assert.doesNotMatch(dlg, /\.margin\(\{ top: 16 \}\)/);
  // 预览行 = 40dp 圆 + labelLarge token + 左12 + 垂直居中 (kt:1116-1133)
  assert.match(dlg, /\.width\(40\)/);
  assert.match(dlg, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(dlg, /\.alignItems\(VerticalAlign\.Center\)/);
});

test('AC-CP2 AddCourse SV面板 = 200高 large16 clip(true); hue48 无逐件margin; 指示器白10+黑0.3描2 (kt:160-211)', () => {
  const sv = addCourse.match(/SVPanel\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(sv.length > 0);
  assert.match(sv, /\.height\(200\)/);
  assert.match(sv, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(sv, /\.clip\(true\)/);
  const hue = addCourse.match(/HueSlider\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(hue.length > 0);
  assert.match(hue, /\.height\(48\)/);
  assert.doesNotMatch(hue, /\.margin\(\{ top: 12 \}\)/);
  assert.match(addCourse, /context\.strokeStyle = 'rgba\(0, 0, 0, 0\.3\)'/);
  assert.match(addCourse, /context\.arc\(cx, cy, 10, 0, Math\.PI \* 2\)/);
  // 幽灵基线双描条 (kt:314-329)
  assert.match(addCourse, /Math\.abs\(this\.hue - this\.hueBaseline\) > 0\.5/);
  assert.match(addCourse, /rgba\(0, 0, 0, 0\.85\)/);
});

test('WE-CP1 WidgetEdit 取色器壳 = widget_background_color_custom classic titleLarge22/28 底16 + padding24 High extraLarge 84% + glass 壳 helper/confirm 槽 + space12 (WidgetEditAppearanceSection.kt:395-397)', () => {
  const dlg = widgetEdit.match(/AppearanceColorPickerDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /app\.string\.widget_background_color_custom/);
  assert.match(dlg, /fontSize\(dialogTitleFontSize\(false\)\)/);
  assert.match(dlg, /lineHeight\(dialogTitleLineHeight\(false\)\)/);
  assert.match(dlg, /\.padding\(\{ bottom: 16 \}\)/);
  assert.match(dlg, /\.padding\(24\)/);
  assert.match(dlg, /surfaceContainerHigh/);
  assert.match(dlg, /\.borderRadius\(SleepyShapes\.extraLarge\)/);
  assert.match(dlg, /\.width\('84%'\)/);
  // scrim 双分支 helper: classic '#99000000', glass withAlpha('#000000', 0.2/0.48)
  assert.match(dlg, /backgroundColor\(dialogShellScrim\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS, this\.isDark\)\)/);
  assert.match(dlg, /Column\(\{ space: 12 \}\)/);
  assert.match(dlg, /DialogActionButtons\(\{/);
  // glass 分支: helper 调用 + actions confirm 槽 (ColorPickerDialog.kt:148 复用)
  assert.match(dlg, /if \(dialogActionsInConfirmSlot\(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)\)/);
  assert.match(dlg, /\.width\(dialogShellWidth\(true\)\)/);
  assert.match(dlg, /constraintSize\(\{ maxWidth: dialogShellMaxWidth\(true\) \}\)/);
  assert.match(dlg, /\.borderRadius\(dialogShellRadius\(true\)\)/);
  assert.match(dlg, /backgroundColor\(dialogShellBackground\(true, this\.isDark\)\)/);
  assert.match(dlg, /backgroundBlurStyle\(dialogShellBlur\(true\), dialogBlurOptions\(this\.isDark\)\)/);
  assert.match(dlg, /padding\(dialogContentPadding\(true\)\)/);
  assert.match(dlg, /fontSize\(dialogTitleFontSize\(true\)\)/);
  assert.match(dlg, /margin\(\{ bottom: dialogTitleGap\(true\) \}\)/);
  assert.doesNotMatch(dlg, /colors\(this\.isDark\)\.surface\)/);
  assert.doesNotMatch(dlg, /\.width\('92%'\)/);
  assert.doesNotMatch(dlg, /\.fontSize\(22\)/);
  assert.doesNotMatch(dlg, /\.margin\(\{ top: 12 \}\)/);
  assert.doesNotMatch(dlg, /\.margin\(\{ top: 16 \}\)/);
  assert.match(dlg, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(dlg, /\.alignItems\(VerticalAlign\.Center\)/);
});

test('WE-CP2 WidgetEdit SV面板 = 200高 large16 clip(true); hue48 无逐件margin + 幽灵双描条 (kt:160-211/314-329)', () => {
  const sv = widgetEdit.match(/AppearanceSVPanel\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(sv.length > 0);
  assert.match(sv, /\.height\(200\)/);
  assert.match(sv, /\.borderRadius\(SleepyShapes\.large\)/);
  assert.match(sv, /\.clip\(true\)/);
  const hue = widgetEdit.match(/AppearanceHueSlider\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(hue.length > 0);
  assert.match(hue, /\.height\(48\)/);
  assert.doesNotMatch(hue, /\.margin\(\{ top: 12 \}\)/);
  assert.match(widgetEdit, /context\.strokeStyle = 'rgba\(0, 0, 0, 0\.3\)'/);
  assert.match(widgetEdit, /Math\.abs\(this\.pickerHue - this\.pickerHueBaseline\) > 0\.5/);
  assert.match(widgetEdit, /rgba\(0, 0, 0, 0\.85\)/);
});
