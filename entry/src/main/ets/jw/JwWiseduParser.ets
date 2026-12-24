import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';

/**
 * 金智 Wisedu jwapp 教务平台课表 JSON 解析器。
 *
 * 适配学校：哈尔滨工程大学 (jwgl.hrbeu.edu.cn) 及其他金智微应用平台。
 * 与其它 JwParser 子类不同：source 不是 HTML，而是课表 API 的 JSON 响应
 * （在 WebView 内通过 fetch 拿到，见 JwWebViewLoginScreen 的 wisedu 分支）。
 *
 * 数据来源：POST /jwapp/sys/wdkb/modules/xskcb/xskcb.do  (body: XNXQDM=学年学期)
 * 返回结构：{"code":"0","datas":{"xskcb":{"rows":[{...}]}}}
 *
 * 字段映射（教务 → JwCourse）：
 *   KCM   课程名      → name
 *   SKJS  上课教师    → teacher
 *   JASMC 教室名称    → room
 *   SKXQ  星期(1=周一..7=周日) → day
 *   KSJC  开始节次    → startNode
 *   JSJC  结束节次    → endNode
 *   SKZC  周次 bitmap → startWeek/endWeek/type（SKZC 第 i 位(0-indexed)='1' 表示第 (i+1) 周上课）
 *
 * 某一周换了教师时 xskcb.do 仍写原教师，实际教师在网页课表的 getMyTimetables.do 里逐周逐节给出；
 * 抓取脚本把它放进 datas.timetables（JXBID 教学班、ZC 周次、XQ 星期、JC 节次、JSM 教师），这里按周替换教师。
 *
 * 一门课多时段 = 多行（按行展开）；不连续周次 = 拆成多个连续段，每段一个 JwCourse。
 * 整体等差 step=2 的周次（如 11,13,15,17）压缩成单周/双周（type=1/2）。
 *
 * 星期映射：1=周一 2=周二 3=周三 4=周四 5=周五 6=周六 7=周日
 * 周次类型：0=每周 1=单周 2=双周
 */
export class JwWiseduParser extends JwParser {

  override nameForDiag(): string {
    return 'JwWiseduParser';
  }

  override generateCourseList(): JwCourse[] {
    // 解析 JSON
    let root: Record<string, Object>;
    try {
      root = JSON.parse(this.source) as Record<string, Object>;
    } catch (e) {
      console.error('JwWiseduParser: JSON parse failed', e);
      return [];
    }

    const datas = root['datas'] as Record<string, Object> | undefined;
    if (datas === undefined) {
      return [];
    }
    const xskcb = datas['xskcb'] as Record<string, Object> | undefined;
    if (xskcb === undefined) {
      return [];
    }
    const rows = xskcb['rows'] as Array<Record<string, Object>> | undefined;
    if (rows === undefined) {
      return [];
    }

    const weeklyTeachers: Map<string, string> = weeklyTeacherMap(datas['timetables']);
    const result: JwCourse[] = [];
    for (const el of rows) {
      const name = str(el, "KCM");
      if (name.trim().length === 0) {
        continue;
      }
      const teacher = str(el, "SKJS");
      const room = str(el, "JASMC");
      const day = int(el, "SKXQ");
      if (day === null) {
        continue;
      }
      const startNode = int(el, "KSJC");
      if (startNode === null) {
        continue;
      }
      const endNode = int(el, "JSJC") ?? startNode;
      const skzc = str(el, "SKZC");

      // 逐周教师用教务原始节次编号，与 KSJC、JSJC 相同。Map 按插入顺序遍历，教师依首次出现的周排序。
      const clazz = str(el, "JXBID");
      const bitmaps: Map<string, string> = new Map<string, string>();
      for (let i = 0; i < skzc.length; i++) {
        if (skzc[i] !== '1') {
          continue;
        }
        const weekTeacher = teacherOfWeek(weeklyTeachers, clazz, i + 1, day, startNode, endNode) ?? teacher;
        bitmaps.set(weekTeacher, (bitmaps.get(weekTeacher) ?? '').padEnd(i, '0') + '1');
      }
      bitmaps.forEach((bitmap: string, weekTeacher: string): void => {
        for (const run of weekRuns(bitmap)) {
          result.push(createJwCourse(
            name,
            clamp(day, 1, 7),
            Math.max(startNode, 1),
            Math.max(endNode, startNode),
            run[0], run[1], run[2],
            room, weekTeacher
          ));
        }
      });
    }
    return result;
  }
}

// ─── JSON 字段访问 ─────────────────────────────────────────

function str(o: Record<string, Object>, k: string): string {
  const v = o[k];
  if (v === undefined || v === null) {
    return '';
  }
  return String(v).trim();
}

