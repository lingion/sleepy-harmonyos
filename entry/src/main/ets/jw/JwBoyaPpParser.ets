import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { asJsonArray, asJsonObject, jsonContent, parseJsonOrNull } from './JwParserSupport';

/**
 * 博雅研究生平台 (超星 chaoxingbook 旗下"博雅研究生", /pp/ 前端) 课表 JSON 解析器。
 *
 * 适配学校：燕山大学研究生 (yjsxt.ysu.edu.cn/pp, fid=41571, 2026-09-06
 * 采集包 + 逐周接口实采 390 行双实锤)。平台为多校 SaaS
 * (代码内含 YANSHANDAXUE / DALIANJIAOTONG 等校 fid 常量), 后续同产品
 * 学校可直接复用本 type。
 *
 * 数据来源 (WebView 内 fetch 三段, token 头 + 同源 Cookie):
 *   1) GET /api/microForm/term                     → 学期列表
 *   2) GET /api/schedule/class/setting/current?yearTerm=… → lessonConfig 节次时间
 *   3) GET /api/schedule/table/byStudent?whichWeek=N&yearTerm=…
 *      → 逐周排课行 (每行自带 whichWeek int; 19 周 390 行)
 *
 * 输入 JSON 形态 (fetch JS 组装; 兼容裸 byStudent 数组与 {code,data} 信封):
 *   {"term":"2026-2027-1","rows":[{…}]}   ← fetch JS 组装形态
 *   [ {…}, … ]                            ← byStudent data 裸数组
 *   {"code":200,"data":[{…}]}             ← byStudent 完整信封
 *
 * 行字段映射 (博雅 → JwCourse):
 *   courseName        课程名                                → name
 *   courseTeacher[].name 教师 (多人按姓名排序后"、"连接)     → teacher
 *   classroomName     教室 (空则回退 classroomCode)          → room
 *   week              星期 1..7 (int)                        → day
 *   lessonNumber      起始节 (int; 每行单节粒度)             → startNode=endNode
 *   whichWeek         周次 (int; 容忍字符串, 回退 originWhichWeek) → 周次集合
 *
 * 合并规则：同 (课名, 星期, 教室, 教师集合) 分组; 组内各节号的周次集合
 * 完全相等且节号连续 → 合并为 startNode..endNode 单条。
 * suspension(停课) / deleted 行剔除 — 停课课不该进个人课表。
 *
 * 源文件: app/src/main/java/com/lingion/sleepy/data/jw/JwBoyaPpParser.kt
 */

/** 一段周次（对应 Android 的 Triple<Int,Int,Int>）。 */
export interface BoyaWeekRun {
  first: number;
  last: number;
  type: number;
}

/** 分组前的一行原始排课记录（对应 Android 的局部 data class Prim）。 */
interface BoyaPrim {
  name: string;
  day: number;
  node: number;
  week: number;
  room: string;
  teacher: string;
}

/**
 * 一个分组（对应 Android 里 LinkedHashMap 的 Triple<String,Int,Pair<String,String>> 键）。
 * ArkTS 没有内建 Pair/Triple，键的各字段直接存在值对象里，不需要再拆回字符串。
 */
interface BoyaGroup {
  name: string;
  day: number;
  room: string;
  teacher: string;
  nodeWeeks: Map<number, number[]>;
}

export class JwBoyaPpParser extends JwParser {

  constructor(source: string) {
    super(source);
  }

  /** 静态锚点快查 (confidence 不做完整解析, 避免 Registry 兜底时 N+1) */
  override confidence(): number {
    return this.source.indexOf('"rows"') >= 0 && this.source.indexOf('"courseName"') >= 0 ? 90 : 0;
  }

  override matchedFeatures(): string[] {
    const hits: string[] = [];
    if (this.source.indexOf('"rows"') >= 0) {
      hits.push('boya_pp:rows');
    }
    if (this.source.indexOf('"courseName"') >= 0) {
      hits.push('boya_pp:courseName');
    }
    if (this.source.indexOf('"whichWeek"') >= 0) {
      hits.push('boya_pp:whichWeek');
    }
    if (this.source.indexOf('"lessonNumber"') >= 0) {
      hits.push('boya_pp:lessonNumber');
    }
    return hits;
  }

