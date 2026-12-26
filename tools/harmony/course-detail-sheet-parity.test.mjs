// CourseDetailSheet ↔ Android CourseDetailSheet.kt 契约 (2026-12-13)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   kt:96-99  sameDay 先逐课 normalizeNode(timeJson) 再 findClusters (ownTime 占位节点不制造假簇);
//   kt:214-241 DefaultTopPicker 行 = heightIn(min48) + padding(v8) + spacedBy(8) + 整行 selectable,
//              RadioButton onClick=null, colors(selected=primary, unselected=onSurfaceVariant);
//   kt:146-153 编辑按钮 heightIn(min=regularHeight48), 无额外 margin (间距由 spacedBy12 提供);
//   ScheduleScreen.kt:565-572 onDefaultTopChanged = rotationSteps - clusterKey + setTopOverride + 持久化
//              (鸿蒙同帧通道 = AppPrefs 写入即广播 AppStorage, CourseTableView @Watch 消费)。
// 红绿: COURSE_DETAIL_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.COURSE_DETAIL_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const detail = read('entry/src/main/ets/components/CourseDetailSheet.ets');
const grid = read('entry/src/main/ets/components/CourseTableView.ets');
const prefs = read('entry/src/main/ets/utils/AppPrefs.ets');

test('CD11 选课弹层挂载传 topOverrideId + rotationStep (kt ConflictCard:486-495 baselineOrder/rotationLayerOrder 同源)', () => {
  const mount = grid.slice(grid.indexOf('ConflictCoursePickerSheet({'));
  const body = mount.slice(0, mount.indexOf('\n        })'));
  assert.match(body, /topOverrideId: this\.pickerTopOverride\(\)/);
  assert.match(body, /rotationStep: this\.pickerRotationStep\(\)/);
  assert.match(body, /onPickFromBadge: \(target: number\): void => \{\s*this\.handlePickerFromBadge\(target\);/);
  assert.match(grid, /@State pickerClusterKey: string = ''/);
  const open = grid.slice(grid.indexOf('private openPickerFor('));
  const openBody = open.slice(0, open.indexOf('\n  }'));
  assert.match(openBody, /this\.pickerClusterKey = key/);
});

test('CD12 handlePickerFromBadge = 会话轮换不落盘; target<=0 清轮换 (kt CourseTableView:1207-1209 → ScheduleScreen:452-455)', () => {
  const fn = grid.slice(grid.indexOf('private handlePickerFromBadge('));
  const body = fn.slice(0, fn.indexOf('\n  }'));
  assert.match(body, /if \(target <= 0\) \{\s*this\.rotationSteps\.delete\(this\.pickerClusterKey\);/);
  assert.match(body, /this\.rotationSteps\.set\(this\.pickerClusterKey, target\)/);
  assert.match(body, /this\.rotationVersion\+\+/);
  assert.doesNotMatch(body, /persistTopFor|setConflictDefaultTop|topCache\.set/, 'N≥3 换来看会话态, 禁止写持久置顶');
  assert.match(body, /this\.pickerVisible = false/);
});

test('CD13 弹层输入按簇键实时读 (轮换/置顶版本驱动), 两节簇回落 onPick 仍持久化', () => {
  const ovr = grid.slice(grid.indexOf('private pickerTopOverride('));
  const ovrBody = ovr.slice(0, ovr.indexOf('\n  }'));
  assert.match(ovrBody, /this\.rotationVersion;/);
  assert.match(ovrBody, /this\.topOverrides\(\)\.get\(this\.pickerClusterKey\)/);
  const rot = grid.slice(grid.indexOf('private pickerRotationStep('));
  const rotBody = rot.slice(0, rot.indexOf('\n  }'));
  assert.match(rotBody, /this\.rotationVersion;/);
  assert.match(rotBody, /this\.rotationSteps\.get\(this\.pickerClusterKey\)/);
  const pick = grid.slice(grid.indexOf('private handlePickerPick('));
  const pickBody = pick.slice(0, pick.indexOf('\n  }'));
  assert.match(pickBody, /this\.persistTopFor\(pseudo, courseId\)/);
  assert.match(pickBody, /this\.pickerClusterKey = ''/);
});

test('CD14 长按选课模式: chooseOccurrence 弹层点选 = onCourseLongClick(该课), 不置顶不轮换 (kt:521-524, :1003-1006)', () => {
  assert.match(grid, /@State pickerOccurrenceMode: boolean = false/);
  const open = grid.slice(grid.indexOf('private openOccurrencePickerFor('));
  const openBody = open.slice(0, open.indexOf('\n  }'));
  assert.match(openBody, /this\.pickerOccurrenceMode = true/);
  assert.match(openBody, /this\.pickerVisible = true/);
  const badgeOpen = grid.slice(grid.indexOf('private openPickerFor('));
  const badgeOpenBody = badgeOpen.slice(0, badgeOpen.indexOf('\n  }'));
  assert.match(badgeOpenBody, /this\.pickerOccurrenceMode = false/);
  // handlePickerPick 与 handlePickerFromBadge 都必须先走 occurrence 分支
  const pick = grid.slice(grid.indexOf('private handlePickerPick('));
  const pickBody = pick.slice(0, pick.indexOf('\n  }'));
  assert.match(pickBody, /if \(this\.pickerOccurrenceMode\) \{/);
  const occBranch = pickBody.slice(pickBody.indexOf('if (this.pickerOccurrenceMode)'), pickBody.indexOf('if (this.pickerCourses.length > 0)'));
  assert.match(occBranch, /this\.onCourseLongClick/);
  assert.doesNotMatch(occBranch, /persistTopFor|rotationSteps\.set/);
  const badge = grid.slice(grid.indexOf('private handlePickerFromBadge('));
  const badgeBody = badge.slice(0, badge.indexOf('\n  }'));
  assert.match(badgeBody, /if \(this\.pickerOccurrenceMode\) \{/);
  const badgeOcc = badgeBody.slice(badgeBody.indexOf('if (this.pickerOccurrenceMode)'), badgeBody.indexOf("if (this.pickerClusterKey !== '')"));
  assert.match(badgeOcc, /memberToLayerRep\(this\.pickerCourses\)/);
  assert.match(badgeOcc, /overrideAwareLayerOrder\(this\.pickerCourses, this\.pickerTopOverride\(\)\)/);
  assert.doesNotMatch(badgeOcc, /rotationSteps\.set|persistTopFor/);
});

test('CD15 宿主接线: ConflictClusterCard onCourseLongClick/onChooseOccurrence + SchedulePage 两视图 openFloatOccurrence(edit=false)', () => {
  const mount = grid.slice(grid.indexOf('ConflictClusterCard({'));
  const body = mount.slice(0, mount.indexOf('\n                })'));
  assert.match(body, /onCourseLongClick: \(course: CourseEntity\): void => \{/);
  assert.match(body, /onChooseOccurrence: \(\): void => \{\s*this\.openOccurrencePickerFor\(cluster\);/);
  const page = read('entry/src/main/ets/pages/SchedulePage.ets');
  const hits = [...page.matchAll(/onCourseLongClick: \(course: CourseEntity\): void => \{\s*this\.openFloatOccurrence\(course, pageIndex \+ 1, false, false\);/g)];
  assert.equal(hits.length, 2, 'FullWeekView 与 CardsGridView 各接一处 (kt:413/438)');
  assert.match(grid, /onCourseLongClick\?: \(course: CourseEntity\) => void;/);
});

test('CD16 FullWeekView 长按通道: LessonRow + mini-list 课名 (kt:2131/2360/2401/2493)', () => {
  const fw = grid.slice(grid.indexOf('export struct FullWeekView'));
  assert.match(fw, /onCourseLongClick\?: \(course: CourseEntity\) => void;/);
  const lesson = fw.slice(fw.indexOf('LessonRow(course: CourseEntity'));
  const lessonBody = lesson.slice(0, lesson.indexOf('\n  }'));
  assert.match(lessonBody, /LongPressGesture\(\{ fingers: 1, repeat: false, duration: 500 \}\)/);
  assert.match(lessonBody, /this\.onCourseLongClick\(course\)/);
  const mini = fw.slice(fw.indexOf('// mini-list'));
  const miniBody = mini.slice(0, mini.indexOf('.margin({ top: 4'));
  assert.match(miniBody, /this\.onCourseClick\(c\)/);
  assert.match(miniBody, /this\.onCourseLongClick\(c\)/);
});

test('CD17 floatAware 浮起优先: 簇真卡长按 → onCourseLift → 手势层 liftExternal; 未接线回落编辑器 (kt:1212/677-679)', () => {
  assert.match(grid, /onCourseLift\?: \(course: CourseEntity\) => void;/);
  const mount = grid.slice(grid.indexOf('ConflictClusterCard({'));
  const body = mount.slice(0, mount.indexOf('\n                })'));
  const liftBranch = body.slice(body.indexOf('onCourseLongClick:'));
  assert.match(liftBranch, /if \(this\.onCourseLift\) \{\s*this\.onCourseLift\(course\);\s*\} else if \(this\.onCourseLongClick\)/);
  const layer = read('entry/src/main/ets/components/FloatDragLayer.ets');
  assert.match(layer, /onLiftChannelReady\?: \(lift: \(\(course: CourseEntity\) => void\) \| null\) => void;/);
  assert.match(layer, /private liftExternal\(course: CourseEntity\): void/);
  const liftFn = layer.slice(layer.indexOf('private liftExternal('));
  const liftBody = liftFn.slice(0, liftFn.indexOf('\n  }'));
  assert.match(liftBody, /this\.gestureEnabled/);
  assert.match(liftBody, /geo\.courseTopLeft\(li, dayIdx, this\.scrollHat\)/);
  assert.match(liftBody, /this\.lifted = course/);
  assert.match(layer, /aboutToAppear\(\): void \{\s*if \(this\.onLiftChannelReady\)/);
  assert.match(layer, /this\.onLiftChannelReady\(null\)/);
  const page = read('entry/src/main/ets/pages/SchedulePage.ets');
  assert.match(page, /onLiftChannelReady: \(lift: \(\(course: CourseEntity\) => void\) \| null\): void => \{\s*this\.clusterLift = lift;/);
  assert.match(page, /onCourseLift: \(course: CourseEntity\): void => \{\s*if \(this\.clusterLift !== null && pageIndex \+ 1 === this\.selectedWeek\)/);
});

test('CD1 conflictCluster: sameDay 先 normalizeNode(timeJson) 再 findClusters (kt:96-99)', () => {
  const fn = detail.slice(detail.indexOf('private conflictCluster('));
  const body = fn.slice(0, fn.indexOf('\n  }'));
  const normIdx = body.indexOf('normalizeNode(this.timeJson)');
  const findIdx = body.indexOf('findClusters(sameDay');
  assert.ok(normIdx > 0, 'sameDay 必须逐课 normalizeNode');
  assert.ok(findIdx > normIdx, 'normalize 必须先于 findClusters');
});

test('CD2 RadioButton 色 = selected primary / unselected onSurfaceVariant; Radio 自身不吃点击 (kt:225/236-241)', () => {
  assert.match(detail, /\.radioStyle\(\{/);
  assert.match(detail, /checkedBackgroundColor: colors\(this\.isDark\)\.primary/);
  assert.match(detail, /uncheckedBorderColor: colors\(this\.isDark\)\.onSurfaceVariant/);
  assert.match(detail, /indicatorColor: colors\(this\.isDark\)\.primary/);
  assert.match(detail, /\.hitTestBehavior\(HitTestMode\.None\)/);
  assert.doesNotMatch(detail, /Radio\([\s\S]*?\.onChange\(/, 'Radio 不得自带 onChange (整行 selectable)');
});

test('CD3 置顶行 = min48 + padding(v8) + space8 + 整行 onClick (kt:214-227)', () => {
  const picker = detail.slice(detail.indexOf('@Builder\n  DefaultTopPicker('));
  const body = picker.slice(0, picker.indexOf('@Builder', 10));
  assert.match(body, /Row\(\{ space: 8 \}\)/);
  assert.match(body, /\.constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(body, /\.padding\(\{ top: 8, bottom: 8 \}\)/);
  assert.match(body, /\.onClick\(\(\): void => \{ this\.changeDefaultTop\(/);
  assert.doesNotMatch(body, /\.height\(48\)/, '固定高 48 禁止回潮 (kt heightIn min)');
});

test('CD4 编辑按钮 = min48, 上方在 spacedBy12 之外再留 4 (lingion/sleepy#572)', () => {
  const btn = detail.slice(detail.indexOf("Button(this.str($r('app.string.course_detail_edit_course')))"));
  const body = btn.slice(0, btn.indexOf('.onClick'));
  assert.match(body, /\.constraintSize\(\{ minHeight: 48 \}\)/);
  assert.match(body, /\.margin\(\{ top: 4 \}\)/);
  assert.doesNotMatch(body, /\.height\(48\)/);
});

test('CD5 AppPrefs 写入即广播: setConflictDefaultTop → TOP_VERSION; putConflictDefaultTop → TOP_LAST (conflictDefaultTopFlow 同义)', () => {
  assert.match(prefs, /export const STORAGE_KEY_CONFLICT_TOP_VERSION = 'sleepy_conflict_top_version'/);
  assert.match(prefs, /export const STORAGE_KEY_CONFLICT_TOP_LAST = 'sleepy_conflict_top_last'/);
  const setFn = prefs.slice(prefs.indexOf('export function setConflictDefaultTop('));
  const setBody = setFn.slice(0, setFn.indexOf('\n}'));
  assert.match(setBody, /AppStorage\.setOrCreate<number>\(STORAGE_KEY_CONFLICT_TOP_VERSION/);
  const putFn = prefs.slice(prefs.indexOf('export function putConflictDefaultTop('));
  const putBody = putFn.slice(0, putFn.indexOf('\n}'));
  assert.match(putBody, /AppStorage\.setOrCreate<string>\(STORAGE_KEY_CONFLICT_TOP_LAST, clusterKey\)/);
});

test('CD6 CourseTableView @StorageProp+@Watch 消费广播: 清同簇轮换 + 置顶缓存失效 + 版本号驱动 (kt:565-572)', () => {
  assert.match(grid, /@StorageProp\(STORAGE_KEY_CONFLICT_TOP_VERSION\) @Watch\('onConflictTopBroadcast'\)/);
  assert.match(grid, /@StorageProp\(STORAGE_KEY_CONFLICT_TOP_LAST\) @Watch\('onConflictTopBroadcast'\)/);
  const fn = grid.slice(grid.indexOf('onConflictTopBroadcast(): void'));
  const body = fn.slice(0, fn.indexOf('\n  }'));
  assert.match(body, /this\.rotationSteps\.delete\(this\.conflictTopLastKey\)/);
  assert.match(body, /this\.topCacheKey = ''/);
  assert.match(body, /this\.rotationVersion\+\+/);
});

test('CD7 conflictClustersFor 读 conflictTopVersion — 广播帧强制重算 (置顶换层同帧可见)', () => {
  const fn = grid.slice(grid.indexOf('private conflictClustersFor('));
  const body = fn.slice(0, fn.indexOf('\n  }'));
  assert.match(body, /this\.conflictTopVersion;/);
});

test('CD8 changeDefaultTop 持久化走 AppPrefs.putConflictDefaultTop + 本地选中态刷新', () => {
  const fn = detail.slice(detail.indexOf('private changeDefaultTop('));
  const body = fn.slice(0, fn.indexOf('\n  }'));
  assert.match(body, /AppPrefs\.putConflictDefaultTop\(conflictClusterKeyOfCluster\(cluster\), rep\)/);
  assert.match(body, /this\.savedTopVersion\+\+/);
});

test('CD9 壳双分支: classic M3 三件套 (scrim0.32/Low/28/DragHandle) + glass (外8/顶36底20/透明模糊/scrim0.2|0.48/header透明/编辑钮胶囊)', () => {
  // classic 三件套保留 (helper false 侧)
  assert.match(detail, /sheetBackground\(this\.glass\(\), this\.isDark\)/);
  assert.match(detail, /sheetScrim\(this\.glass\(\), this\.isDark\)/);
  assert.match(detail, /sheetTopRadius\(this\.glass\(\)\), topRight: sheetTopRadius\(this\.glass\(\)\)/);
  assert.match(detail, /sheetBottomRadius\(this\.glass\(\)\), bottomRight: sheetBottomRadius\(this\.glass\(\)\)/);
  assert.match(detail, /sheetGlassOuterInset\(this\.glass\(\)\)/);
  assert.match(detail, /\.width\(32\)\.height\(4\)/);
  assert.match(detail, /withAlpha\(colors\(this\.isDark\)\.onSurfaceVariant, 0\.4\)/);
  assert.match(detail, /\.padding\(\{ top: 22, bottom: 22 \}\)/);
  // 标题不单独上色: 弹层本体是 surfaceContainerLow, 另设底色会在拖动条下方形成色带
  const titleAt = detail.indexOf('.fontSize(22)');
  assert.ok(titleAt > 0);
  assert.doesNotMatch(detail.slice(titleAt, detail.indexOf('Column({ space: 12 })', titleAt)), /backgroundColor/);
  // kt:143-152 glass 编辑钮 = standalone 胶囊 16 Normal h12v6; classic 14 Medium large16
  assert.match(detail, /\.borderRadius\(24\)/);
  assert.match(detail, /\.padding\(\{ left: 12, right: 12, top: 6, bottom: 6 \}\)/);
  assert.match(detail, /\.borderRadius\(16\)/);
});

test('CD10 行文本 bodyMedium14 单行省略 + 卡片标题 14 半粗 仅上边距 4 (kt:196-201/243-249)', () => {
  assert.match(detail, /\.fontSize\(SettingsLayout\.cardTitleStyle\.fontSize\)[\s\S]{0,160}?\.fontWeight\(SettingsLayout\.cardTitleStyle\.fontWeight\)/);
  assert.match(detail, /Column\(\{ space: 4 \}\) \{\s*Text\(this\.str\(\$r\('app\.string\.conflict_default_top_title'\)\)\)/);
  assert.match(detail, /\.padding\(\{ top: 4 \}\);/);
  assert.match(detail, /\.maxLines\(1\)/);
  assert.match(detail, /TextOverflow\.Ellipsis/);
});

test('CD18 标题完整显示课名一次: 不限行, 无重复的课程行 (lingion/sleepy#569)', () => {
  const titleAt = detail.indexOf('.fontSize(22)');
  const title = detail.slice(titleAt, detail.indexOf('Column({ space: 12 })', titleAt));
  assert.doesNotMatch(title, /maxLines|textOverflow/);
  assert.match(title, /\.padding\(\{ left: 16, right: 16, bottom: 8 \}\)/);
  assert.doesNotMatch(detail, /course_field_name/);
});

test('CD19 正文左右 16、时间胶囊上下 4 (lingion/sleepy#572)', () => {
  assert.doesNotMatch(detail, /left: 20, right: 20/);
  assert.match(detail, /\.padding\(\{ left: 16, right: 16 \}\);/);
  assert.match(detail, /\.padding\(\{ left: 12, right: 12, top: 4, bottom: 4 \}\);/);
});

test('CD20 课名全是空白时标题回落为固定文字 (对齐 Android ifBlank)', () => {
  assert.match(detail, /Text\(this\.course\.courseName\.trim\(\)\.length > 0 \? this\.course\.courseName :/);
});
