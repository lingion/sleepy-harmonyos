/**
 * WidgetGalleryPage — 小组件画廊 (移植 Android WidgetGalleryScreen)
 *
 * Android 真源: ui/screen/widget/WidgetGalleryScreen.kt + widget/WidgetGalleryData.kt
 * Android 端点击卡片即 requestPinAppWidget 发起系统添加确认, 预览是静态图。
 *
 * 鸿蒙端平台差异 (如实记录, 前两条编译实测):
 * 1. 程序化加卡不可行: formProvider 只有 updateForm / setFormNextRefreshTime /
 *    getFormsInfo / openFormManager, 没有 publishForm / requestPin。
 *    画廊页 = 预览 + 添加方式指引 + 打开系统小组件管理 (同 WidgetSettingsPage 先例)。
 * 2. 预览用真组件但只能"点选即预览": 卡片 struct 的数据全部走 @LocalStorageProp,
 *    本 SDK 编译器 (a) 拒绝给子组件传独立 LocalStorage 实例 (Child({ localStorage: ... })
 *    报 "localStorage does not exist in type"), (b) 禁止父组件初始化 @LocalStorageProp
 *    ("cannot be initialized here (forbidden to specify)")。四种卡片的数据键有重叠
 *    而 daysJson 三种形状互斥, 无法同屏各自正确渲染, 所以采用
 *    "点选变体 → 重写 page 级存储 → 挂载对应真 struct": 每个变体都能看到
 *    真组件真数据预览, 只是同屏一个。这是编译器双重限制下的最大保真方案。
 * 3. Android 预览是静态图; 这里是活组件, 渲染代码与桌面卡片同一份。
 *
 * 示例数据形状对照 (与 ScheduleWidget.ets 下发的 FormBindingPayload 同构):
 *   Today    卡: coursesJson + scheme* 独立键
 *   WeekGrid 卡: daysJson[{dow,isToday,dayName,dateStr,courseCount,coursesJson}] + slotsJson + schemeJson + 几何键
 *   WeekList 卡: daysJson[{dayOfWeek,dayLabel,isToday,courseCount,coursesJson}] + schemeJson
 *   TwoDay   卡: daysJson[{title,dayLabel,isToday,isTomorrow,dayOfWeek,courses}] + schemeJson
 */

import { router, promptAction } from '@kit.ArkUI';
import { Want } from '@kit.AbilityKit';
import { formProvider } from '@kit.FormKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import {
  FORM_BUNDLE_NAME,
  TodayWidgetCard,
  WeekGridWidgetCard,
  WeekListWidgetCard,
  TwoDayWidgetCard
} from '../widgets/WidgetCards';

// ── 预览变体标识 ──

const KIND_TODAY: string = 'today';
const KIND_WEEK_GRID_44: string = 'weekgrid44';
const KIND_WEEK_GRID_24: string = 'weekgrid24';
const KIND_TWO_DAY: string = 'twoday';
const KIND_WEEK_LIST: string = 'weeklist';

// ── 示例数据 (与 ScheduleWidget.ets 下发的 FormBindingPayload 同构) ──

/** 示例周次中今天是周几 (1=周一) */
const SAMPLE_TODAY_DOW: number = 1;

/** 星期名, 对齐 ScheduleWidget 的 localizedDay */
const SAMPLE_DAY_NAMES: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/** 示例日期标签, 静态示例不跟随真实日历 */
const SAMPLE_DATE_LABELS: string[] = ['11/30', '12/1', '12/2', '12/3', '12/4', '12/5', '12/6'];

/** 示例课程底色, 浅色系, isDarkOn=0 文字自动用深色 */
const SAMPLE_COLORS: string[] = ['#D0BCFF', '#C2E7FF', '#FFD8E4', '#C4EED0', '#FCE9A8'];

/** 通用示例课程条目, 覆盖四种卡片解析所需的全部字段 */
class GalleryCourseSample {
  id: number = 0;
  courseName: string = '';
  alias: string = '';
  room: string = '';
  startNode: number = 0;
  step: number = 2;
  timeStr: string = '';
  bgColor: string = '';
  isDarkOn: number = 0;
  day: number = 0;
}

