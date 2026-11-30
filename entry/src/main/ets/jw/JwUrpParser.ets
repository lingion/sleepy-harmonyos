import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { parseHtml } from './SimpleHtml';

/**
 * 老版 URP 教务系统解析器（HTML 表格版本）
 *
 * 数据来源：URP 综合教务（部分校）课表页用 HTML 表格展示，class 为
 *   "displayTag" 或 "table table-striped table-bordered"。
 * 表头：课程名/教师/星期/节次/周次/教学楼/教室/节数
 *
 * 基于 dIT8Zv/WakeupSchedule_BUPT (Apache-2.0) UrpParser.kt 简化而来
 * https://github.com/dIT8Zv/WakeupSchedule_BUPT/blob/master/app/src/main/java/com/suda/yzune/wakeupschedule/schedule_import/parser/UrpParser.kt
 *
 * 星期映射：1=周一 2=周二 3=周三 4=周四 5=周五 6=周六 7=周日
 * 周次类型：0=每周 1=单周 2=双周
 */
export class JwUrpParser extends JwParser {

  override nameForDiag(): string {
    return 'JwUrpParser';
  }

  override generateCourseList(): JwCourse[] {
    const result: JwCourse[] = [];
    const doc = parseHtml(this.source);

    // 找所有 displayTag 或 table table-striped table-bordered 的表格
    let tables = doc.getElementsByAttributeValue("class", "displayTag");
    if (tables.length === 0) {
      tables = doc.getElementsByAttributeValue("class", "table table-striped table-bordered");
    }
    if (tables.length === 0) {
      return result;
    }

    for (const table of tables) {
      // 跳过非课表（第一行含"星期一"的是顶部信息行）
      if (table.text().indexOf("星期一") >= 0) {
        continue;
      }

      const theads = table.getElementsByTag("thead");
      if (theads.length === 0) {
        continue;
      }
      const thead = theads[0];
      const ths = thead.getElementsByTag("th");
      const headSize = ths.length;

      let nameIdx = -1;
      let teacherIdx = -1;
      let weekIdx = -1;
      let dayIdx = -1;
      let nodeIdx = -1;
      let stepIdx = -1;
      let buildingIdx = -1;
      let roomIdx = -1;

      const thTexts = ths.map(t => t.text().trim());
      for (let i = 0; i < thTexts.length; i++) {
        switch (thTexts[i]) {
          case "课程名": nameIdx = i; break;
          case "教师": teacherIdx = i; break;
          case "周次": weekIdx = i; break;
          case "星期": dayIdx = i; break;
          case "节次": nodeIdx = i; break;
          case "节数": stepIdx = i; break;
          case "教学楼": buildingIdx = i; break;
          case "教室": roomIdx = i; break;
        }
      }
      if (dayIdx === -1) {
        continue;
      }

      const tbodys = table.getElementsByTag("tbody");
      if (tbodys.length === 0) {
        continue;
      }
      const tbody = tbodys[0];
      let courseName = "";
      let teacherName = "";

      for (const tr of tbody.getElementsByTag("tr")) {
        const tds = tr.getElementsByTag("td");
        const wholeFlag = tds.length > headSize - weekIdx;
        const acDayIdx = wholeFlag ? dayIdx : dayIdx - weekIdx;

        if (acDayIdx >= tds.length || tds[acDayIdx].text().trim().length === 0) {
          continue;
        }

        if (wholeFlag) {
          courseName = tds[nameIdx].text();
          teacherName = tds[teacherIdx].text().trim();
        }

        // 教室：教学楼 + 教室
        let room = "";
        try {
          const bIdx = wholeFlag ? buildingIdx : buildingIdx - weekIdx;
          const rIdx = wholeFlag ? roomIdx : roomIdx - weekIdx;
          if (bIdx >= 0 && rIdx >= 0 && bIdx < tds.length && rIdx < tds.length) {
            room = tds[bIdx].text().trim() + tds[rIdx].text().trim();
          }
        } catch (e) {
          console.error('JwUrpParser: room parse index error', e);
        }

        // 节次
        const nodeIdxAdjusted = wholeFlag ? nodeIdx : nodeIdx - weekIdx;
        if (nodeIdxAdjusted < 0 || nodeIdxAdjusted >= tds.length) {
          continue;
        }
        const nodeE = tds[nodeIdxAdjusted];
        const startNode = getStartNode(nodeE.text());

        // 节数（step）
        let step: number;
        if (stepIdx !== -1) {
          const sIdx = wholeFlag ? stepIdx : stepIdx - weekIdx;
          if (sIdx >= 0 && sIdx < tds.length) {
            step = getStep(tds[sIdx].text().trim());
          } else {
            step = 1;
          }
        } else {
          const nodeText = nodeE.text().trim();
          const afterDash = nodeText.substring(nodeText.indexOf('-') + 1);
          const beforeJie = afterDash.substring(0, Math.max(afterDash.indexOf('节'), 0));
          const end = parseToInt(beforeJie.trim(), startNode);
          step = end - startNode + 1;
        }

        const day = getDay(tds[acDayIdx].text());
        const acWeekIdx = wholeFlag ? weekIdx : 0;
        const weekStr = acWeekIdx < tds.length ? tds[acWeekIdx].text().trim() : "";

        const ranges = weekStrToRanges(weekStr);
        for (const r of ranges) {
          result.push(createJwCourse(
            courseName, day, startNode, startNode + step - 1,
            r[0], r[1], r[2], room, teacherName
          ));
        }
      }
    }
    return result;
  }
}

