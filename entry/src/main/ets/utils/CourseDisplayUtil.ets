/**
 * CourseDisplayUtil — 课程展示名解析
 * 1:1 翻译 Android util/CourseDisplayUtil.kt
 *
 * Android 原义:
 *   displayName(course, useAlias): useAlias 为 false → 返回 courseName;
 *   为 true → 返回 trim 过的 alias, alias 为空时回退 courseName。
 *   别名只是"展示名", 不参与身份判定与匹配。
 *
 * 三个 useAlias 开关(Android AppPrefs):
 *   KEY_WEEK_USE_ALIAS   周视图显示别名
 *   KEY_GRID_USE_ALIAS   网格视图显示别名
 *   KEY_WIDGET_USE_ALIAS 全部小组件显示别名
 */
import { CourseEntity } from '../model/ScheduleData';

/**
 * 取课程展示名 — 对齐 Android CourseDisplayUtil.displayName(course, useAlias)。
 * @param course  课程实体
 * @param useAlias 是否用别名(开关打开时为 true)
 */
export function courseDisplayName(course: CourseEntity, useAlias: boolean): string {
  return displayNameOf(course.courseName, course.alias, useAlias);
}

/**
 * 取课程展示名 — 字符串版, 小组件卡片用(卡片里传的是 JSON 字符串, 不是 CourseEntity)。
 * 语义与 courseDisplayName 完全一致: 开关关 → 原名; 开关开 → trim 过的别名, 别名为空回退原名。
 */
export function displayNameOf(courseName: string, alias: string, useAlias: boolean): string {
  if (!useAlias) return courseName;
  const trimmed: string = alias.trim();
  return trimmed.length > 0 ? trimmed : courseName;
}
