import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import {
  createCourse, JwCourseRecord, selectAll, selectFirstOf, elementText, elementChildren, attr,
  schoolWeekRanges, schoolNodeRanges, ownText, closestOf, EXPLICIT_SCHEDULE_RESOURCE_BOUND
} from './JwExplicitScheduleBounds';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { asJsonObject, jsonOptInt } from './JwParserSupport';

/**
 * Port of the Android JwWhutParser.kt.
 *
 * 武汉理工大学 (WHUT) — 金智 wisedu jwapp 变体解析器 (2026-09-05 调研落地)。
 *
 * WHUT 与 HEU 同属金智 jwapp 家族, 行字段 (KCM/SKJS/JASMC/SKXQ/KSJC/JSJC/SKZC)
 * 一一对应, 解析内核完全复用 [JwWiseduParser] (SKZC bitmap → weekRuns 单双周
 * 压缩)。两处 WHUT 特有差异:
 *
 * 1. **取数微应用不同**: 学生课表主通道是 wdkbby 微应用 (`cxxszhxqkb.do`,
 *    响应 `datas.cxxszhxqkb.rows[]`, 2026-09-05 用户采集包实锤 — 学生
 *    "我的课表"页面走它; 旧认知 kcbcxby/cxxskcb.do 实为教室课表(教师端),
 *    学生账号常 403/空, 降级为兜底通道)。moduleNames 按优先级认三条路径,
 *    HEU 数据喂进来也照常解析 (兼容回归测试钉死)。
 * 2. **节次 DM ≠ 物理节次**: WHUT 大节 DM 序列 1..16 中 6/7/13 缺位
 *    (中课/晚课大节), DM 8→物理6, 9→7, 14→11 …。不映射则下午/晚上课全部
 *    错位。表外 DM (教务改版新增) 原值直通, 禁丢行。取数 JS 透传
 *    jcjcx.do 动态映射和原始 DM，由本解析器唯一转换，此表兜底。
 *
 * 上游协议形态参考: XingHeYuZhuan/shiguang_warehouse (MIT) resources/WHUT/whut_01.js
 * 与 TokenTeam/iwut (AGPL-3.0, 仅引协议形态不抄码)。代码自写, 节次映射表
 * 为事实性数据。
 *
 * 取数 JS (登录态 WebView fetch): 见 JwWebViewLoginScreen WHUT_FETCH_JS。
 *
 * The HarmonyOS JwWiseduParser has no moduleNames / mapSection hooks, so the
 * wisedu rows are read here directly, with the same field mapping.
 */

/** The rows module names, in priority order. */
const MODULE_NAMES: string[] = ['cxxszhxqkb', 'cxxskcb', 'xskcb'];
/** The legacy table of the xqkb page. */
const LEGACY_SELECTOR: string = '#xqkb .table-class-even';
/** The time cell of the legacy table. */
const RE_LEGACY_TIME: RegExp = /(.+)\(([^()]*)节\)/;

/** The WHUT section DM to physical section map. */
const SECTION_DM_TO_NODE: Map<number, number> = new Map<number, number>([
  [1, 1], [2, 2], [3, 3], [4, 4], [5, 5],
  [8, 6], [9, 7], [10, 8], [11, 9], [12, 10],
  [14, 11], [15, 12], [16, 13]
]);

export class JwWhutParser extends JwParser {

  override nameForDiag(): string {
    return 'JwWhutParser';
  }

  /** The legacy table of the xqkb page, when present. */
  private legacyTable(): SimpleHtmlElement | null {
    return selectFirstOf(parseHtml(this.source), LEGACY_SELECTOR);
  }

