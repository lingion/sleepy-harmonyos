import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { createCourse, JwCourseRecord, EXPLICIT_SCHEDULE_RESOURCE_BOUND, htmlToText } from './JwExplicitScheduleBounds';
import { asJsonArray, asJsonObject, jsonContent } from './JwParserSupport';

/**
 * Port of the Android JwChaoxingParser.kt.
 *
 * 超星学习通/ChaoXing「综合教务管理系统」课表 JSON 解析器。
 *
 * 适配学校：吉林工商学院 (jwxt.jlbtc.edu.cn) 及其他超星综合教务部署。
 *
 * 数据来源（WebView 内 fetch 两段）：
 *   1) GET /pkgl/xskb/queryKbForGrdb?sf_request_type=ajax   → 个人课表 rows
 *   2) GET /admin/api/getZclistByXnxq?xnxq=…&sf_request_type=ajax → 节次时间
 *
 * 字段映射（超星 → JwCourse）：
 *   kcmc    课程名（班级表形态带 <a onclick=openKckb(..)>，剥 HTML）→ name
 *   croommc 教室（同上剥 HTML；可空——体育课常无固定教室）       → room
 *   tmc     教师（同上剥 HTML）                                  → teacher
 *   xingqi  星期 1..7（int）；缺位回退 rqxl/100                  → day
 *   xjc     节号（字符串/数字皆容）；缺位回退 rqxl%100            → startNode=endNode
 *   zcstr   周次串 "1,2,3" 逗号形态 / "1-16" 区间形态             → 周次段
 */

/** A week segment: first..last plus the parity marker. */
interface WeekTriple {
  first: number;
  last: number;
  type: number;
}

/** A node interval. */
interface NodeBlock {
  first: number;
  last: number;
}

/** One parsed schedule row. */
interface ChaoxingRow {
  name: string;
  day: number;
  node: number;
  weeks: number[];
  room: string;
  teacher: string;
}

/** The grouping key of a schedule row. */
interface ChaoxingKey {
  name: string;
  day: number;
  teacher: string;
  room: string;
}

/** One week together with the node set booked in that week. */
interface WeekNodes {
  week: number;
  nodes: number[];
}

export class JwChaoxingParser extends JwParser {

  override nameForDiag(): string {
    return 'JwChaoxingParser';
  }

  override generateCourseList(): JwCourse[] {
    const parsed: Object | null = parseJsonLoose(this.source);
    if (parsed === null) {
      return [];
    }
    let rows: Object[] | null = null;
    const direct: Object[] | null = asJsonArray(parsed);
    if (direct !== null) {
      rows = direct;
    } else {
      const root: Record<string, Object> | null = asJsonObject(parsed);
      if (root === null) {
        return [];
      }
      rows = asJsonArray(root['rows']);
    }
    if (rows === null) {
      return [];
    }

    const parsedRows: ChaoxingRow[] = [];
    for (const element of rows) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      const name: string = JwChaoxingParser.stripHtml(JwChaoxingParser.str(item, 'kcmc'));
      if (name.length === 0) {
        continue;
      }

      // 星期: xingqi 优先, 缺位回退 rqxl 前缀 (rqxl = 星期*100 + 节号)
      const explicitDay: Object | null = JwChaoxingParser.field(item, ['xingqi']);
      let day: number | null = null;
      if (explicitDay !== null) {
        day = JwChaoxingParser.integer(explicitDay);
      } else {
        const rqxl: number | null = JwChaoxingParser.integer(
          JwChaoxingParser.field(item, ['rqxl']));
        if (rqxl !== null) {
          day = Math.floor(rqxl / 100);
        }
      }
      if (day === null || day < 1 || day > 7) {
        continue;
      }

      // Each djc is one period. Only absent fields permit fallback.
      const explicitNode: Object | null = JwChaoxingParser.field(item, ['xjc', 'djc']);
      let node: number | null = null;
      if (explicitNode !== null) {
        node = JwChaoxingParser.integer(explicitNode);
      } else {
        const rqxl: number | null = JwChaoxingParser.integer(
          JwChaoxingParser.field(item, ['rqxl']));
        if (rqxl !== null) {
          node = rqxl > 99 ? rqxl % 100 : rqxl;
        }
      }
      if (node === null || node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }

      const weeks: number[] = JwChaoxingParser.expandWeeks(
        JwChaoxingParser.field(item, ['zcstr', 'zc']));
      if (weeks.length === 0) {
        continue;
      }

      const campus: string = JwChaoxingParser.field(item, ['xjc']) === null &&
        JwChaoxingParser.field(item, ['djc']) !== null
        ? JwChaoxingParser.stripHtml(JwChaoxingParser.str(item, 'xqmc')) : '';
      const roomText: string = JwChaoxingParser.stripHtml(JwChaoxingParser.str(item, 'croommc'));
      const room: string = roomText + (campus.length > 0 ? '（' + campus + '）' : '');

      const row: ChaoxingRow = {
        name: name,
        day: day,
        node: node,
        weeks: weeks,
        room: room,
        teacher: JwChaoxingParser.stripHtml(JwChaoxingParser.str(item, 'tmc'))
      };
      parsedRows.push(row);
    }

