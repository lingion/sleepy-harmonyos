import { SourcePeriodRow } from './JwExplicitScheduleBounds';

/**
 * 对应 Android data/jw/JwPostgradSourcePeriods.kt (internal object)。
 * Optional source defaults. Captured authenticated periods must take priority at the caller.
 */
export class JwPostgradSourcePeriods {
  private constructor() {
  }

  static resolve(type: string): SourcePeriodRow[] {
    let text: string;
    if (type === 'shtu_post' || type === 'shtu_post_2024') {
      text = '08:15-09:00 09:10-09:55 10:15-11:00 11:10-11:55 13:00-13:45 13:55-14:40 15:00-15:45 15:55-16:40 16:50-17:35 18:00-18:45 18:55-19:40 19:50-20:35 20:45-21:30';
    } else if (type === 'xjtu_post') {
      text = '08:00-08:50 09:00-09:50 10:10-11:00 11:10-12:00 14:30-15:20 15:30-16:20 16:40-17:30 17:40-18:30 19:40-20:30 20:40-21:30 21:40-22:30';
    } else if (type === 'ustc_post') {
      text = '07:50-08:35 08:40-09:25 09:45-10:30 10:35-11:20 11:25-12:10 14:00-14:45 14:50-15:35 15:55-16:40 16:45-17:30 17:35-18:20 19:30-20:15 20:20-21:05 21:10-21:55';
    } else if (type === 'bfa_post') {
      text = '08:30-09:15 09:15-10:00 10:15-11:00 11:00-11:45 13:30-14:15 14:15-15:00 15:15-16:00 16:00-16:45 18:00-18:45 18:45-19:30 19:45-20:30 20:30-21:15';
    } else {
      return [];
    }
    return JwPostgradSourcePeriods.rows(text);
  }

  private static rows(text: string): SourcePeriodRow[] {
    const parts: string[] = text.split(' ');
    const out: SourcePeriodRow[] = [];
    for (let index = 0; index < parts.length; index++) {
      const value: string = parts[index];
      const row: SourcePeriodRow = {
        node: index + 1,
        start: JwPostgradSourcePeriods.before(value, '-'),
        end: JwPostgradSourcePeriods.after(value, '-'),
      };
      out.push(row);
    }
    return out;
  }

  private static before(text: string, separator: string): string {
    const idx: number = text.indexOf(separator);
    return idx < 0 ? text : text.substring(0, idx);
  }

  private static after(text: string, separator: string): string {
    const idx: number = text.indexOf(separator);
    return idx < 0 ? '' : text.substring(idx + separator.length);
  }
}
