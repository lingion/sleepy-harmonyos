/**
 * HolidayNameText — 节假日名称的显示文字。
 *
 * 内置表、联网数据与缓存里的名称都是中文, 存盘、合并与匹配一律用原值, 只在显示时换成当前语言。
 * 不认识的名称(用户自己起的)整段原样显示。
 */

import { localizedText } from './LocalizedText';

const MAKEUP_SUFFIX: string = '补班';
const NAME_SEPARATOR: string = '、';

function holidayNameKey(name: string): string {
  if (name === '元旦') return 'holiday_name_new_year';
  if (name === '春节') return 'holiday_name_spring_festival';
  if (name === '清明节') return 'holiday_name_qingming';
  if (name === '劳动节') return 'holiday_name_labor_day';
  if (name === '端午节') return 'holiday_name_dragon_boat';
  if (name === '中秋节') return 'holiday_name_mid_autumn';
  if (name === '国庆节') return 'holiday_name_national_day';
  return '';
}

export function holidayDisplayName(raw: string): string {
  const isMakeup: boolean = raw.endsWith(MAKEUP_SUFFIX);
  const base: string = isMakeup ? raw.substring(0, raw.length - MAKEUP_SUFFIX.length) : raw;
  let text: string = '';
  for (const part of base.split(NAME_SEPARATOR)) {
    const key: string = holidayNameKey(part);
    if (key.length === 0) {
      return raw;
    }
    const name: string = localizedText(key, part);
    text = text.length === 0 ? name
      : localizedText('holiday_name_pair', `${text}${NAME_SEPARATOR}${name}`, text, name);
  }
  return isMakeup ? localizedText('holiday_name_makeup', `${text}${MAKEUP_SUFFIX}`, text) : text;
}

/** 编辑框里预填的是显示名; 用户没改名时存回原值, 避免把译名写进数据 */
export function holidayNameToStore(original: string, typed: string): string {
  const name: string = typed.trim();
  return name === holidayDisplayName(original) ? original : name;
}