    // Keep each week's node set attached to the teacher and room supplied by that row.
    // Taking independent unions of weeks and nodes would create a Cartesian product.
    const result: JwCourseRecord[] = [];
    const keys: ChaoxingKey[] = [];
    const groups: ChaoxingRow[][] = [];
    for (const row of parsedRows) {
      const key: ChaoxingKey = {
        name: row.name, day: row.day, teacher: row.teacher, room: row.room
      };
      let index: number = -1;
      for (let probe = 0; probe < keys.length; probe++) {
        const seen: ChaoxingKey = keys[probe];
        if (seen.name === key.name && seen.day === key.day && seen.teacher === key.teacher &&
          seen.room === key.room) {
          index = probe;
          break;
        }
      }
      if (index < 0) {
        keys.push(key);
        groups.push([row]);
      } else {
        groups[index].push(row);
      }
    }

    for (let groupIndex = 0; groupIndex < groups.length; groupIndex++) {
      const group: ChaoxingRow[] = groups[groupIndex];
      const key: ChaoxingKey = keys[groupIndex];
      const weekNodes: WeekNodes[] = [];
      for (const row of group) {
        for (const week of row.weeks) {
          let index: number = -1;
          for (let probe = 0; probe < weekNodes.length; probe++) {
            if (weekNodes[probe].week === week) {
              index = probe;
              break;
            }
          }
          if (index < 0) {
            const entry: WeekNodes = { week: week, nodes: [row.node] };
            weekNodes.push(entry);
            continue;
          }
          if (weekNodes[index].nodes.indexOf(row.node) < 0) {
            weekNodes[index].nodes.push(row.node);
          }
        }
      }
      // group by identical node set
      const setKeys: string[] = [];
      const setNodes: number[][] = [];
      const setWeeks: number[][] = [];
      for (const entry of weekNodes) {
        const sortedNodes: number[] = entry.nodes.slice()
          .sort((left: number, right: number): number => left - right);
        const setKey: string = sortedNodes.join(',');
        let position: number = setKeys.indexOf(setKey);
        if (position < 0) {
          setKeys.push(setKey);
          setNodes.push(sortedNodes);
          setWeeks.push([entry.week]);
        } else {
          setWeeks[position].push(entry.week);
        }
      }
      for (let index = 0; index < setKeys.length; index++) {
        const nodes: number[] = setNodes[index];
        const weekList: number[] = setWeeks[index].slice()
          .sort((left: number, right: number): number => left - right);
        const blocks: NodeBlock[] = [];
        for (const node of nodes) {
          const previous: NodeBlock | undefined = blocks.length > 0
            ? blocks[blocks.length - 1] : undefined;
          if (previous !== undefined && node === previous.last + 1) {
            blocks[blocks.length - 1] = { first: previous.first, last: node };
          } else {
            blocks.push({ first: node, last: node });
          }
        }
        for (const block of blocks) {
          for (const run of JwChaoxingParser.weekRuns(weekList)) {
            result.push(createCourse(key.name, key.room, key.teacher, key.day,
              block.first, block.last, run.first, run.last, run.type));
          }
        }
      }
    }