/** WeekGrid 卡 daysJson 元素 */
class GalleryWeekGridDay {
  dow: number = 0;
  isToday: number = 0;
  dayName: string = '';
  dateStr: string = '';
  courseCount: number = 0;
  coursesJson: string = '[]';
}

/** WeekList 卡 daysJson 元素 */
class GalleryWeekListDay {
  dayOfWeek: number = 0;
  dayLabel: string = '';
  isToday: number = 0;
  courseCount: number = 0;
  coursesJson: string = '[]';
}

/** TwoDay 卡 daysJson 元素 */
class GalleryTwoDaySection {
  title: string = '';
  dayLabel: string = '';
  isToday: number = 0;
  isTomorrow: number = 0;
  dayOfWeek: number = 0;
  courses: GalleryCourseSample[] = [];
}

/** WeekGrid 卡 slotsJson 元素 */
class GallerySlotSample {
  node: number = 0;
  start: string = '';
  period: number = 0;
}

/** 示例课程池: [课名, 教室, 开始节次, 步长, 颜色序号] */
const SAMPLE_WEEK: string[][] = [
  ['高等数学', 'A101', '1', '2', '0'],
  ['大学英语', 'B203', '3', '2', '1'],
  ['数据结构', 'C305', '5', '2', '2'],
  ['体育', '田径场', '7', '2', '3'],
  ['线性代数', 'D406', '2', '2', '4'],
  ['操作系统', 'E107', '5', '2', '1'],
  ['概率论', 'A202', '3', '2', '0'],
  ['软件工程', 'B105', '6', '2', '2']
];

/** 每天课程排布: dow(1..7) 对应 SAMPLE_WEEK 下标 */
const SAMPLE_DAY_PLAN: number[][] = [
  [0, 1, 2],
  [3, 1],
  [0, 4],
  [2, 5, 1],
  [0, 3],
  [],
  []
];

/** 组一门示例课 */
function makeSampleCourse(weekIdx: number, dow: number, withTime: boolean): GalleryCourseSample {
  const plan: string[] = SAMPLE_WEEK[weekIdx];
  const c = new GalleryCourseSample();
  c.id = weekIdx * 10 + dow;
  c.courseName = plan[0];
  c.room = plan[1];
  const startNode: number = Number(plan[2]);
  c.startNode = startNode;
  c.step = Number(plan[3]);
  c.bgColor = SAMPLE_COLORS[Number(plan[4])];
  c.day = dow;
  if (withTime) {
    c.timeStr = '第' + startNode + '节';
  }
  return c;
}

/** 组今天全部课的 coursesJson */
function buildTodayCoursesJson(): string {
  const plan: number[] = SAMPLE_DAY_PLAN[SAMPLE_TODAY_DOW - 1];
  const courses: GalleryCourseSample[] = [];
  for (const idx of plan) {
    courses.push(makeSampleCourse(idx, SAMPLE_TODAY_DOW, true));
  }
  return JSON.stringify(courses);
}

/** 组 WeekGrid 一天的 daysJson 元素 */
function buildWeekGridDay(dow: number): GalleryWeekGridDay {
  const d = new GalleryWeekGridDay();
  d.dow = dow;
  d.isToday = dow === SAMPLE_TODAY_DOW ? 1 : 0;
  d.dayName = SAMPLE_DAY_NAMES[dow - 1];
  d.dateStr = SAMPLE_DATE_LABELS[dow - 1];
  const plan: number[] = SAMPLE_DAY_PLAN[dow - 1];
  const courses: GalleryCourseSample[] = [];
  for (const idx of plan) {
    courses.push(makeSampleCourse(idx, dow, false));
  }
  d.courseCount = courses.length;
  d.coursesJson = JSON.stringify(courses);
  return d;
}

/** 组 WeekGrid 卡 7 天的 daysJson */
function buildWeekGridDaysJson(): string {
  const days: GalleryWeekGridDay[] = [];
  for (let dow = 1; dow <= 7; dow++) {
    days.push(buildWeekGridDay(dow));
  }
  return JSON.stringify(days);
}

