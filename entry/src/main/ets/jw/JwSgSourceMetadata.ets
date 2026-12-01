import { JwProtocol } from './JwProtocol';
import { parseSourceDate, CalendarDate } from './JwParserSupport';

/**
 * 对应 Android data/jw/JwSgSourceMetadata.kt (object)。
 * Provenance and presence-aware suggestions, kept separately from editable confirmed values.
 */
export class JwSgSourceMetadata {
  private constructor() {
  }

  static capture(source: string, type: string | null): string {
    if (type !== JwProtocol.TYPE_SG_ASSET || !source.trimStart().startsWith('{')) {
      return '';
    }
    // Android: JSONObject(source) 解析失败会抛异常并沿调用链传播。
    const root: Record<string, Object> | null = JwSgSourceMetadata.parseObjectStrict(source);
    if (root === null) {
      throw new Error('Invalid source timetable JSON');
    }
    const flag: Object | undefined = root['sleepySgAsset'];
    if (flag !== true) {
      return '';
    }
    const configValue: Object | undefined = root['config'];
    if (configValue === undefined || typeof configValue !== 'object' || configValue === null ||
      Array.isArray(configValue)) {
      throw new Error('Invalid source timetable metadata');
    }
    const metadata: Record<string, Object> = {};
    metadata['schemaVersion'] = 1;
    metadata['config'] = configValue;
    if (root['adapter'] !== undefined) {
      const adapterValue: Object | undefined = root['adapter'];
      if (adapterValue === undefined || typeof adapterValue !== 'object' || adapterValue === null ||
        Array.isArray(adapterValue)) {
        throw new Error('Invalid source timetable metadata');
      }
      metadata['adapter'] = adapterValue;
    }
    const json: string = JSON.stringify(metadata);
    if (JwSgSourceMetadata.read(json) === null) {
      throw new Error('Invalid source timetable metadata');
    }
    return json;
  }

  /** Null means invalid, rather than a full config filled with invented defaults. */
  static read(json: string): Record<string, Object> | null {
    const root: Record<string, Object> | null = JwSgSourceMetadata.parseObject(json);
    if (root === null) {
      return null;
    }
    const schemaVersion: Object | undefined = root['schemaVersion'];
    if (schemaVersion !== 1) {
      return null;
    }
    const configValue: Object | undefined = root['config'];
    if (configValue === undefined || typeof configValue !== 'object' || configValue === null ||
      Array.isArray(configValue)) {
      return null;
    }
    const config: Record<string, Object> = configValue as Record<string, Object>;
    if (root['adapter'] !== undefined) {
      const adapterValue: Object | undefined = root['adapter'];
      if (adapterValue === undefined || typeof adapterValue !== 'object' || adapterValue === null ||
        Array.isArray(adapterValue)) {
        return null;
      }
      const adapter: Record<string, Object> = adapterValue as Record<string, Object>;
      const keys: string[] = ['schoolId', 'adapterId', 'name', 'category', 'importUrl'];
      for (const key of keys) {
        if (adapter[key] !== undefined) {
          const value: Object | undefined = adapter[key];
          if (typeof value !== 'string') {
            return null;
          }
        }
      }
    }
    if (config['semesterStartDate'] !== undefined && config['semesterStartDate'] !== null) {
      const dateValue: Object | undefined = config['semesterStartDate'];
      if (dateValue === undefined || typeof dateValue !== 'string') {
        return null;
      }
      const parsed: CalendarDate | null = parseSourceDate(dateValue);
      if (parsed === null || JwSgSourceMetadata.formatDate(parsed) !== dateValue) {
        return null;
      }
    }
    const specs: BoundSpec[] = [
      { key: 'semesterTotalWeeks', min: 1, max: 366 },
      { key: 'firstDayOfWeek', min: 1, max: 7 },
      { key: 'defaultClassDuration', min: 1, max: 9007199254740991 },
      { key: 'defaultBreakDuration', min: 0, max: 9007199254740991 },
    ];
    for (const spec of specs) {
      if (config[spec.key] !== undefined) {
        const value: Object | undefined = config[spec.key];
        if (typeof value !== 'number' || !Number.isFinite(value) || !Number.isInteger(value)) {
          return null;
        }
        if (value < spec.min || value > spec.max) {
          return null;
        }
      }
    }
    return root;
  }

  private static parseObject(text: string): Record<string, Object> | null {
    try {
      const parsed: Object | null = JSON.parse(text) as Object | null;
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return null;
      }
      return parsed as Record<string, Object>;
    } catch (e) {
      return null;
    }
  }

  private static parseObjectStrict(text: string): Record<string, Object> | null {
    const parsed: Object | null = JSON.parse(text) as Object | null;
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return null;
    }
    return parsed as Record<string, Object>;
  }

  /** Android LocalDate.toString() 的零填充 "YYYY-MM-DD" 形态。 */
  static formatDate(date: CalendarDate): string {
    return JwSgSourceMetadata.pad(date.year, 4) + '-' + JwSgSourceMetadata.pad(date.month, 2) +
      '-' + JwSgSourceMetadata.pad(date.day, 2);
  }

  private static pad(value: number, width: number): string {
    let text: string = String(value);
    while (text.length < width) {
      text = '0' + text;
    }
    return text;
  }
}

/** 数值边界规格（Android 的 key to LongRange 对）。 */
interface BoundSpec {
  key: string;
  min: number;
  max: number;
}
