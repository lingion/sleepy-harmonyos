import { JwProtocol } from './JwProtocol';
import { JwThuCapturePayload } from './JwThuparser';
import { JwShsmuCaptureCalendar } from './JwShsmuCaptureCalendar';
import { JwBannerParser } from './JwBannerParser';
import { StudIpTeachingPeriod, studIpTeachingPeriod } from './JwStudIpParser';
import { JwBannerParser } from './JwBannerParser';
import { CalendarDate, parseSourceDate, mondayOf, jsonHas, jsonOptObject, jsonOptArray,
  jsonOptString, parseJsonOrNull, asJsonObject } from './JwParserSupport';

/** org.json optBoolean 同构: boolean 直取, 其余回退(Android optBoolean 默认形态)。 */
function optBooleanOf(obj: Record<string, Object>, key: string, fallback: boolean): boolean {
  const value: Object = obj[key];
  if (typeof value === 'boolean') {
    return value as boolean;
  }
  if (typeof value === 'string') {
    return (value as string).toLowerCase() === 'true';
  }
  return fallback;
}

/** org.json opt(...).toString() 等价: 数字/布尔转文本, 对象数组转 JSON 文本, null → null。 */
function jsonValueText(value: Object | undefined | null): string | null {
  if (value === undefined || value === null) {
    return null;
  }
  if (typeof value === 'string') {
    return value as string;
  }
  if (typeof value === 'number' || typeof value === 'boolean') {
    return String(value);
  }
  return JSON.stringify(value);
}

/** Kotlin String.toIntOrNull 严格形态: 全串十进制整数才可解析(含前导零/负号)。 */
function strictIntOrNull(text: string): number | null {
  const re: RegExp = new RegExp('^-?[0-9]+$');
  if (!re.test(text)) {
    return null;
  }
  const parsed: number = Number(text);
  if (isNaN(parsed) || parsed > 2147483647 || parsed < -2147483648) {
    return null;
  }
  return parsed;
}

/** LocalDate.toString() (ISO yyyy-MM-DD, 年份补零) 等价。 */
function formatCalendarDate(date: CalendarDate): string {
  const year: string = String(date.year).padStart(4, '0');
  const month: string = String(date.month).padStart(2, '0');
  const day: string = String(date.day).padStart(2, '0');
  return year + '-' + month + '-' + day;
}

/**
 * 对应 Android data/jw/JwSourceCalendar.kt。
 * Calendar fields read from a declared protocol, before the user confirms the import.
 */
export class JwSourceCalendar {
  private constructor() {
  }