/** 组 WeekList 一天的 daysJson 元素 */
function buildWeekListDay(dow: number): GalleryWeekListDay {
  const d = new GalleryWeekListDay();
  d.dayOfWeek = dow;
  d.dayLabel = SAMPLE_DAY_NAMES[dow - 1];
  d.isToday = dow === SAMPLE_TODAY_DOW ? 1 : 0;
  const plan: number[] = SAMPLE_DAY_PLAN[dow - 1];
  d.courseCount = plan.length;
  const courses: GalleryCourseSample[] = [];
  for (const idx of plan) {
    courses.push(makeSampleCourse(idx, dow, false));
  }
  d.coursesJson = JSON.stringify(courses);
  return d;
}

/** 组 WeekList 卡 7 天的 daysJson */
function buildWeekListDaysJson(): string {
  const days: GalleryWeekListDay[] = [];
  for (let dow = 1; dow <= 7; dow++) {
    days.push(buildWeekListDay(dow));
  }
  return JSON.stringify(days);
}

/** 组 TwoDay 卡的 daysJson (今天 + 明天) */
function buildTwoDayJson(): string {
  const sections: GalleryTwoDaySection[] = [];
  const todayPlan: number[] = SAMPLE_DAY_PLAN[SAMPLE_TODAY_DOW - 1];
  const today = new GalleryTwoDaySection();
  today.title = '今天';
  today.dayLabel = SAMPLE_DATE_LABELS[SAMPLE_TODAY_DOW - 1] + ' ' + SAMPLE_DAY_NAMES[SAMPLE_TODAY_DOW - 1];
  today.isToday = 1;
  today.isTomorrow = 0;
  today.dayOfWeek = SAMPLE_TODAY_DOW;
  for (const idx of todayPlan) {
    today.courses.push(makeSampleCourse(idx, SAMPLE_TODAY_DOW, true));
  }
  sections.push(today);

  const tomorrowDow: number = SAMPLE_TODAY_DOW >= 7 ? 1 : SAMPLE_TODAY_DOW + 1;
  const tomorrowPlan: number[] = SAMPLE_DAY_PLAN[tomorrowDow - 1];
  const tomorrow = new GalleryTwoDaySection();
  tomorrow.title = '明天';
  tomorrow.dayLabel = SAMPLE_DATE_LABELS[tomorrowDow - 1] + ' ' + SAMPLE_DAY_NAMES[tomorrowDow - 1];
  tomorrow.isToday = 0;
  tomorrow.isTomorrow = 1;
  tomorrow.dayOfWeek = tomorrowDow;
  for (const idx of tomorrowPlan) {
    tomorrow.courses.push(makeSampleCourse(idx, tomorrowDow, true));
  }
  sections.push(tomorrow);
  return JSON.stringify(sections);
}

/** 组 12 节的 slotsJson */
function buildSlotsJson(): string {
  const slots: GallerySlotSample[] = [];
  const starts: string[] = ['08:00', '08:55', '09:50', '10:45', '11:35', '12:20',
    '14:00', '14:55', '15:50', '16:45', '17:35', '19:00'];
  for (let i = 0; i < 12; i++) {
    const s = new GallerySlotSample();
    s.node = i + 1;
    s.start = starts[i];
    s.period = i + 1;
    slots.push(s);
  }
  return JSON.stringify(slots);
}

/** 组 schemeJson (浅色 Material 3 默认, 与卡片 struct 兜底一致) */
function buildSchemeJson(): string {
  const scheme: Record<string, string> = {
    'bg': '#FDFCFF',
    'surface': '#FFFBFE',
    'primary': '#6750A4',
    'onSurface': '#1C1B1F',
    'onSurfaceVariant': '#79747E',
    'surfaceContainer': '#F3EDF7',
    'surfaceVariant': '#E7E0EC',
    'primaryContainer': '#EADDFF',
    'onPrimaryContainer': '#1C1B1F'
  };
  return JSON.stringify(scheme);
}

// ── page 级预览存储 (@Entry(previewStorage) 注入, 整页共享) ──

/** 共享基础键: 四种卡片都读 */
function withCommonProps(props: Record<string, Object>): Record<string, Object> {
  props['loading'] = 0;
  props['hasTable'] = 1;
  props['isDark'] = 0;
  props['useAlias'] = 0;
  return props;
}

