export class WidgetVariant {
  key: string;
  formName: string;
  dimension: string;
  labelKey: string;

  constructor(key: string, formName: string, dimension: string, labelKey: string) {
    this.key = key;
    this.formName = formName;
    this.dimension = dimension;
    this.labelKey = labelKey;
  }
}

export function widgetVariantByKey(formName: string, dimension: string): WidgetVariant {
  if (formName === 'WeekGridWidgetCard') return new WidgetVariant('weekgrid44', formName, dimension, 'widget_week_grid_label');
  if (formName === 'WeekGridSmallWidgetCard') return new WidgetVariant('weekgrid22', formName, dimension, 'widget_week_grid_small_label');
  if (formName === 'WeekGridWideWidgetCard') return new WidgetVariant('weekgrid42v', formName, dimension, 'widget_week_grid_vertical_label');
  if (formName === 'WeekGridWideHWidgetCard') return new WidgetVariant('weekgrid42h', formName, dimension, 'widget_week_grid_horizontal_label');
  if (formName === 'TodayWidgetCard') return new WidgetVariant('today44', formName, dimension, 'widget_today_label');
  if (formName === 'TodaySmallWidgetCard') return new WidgetVariant('today22', formName, dimension, 'widget_today_small_label');
  if (formName === 'TodayWideWidgetCard') return new WidgetVariant('today42', formName, dimension, 'widget_today_wide_label');
  if (formName === 'WeekListWidgetCard') return new WidgetVariant('weeklist44', formName, dimension, 'widget_week_list_label');
  if (formName === 'WeekListSmallWidgetCard') return new WidgetVariant('weeklist22', formName, dimension, 'widget_week_list_small_label');
  if (formName === 'WeekListWideWidgetCard') return new WidgetVariant('weeklist42', formName, dimension, 'widget_week_list_wide_label');
  if (formName === 'WeekViewWidgetCard') return new WidgetVariant('weekview44', formName, dimension, 'widget_week_view_label');
  if (formName === 'WeekViewSmallWidgetCard') return new WidgetVariant('weekview22', formName, dimension, 'widget_week_view_small_label');
  if (formName === 'TwoDayWidgetCard') return new WidgetVariant('twoday44', formName, dimension, 'widget_twoday_label');
  if (formName === 'TwoDaySmallWidgetCard') return new WidgetVariant('twoday22', formName, dimension, 'widget_twoday_small_label');
  if (formName === 'TwoDayWideWidgetCard') return new WidgetVariant('twoday42', formName, dimension, 'widget_twoday_wide_label');
  return new WidgetVariant('', formName, dimension, 'widget_gallery_title');
}

export function widgetFormNameForKey(key: string): string {
  if (key === 'weekgrid44') return 'WeekGridWidgetCard';
  if (key === 'weekgrid22') return 'WeekGridSmallWidgetCard';
  if (key === 'weekgrid42v') return 'WeekGridWideWidgetCard';
  if (key === 'weekgrid42h') return 'WeekGridWideHWidgetCard';
  if (key === 'today44') return 'TodayWidgetCard';
  if (key === 'today22') return 'TodaySmallWidgetCard';
  if (key === 'today42') return 'TodayWideWidgetCard';
  if (key === 'weeklist44') return 'WeekListWidgetCard';
  if (key === 'weeklist22') return 'WeekListSmallWidgetCard';
  if (key === 'weeklist42') return 'WeekListWideWidgetCard';
  if (key === 'weekview44') return 'WeekViewWidgetCard';
  if (key === 'weekview22') return 'WeekViewSmallWidgetCard';
  if (key === 'twoday44') return 'TwoDayWidgetCard';
  if (key === 'twoday22') return 'TwoDaySmallWidgetCard';
  if (key === 'twoday42') return 'TwoDayWideWidgetCard';
  return '';
}