// ─── 解析工具函数 ────────────────────────────────────────

/**
 * 星期字符串 → 数字
 * 支持 "1".."7"、"星期一".."星期日"/"星期天"、"周一".."周日"
 * 1=周一 2=周二 3=周三 4=周四 5=周五 6=周六 7=周日
 */
function getDay(str: string): number {
  const t = str.trim();
  const n = parseInt(t, 10);
  if (!isNaN(n)) {
    return n;
  }
  switch (t) {
    case "星期一": return 1;
    case "星期二": return 2;
    case "星期三": return 3;
    case "星期四": return 4;
    case "星期五": return 5;
    case "星期六": return 6;
    case "星期日":
    case "星期天": return 7;
    case "周一": return 1;
    case "周二": return 2;
    case "周三": return 3;
    case "周四": return 4;
    case "周五": return 5;
    case "周六": return 6;
    case "周日": return 7;
    default: return 1;
  }
}

/** 节次字符串 → 开始节次（如 "3-4节" → 3, "第一大节" → 1） */
function getStartNode(s: string): number {
  const t = s.trim();
  if (t.indexOf('-') >= 0) {
    return parseToInt(t.substring(0, t.indexOf('-')), 1);
  } else {
    const afterDi = t.substring(t.indexOf('第') + 1);
    const beforeDa = afterDi.substring(0, Math.max(afterDi.indexOf('大'), 0));
    const beforeXiao = beforeDa.substring(0, Math.max(beforeDa.indexOf('小'), 0));
    return parseToInt(beforeXiao, 1);
  }
}

/** 节数字符串 → 数字（兼容中文数字如 "三"） */
function getStep(s: string): number {
  const n = parseInt(s, 10);
  if (!isNaN(n)) {
    return n;
  }
  // 对齐 Kotlin Common.getNodeInt：中文数字 → 阿拉伯数字
  return chineseToInt(s, 1);
}

/**
 * 周次字符串 → [(startWeek, endWeek, type), ...] 范围列表
 * type: 0=每周, 1=单周, 2=双周
 * 支持 "1-16周", "1,3,5周", "1-16周(单)" 等格式
 * 支持中文逗号/分号分隔
 *
 * 对齐 Kotlin UrpParser 双重分支逻辑：
 * - 纯逗号分隔无横线（如 "1,3,5,7"）走 weekIntList2WeekBeanList 归并
 * - 其余格式逐段解析
 */
