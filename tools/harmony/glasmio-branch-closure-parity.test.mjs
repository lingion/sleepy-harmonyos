// Glasmio 分支闭包 ↔ Android 契约 (2026-12-13 第十八节)。
// Android 真源: git -C ~/sleepy show github/main:<path> (2821323d2)。
// 覆盖 20 个 isGlasmioSettings 消费文件中此前恒 Material 的 7 处:
//   G ImportSheet.kt:350/526/830-995 ImportMethodsGrouped/SupportedFormatsGrouped/FormatRow
//   D BackupScreen.kt:322-340 + WebDavBackupControls.kt:72-105 双行卡/WebDav 卡
//   C AboutScreen.kt:629-712 InfoCard/AboutExternalLinks
//   B CustomThemeEditorScreen.kt:172-232/412-490 ActionEntry/RoleRow
//   A PeriodTablesScreen.kt:134-160 行式 GroupedList + IsolatedIcon 行尾
//   E PeriodHeaderSettingsScreen.kt:110-152 DisplaySettingsGroup + hanging GroupedContent
//   F WidgetEditAppearanceSection.kt:263/345/361 Divider 仅 Material
// 共享 chrome 组件: GlasmioChromeBridge.kt:315-399 PlainDisclosure(48/20)/PlainInfo(44/22 primary)/
//   IsolatedIcon(44/20 onSurfaceVariant); AccordionControls.kt:175-207 AccordionHeader。
// 红绿: GLASMIO_BRANCH_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-glasmio) 时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.GLASMIO_BRANCH_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
// 共享组件恒从工作树读 (红树只导出独占页面文件)
const readWork = (p) => fs.readFileSync(path.join(repoRoot, p), 'utf8');
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:${p}`], { encoding: 'utf8' });
const KT_UI = 'app/src/main/java/com/lingion/sleepy/ui';

const importSheet = read('entry/src/main/ets/components/ImportSheet.ets');
const backup = read('entry/src/main/ets/pages/BackupPage.ets');
const about = read('entry/src/main/ets/pages/AboutPage.ets');
const theme = read('entry/src/main/ets/pages/CustomThemeEditorPage.ets');
const tables = read('entry/src/main/ets/pages/PeriodTablesPage.ets');
const header = read('entry/src/main/ets/pages/PeriodHeaderSettingsPage.ets');
const widgetEdit = read('entry/src/main/ets/pages/WidgetEditPage.ets');
const cards = readWork('entry/src/main/ets/components/SettingsCards.ets');

const structBody = (src, name) => {
  const i = src.indexOf(`struct ${name} {`);
  assert.ok(i >= 0, `struct ${name} missing`);
  const j = src.indexOf('{', i);
  let depth = 0;
  let k = j;
  while (k < src.length) {
    if (src[k] === '{') depth++;
    else if (src[k] === '}') {
      depth--;
      if (depth === 0) break;
    }
    k++;
  }
  return src.slice(j, k + 1);
};

// ═══════════ K: Android 真源锚 ═══════════

test('GBK1 Android ImportSheet: 方法组仍双分支, 支持格式组两种风格共用且整行打开详情', () => {
  const k = kt(`${KT_UI}/screen/imports/ImportSheet.kt`);
  assert.match(k, /if \(SettingsLayout\.isGlasmioSettings\) \{\s*\n\s*ImportMethodsGrouped\(/);
  assert.doesNotMatch(k, /if \(SettingsLayout\.isGlasmioSettings\) \{\s*\n\s*SupportedFormatsGrouped\(/);
  assert.match(k, /\n\s*SupportedFormatsGrouped\(onDetail =/);
  assert.doesNotMatch(k, /ImportFormatRow\(/);
  const from = k.indexOf('private fun SupportedFormatsGrouped(');
  const grouped = k.slice(from, k.indexOf('private fun ImportMethodRow(', from));
  assert.ok(from >= 0 && grouped.length > 0);
  assert.match(grouped, /SettingsSectionTitle\(stringResource\(R\.string\.import_supported_formats\)\)/);
  assert.match(grouped, /onClick = \{ onDetail\(format\) \}/);
  assert.match(grouped, /Icons\.Outlined\.Info/);
  assert.match(grouped, /tint = MaterialTheme\.colorScheme\.onSurfaceVariant/);
  assert.match(grouped, /Modifier\.size\(20\.dp\)/);
  assert.match(grouped, /showDisclosure = false/);
  assert.doesNotMatch(grouped, /GlasmioPlainInfoButton/);
  const layout = kt(`${KT_UI}/component/SettingsLayout.kt`);
  const titleAt = layout.indexOf('fun SettingsSectionTitle(');
  assert.ok(titleAt >= 0);
  const title = layout.slice(titleAt, titleAt + 500);
  assert.match(title, /padding\(horizontal = SettingsLayout\.cardInset\)/);
  assert.match(title, /padding\(bottom = SettingsLayout\.headerGap\)/);
  assert.match(title, /style = SettingsLayout\.headingStyle/);
  assert.match(title, /color = SettingsLayout\.secondaryContentColor\(\)/);
});

test('GBK2 Android chrome 几何: PlainDisclosure 48/20 onSurfaceVariant, PlainInfo 44/22 primary, Isolated 默认 iconSize20', () => {
  const k = kt(`${KT_UI}/component/liquidglass/GlasmioChromeBridge.kt`);
  const disc = k.slice(k.indexOf('internal fun GlasmioPlainDisclosureButton('), k.indexOf('internal fun GlasmioPlainInfoButton('));
  assert.match(disc, /\.size\(48\.dp\)/);
  assert.match(disc, /size = 20\.dp/);
  assert.match(disc, /tint: Color = MaterialTheme\.colorScheme\.onSurfaceVariant/);
  const info = k.slice(k.indexOf('internal fun GlasmioPlainInfoButton('), k.indexOf('internal fun GlasmioIsolatedIconButton('));
  assert.match(info, /\.size\(44\.dp\)/);
  assert.match(info, /size = 22\.dp/);
  assert.match(info, /tint: Color = MaterialTheme\.colorScheme\.primary/);
  const iso = k.slice(k.indexOf('internal fun GlasmioIsolatedIconButton('));
  assert.match(iso, /iconSize: Dp = 20\.dp/);
  assert.match(iso, /tint: Color = MaterialTheme\.colorScheme\.onSurfaceVariant/);
});

// ═══════════ 共享 chrome 组件 ═══════════

test('GBH0 SettingsCards 三个 Glasmio chrome 组件 + AccordionHeaderRow 几何齐备', () => {
  const disc = structBody(cards, 'GlasmioPlainDisclosureButton');
  assert.match(disc, /\.width\(GLASMIO_PLAIN_DISCLOSURE_BOX\)\.height\(GLASMIO_PLAIN_DISCLOSURE_BOX\)/);
  assert.match(disc, /\.width\(GLASMIO_PLAIN_DISCLOSURE_ICON\)\.height\(GLASMIO_PLAIN_DISCLOSURE_ICON\)/);
  assert.match(disc, /colors\(this\.isDark\)\.onSurfaceVariant/);
  const info = structBody(cards, 'GlasmioPlainInfoButton');
  assert.match(info, /\.width\(GLASMIO_PLAIN_INFO_BOX\)\.height\(GLASMIO_PLAIN_INFO_BOX\)/);
  assert.match(info, /\.width\(GLASMIO_PLAIN_INFO_ICON\)\.height\(GLASMIO_PLAIN_INFO_ICON\)/);
  assert.match(info, /colors\(this\.isDark\)\.primary/);
  const iso = structBody(cards, 'GlasmioIsolatedIconButton');
  assert.match(iso, /boxSize: number = GLASMIO_ISOLATED_ICON_BOX/);
  assert.match(iso, /iconSize: number = GLASMIO_ISOLATED_ICON_SIZE/);
  assert.match(iso, /colors\(this\.isDark\)\.onSurfaceVariant/);
  // 常量值 (kt 实证)
  assert.match(cards, /const GLASMIO_PLAIN_DISCLOSURE_BOX: number = 48;/);
  assert.match(cards, /const GLASMIO_PLAIN_DISCLOSURE_ICON: number = 20;/);
  assert.match(cards, /const GLASMIO_PLAIN_INFO_BOX: number = 44;/);
  assert.match(cards, /const GLASMIO_PLAIN_INFO_ICON: number = 22;/);
  assert.match(cards, /const GLASMIO_ISOLATED_ICON_BOX: number = 44;/);
  assert.match(cards, /const GLASMIO_ISOLATED_ICON_SIZE: number = 20;/);
  const acc = structBody(cards, 'AccordionHeaderRow');
  assert.match(acc, /constraintSize\(\{ minHeight: ACCORDION_HEADER_MIN_HEIGHT \}\)/);
  assert.match(acc, /GlasmioPlainDisclosureButton\(\{/);
  assert.match(acc, /app\.media\.ic_expand_more/);
  assert.match(acc, /\.rotate\(\{ angle: this\.expanded \? 180 : 0 \}\)/);
  assert.match(acc, /horizontalPadding: number = ACCORDION_HEADER_HORIZONTAL_PADDING/);
});

// ═══════════ G: ImportSheet ═══════════

test('GBG1 ImportSheet: 方法组双分支 (Glasmio GroupedList / Material 裸列), 支持格式组两分支共用', () => {
  const body = importSheet.slice(importSheet.indexOf('SheetBody() {'));
  const glassAt = body.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
  // 壳分支内解析按钮/copy_prompt 等也有 if(this.glass()){}else{} — 用 6 空格缩进的
  // 顶层 else 定位 SheetBody 的 Material 分支, 避免截到内层按钮 else
  const elseAt = body.indexOf('\n      } else {', glassAt);
  const sharedAt = body.indexOf('// kt:525 Spacer(20)', elseAt);
  assert.ok(glassAt >= 0 && elseAt > glassAt && sharedAt > elseAt, 'SheetBody 必须有 dockTheme 双分支与共用段');
  const glass = body.slice(glassAt, elseAt);
  const material = body.slice(elseAt, sharedAt);
  const shared = body.slice(sharedAt, body.indexOf('@Builder', sharedAt));
  // Glasmio: 方法组 GroupedList + no_table_hint h16 descriptionStyle
  assert.match(glass, /SettingsGroupedList\(\)/);
  assert.match(glass, /manage_no_table_hint/);
  assert.match(glass, /SettingsLayout\.descriptionStyle\.fontSize/);
  assert.match(glass, /this\.PasteGlassDisclosure\(\)/);
  assert.match(importSheet, /GlasmioPlainDisclosureButton\(\{/);
  assert.match(glass, /SettingsGroupedContent\(\{ horizontalInset: SettingsLayout\.cardInset, verticalInset: 16 \}\)/);
  // Material: 无 GroupedList; 方法行 40盒 primaryContainer + v14h4 + bodyLarge Medium;
  // 粘贴行 AccordionHeaderRow(h4 v8) + 展开区 start56 top4 bottom8 end4 spacedBy8
  assert.doesNotMatch(material, /SettingsGroupedList\(\)/);
  assert.match(material, /AccordionHeaderRow\(\{/);
  assert.match(material, /horizontalPadding: 4/);
  assert.match(material, /verticalPadding: 8/);
  assert.match(material, /padding\(\{ left: 56, top: 4, bottom: 8, right: 4 \}\)/);
  assert.match(material, /Column\(\{ space: 8 \}\)/);
  // 共用段: Spacer(20) + 组外标题 + GroupedList 六行格式
  assert.match(shared, /Column\(\)\.height\(20\)/);
  assert.match(shared, /SettingsSectionTitle\(\{ title: \$r\('app\.string\.import_supported_formats'\) \}\)/);
  assert.match(shared, /SettingsGroupedList\(\)/);
  for (const format of ['PLAIN', 'WAKEUP_SHARE', 'WAKEUP_JSON', 'ICS', 'CSV', 'HTML']) {
    assert.match(shared, new RegExp(`this\\.FormatRow\\([^\\n]*ImportFormat\\.${format}, `), format);
  }
  assert.equal(importSheet.match(/SettingsSectionTitle\(\{ title: \$r\('app\.string\.import_supported_formats'\) \}\)/g).length, 1);
  assert.doesNotMatch(importSheet, /MaterialFormatRow/);
});

test('GBG2 格式行 = 整行打开详情 + 20 不可点 info 图标 onSurfaceVariant, 无自绘度量行', () => {
  const from = importSheet.indexOf('FormatRow(name: ResourceStr');
  const to = importSheet.indexOf('ImportMethodLeading(icon: Resource)');
  assert.ok(from >= 0 && to > from);
  const row = importSheet.slice(from, to);
  assert.match(row, /SettingsListRow\(\{/);
  assert.match(row, /title: name,\s*subtitle: desc,/);
  assert.match(row, /onActivated: \(\): void => \{ this\.detailFormat = format; \}/);
  assert.match(row, /hasOnClick: true/);
  assert.match(row, /showDisclosure: 0/);
  assert.match(row, /hasTrailing: true/);
  assert.match(row, /app\.media\.ic_info/);
  assert.match(row, /\.width\(20\)\.height\(20\)/);
  assert.match(row, /colors\(this\.isDark\)\.onSurfaceVariant/);
  assert.match(row, /format_detail_content_desc/);
  assert.doesNotMatch(row, /GlasmioPlainInfoButton/);
  assert.doesNotMatch(importSheet, /struct ImportFormatRow/);
});

test('GBG3 Material ImportMethodRow = kt:1032-1090 (40盒 medium12 primaryContainer + Icon20 onPrimaryContainer + v14h4 + label 左距 controlGap 行标题 14 常规)', () => {
  const i = importSheet.indexOf('ImportMethodRow(icon: Resource, label: ResourceStr, subtitle: ResourceStr, onClick: () => void)');
  assert.ok(i >= 0, 'Material ImportMethodRow 签名缺失');
  const row = importSheet.slice(i, importSheet.indexOf('PasteHeaderLabel()', i));
  assert.match(row, /\.width\(40\)\.height\(40\)/);
  assert.match(row, /\.width\(20\)\.height\(20\)\.fillColor\(colors\(this\.isDark\)\.onPrimaryContainer\)/);
  assert.match(row, /\.borderRadius\(SleepyShapes\.medium\)/);
  assert.match(row, /colors\(this\.isDark\)\.primaryContainer/);
  assert.match(row, /padding\(\{ left: 4, right: 4, top: 14, bottom: 14 \}\)/);
  assert.match(row, /padding\(\{ left: SettingsLayout\.controlGap \}\)/);
  assert.match(row, /SettingsLayout\.itemStyle\.fontSize/);
  assert.doesNotMatch(row, /FontWeight\.Medium/);
  // 旧 SettingsListRow 形态禁止回潮 (Material 方法行不是设置行)
  assert.doesNotMatch(row, /SettingsListRow\(\{/);
});

// ═══════════ D: BackupPage ═══════════

test('GBD1 BackupPage 双分支: Glasmio 双行卡 sep=false/true + WebDav 卡 (reentry error 无箭头, busy Progress18, upload/restore 无箭头)', () => {
  const body = backup.slice(backup.indexOf('PageBody() {'));
  const glassAt = body.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
  assert.ok(glassAt >= 0);
  const elseAt = body.indexOf('} else {', glassAt);
  const glass = body.slice(glassAt, elseAt);
  assert.match(glass, /settings_backup_create/);
  assert.match(glass, /settings_backup_restore/);
  assert.match(glass, /showTopSeparator: false/);
  assert.match(glass, /webdav_section_title/);
  assert.match(glass, /webdav_configured_sub/);
  assert.match(glass, /titleColor: colors\(this\.isDark\)\.error/);
  assert.match(glass, /this\.busy \? \$r\('app\.string\.webdav_working'\) : \$r\('app\.string\.webdav_upload'\)/);
  assert.match(glass, /hasTrailing: this\.busy/);
  assert.match(glass, /isInteractive: !this\.busy && !this\.passwordNeedsReentry/);
  assert.match(glass, /showDisclosure: 0/);
  const spinner = backup.slice(backup.indexOf('WebDavGlassBusySpinner() {'));
  assert.match(spinner, /LoadingProgress\(\)\.width\(18\)\.height\(18\)/);
  // Material 分支保留 (B1/B2 已锁)
  assert.match(body.slice(elseAt), /this\.ActionRow\(/);
});

// ═══════════ C: AboutPage ═══════════

test('GBC1 AboutInfoCard 双分支 = kt InfoCard: Glasmio GroupedList+GroupedContent(cardInset v16) / Material large16+padding cardInset', () => {
  const card = structBody(about, 'AboutInfoCard');
  assert.match(card, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.match(card, /SettingsGroupedList\(\)/);
  assert.match(card, /SettingsGroupedContent\(\{ horizontalInset: SettingsLayout\.cardInset, verticalInset: 16 \}\)/);
  assert.match(card, /\.padding\(SettingsLayout\.cardInset\)/);
  assert.match(card, /\.borderRadius\(SleepyShapes\.large\)/);
  // 8 张卡全部经 AboutInfoCard, 无裸 padding(20) 卡壳残留
  const uses = about.match(/AboutInfoCard\(\) \{/g) ?? [];
  assert.ok(uses.length >= 8, `AboutInfoCard 消费点 ${uses.length} < 8`);
  assert.doesNotMatch(about, /\.width\('100%'\)\.padding\(20\)\.borderRadius\(SleepyShapes\.large\)/);
});

test('GBC2 About 行尾按钮双分支: glasmio Isolated44/20 primary (外链卡48), Material IconButton48+Icon20; 许可行 glass=外链卡形态', () => {
  const i = about.indexOf('AboutTrailingButton(icon: Resource, desc: Resource, boxSize: number, onClick: () => void)');
  assert.ok(i >= 0);
  const btn = about.slice(i, about.indexOf('@Builder', i + 10) > 0 ? about.indexOf('\n  @Builder\n  Body()', i) : i + 2000);
  assert.match(btn, /GlasmioIsolatedIconButton\(\{/);
  assert.match(btn, /boxSize: boxSize/);
  assert.match(btn, /iconSize: 20/);
  assert.match(btn, /tint: colors\(this\.isDark\)\.primary/);
  assert.match(btn, /\.width\(48\)\.height\(48\)\.padding\(14\)/);
  // 外链三卡 boxSize 48; 反馈/QQ/作者 44
  assert.match(about, /\$r\('app\.string\.about_source'\), 48/);
  assert.match(about, /\$r\('app\.string\.about_privacy'\), 48/);
  assert.match(about, /\$r\('app\.string\.about_license_title'\), 48/);
  assert.match(about, /\$r\('app\.string\.about_feedback_github'\), 44/);
  assert.match(about, /\$r\('app\.string\.about_qq_copy_action'\), 44/);
  // 许可 glass 分支 = AboutExternalLinkCard: ic_description 24 primary + primary 下划线 detail
  const lic = about.slice(about.indexOf('// ── 许可入口行'));
  assert.match(lic, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.match(lic, /app\.media\.ic_description/);
  assert.match(lic, /TextDecorationType\.Underline/);
  // 行标题两种风格同为 itemStyle 常规
  assert.match(about, /\.fontWeight\(SettingsLayout\.itemStyle\.fontWeight\)/);
  assert.doesNotMatch(about, /aboutTitleWeight/);
});

// ═══════════ B: CustomThemeEditorPage ═══════════

test('GBB1 三动作区双分支: Glasmio GroupedList{3 ActionEntry}+AccordionContent{GroupedList{4 RoleRow}}; ActionEntry 22 primary, chevron17 tertiary, showDisclosure=expanded==null', () => {
  const glassAt = theme.indexOf('// ── Glasmio (kt:172-232)');
  assert.ok(glassAt >= 0);
  const glass = theme.slice(glassAt, theme.indexOf('} else {', glassAt));
  assert.match(glass, /SettingsGroupedList\(\)/);
  assert.match(glass, /this\.GlassActionEntry\(\$r\('app\.media\.ic_palette'\)/);
  assert.match(glass, /this\.GlassActionEntry\(\$r\('app\.media\.ic_auto_awesome'\)/);
  assert.match(glass, /this\.GlassActionEntry\(\$r\('app\.media\.ic_tune'\)/);
  assert.match(glass, /if \(this\.manualExpanded\)/);
  assert.match(glass, /this\.GlassRoleRow\(/);
  const act = theme.slice(theme.indexOf('GlassActionEntry(icon: Resource'), theme.indexOf('GlassRoleRow(title: ResourceStr'));
  assert.match(act, /showDisclosure: hasExpanded \? 0 : -1/);
  assert.match(act, /hasTrailing: hasExpanded/);
  assert.match(act, /\.width\(22\)\.height\(22\)\.fillColor\(colors\(this\.isDark\)\.primary\)/);
  assert.match(act, /\.width\(17\)\.height\(17\)/);
  assert.match(act, /SettingsLayout\.tertiaryContentColor\(this\.isDark\)/);
  const role = theme.slice(theme.indexOf('GlassRoleRow(title: ResourceStr'), theme.indexOf('GlassRoleSwatch(role: string)'));
  assert.match(role, /showDisclosure: 0/);
  const swatch = theme.slice(theme.indexOf('GlassRoleSwatch(role: string)'), theme.indexOf('// ═', theme.indexOf('GlassRoleSwatch(role: string)')));
  assert.match(swatch, /\.width\(32\)\.height\(32\)\.borderRadius\(16\)/);
});

// ═══════════ A: PeriodTablesPage ═══════════

test('GBA1 行双分支: Glasmio 每行 GroupedList{SettingsListRow(sep=false, disclosure=0, trailing=Row space8 Isolated×2)}; Material 48盒保留', () => {
  const row = tables.slice(tables.indexOf('PeriodTableRow(periodTable: PeriodTableEntity) {'));
  const glassAt = row.indexOf('if (this.dockTheme === DOCK_THEME_LIQUID_GLASS)');
  assert.ok(glassAt >= 0);
  const elseAt = row.indexOf('} else {', glassAt);
  const glass = row.slice(glassAt, elseAt);
  assert.match(glass, /SettingsGroupedList\(\)/);
  assert.match(glass, /SettingsListRow\(\{/);
  assert.match(glass, /period_table_bound_count/);
  assert.match(glass, /showTopSeparator: false/);
  assert.match(glass, /showDisclosure: 0/);
  assert.match(glass, /this\.GlassRowActions\(periodTable\)/);
  const actions = tables.slice(tables.indexOf('GlassRowActions(periodTable: PeriodTableEntity) {'));
  assert.match(actions, /Row\(\{ space: 8 \}\)/);
  assert.match(actions, /GlasmioIsolatedIconButton\(\{/);
  assert.match(actions, /app\.media\.ic_edit/);
  assert.match(actions, /app\.media\.ic_content_copy/);
  // Material 分支 48 盒仍在 (PT2 已锁)
  assert.match(row.slice(elseAt), /\.width\(48\)\.height\(48\)/);
});

// ═══════════ E: PeriodHeaderSettingsPage ═══════════

test('GBE1 DisplayGroupShell 同构壳 + hanging GroupedContent 双分支内缩 (glass h16 v12 / classic h0 v4)', () => {
  const shell = structBody(header, 'DisplayGroupShell');
  assert.match(shell, /if \(this\.dockTheme === DOCK_THEME_LIQUID_GLASS\)/);
  assert.match(shell, /SettingsGroupedList\(\)/);
  assert.match(shell, /horizontalInset: SettingsLayout\.cardInset/);
  assert.match(shell, /verticalInset: 16/);
  assert.match(shell, /\.padding\(16\)/);
  assert.match(shell, /Column\(\{ space: SettingsLayout\.cardGap \}\)/);
  assert.match(header, /DisplayGroupShell\(\) \{/);
  assert.match(header, /horizontalInset: this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? SettingsLayout\.cardInset : 0/);
  assert.match(header, /verticalInset: this\.dockTheme === DOCK_THEME_LIQUID_GLASS \? SettingsLayout\.cardGap : 4/);
  // 旧手搓壳禁止回潮
  assert.doesNotMatch(header, /\.padding\(16\)\.borderRadius\(16\)\.backgroundColor\(colors\(this\.isDark\)\.surfaceContainer\)/);
});

// ═══════════ F: WidgetEditPage ═══════════

test('GBF1 外观组三条 Divider 仅 Material; marker/capsule toggle showTopSeparator=false (Glasmio Entry 行内分隔)', () => {
  const seg = widgetEdit.slice(widgetEdit.indexOf('SettingsGroupedContent({ verticalSpace: SettingsLayout.headerGap })'),
    widgetEdit.indexOf('widget_reset_appearance'));
  const guards = seg.match(/if \(this\.dockTheme !== DOCK_THEME_LIQUID_GLASS\) \{/g) ?? [];
  assert.equal(guards.length, 3, '三条 HorizontalDivider 都要 Material-only 守卫');
  assert.match(widgetEdit, /@StorageProp\(STORAGE_KEY_DOCK_THEME\) dockTheme: string = DOCK_THEME_CLASSIC;/);
  const marker = seg.slice(seg.indexOf('widget_course_color_marker'));
  assert.match(marker, /showTopSeparator: false/);
  const capsule = seg.slice(seg.indexOf('widget_show_remaining_course_capsule'));
  assert.match(capsule, /showTopSeparator: false/);
});
