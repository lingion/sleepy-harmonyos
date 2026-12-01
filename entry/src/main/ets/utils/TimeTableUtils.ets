/**
 * TimeTableUtils — 课表/作息表名称工具
 *
 * 等同 Android util/TimeTableUtils.kt 的两个纯函数 (isTableNameTaken / suggestUniqueName)。
 * 原位于 pages/PeriodTablesPage.ets, 移入 utils 供仓储层(ScheduleRepository.duplicateTable)
 * 复用 — model 层 import pages/ 会造成层次倒挂与循环依赖
 * (PeriodTablesPage 依赖 ScheduleRepository), 故上移。
 */

/**
 * 名称是否已被占用 — 课表与作息表全域互斥(用户 2026-09-16: 整个系统不能有相同名称)。
 *
 * 等同 Android TimeTableUtils.isTableNameTaken 的简化形态:
 * 名字在课表名列表或作息表名列表里已存在(忽略大小写)就返回 true。
 * 纯函数 — 名单由调用方查好传入, 本函数零库访问。
 */
export function isTableNameTaken(
  name: string,
  existingTableNames: string[],
  existingPeriodTableNames: string[]
): boolean {
  const candidate = name.trim();
  if (candidate === '') {
    return false;
  }
  const lower = candidate.toLowerCase();
  for (const n of existingTableNames) {
    if (n.toLowerCase() === lower) {
      return true;
    }
  }
  for (const n of existingPeriodTableNames) {
    if (n.toLowerCase() === lower) {
      return true;
    }
  }
  return false;
}

/**
 * 撞名自动顺延: 原名 → 原名2 → 原名3…(复制/导入自动建表用)。
 * 兼容历史 "名字(2)" 形态, 顺延跳过 plain 与 paren 两种占用。
 * 等同 Android TimeTableUtils.suggestUniqueName。
 */
export function suggestUniqueName(
  base: string,
  existingTableNames: string[],
  existingPeriodTableNames: string[],
  defaultName: string = ''
): string {
  const effective = base.trim() === '' ? defaultName : base;
  if (!isTableNameTaken(effective, existingTableNames, existingPeriodTableNames)) {
    return effective;
  }
  let index = 2;
  while (isTableNameTaken(`${effective}${index}`, existingTableNames, existingPeriodTableNames) ||
    isTableNameTaken(`${effective}(${index})`, existingTableNames, existingPeriodTableNames)) {
    index++;
  }
  return `${effective}${index}`;
}