function weekStrToRanges(weekStr: string): [number, number, number][] {
  const trimmed = weekStr.trim();
  if (trimmed.length === 0) {
    return [[1, 20, 0]];
  }

  // 对齐 Kotlin：纯逗号+无横线 → weekIntList2WeekBeanList 归并
  if (hasComma(trimmed) && trimmed.indexOf('-') < 0) {
    const nums: number[] = [];
    const parts = trimmed.split(/[,，;；]/);
    for (const p of parts) {
      const n = parseToInt(p.replace(/周/g, '').trim(), -1);
      if (n >= 1) {
        nums.push(n);
      }
    }
    if (nums.length > 0) {
      nums.sort((a, b) => a - b);
      return weekIntListToRanges(nums);
    }
  }

  // 横线/混合格式：逐段解析
  const result: [number, number, number][] = [];
  const parts = trimmed.split(/[,，;；]/);

  for (const week of parts) {
    const cleaned = week.replace(/周/g, "").replace(/\(/g, "").replace(/\)/g, "").trim();
    if (cleaned.length === 0) {
      continue;
    }
    let type = 0;
    if (week.indexOf('单') >= 0) {
      type = 1;
    } else if (week.indexOf('双') >= 0) {
      type = 2;
    }

    if (cleaned.indexOf('-') >= 0) {
      const dashParts = cleaned.split('-');
      const s = parseToInt(dashParts[0].trim(), 1);
      const e = dashParts.length > 1 ? parseToInt(dashParts[1].trim(), s) : s;
      result.push([s, e, type]);
    } else {
      const v = parseToInt(cleaned, 1);
      result.push([v, v, type]);
    }
  }
  return result.length > 0 ? result : [[1, 20, 0]];
}

/**
 * 对齐 Kotlin Common.weekIntList2WeekBeanList
 * 将已排序的周次列表归并为 [(start, end, type), ...]
 * gap=1 → type=0（连续周）；gap=2 → type=1/2（单/双周）；gap>2 → type=0（单独一周）
 */
function weekIntListToRanges(input: number[]): [number, number, number][] {
  const list: [number, number, number][] = [];
  let reset = 0;
  let temp: [number, number, number] = [0, 0, -1];

  for (let i = 0; i < input.length; i++) {
    if (reset === 1) {
      list.push([temp[0], temp[1], temp[2]]);
      temp = [0, 0, -1];
      reset = 0;
    }
    if (i < input.length - 1) {
      const gap = input[i + 1] - input[i];
      if (temp[2] === -1) {
        temp[0] = input[i];
        temp[1] = input[i];
      }
      if (gap === 1) {
        temp[2] = 0;
        temp[1] = input[i + 1];
      } else if (gap === 2) {
        temp[2] = input[i] % 2 !== 0 ? 1 : 2;
        temp[1] = input[i + 1];
      } else {
        temp[1] = input[i];
        temp[2] = 0;
        reset = 1;
      }
    }
    if (i === input.length - 1 && temp[2] !== -1) {
      list.push([temp[0], temp[1], temp[2]]);
    }
    if (i === input.length - 1 && temp[2] === -1) {
      list.push([input[i], input[i], 0]);
    }
  }
  return list;
}

function hasComma(s: string): boolean {
  return s.indexOf(',') >= 0 || s.indexOf('，') >= 0 || s.indexOf(';') >= 0 || s.indexOf('；') >= 0;
}

/**
 * 中文数字 → 阿拉伯数字（对齐 Kotlin Common.getNodeInt）
 * 支持 "一".."二十"
 */
function chineseToInt(s: string, defaultVal: number): number {
  const map: Record<string, number> = {
    "一": 1, "二": 2, "三": 3, "四": 4, "五": 5,
    "六": 6, "七": 7, "日": 7, "八": 8, "九": 9, "十": 10,
    "十一": 11, "十二": 12, "十三": 13, "十四": 14, "十五": 15,
    "十六": 16, "十七": 17, "十八": 18, "十九": 19, "二十": 20
  };
  return map[s.trim()] ?? defaultVal;
}

function parseToInt(s: string, defaultVal: number): number {
  const n = parseInt(s, 10);
  return isNaN(n) ? defaultVal : n;
}