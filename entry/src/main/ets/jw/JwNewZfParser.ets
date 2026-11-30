import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { parseHtml } from './SimpleHtml';
import { JwQzParser } from './JwQzParser';

/**
 * 正方教务（新版）课表解析器。
 *
 * 适配 zf_new 协议学校（52所）。正方新版教务（基于 SpringMVC / Vue）课表页：
 *   1. 数据可能嵌入在 `<script>` 标签 JSON 中（API 响应直出 / Vue data）
 *   2. 或渲染为标准 HTML 表格（`<div class="kbcontent">` + `<font title="...">`）
 *
 * 解析策略：JSON 优先 → HTML 表格兜底（兼容 QZ 结构 + zf_new kbgrid 结构）。
 *
 * 参考：
 *   - dIT8Zv/WakeupSchedule_BUPT NewZfParser.kt
 *   - nKEatonxuan/CourseAdapter 正方协议适配
 *
 * 星期映射：1=周一 2=周二 3=周三 4=周四 5=周五 6=周六 7=周日
 * 周次类型：0=每周 1=单周 2=双周
 */
export class JwNewZfParser extends JwParser {

  override nameForDiag(): string {
    return 'JwNewZfParser';
  }

  override generateCourseList(): JwCourse[] {
    // 1. 尝试从页面提取嵌入的 JSON
    const embedded = this.parseEmbeddedJson();
    if (embedded.length > 0) {
      return embedded;
    }

    // 2. HTML 表格解析
    return this.parseHtmlTable();
  }

  // ─── JSON 提取 ────────────────────────────────────────────

  /**
   * 从 HTML 中提取正方新版课表 JSON。
   *
   * 常见嵌入方式：
   *   - `<script>var kbxx = [...];</script>`
   *   - `<script>window.__INITIAL_STATE__ = {…"kbxx":[…]…};</script>`
   *   - API 响应直接嵌入（纯 JSON 页面 `{"kbxx":[…]}`）
   *   - `var xskbcx_json = {"tmp_list":[…]};`（部分版本）
   */
  private parseEmbeddedJson(): JwCourse[] {
    // 标记关键字 → 多种正方版本的字段名
    const markers: string[] = ['"kbxx"', '"tmp_list"', '"xskbcx"', 'xskbcx_json'];

    for (const marker of markers) {
      const idx = this.source.indexOf(marker);
      if (idx < 0) {
        continue;
      }

      // 找到 marker 后的数组/对象开始位置 '[' 或 '{'
      let arrStart = idx + marker.length;
      while (arrStart < this.source.length &&
             this.source[arrStart] !== '[' &&
             this.source[arrStart] !== '{') {
        arrStart++;
      }
      if (arrStart >= this.source.length) {
        continue;
      }

      const jsonStr = extractBalanced(this.source, arrStart);
      if (jsonStr === null) {
        continue;
      }
      const courses = parseCourseJsonArray(jsonStr);
      if (courses.length > 0) {
        return courses;
      }
    }

    // 尝试纯 JSON 页面（API 响应被 WebView 直接渲染）
    const trimmed = this.source.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      const courses = parseCourseJsonArray(trimmed);
      if (courses.length > 0) {
        return courses;
      }
    }

    return [];
  }

  // ─── HTML 表格解析（兜底） ─────────────────────────────────

  /**
   * 正方新版渲染后的 HTML 与强智类似但容器 ID 可能不同。
   * 尝试 "kbtable" / "kbgrid" / class 选择器。
   */
  private parseHtmlTable(): JwCourse[] {
    const doc = parseHtml(this.source);

    // 多种容器选择器
    let container = doc.getElementById("kbtable");
    if (container === null) {
      container = doc.getElementById("kbgrid");
    }
    if (container === null) {
      container = doc.selectFirst("table.el-table__body");
    }
    if (container === null) {
      container = doc.selectFirst(".kbcapi-table");
    }
    if (container === null) {
      container = doc.selectFirst("[id*=kb]");
    }

    if (container === null) {
      // 完全 fallback 到 QZ 逻辑
      return this.parseHtmlTableFromQz();
    }

    const result: JwCourse[] = [];
    const trs = container.getElementsByTag("tr");
    let nodeCount = 0;

    for (const tr of trs) {
      const tds = tr.getElementsByTag("td");
      if (tds.length === 0) {
        continue;
      }
      nodeCount++;

      let day = 0;
      for (const td of tds) {
        day++;
        const cells = td.getElementsByClass("kbcontent");
        if (cells.length === 0) {
          continue;
        }

        for (const cell of cells) {
          const cellHtml = cell.html();
          if (cellHtml.trim().length === 0) {
            continue;
          }
          // 同格多门课用 "-----" 分隔（与 QZ 一致）
          const parts = cellHtml.split("-----");
          for (const part of parts) {
            const parsed = this.parseCell(part.trim(), day, nodeCount);
            for (const c of parsed) {
              result.push(c);
            }
          }
        }
      }
    }

    return result.length > 0 ? result : this.parseHtmlTableFromQz();
  }

  /**
   * 解析一个 kbcontent 单元格的 HTML
   * 对齐 Kotlin parseCell()
   */
  private parseCell(html: string, day: number, nodeCount: number): JwCourse[] {
    // 解析课程名
    let name: string;
    try {
      const fontIdx = html.indexOf("<font");
      const textPart = fontIdx >= 0 ? html.substring(0, fontIdx) : html;
      name = parseHtml(textPart.trim()).text();
    } catch (e) {
      console.error('JwNewZfParser: parseCourseName failed', e);
      const fontIdx = html.indexOf("<font");
      name = (fontIdx >= 0 ? html.substring(0, fontIdx) : html).trim();
    }
    if (name.trim().length === 0) {
      return [];
    }

    const cellDoc = parseHtml(html);
    const teacher = cellDoc.getElementsByAttributeValue("title", "老师")
      .map(e => e.text()).join("").trim();
    const room = cellDoc.getElementsByAttributeValue("title", "教室")
      .map(e => e.text()).join("").trim();
    const weekRaw = cellDoc.getElementsByAttributeValue("title", "周次(节次)")
      .map(e => e.text()).join("");
    // 对齐 Kotlin substringBefore("(周)"): 若 "(周)" 不在文本中则保留全文
    const weekIdx = weekRaw.indexOf("(周)");
    const weekStr = weekIdx >= 0 ? weekRaw.substring(0, weekIdx) : weekRaw;

    const ranges = parseWeekStr(weekStr);
    const node = nodeCount * 2 - 1;

    const result: JwCourse[] = [];
    for (const r of ranges) {
      result.push(createJwCourse(
        name, day, node, node + 1,
        r[0], r[1], r[2], room, teacher
      ));
    }
    return result;
  }

  /** 完全 fallback 到 QZ 解析逻辑（对齐 Kotlin parseHtmlTableFromQz） */
  private parseHtmlTableFromQz(): JwCourse[] {
    return new JwQzParser(this.source).generateCourseList();
  }
}