  /** The dynamic section map captured by the fetch script. */
  private dynamicSections(): Map<number, number> {
    const result: Map<number, number> = new Map<number, number>();
    let root: Record<string, Object> | null = null;
    try {
      root = asJsonObject(JSON.parse(this.source) as Object);
    } catch (error) {
      return result;
    }
    if (root === null) {
      return result;
    }
    const values: Record<string, Object> | null = asJsonObject(root['sleepyWhutSectionMap']);
    if (values === null) {
      return result;
    }
    for (const key of Object.keys(values)) {
      const dm: number = parseInt(key, 10);
      if (isNaN(dm) || dm <= 0) {
        continue;
      }
      const node: number = jsonOptInt(values, key, 0);
      if (node < 1 || node > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      result.set(dm, node);
    }
    return result;
  }

  override generateCourseList(): JwCourse[] {
    const table: SimpleHtmlElement | null = this.legacyTable();
    if (table !== null) {
      return this.legacyCourses(table);
    }
    return this.jsonCourses();
  }

  /** The legacy xqkb table: the physical periods are already in the HTML. */
  private legacyCourses(table: SimpleHtmlElement): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    for (const row of selectAll(table, 'tr')) {
      if (closestOf(row, 'table') !== table) {
        continue;
      }
      const all: SimpleHtmlElement[] = elementChildren(row).filter(
        (child: SimpleHtmlElement): boolean => child.tag === 'td');
      const cells: SimpleHtmlElement[] = [];
      let dropping: boolean = true;
      for (const cell of all) {
        if (dropping && attr(cell, 'style').length === 0) {
          continue;
        }
        dropping = false;
        cells.push(cell);
      }
      for (let index = 0; index < cells.length; index++) {
        const day: number = index + 1;
        if (day < 1 || day > 7) {
          continue;
        }
        for (const item of selectAll(cells[index], 'a')) {
          const name: string = ownText(item).trim();
          const children: SimpleHtmlElement[] = elementChildren(item);
          if (name.length === 0 || children.length < 2) {
            continue;
          }
          const time: string = elementText(children[1]).trim()
            .replace(/（/g, '(').replace(/）/g, ')');
          const match: RegExpExecArray | null = RE_LEGACY_TIME.exec(time);
          if (match === null) {
            continue;
          }
          const weeks = schoolWeekRanges(match[1]);
          const nodes = schoolNodeRanges(match[2]);
          for (const node of nodes) {
            for (const week of weeks) {
              result.push(createCourse(name, '', elementText(children[0]).trim()
                .replace(/^@/, ''), day,
                node.start, node.end, week.first, week.last, week.parity));
            }
          }
        }
      }
    }
    return JwWhutParser.distinct(result);
  }

