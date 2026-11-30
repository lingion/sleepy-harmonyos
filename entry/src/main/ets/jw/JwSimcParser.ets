import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, selectAll, selectFirstOf, elementText } from './JwExplicitScheduleBounds';
import { JwScriptSource } from './JwParserSupport';
import { JwClassicEamsParser, EamsActivity } from './JwClassicEamsParser';
import { parseHtml } from './SimpleHtml';

/**
 * Port of the Android JwSimcParser.kt.
 *
 * SIMC's TaskActivity variant has its own week origin, section map and extended sessions.
 */

/** One credit row of the .grid table: the course name with its code and credit. */
interface CreditRow {
  name: string;
  credit: number;
}

/** The grouping key of a schedule entry. */
interface Identity {
  name: string;
  teacher: string;
  room: string;
  day: number;
  credit: number;
  startTime: string;
  endTime: string;
}

/** A node interval. */
interface NodeRange {
  first: number;
  last: number;
}

/** An extended session of the SIMC timetable. */
interface Special {
  nodes: number[];
  startTime: string;
  endTime: string;
}

/** One period of the SIMC period table. */
interface PeriodTime {
  start: string;
  end: string;
}

/** The SIMC period table. */
const PERIOD_TIMES: PeriodTime[] = [
  { start: '08:30', end: '09:15' },
  { start: '09:15', end: '10:00' },
  { start: '10:15', end: '11:00' },
  { start: '11:00', end: '11:45' },
  { start: '13:00', end: '13:45' },
  { start: '13:45', end: '14:30' },
  { start: '14:45', end: '15:30' },
  { start: '15:30', end: '16:15' },
  { start: '16:15', end: '17:00' },
  { start: '17:00', end: '17:45' }
];

/** The key text of an identity; ArkTS has no data class with structural equality. */
function identityKey(value: Identity): string {
  return value.name + '' + value.teacher + '' + value.room + '' +
    value.day.toString() + '' + value.credit.toString() + '' +
    value.startTime + '' + value.endTime;
}

export class JwSimcParser extends JwParser {

  override nameForDiag(): string {
    return 'JwSimcParser';
  }

  private script: JwScriptSource | null = null;
  private marshalCache: number[] | null = null;
  private marshalLoaded: boolean = false;

  private marshal(): number[] | null {
    if (!this.marshalLoaded) {
      this.marshalLoaded = true;
      if (this.script === null) {
        this.script = new JwScriptSource(this.source);
      }
      this.marshalCache = this.script.marshalArguments();
    }
    return this.marshalCache;
  }

  /**
   * The SIMC week bitmap transform.
   *
   * The original helper is repeat(2), not drop(2). A prefix index zero is added
   * for the shared decoder.
   */
  private weeks(bitmap: string): string {
    const values: number[] | null = this.marshal();
    if (values === null) {
      return '';
    }
    const origin: number = values[0];
    const from: number = values[1];
    const to: number = values[2];
    if (bitmap.length === 0 || origin <= 0 || from <= 0 || to < from) {
      return '';
    }
    for (let index = 0; index < bitmap.length; index++) {
      const ch: string = bitmap.charAt(index);
      if (ch !== '0' && ch !== '1') {
        return '';
      }
    }
    const first: number = origin + from - 2;
    const last: number = origin + to - 2;
    if (first < 0 || last >= bitmap.length * 2) {
      return '';
    }
    const repeated: string = bitmap + bitmap;
    let result: string = '0';
    for (let week = 1; week <= to; week++) {
      result += week < from ? '0' : repeated.charAt(origin + week - 2);
    }
    return result;
  }