// ─── JSON 提取工具 ──────────────────────────────────────────

/** 从 start 位置提取配对的 JSON 数组/对象（括号匹配） */
function extractBalanced(s: string, start: number): string | null {
  if (start >= s.length) {
    return null;
  }
  const open = s[start];
  let close: string;
  if (open === '[') {
    close = ']';
  } else if (open === '{') {
    close = '}';
  } else {
    return null;
  }

  let depth = 0;
  let inStr = false;
  let esc = false;
  for (let i = start; i < s.length; i++) {
    const c = s[i];
    if (esc) {
      esc = false;
      continue;
    }
    if (c === '\\') {
      esc = true;
      continue;
    }
    if (c === '"') {
      inStr = !inStr;
      continue;
    }
    if (inStr) {
      continue;
    }
    if (c === open) {
      depth++;
    } else if (c === close) {
      depth--;
      if (depth === 0) {
        return s.substring(start, i + 1);
      }
    }
  }
  return null;
}

/**
 * 解析课程 JSON 数组，产出 JwCourse 列表
 * 支持多种正方版本字段名
 */
function parseCourseJsonArray(jsonStr: string): JwCourse[] {
  const result: JwCourse[] = [];
  try {
    const trimmed = jsonStr.trim();
    let arr: Object[];

    if (trimmed.startsWith('[')) {
      const parsed = JSON.parse(trimmed) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      arr = parsed as Object[];
    } else if (trimmed.startsWith('{')) {
      const obj = JSON.parse(trimmed) as Record<string, Object>;
      // 找第一个数组属性
      let found: Object[] | null = null;
      const keys = Object.keys(obj);
      for (const key of keys) {
        const v = obj[key];
        if (Array.isArray(v) && (v as Object[]).length > 0) {
          found = v as Object[];
          break;
        }
      }
      if (found === null) {
        return [];
      }
      arr = found;
    } else {
      return [];
    }

    for (const item of arr) {
      if (item === null || typeof item !== 'object') {
        continue;
      }
      const o = item as Record<string, Object>;

      // 课程名（正方多版本字段名）
      const name = firstStr(o, "kcmc", "kcm", "kc_mc", "courseName", "rlkcmc", "jxbmc");
      if (name.trim().length === 0) {
        continue;
      }

      const teacher = firstStr(o, "jsxm", "jsmc", "teacher", "attendClassTeacher", "skjs");
      const room = firstStr(o, "jasmc", "jsmc", "classroomName", "jxlh", "jasdm");

      // 星期
      const day = firstInt(o, "kcxq", "xq", "xqj", "classDay", "skxq");
      if (day === null) {
        continue;
      }

      // 节次
      const startNode = firstInt(o, "ksjcsd", "ksjc", "jc", "classSessions", "ksjcd");
      if (startNode === null) {
        continue;
      }
      const endNodeRaw = firstInt(o, "jsjcsd", "jsjc", "jsjssd", "continuingSession");
      const endNode = endNodeRaw !== null
        ? (endNodeRaw < startNode ? startNode : endNodeRaw)
        : (startNode + 1);

      // 周次
      const zcStr = firstStr(o, "zcd", "kkzc", "zc", "classWeek", "skzc");
      const ranges = parseWeekStr(zcStr);

      for (const r of ranges) {
        result.push(createJwCourse(
          name,
          clamp(day, 1, 7),
          Math.max(startNode, 1),
          Math.max(endNode, startNode),
          r[0], r[1], r[2],
          room, teacher
        ));
      }
    }
  } catch (e) {
    console.error('JwNewZfParser: JSON parse failed, returning empty result', e);
  }
  return result;
}