function int(o: Record<string, Object>, k: string): number | null {
  const v = o[k];
  if (v === undefined || v === null) {
    return null;
  }
  if (typeof v === 'number') {
    return v as number;
  }
  if (typeof v === 'string') {
    const n = parseInt(v as string, 10);
    return isNaN(n) ? null : n;
  }
  return null;
}

// ─── 逐周教师 ──────────────────────────────────────────────

function cellKey(clazz: string, week: number, day: number, node: number): string {
  return `${week}|${day}|${node}|${clazz}`;
}

/** 整段文字是整数才收，"3x" 这类值不收。 */
function strictInt(o: Record<string, Object>, k: string): number | null {
  const text = str(o, k);
  return /^[+-]?[0-9]+$/.test(text) ? parseInt(text, 10) : null;
}

/** 每个教学班每周每节的教师；同一格出现两个不同教师时无从判断，不收录。 */
function weeklyTeacherMap(cells: Object | undefined): Map<string, string> {
  const teachers: Map<string, string> = new Map<string, string>();
  if (!Array.isArray(cells)) {
    return teachers;
  }
  const conflicts: Set<string> = new Set<string>();
  for (const cell of cells as Array<Record<string, Object> | null>) {
    if (cell === null) {
      continue;
    }
    const clazz = str(cell, 'JXBID');
    const teacher = str(cell, 'JSM');
    const week = strictInt(cell, 'ZC');
    const day = strictInt(cell, 'XQ');
    const node = strictInt(cell, 'JC');
    if (clazz.length === 0 || teacher.length === 0 || week === null || day === null || node === null) {
      continue;
    }
    const key = cellKey(clazz, week, day, node);
    const known = teachers.get(key);
    if (known !== undefined && known !== teacher) {
      conflicts.add(key);
    }
    teachers.set(key, teacher);
  }
  conflicts.forEach((key: string): void => {
    teachers.delete(key);
  });
  return teachers;
}

/** 这一周全部节次都给出同一位教师时返回该教师，否则返回 null。 */
function teacherOfWeek(teachers: Map<string, string>, clazz: string, week: number, day: number,
  startNode: number, endNode: number): string | null {
  let result: string | null = null;
  for (let node = startNode; node <= endNode; node++) {
    const teacher = teachers.get(cellKey(clazz, week, day, node));
    if (teacher === undefined || (result !== null && result !== teacher)) {
      return null;
    }
    result = teacher;
  }
  return result;
}

// ─── 周次 bitmap 处理 ──────────────────────────────────────

/**
 * SKZC 周次 bitmap → 连续段列表 [(startWeek, endWeek, type)]。
 * type: 0=每周(连续段), 1=单周, 2=双周。
 *
 * - 单个连续段 → type=0。
 * - 整体等差 step=2（全奇或全偶）→ 压缩成单周(1)/双周(2)。
 * - 其余（多段非等差）→ 拆成多个连续段，每段 type=0。
 *
 * 此逻辑已用哈工程真实数据校验：解析周次集合与教务 ZCMC 100% 一致、无损还原。
 * 对齐 Kotlin JwWiseduParser.weekRuns()
 */
function weekRuns(skzc: string): [number, number, number][] {
  // 提取所有 '1' 位对应的周次
  const weeks: number[] = [];
  for (let i = 0; i < skzc.length; i++) {
    if (skzc[i] === '1') {
      weeks.push(i + 1);
    }
  }
  if (weeks.length === 0) {
    return [];
  }

  // 拆连续段
  const runs: [number, number][] = [];
  let start = weeks[0];
  let prev = weeks[0];
  for (let idx = 1; idx < weeks.length; idx++) {
    const w = weeks[idx];
    if (w === prev + 1) {
      prev = w;
    } else {
      runs.push([start, prev]);
      start = w;
      prev = w;
    }
  }
  runs.push([start, prev]);

  if (runs.length === 1) {
    return [[runs[0][0], runs[0][1], 0]];
  }

  // 整体单/双周（等差 step=2）
  if (weeks.length >= 2) {
    let allStep2 = true;
    for (let idx = 1; idx < weeks.length; idx++) {
      if (weeks[idx] - weeks[idx - 1] !== 2) {
        allStep2 = false;
        break;
      }
    }
    if (allStep2) {
      const type = weeks[0] % 2 === 1 ? 1 : 2;
      return [[weeks[0], weeks[weeks.length - 1], type]];
    }
  }

  const result: [number, number, number][] = [];
  for (const r of runs) {
    result.push([r[0], r[1], 0]);
  }
  return result;
}

function clamp(n: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, n));
}