  /** The wisedu rows of the student timetable micro application. */
  private jsonCourses(): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    let root: Record<string, Object> | null = null;
    try {
      root = asJsonObject(JSON.parse(this.source) as Object);
    } catch (error) {
      return result;
    }
    if (root === null) {
      return result;
    }
    const datas: Record<string, Object> | null = asJsonObject(root['datas']);
    if (datas === null) {
      return result;
    }
    let rows: Object[] | null = null;
    for (const module of MODULE_NAMES) {
      const container: Record<string, Object> | null = asJsonObject(datas[module]);
      if (container === null) {
        continue;
      }
      const candidate: Object[] | null = asJsonArrayValue(container['rows']);
      if (candidate !== null) {
        rows = candidate;
        break;
      }
    }
    if (rows === null) {
      return result;
    }
    const dynamic: Map<number, number> = this.dynamicSections();
    for (const element of rows) {
      const item: Record<string, Object> | null = asJsonObject(element);
      if (item === null) {
        continue;
      }
      const name: string = JwWhutParser.str(item, 'KCM');
      if (name.length === 0) {
        continue;
      }
      const teacher: string = JwWhutParser.str(item, 'SKJS');
      const room: string = JwWhutParser.str(item, 'JASMC');
      const dayValue: number | null = JwWhutParser.int(item, 'SKXQ');
      if (dayValue === null) {
        continue;
      }
      const day: number = dayValue;
      const startDmValue: number | null = JwWhutParser.int(item, 'KSJC');
      if (startDmValue === null) {
        continue;
      }
      const startDm: number = startDmValue;
      const startNode: number = JwWhutParser.mapSection(startDm, dynamic);
      let endNode: number = startNode;
      if (item['JSJC'] !== undefined && item['JSJC'] !== null) {
        const endDmValue: number | null = JwWhutParser.int(item, 'JSJC');
        if (endDmValue === null) {
          continue;
        }
        const endDm: number = endDmValue;
        endNode = JwWhutParser.mapSection(endDm, dynamic);
      }
      if (day < 1 || day > 7 || startNode < 1 || startNode > EXPLICIT_SCHEDULE_RESOURCE_BOUND ||
        endNode < startNode || endNode > EXPLICIT_SCHEDULE_RESOURCE_BOUND) {
        continue;
      }
      const skzc: string = JwWhutParser.str(item, 'SKZC');
      for (const run of JwWhutParser.weekRuns(skzc)) {
        result.push(createCourse(name, room, teacher, day, startNode, endNode,
          run.first, run.last, run.type));
      }
    }
    return result;
  }

  /** The dynamic section map wins; the static table is the fallback. */
  static mapSection(dm: number, dynamic: Map<number, number>): number {
    if (dynamic.has(dm)) {
      return dynamic.get(dm) as number;
    }
    if (SECTION_DM_TO_NODE.has(dm)) {
      return SECTION_DM_TO_NODE.get(dm) as number;
    }
    return dm;
  }

  /** The SKZC bitmap to the continuous week segments. */
  static weekRuns(skzc: string): WhutWeekRun[] {
    const weeks: number[] = [];
    for (let i = 0; i < skzc.length; i++) {
      if (skzc.charAt(i) === '1') {
        weeks.push(i + 1);
      }
    }
    if (weeks.length === 0) {
      return [];
    }
    const runs: WhutWeekRun[] = [];
    let start: number = weeks[0];
    let prev: number = weeks[0];
    for (let index = 1; index < weeks.length; index++) {
      const w: number = weeks[index];
      if (w === prev + 1) {
        prev = w;
      } else {
        runs.push({ first: start, last: prev, type: 0 });
        start = w;
        prev = w;
      }
    }
    runs.push({ first: start, last: prev, type: 0 });
    if (runs.length === 1) {
      return [runs[0]];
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
        return [{ first: weeks[0], last: weeks[weeks.length - 1], type: weeks[0] % 2 === 1 ? 1 : 2 }];
      }
    }
    return runs;
  }

  private static str(item: Record<string, Object>, key: string): string {
    const value: Object = item[key];
    if (value === undefined || value === null) {
      return '';
    }
    if (typeof value === 'string') {
      return (value as string).trim();
    }
    if (typeof value === 'number') {
      return String(value);
    }
    return '';
  }

  private static int(item: Record<string, Object>, key: string): number | null {
    const text: string = JwWhutParser.str(item, key);
    if (text.length === 0) {
      return null;
    }
    const parsed: number = parseInt(text, 10);
    return isNaN(parsed) ? null : parsed;
  }

  /** The distinct courses, keeping the first occurrence of each. */
  private static distinct(courses: JwCourseRecord[]): JwCourseRecord[] {
    const result: JwCourseRecord[] = [];
    const keys: string[] = [];
    for (const course of courses) {
      const key: string = course.name + '' + course.room + '' + course.teacher + '' +
        course.day.toString() + '' + course.startNode.toString() + '' + course.endNode.toString() +
        '' + course.startWeek.toString() + '' + course.endWeek.toString() + '' + course.type.toString();
      if (keys.indexOf(key) >= 0) {
        continue;
      }
      keys.push(key);
      result.push(course);
    }
    return result;
  }

  override confidence(): number {
    if (this.legacyTable() !== null) {
      return 100;
    }
    // 2026-09 采集包实锤: 学生课表主通道 wdkbby/cxxszhxqkb.do
    if (this.source.indexOf('cxxszhxqkb') >= 0) {
      return 96;
    }
    if (this.source.indexOf('cxxskcb.do') >= 0) {
      return 95;
    }
    // 微应用名 cxxskcb (JSON key 与 URL 段都含), 兼容 pretty-print 响应
    if (this.source.indexOf('cxxskcb') >= 0) {
      return 90;
    }
    // cxxskcb 与 xskcb 锚点可能同现 (取数 JS 带两条路径痕迹), WHUT 规则优先
    if (this.source.indexOf('xskcb.do') >= 0) {
      return 90;
    }
    if (this.source.indexOf('datas.xskcb') >= 0) {
      return 80;
    }
    if (this.source.indexOf('/jwapp/sys/wdkb/') >= 0) {
      return 100;
    }
    return 0;
  }

  override matchedFeatures(): string[] {
    const result: string[] = [];
    if (this.legacyTable() !== null) {
      result.push('xqkb/table-class-even');
    }
    if (this.source.indexOf('cxxszhxqkb') >= 0) {
      result.push('wdkbby/cxxszhxqkb.do');
    }
    if (this.source.indexOf('cxxskcb.do') >= 0) {
      result.push('kcbcxby/cxxskcb.do');
    }
    if (this.source.indexOf('cxxskcb') >= 0) {
      result.push('datas.cxxskcb.rows');
    }
    return result;
  }
}

/** A week segment: first..last plus the parity marker. */
interface WhutWeekRun {
  first: number;
  last: number;
  type: number;
}

/** The rows array of a wisedu module container. */
function asJsonArrayValue(value: Object): Object[] | null {
  if (!Array.isArray(value)) {
    return null;
  }
  const result: Object[] = [];
  for (const element of value as Object[]) {
    result.push(element);
  }
  return result;
}