// ─── JSON 字段提取 ─────────────────────────────────────────

function firstStr(o: Record<string, Object>, ...keys: string[]): string {
  for (const k of keys) {
    const v = o[k];
    if (v !== undefined && v !== null) {
      const s = String(v).trim();
      if (s.length > 0) {
        return s;
      }
    }
  }
  return '';
}

function firstInt(o: Record<string, Object>, ...keys: string[]): number | null {
  for (const k of keys) {
    const v = o[k];
    if (v === undefined || v === null) {
      continue;
    }
    if (typeof v === 'number') {
      return v as number;
    }
    const s = String(v).trim();
    if (s.length > 0) {
      const n = parseInt(s, 10);
      if (!isNaN(n)) {
        return n;
      }
    }
  }
  return null;
}

// ─── 周次字符串解析 ─────────────────────────────────────────

/**
 * 周次字符串 → [(start, end, type), ...] 范围列表
 * type: 0=每周 1=单周 2=双周
 * 支持：
 *   - bitmap 模式："11111111111100000"（每位 = 第 N 周）
 *   - 范围模式："1-16" / "1-16周" / "1-16周(单)" / "1,3,5,7"
 * 支持英文逗号、中文逗号、分号分隔
 */
function parseWeekStr(s: string): [number, number, number][] {
  if (s.trim().length === 0) {
    return [[1, 20, 0]];
  }

  // bitmap 模式：全由 0/1 组成且长度 ≥ 10
  if (s.length >= 10 && isAll01(s)) {
    const weeks: number[] = [];
    for (let i = 0; i < s.length; i++) {
      if (s[i] === '1') {
        weeks.push(i + 1);
      }
    }
    return bitsToRanges(weeks);
  }

  // 范围/列表模式：按英文逗号、中文逗号、分号分隔
  const result: [number, number, number][] = [];
  const parts = s.split(/[,，;；]/);

  for (const part of parts) {
    const trimmed = part.trim();
    if (trimmed.length === 0) {
      continue;
    }
    const cleaned = trimmed.replace(/周/g, "").replace(/\(/g, "").replace(/\)/g, "").trim();
    let type = 0;
    if (trimmed.indexOf('单') >= 0) {
      type = 1;
    } else if (trimmed.indexOf('双') >= 0) {
      type = 2;
    }

    if (cleaned.indexOf('-') >= 0) {
      const dashParts = cleaned.split('-');
      const start = parseToInt(filterDigits(dashParts[0] ?? ''), 1);
      const end = parseToInt(filterDigits(dashParts[1] ?? ''), start);
      result.push([start, end, type]);
    } else {
      const v = parseToInt(filterDigits(cleaned), 1);
      result.push([v, v, type]);
    }
  }
  return result.length > 0 ? result : [[1, 20, 0]];
}

/**
 * 把周次数组归并成 (start, end, type) 范围
 * 算法：连续段(type=0), 等差2的单/双周(type=1/2)
 */
function bitsToRanges(weeks: number[]): [number, number, number][] {
  if (weeks.length === 0) {
    return [];
  }
  const result: [number, number, number][] = [];
  let i = 0;
  while (i < weeks.length) {
    const start = weeks[i];
    let end = start;

    if (i + 1 < weeks.length) {
      if (weeks[i + 1] - start === 2) {
        // 单/双周模式（先检测 gap=2，对齐 Kotlin 原版逻辑）
        end = weeks[i + 1];
        let k = i + 1;
        while (k + 1 < weeks.length && weeks[k + 1] - weeks[k] === 2) {
          k++;
          end = weeks[k];
        }
        const type = start % 2 === 1 ? 1 : 2;
        result.push([start, end, type]);
        i = k + 1;
      } else if (weeks[i + 1] - start === 1) {
        // 连续周
        end = weeks[i + 1];
        let k = i + 1;
        while (k + 1 < weeks.length && weeks[k + 1] - weeks[k] === 1) {
          k++;
          end = weeks[k];
        }
        result.push([start, end, 0]);
        i = k + 1;
      } else {
        result.push([start, end, 0]);
        i++;
      }
    } else {
      result.push([start, end, 0]);
      i++;
    }
  }
  return result;
}

// ─── 辅助函数 ────────────────────────────────────────────────

function clamp(n: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, n));
}

function isAll01(s: string): boolean {
  for (const c of s) {
    if (c !== '0' && c !== '1') {
      return false;
    }
  }
  return true;
}

function filterDigits(s: string): string {
  let result = '';
  for (const c of s) {
    if (c >= '0' && c <= '9') {
      result += c;
    }
  }
  return result;
}

function parseToInt(s: string, defaultVal: number): number {
  const n = parseInt(s, 10);
  return isNaN(n) ? defaultVal : n;
}