  override generateCourseList(): JwCourse[] {
    if (this.marshal() === null) {
      return [];
    }
    const creditRows: CreditRow[] = this.creditRows();
    const schedules: Map<string, Identity> = new Map<string, Identity>();
    const scheduleOrder: string[] = [];
    const weekNodes: Map<string, Map<number, number[]>> = new Map<string, Map<number, number[]>>();
    const weekOrder: Map<string, number[]> = new Map<string, number[]>();
    // SIMC declares fourteen raw slots even when unitCount is supplied by an external script.
    const parser: JwSimcClassicParser = new JwSimcClassicParser(this.source, (bitmap: string): string =>
      this.weeks(bitmap));
    const activities: EamsActivity[] = parser.activities();
    for (const activity of activities) {
      const credit: number = JwSimcParser.creditOf(creditRows, activity.name);
      const days: number[] = [];
      for (const pair of activity.indices) {
        if (days.indexOf(pair[0]) < 0) {
          days.push(pair[0]);
        }
      }
      days.sort((left: number, right: number): number => left - right);
      for (const rawDay of days) {
        const nodes: number[] = [];
        for (const pair of activity.indices) {
          if (pair[0] !== rawDay) {
            continue;
          }
          const raw: number = pair[1];
          const mapped: number = raw === 13 ? 10 : (raw < 9 ? raw + 1 : raw + 2);
          if (nodes.indexOf(mapped) < 0) {
            nodes.push(mapped);
          }
        }
        nodes.sort((left: number, right: number): number => left - right);
        const special: Special | null = JwSimcParser.specialOf(nodes);
        const key: Identity = {
          name: activity.name,
          teacher: activity.teacher,
          room: activity.room,
          day: rawDay + 1,
          credit: credit,
          startTime: special === null ? '' : special.startTime,
          endTime: special === null ? '' : special.endTime
        };
        const text: string = identityKey(key);
        if (!schedules.has(text)) {
          schedules.set(text, key);
          scheduleOrder.push(text);
          weekNodes.set(text, new Map<number, number[]>());
          weekOrder.set(text, []);
        }
        const perWeek: Map<number, number[]> = weekNodes.get(text) as Map<number, number[]>;
        const order: number[] = weekOrder.get(text) as number[];
        const booked: number[] = special === null ? nodes : special.nodes;
        for (const week of activity.weeks) {
          let list: number[] | undefined = perWeek.get(week);
          if (list === undefined) {
            list = [];
            perWeek.set(week, list);
            order.push(week);
          }
          for (const node of booked) {
            if (list.indexOf(node) < 0) {
              list.push(node);
            }
          }
        }
      }
    }
    const output: JwCourseRecord[] = [];
    for (const text of scheduleOrder) {
      const key: Identity = schedules.get(text) as Identity;
      const perWeek: Map<number, number[]> = weekNodes.get(text) as Map<number, number[]>;
      const order: number[] = weekOrder.get(text) as number[];
      for (const week of order) {
        const nodes: number[] = (perWeek.get(week) as number[]).slice()
          .sort((left: number, right: number): number => left - right);
        const ranges: NodeRange[] = [];
        for (const node of nodes) {
          const previous: NodeRange | undefined = ranges.length > 0 ? ranges[ranges.length - 1] : undefined;
          if (previous !== undefined && previous.last !== 4 && node === previous.last + 1) {
            ranges[ranges.length - 1] = { first: previous.first, last: node };
          } else {
            ranges.push({ first: node, last: node });
          }
        }
        for (const range of ranges) {
          let startTime: string = '';
          let endTime: string = '';
          if (key.startTime.length > 0 && key.endTime.length > 0) {
            startTime = key.startTime;
            endTime = key.endTime;
          } else if (range.first >= 1 && range.first <= PERIOD_TIMES.length &&
            range.last >= 1 && range.last <= PERIOD_TIMES.length) {
            startTime = PERIOD_TIMES[range.first - 1].start;
            endTime = PERIOD_TIMES[range.last - 1].end;
          }
          output.push(createCourse(
            JwSimcParser.stripCourseCode(key.name),
            key.room,
            key.teacher,
            key.day,
            range.first,
            range.last,
            week,
            week,
            0,
            startTime,
            endTime,
            key.credit,
            ''
          ));
        }
      }
    }
    return output;
  }

  /** The credit rows of the .grid table. */
  private creditRows(): CreditRow[] {
    const result: CreditRow[] = [];
    const doc = parseHtml(this.source);
    const table = selectFirstOf(doc, '.grid > table');
    if (table === null) {
      return result;
    }
    const rows = selectAll(table, 'tr');
    for (let index = 1; index < rows.length; index++) {
      const cells = selectAll(rows[index], 'td');
      if (cells.length < 4) {
        continue;
      }
      const creditText: string = elementText(cells[3]);
      const credit: number = parseFloat(creditText);
      if (isNaN(credit) || !isFinite(credit) || credit < 0) {
        continue;
      }
      const code: string = elementText(cells[0]).trim();
      const name: string = elementText(cells[2]).trim();
      if (name.length === 0) {
        continue;
      }
      const row: CreditRow = {
        name: name + (code.length === 0 ? '' : '(' + code + ')'),
        credit: credit
      };
      result.push(row);
    }
    return result;
  }

  /** The credit of the last matching credit row. */
  private static creditOf(rows: CreditRow[], name: string): number {
    let credit: number = 0;
    for (const row of rows) {
      if (name.startsWith(row.name)) {
        credit = row.credit;
      }
    }
    return credit;
  }

  /** The extended session of a single-node entry, when the raw slot declares one. */
  private static specialOf(nodes: number[]): Special | null {
    if (nodes.length !== 1) {
      return null;
    }
    const node: number = nodes[0];
    if (node === 11) {
      return { nodes: [1, 2, 3, 4, 5], startTime: '07:00', endTime: '13:30' };
    }
    if (node === 12) {
      return { nodes: [6, 7, 8, 9, 10], startTime: '14:00', endTime: '20:30' };
    }
    if (node === 13) {
      return { nodes: [1, 2, 3, 4, 5, 6, 7, 8], startTime: '08:15', endTime: '15:30' };
    }
    if (node === 14) {
      return { nodes: [9, 10], startTime: '16:00', endTime: '22:00' };
    }
    return null;
  }

  /** The trailing course code is removed from the displayed name. */
  private static stripCourseCode(name: string): string {
    return name.replace(/\(([0-9]{4})\)\((.*?)\)/, '');
  }

  override confidence(): number {
    if (this.marshal() !== null && this.source.indexOf('TaskActivity') >= 0) {
      return 100;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    if (this.marshal() !== null) {
      return ['declared-simc', 'table.marshalTable(origin,from,to)'];
    }
    return [];
  }
}

/** The classic EAMS parser with the SIMC week transform. */
class JwSimcClassicParser extends JwClassicEamsParser {
  private readonly transform: (bitmap: string) => string;

  constructor(source: string, transform: (bitmap: string) => string) {
    super(source);
    this.transform = transform;
  }

  protected override transformWeekBitmap(bitmap: string): string {
    return this.transform(bitmap);
  }

  /** The decoded activities; SIMC declares fourteen raw slots. */
  activities(): EamsActivity[] {
    return this.decodedActivitiesWith(14);
  }
}