  override generateCourseList(): JwCourse[] {
    const rows: Object[] | null = this.extractRows();
    if (rows === null) {
      return [];
    }
    const prims: BoyaPrim[] = [];
    for (const element of rows) {
      const o: Record<string, Object> | null = asJsonObject(element);
      if (o === null) {
        continue;
      }
      // 停课/已删除行剔除
      if (boyaRawText(o, 'suspension') === 'true') {
        continue;
      }
      if (boyaRawText(o, 'deleted') === 'true') {
        continue;
      }
      const name: string = boyaStr(o, 'courseName');
      if (name.trim().length === 0) {
        continue;
      }
      const day: number | null = boyaIntOf(o, ['week']);
      if (day === null) {
        continue;
      }
      if (day < 1 || day > 7) {
        continue;
      }
      const node: number | null = boyaIntOf(o, ['lessonNumber']);
      if (node === null) {
        continue;
      }
      if (node < 1) {
        continue;
      }
      const week: number | null = boyaIntOf(o, ['whichWeek', 'originWhichWeek']);
      if (week === null) {
        continue;
      }
      const classroomName: string = boyaStr(o, 'classroomName').trim();
      const classroomCode: string = boyaStr(o, 'classroomCode').trim();
      const room: string = classroomName.length > 0 ? classroomName : classroomCode;
      const teacher: string = boyaTeacher(o);
      const prim: BoyaPrim = {
        name: name,
        day: day,
        node: node,
        week: week,
        room: room,
        teacher: teacher
      };
      prims.push(prim);
    }
    if (prims.length === 0) {
      return [];
    }

    // 分组: (课名, 星期, 教室, 教师) → 节号 → 周次集合
    const grouped: Map<string, BoyaGroup> = new Map<string, BoyaGroup>();
    const groupOrder: string[] = [];
    for (const p of prims) {
      const key: string = boyaGroupKey(p.name, p.day, p.room, p.teacher);
      let group: BoyaGroup | undefined = grouped.get(key);
      if (group === undefined) {
        group = {
          name: p.name,
          day: p.day,
          room: p.room,
          teacher: p.teacher,
          nodeWeeks: new Map<number, number[]>()
        };
        grouped.set(key, group);
        groupOrder.push(key);
      }
      const weeks: number[] | undefined = group.nodeWeeks.get(p.node);
      if (weeks === undefined) {
        group.nodeWeeks.set(p.node, [p.week]);
      } else if (weeks.indexOf(p.week) < 0) {
        weeks.push(p.week);
      }
    }

    // 组内合并: 节号连续且周次集合相等 → 一条课块; 周次段展开
    const result: JwCourse[] = [];
    for (const key of groupOrder) {
      const group: BoyaGroup | undefined = grouped.get(key);
      if (group === undefined) {
        continue;
      }
      const nodeWeeks: Map<number, number[]> = group.nodeWeeks;
      const nodes: number[] = Array.from(nodeWeeks.keys());
      nodes.sort((left: number, right: number): number => left - right);
      let i: number = 0;
      while (i < nodes.length) {
        let j: number = i;
        while (j + 1 < nodes.length &&
          nodes[j + 1] === nodes[j] + 1 &&
          boyaSameWeeks(nodeWeeks.get(nodes[j + 1]), nodeWeeks.get(nodes[j]))) {
          j++;
        }
        const startNode: number = nodes[i];
        const endNode: number = nodes[j];
        const weeks: number[] = nodeWeeks.get(nodes[i]) ?? [];
        weeks.sort((left: number, right: number): number => left - right);
        for (const run of boyaWeekRuns(weeks)) {
          result.push(createJwCourse(group.name, group.day, startNode, endNode, run.first,
            run.last, run.type, group.room, group.teacher));
        }
        i = j + 1;
      }
    }
    return result;
  }

  override nameForDiag(): string {
    return 'JwBoyaPpParser';
  }

  /** 从 source 提取排课行数组: {rows:[…]} / [ … ] / {code,data:[…]} 三形态 */
  private extractRows(): Object[] | null {
    const root: Object | null = parseJsonOrNull(this.source);
    if (root === null) {
      return null;
    }
    const asArray: Object[] | null = asJsonArray(root);
    if (asArray !== null) {
      return asArray;
    }
    const asObject: Record<string, Object> | null = asJsonObject(root);
    if (asObject === null) {
      return null;
    }
    const rows: Object[] | null = asJsonArray(asObject['rows'] as Object);
    if (rows !== null) {
      return rows;
    }
    const data: Object[] | null = asJsonArray(asObject['data'] as Object);
    if (data !== null) {
      return data;
    }
    const dataObject: Record<string, Object> | null = asJsonObject(asObject['data'] as Object);
    if (dataObject !== null) {
      const nested: Object[] | null = asJsonArray(dataObject['rows'] as Object);
      return nested;
    }
    return null;
  }
}

// ─── 私有辅助 ────────────────────────────────────────────────────────────