/** TodayWidgetCard (2×2) 的预览数据 */
function buildTodayProps(): Record<string, Object> {
  const props: Record<string, Object> = {
    'date': '2026-11-30',
    'dayName': SAMPLE_DAY_NAMES[SAMPLE_TODAY_DOW - 1],
    'dateLabel': SAMPLE_DATE_LABELS[SAMPLE_TODAY_DOW - 1],
    'coursesJson': buildTodayCoursesJson(),
    'schemeBg': '#FDFCFF',
    'schemePrimary': '#6750A4',
    'schemeOnSurface': '#1C1B1F',
    'schemeOnSurfaceVariant': '#79747E',
    'schemePrimaryContainer': '#EADDFF',
    'schemeOnPrimaryContainer': '#1C1B1F',
    'schemeSurfaceContainer': '#F3EDF7',
    'schemeSurfaceVariant': '#E7E0EC'
  };
  return withCommonProps(props);
}

/** WeekGridWidgetCard (4×4 或 2×4) 的预览数据, wide=true 用压缩几何适配竖长框 */
function buildWeekGridProps(wide: boolean): Record<string, Object> {
  const props: Record<string, Object> = {
    'maxNode': 12,
    'dayCount': 7,
    'wDp': wide ? 168 : 320,
    'hDp': wide ? 336 : 280,
    'dayW': wide ? 15 : 36,
    'slotH': wide ? 18 : 20,
    'perNodeHeight': wide ? 36 : 40,
    'headerH': wide ? 40 : 56,
    'timeW': wide ? 24 : 40,
    'outerPad': 6,
    'daysJson': buildWeekGridDaysJson(),
    'slotsJson': buildSlotsJson(),
    'schemeJson': buildSchemeJson()
  };
  return withCommonProps(props);
}

/** TwoDayWidgetCard (2×4) 的预览数据 */
function buildTwoDayProps(): Record<string, Object> {
  const props: Record<string, Object> = {
    'daysJson': buildTwoDayJson(),
    'schemeJson': buildSchemeJson()
  };
  return withCommonProps(props);
}

/** WeekListWidgetCard (4×4) 的预览数据 */
function buildWeekListProps(): Record<string, Object> {
  const props: Record<string, Object> = {
    'showSeparator': 0,
    'daysJson': buildWeekListDaysJson(),
    'schemeJson': buildSchemeJson()
  };
  return withCommonProps(props);
}

/** 预取 Today 数据, 页面首帧即有真数据 */
const previewStorage: LocalStorage = new LocalStorage(buildTodayProps());

// ── 页面 ──

/**
 * 添加小组件画廊页 — 对齐 Android WidgetGalleryScreen:
 * 列出 form_config.json 已注册的 4 卡共 5 个尺寸变体; 点选任一变体,
 * 上方预览区用对应真卡片 struct + 示例数据渲染; 每个变体带
 * 添加方式说明与"打开系统小组件管理"真实按钮。
 */