    result.sort((left: JwCourseRecord, right: JwCourseRecord): number => {
      if (left.day !== right.day) {
        return left.day - right.day;
      }
      if (left.startNode !== right.startNode) {
        return left.startNode - right.startNode;
      }
      return left.name < right.name ? -1 : (left.name > right.name ? 1 : 0);
    });
    return result;
  }

  /** 剥离 <a href=.. onclick=..>名字</a> 等标签，留纯文本（班级表接口形态） */
  private static stripHtml(value: string): string {
    return htmlToText(value).trim();
  }

  /** Invalid explicit coordinates must not become a partially invented schedule. */
  private static expandWeeks(value: Object | null): number[] {
    if (value === null) {
      return [];
    }
    const array: Object[] | null = asJsonArray(value);
    if (array !== null) {
      const weeks: number[] = [];
      for (const element of array) {
        const content: string | null = jsonContent(element);
        if (content === null) {
          return [];
        }
        const parsed: number = parseInt(content.trim(), 10);
        if (isNaN(parsed)) {
          return [];
        }
        if (parsed < 1 || parsed > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
          return [];
        }
        if (weeks.indexOf(parsed) < 0) {
          weeks.push(parsed);
        }
      }
      weeks.sort((left: number, right: number): number => left - right);
      return weeks;
    }
    const content: string | null = jsonContent(value);
    if (content === null) {
      return [];
    }
    const trimmed: string = content.trim();
    const zcstr: string = trimmed.endsWith('周')
      ? trimmed.substring(0, trimmed.length - 1).trim() : trimmed;
    if (zcstr.length === 0) {
      return [];
    }
    const weeks: number[] = [];
    for (const part of zcstr.split(/[,，]/)) {
      const match: RegExpExecArray | null =
        /^([0-9]+)(?:\s*[-～~]\s*([0-9]+)(?:\s*\(([单双])\))?)?$/.exec(part.trim());
      if (match === null) {
        return [];
      }
      const first: number = parseInt(match[1], 10);
      if (isNaN(first)) {
        return [];
      }
      const lastText: string = match[2].length > 0 ? match[2] : match[1];
      const last: number = parseInt(lastText, 10);
      if (isNaN(last)) {
        return [];
      }
      if (first <= 0 || last < first || last > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        return [];
      }
      let parity: number | null = null;
      if (match[3] === '单') {
        parity = 1;
      } else if (match[3] === '双') {
        parity = 0;
      }
      for (let week = first; week <= last; week++) {
        if (parity === null || week % 2 === parity) {
          if (weeks.indexOf(week) < 0) {
            weeks.push(week);
          }
        }
      }
    }
    return weeks;
  }

  /** 周次列表 → 连续段, 口径与 [JwWiseduParser.weekRuns] 一致. */
  private static weekRuns(weeks: number[]): WeekTriple[] {
    if (weeks.length === 0) {
      return [];
    }
    const runs: NodeBlock[] = [];
    let start: number = weeks[0];
    let prev: number = weeks[0];
    for (let index = 1; index < weeks.length; index++) {
      const w: number = weeks[index];
      if (w === prev + 1) {
        prev = w;
      } else {
        runs.push({ first: start, last: prev });
        start = w;
        prev = w;
      }
    }
    runs.push({ first: start, last: prev });
    if (runs.length === 1) {
      const single: WeekTriple = { first: runs[0].first, last: runs[0].last, type: 0 };
      return [single];
    }
    if (weeks.length >= 2) {
      let allStepTwo: boolean = true;
      for (let index = 1; index < weeks.length; index++) {
        if (weeks[index] - weeks[index - 1] !== 2) {
          allStepTwo = false;
          break;
        }
      }
      if (allStepTwo) {
        const type: number = weeks[0] % 2 === 1 ? 1 : 2;
        const single: WeekTriple = { first: weeks[0], last: weeks[weeks.length - 1], type: type };
        return [single];
      }
    }
    const result: WeekTriple[] = [];
    for (const run of runs) {
      result.push({ first: run.first, last: run.last, type: 0 });
    }
    return result;
  }

  /** The first present, non-blank field among the given keys. */
  private static field(item: Record<string, Object>, keys: string[]): Object | null {
    for (const key of keys) {
      const value: Object = item[key];
      if (value === undefined || value === null) {
        continue;
      }
      const content: string | null = jsonContent(value);
      if (content !== null && content.trim().length === 0) {
        continue;
      }
      return value;
    }
    return null;
  }

  private static integer(value: Object | null): number | null {
    if (value === null) {
      return null;
    }
    const content: string | null = jsonContent(value);
    if (content === null) {
      return null;
    }
    const parsed: number = parseInt(content.trim(), 10);
    return isNaN(parsed) ? null : parsed;
  }

  private static str(item: Record<string, Object>, key: string): string {
    const content: string | null = jsonContent(item[key]);
    return content === null ? '' : content.trim();
  }
}

/** kotlinx.serialization's lenient JSON read; returns null on a malformed payload. */
function parseJsonLoose(source: string): Object | null {
  try {
    return JSON.parse(source) as Object;
  } catch (error) {
    console.error('JwChaoxingParser: JSON parse failed', error);
    return null;
  }
}