  static resolveWeekCount(source: string, type: string | null, schoolName: string = ''): number {
    try {
      if (type === JwProtocol.TYPE_NWPU_POST) {
        return 22;
      }
      if (type === JwProtocol.TYPE_WIST && schoolName.includes('武汉船舶职业技术学院')) {
        return 20;
      }
      const parsed: Object | null = parseJsonOrNull(source);
      if (parsed === null) {
        return 0;
      }
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return 0;
      }
      if (type === JwProtocol.TYPE_STUDIP) {
        const period: StudIpTeachingPeriod | null = studIpTeachingPeriod(root);
        return period === null ? 0 : period.weeks;
      }
      if (type === JwProtocol.TYPE_SG_ASSET) {
        if (optBooleanOf(root, 'sleepySgAsset', false)) {
          const config: Record<string, Object> | null = jsonOptObject(root, 'config');
          if (config !== null) {
            const text: string | null = jsonValueText(config['semesterTotalWeeks']);
            const weeks: number | null = text === null ? null : strictIntOrNull(text);
            if (weeks !== null && weeks >= 1 && weeks <= 366) {
              return weeks;
            }
          }
          return 0;
        }
        return 0;
      }
      if (type === JwProtocol.TYPE_THU) {
        const semesterJson: string | null = JwThuCapturePayload.semesterJson(source);
        if (semesterJson === null) {
          return 0;
        }
        const semesterParsed: Object | null = parseJsonOrNull(semesterJson);
        if (semesterParsed === null) {
          return 0;
        }
        const semesterRoot: Record<string, Object> | null = asJsonObject(semesterParsed);
        if (semesterRoot === null) {
          return 0;
        }
        return strictIntOf(semesterRoot['weekCount'], 16);
      }
      if (type === JwProtocol.TYPE_CCIBE) {
        const calendar: Record<string, Object> | null = jsonOptObject(root, 'calendar');
        if (calendar !== null) {
          const text: string | null = jsonValueText(calendar['allWeek']);
          const weeks: number | null = text === null ? null : strictIntOrNull(text);
          if (weeks !== null && weeks >= 1 && weeks <= 366) {
            return weeks;
          }
        }
        return 0;
      }
      if (type === JwProtocol.TYPE_CF_NEW) {
        const weeks: Object[] | null = jsonOptArray(root, 'requestedWeeks');
        if (weeks === null) {
          return 0;
        }
        if (!optBooleanOf(root, 'sleepyCfNtss', false) || weeks.length === 0) {
          return 0;
        }
        let maxValue: number = 0;
        for (const item of weeks) {
          const text: string | null = jsonValueText(item);
          const week: number | null = text === null ? null : strictIntOrNull(text);
          if (week === null || week < 1 || week > 366) {
            return 0;
          }
          if (week > maxValue) {
            maxValue = week;
          }
        }
        return maxValue;
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }

  static resolveStartDate(source: string, type: string | null, capturedDate: string): string {
    if (type === JwProtocol.TYPE_SG_ASSET) {
      try {
        const parsed: Object | null = parseJsonOrNull(source);
        if (parsed !== null) {
          const root: Record<string, Object> | null = asJsonObject(parsed);
          if (root !== null && optBooleanOf(root, 'sleepySgAsset', false)) {
            const config: Record<string, Object> | null = jsonOptObject(root, 'config');
            if (config !== null && jsonHas(config, 'semesterStartDate')) {
              // Android: config.opt("semesterStartDate") as? String — 非 String 一律回空。
              const rawValue: Object = config['semesterStartDate'];
              let declaredText: string | null = null;
              if (typeof rawValue === 'string') {
                declaredText = rawValue as string;
              }
              const date: CalendarDate | null =
                declaredText === null ? null : parseSourceDate(declaredText);
              return date === null ? '' : formatCalendarDate(mondayOf(date));
            }
          }
        }
      } catch (e) {
        // Android runCatching: 解析失败落到下方通用通路。
      }
    }
    if (type === JwProtocol.TYPE_SHSMU) {
      const parsed: Object | null = parseJsonOrNull(source);
      if (parsed === null) {
        return '';
      }
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return '';
      }
      const monday: CalendarDate | null = JwShsmuCaptureCalendar.resolve(root);
      return monday === null ? '' : formatCalendarDate(monday);
    }
    if (type === JwProtocol.TYPE_STUDIP) {
      const parsed: Object | null = parseJsonOrNull(source);
      if (parsed === null) {
        return '';
      }
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return '';
      }
      const period: StudIpTeachingPeriod | null = studIpTeachingPeriod(root);
      return period === null ? '' : formatCalendarDate(period.monday);
    }
    let declared: string | null = null;
    if (type === JwProtocol.TYPE_BANNER) {
      try {
        const termStartDate: string = new JwBannerParser(source).termStartDate;
        declared = termStartDate.length === 0 ? null : termStartDate;
      } catch (e) {
        declared = null;
      }
    } else if (type === JwProtocol.TYPE_CCIBE) {
      const parsed: Object | null = parseJsonOrNull(source);
      if (parsed !== null) {
        const root: Record<string, Object> | null = asJsonObject(parsed);
        if (root !== null) {
          const calendar: Record<string, Object> | null = jsonOptObject(root, 'calendar');
          if (calendar !== null) {
            declared = jsonOptString(calendar, 'startTime');
          }
        }
      }
    } else if (type === JwProtocol.TYPE_CPPU) {
      const parsed: Object | null = parseJsonOrNull(source);
      if (parsed !== null) {
        const root: Record<string, Object> | null = asJsonObject(parsed);
        if (root !== null) {
          declared = jsonOptString(root, 'startDate');
        }
      }
    }
    let date: CalendarDate | null = null;
    if (declared !== null) {
      date = parseSourceDate(declared);
    }
    if (date === null) {
      date = parseSourceDate(capturedDate);
    }
    if (date === null) {
      return '';
    }
    return formatCalendarDate(mondayOf(date));
  }
}

/** org.json JSONObject.optInt(key, fallback) 等价: 数字直取, 整数字符串解析, 其余回退。 */
function strictIntOf(value: Object | undefined | null, fallback: number): number {
  if (typeof value === 'number') {
    const n: number = value as number;
    return Number.isInteger(n) && n >= -2147483648 && n <= 2147483647 ? n : fallback;
  }
  if (typeof value === 'string') {
    const parsed: number | null = strictIntOrNull(value as string);
    return parsed === null ? fallback : parsed;
  }
  return fallback;
}