@Entry(previewStorage)
@Component
struct WidgetGalleryPage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @State selectedKey: string = KIND_TODAY;
  @State previewWidth: number = 168;
  @State previewAspect: number = 1;

  async aboutToAppear(): Promise<void> {
    await AppPrefs.init(getContext(this));
    this.isDark = AppPrefs.isDarkMode();
    SleepyThemeContext.fromPrefs(AppPrefs.isDarkMode(), AppPrefs.getThemeKey());
  }

  /** 打开系统小组件管理 — 鸿蒙端加卡片的唯一真实入口 (同 WidgetSettingsPage 先例) */
  private openFormManager(): void {
    try {
      const want: Want = { bundleName: FORM_BUNDLE_NAME };
      formProvider.openFormManager(want);
    } catch (e) {
      const err = e as BusinessError;
      console.error('WidgetGalleryPage: openFormManager failed code=' + err.code + ' msg=' + err.message);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_widget_manage_unsupported')) });
    }
  }

  /** 返回上一页 */
  private goBack(): void {
    router.back();
  }

  /** 把一份预览数据写进 page 存储, 卡片 @LocalStorageProp 单向同步跟随 */
  private applyProps(props: Record<string, Object>): void {
    const keys: string[] = Object.keys(props);
    for (let i = 0; i < keys.length; i++) {
      previewStorage.setOrCreate(keys[i], props[keys[i]]);
    }
  }

  /** 点选变体: 重写存储 + 切预览框尺寸比例 */
  private selectVariant(kind: string, width: number, aspect: number): void {
    if (kind === KIND_TODAY) {
      this.applyProps(buildTodayProps());
    } else if (kind === KIND_WEEK_GRID_44) {
      this.applyProps(buildWeekGridProps(false));
    } else if (kind === KIND_WEEK_GRID_24) {
      this.applyProps(buildWeekGridProps(true));
    } else if (kind === KIND_TWO_DAY) {
      this.applyProps(buildTwoDayProps());
    } else if (kind === KIND_WEEK_LIST) {
      this.applyProps(buildWeekListProps());
    }
    this.previewWidth = width;
    this.previewAspect = aspect;
    this.selectedKey = kind;
  }

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => { this.goBack(); });
        Text($r('app.string.widget_gallery_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 16 }) {
          Text($r('app.string.pg_gallery_intro'))
            .fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%')
            .padding({ left: 4, right: 4 });

          this.PreviewStage();

          this.VariantRow(KIND_TODAY, $r('app.string.pg_form_today'), '2×2', 168, 1,
            $r('app.string.pg_variant_desc_today'));
          this.VariantRow(KIND_WEEK_GRID_44, $r('app.string.view_full'), '4×4', 320, 1,
            $r('app.string.pg_variant_desc_grid44'));
          this.VariantRow(KIND_WEEK_GRID_24, $r('app.string.view_full'), '2×4', 168, 0.5,
            $r('app.string.pg_variant_desc_grid24'));
          this.VariantRow(KIND_TWO_DAY, $r('app.string.pg_today_tomorrow'), '2×4', 168, 0.5,
            $r('app.string.pg_variant_desc_twoday'));
          this.VariantRow(KIND_WEEK_LIST, $r('app.string.pg_week_list'), '4×4', 320, 1,
            $r('app.string.pg_variant_desc_weeklist'));
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 32 })
        .alignItems(HorizontalAlign.Center);
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off);
    }
    .width('100%').height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  /** 预览区: 按当前选中变体挂载对应真卡片 struct */
  @Builder
  PreviewStage() {
    Column() {
      Column() {
        if (this.selectedKey === KIND_TODAY) {
          TodayWidgetCard()
        } else if (this.selectedKey === KIND_WEEK_GRID_44 || this.selectedKey === KIND_WEEK_GRID_24) {
          WeekGridWidgetCard()
        } else if (this.selectedKey === KIND_TWO_DAY) {
          TwoDayWidgetCard()
        } else if (this.selectedKey === KIND_WEEK_LIST) {
          WeekListWidgetCard()
        }
      }
      .width(this.previewWidth)
      .aspectRatio(this.previewAspect)
      .clip(true)
      .borderRadius(20)
      .hitTestBehavior(HitTestMode.Block)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  /** 变体行: 名称+尺寸, 点选预览; 附添加方式说明与真实按钮 */
  @Builder
  VariantRow(kind: string, title: Resource, dim: string, width: number, aspect: number, hint: ResourceStr) {
    Column({ space: 8 }) {
      Row() {
        Column() {
          Text(getContext(this).resourceManager.getStringSync(title) + ' · ' + dim)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.selectedKey === kind ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface);
          Text(hint)
            .fontSize(12)
            .fontColor(this.selectedKey === kind ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant)
            .margin({ top: 2 });
        }.layoutWeight(1).alignItems(HorizontalAlign.Start);

        if (this.selectedKey === kind) {
          Text($r('app.string.pg_previewing'))
            .fontSize(11)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(10)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 });
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(20)
      .backgroundColor(this.selectedKey === kind ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
      .onClick(() => { this.selectVariant(kind, width, aspect); });

      Button($r('app.string.pg_open_widget_manage'))
        .fontSize(13)
        .fontColor(colors(this.isDark).onSecondaryContainer)
        .backgroundColor(colors(this.isDark).secondaryContainer)
        .borderRadius(14)
        .width('100%')
        .onClick(() => { this.openFormManager(); });
    }
    .width('100%')
  }
}