/**
 * 分组键（对应 Android 的 Triple(name, day, room to teacher)）。
 * ArkTS 没有内建 Pair/Triple，用不可见分隔符拼键；键只用于查表，从不反解，
 * 各字段另存在 BoyaGroup 里，所以分隔符出现在字段中也不会串组。
 */
function boyaGroupKey(name: string, day: number, room: string, teacher: string): string {
  const sep: string = '';
  return name + sep + day.toString() + sep + room + sep + teacher;
}

/** 取字符串字段并 trim（缺键/非原始类型返回空串）。 */
function boyaStr(obj: Record<string, Object>, key: string): string {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  const content: string | null = jsonContent(value);
  return content !== null ? content.trim() : '';
}

/** 原始字符串内容，不 trim（Android 的 contentOrNull 原样比较）。 */
function boyaRawText(obj: Record<string, Object>, key: string): string {
  const value: Object | undefined = obj[key];
  if (value === undefined || value === null) {
    return '';
  }
  const content: string | null = jsonContent(value);
  return content !== null ? content : '';
}

/** 取 int: 原始数字 / 数字字符串 / [n,…] 数组首元素 皆容 */
function boyaIntOf(obj: Record<string, Object>, keys: string[]): number | null {
  for (const key of keys) {
    const element: Object | undefined = obj[key];
    if (element === undefined || element === null) {
      continue;
    }
    const asArray: Object[] | null = asJsonArray(element);
    if (asArray !== null) {
      if (asArray.length === 0) {
        continue;
      }
      const first: number | null = boyaPrimitiveInt(asArray[0]);
      if (first !== null) {
        return first;
      }
      continue;
    }
    const value: number | null = boyaPrimitiveInt(element);
    if (value !== null) {
      return value;
    }
  }
  return null;
}

/** JSON 原始值转 int（数字或数字字符串）。 */
function boyaPrimitiveInt(value: Object): number | null {
  if (typeof value === 'number') {
    const n: number = value as number;
    return isFinite(n) ? Math.trunc(n) : null;
  }
  const content: string | null = jsonContent(value);
  if (content === null) {
    return null;
  }
  const trimmed: string = content.trim();
  if (!/^[+-]?[0-9]+$/.test(trimmed)) {
    return null;
  }
  const parsed: number = parseInt(trimmed, 10);
  return isNaN(parsed) ? null : parsed;
}

/** 教师字段: courseTeacher[].name 去重排序后用"、"连接。 */
function boyaTeacher(obj: Record<string, Object>): string {
  const value: Object | undefined = obj['courseTeacher'];
  if (value === undefined || value === null) {
    return '';
  }
  const list: Object[] | null = asJsonArray(value);
  if (list === null) {
    return '';
  }
  const names: string[] = [];
  for (const item of list) {
    const entry: Record<string, Object> | null = asJsonObject(item);
    if (entry === null) {
      continue;
    }
    const raw: Object | undefined = entry['name'];
    if (raw === undefined || raw === null) {
      continue;
    }
    const content: string | null = jsonContent(raw);
    if (content === null) {
      continue;
    }
    const name: string = content.trim();
    if (name.length > 0 && names.indexOf(name) < 0) {
      names.push(name);
    }
  }
  names.sort((left: string, right: string): number => left < right ? -1 : (left > right ? 1 : 0));
  return names.join('、');
}

/** 两个周次集合是否相等（顺序无关）。 */
function boyaSameWeeks(left: number[] | undefined, right: number[] | undefined): boolean {
  if (left === undefined || right === undefined) {
    return left === right;
  }
  if (left.length !== right.length) {
    return false;
  }
  const sortedLeft: number[] = left.slice().sort((a: number, b: number): number => a - b);
  const sortedRight: number[] = right.slice().sort((a: number, b: number): number => a - b);
  for (let index = 0; index < sortedLeft.length; index++) {
    if (sortedLeft[index] !== sortedRight[index]) {
      return false;
    }
  }
  return true;
}

/** 周次列表 → 连续段 [(startWeek, endWeek, type)]，口径与 JwChaoxingParser 一致。 */
function boyaWeekRuns(weeks: number[]): BoyaWeekRun[] {
  if (weeks.length === 0) {
    return [];
  }
  const runs: BoyaWeekRun[] = [];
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
    const single: BoyaWeekRun[] = [{ first: runs[0].first, last: runs[0].last, type: 0 }];
    return single;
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
      const single: BoyaWeekRun[] = [{
        first: weeks[0], last: weeks[weeks.length - 1], type: type
      }];
      return single;
    }
  }
  return runs;
}
