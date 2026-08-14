import { JwParser } from './JwParser';
import { JwCourse, createJwCourse } from './JwCourse';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';

/**
 * 强智教务系统解析器（基础版）。
 *
 * 基于 dIT8Zv/WakeupSchedule_BUPT (Apache-2.0) QzParser.kt
 * 简化而来（去掉了 CourseBaseBean/CourseDetailBean 转换层）。
 *
 * 源仓库：https://github.com/dIT8Zv/WakeupSchedule_BUPT/blob/master/app/src/main/java/com/suda/yzune/wakeupschedule/schedule_import/parser/qz/QzParser.kt
 *
 * 抓取对象：教务系统课表页的 `id="kbtable"` 节点，
 * 遍历 tr/td/div[class="tableName"]，用 `title="老师"` / `title="教室"` /
 * `title="周次(节次)"` 三个属性提数据。同格内多门课用 "-----" 分隔。
 *
 * 子类（如 JwQzCrazyParser）可重写 tableName 适配不同变体。
 */
export class JwQzParser extends JwParser {

  /** 课表单元格内 class 名（多数强智学校为 "kbcontent"，部分 crazy 变体为 "kbcontent1"） */
  get tableName(): string {
    return "kbcontent";
  }

  /**
   * 从课程信息字符串中提取课程名。
   * 原版用 Jsoup.parse() 解析 <font 之前的 HTML 取 text()；
   * ArkTS 版使用 SimpleHtml 做同样的事，失败时直接取子串兜底。
   */
  parseCourseName(infoStr: string): string {
    try {
      const fontIdx = infoStr.indexOf("<font");
      const textPart = fontIdx >= 0 ? infoStr.substring(0, fontIdx) : infoStr;
      const doc = parseHtml(textPart.trim());
      return doc.text();
    } catch (e) {
      console.error('JwQzParser: parseCourseName failed', e);
      const fontIdx = infoStr.indexOf("<font");
      return (fontIdx >= 0 ? infoStr.substring(0, fontIdx) : infoStr).trim();
    }
  }

  /**
   * 解析一个课程单元格（div.kbcontent）的 HTML，产出 JwCourse 条目
   * @param day 星期几（1=周一 .. 7=周日）
   * @param nodeCount 当前 tr 是第几行（用于计算节次 node）
   * @param infoStr 该单元格的 inner HTML
   * @param courseList 累积结果列表
   */
  convert(day: number, nodeCount: number, infoStr: string, courseList: JwCourse[]): void {
    const node = nodeCount * 2 - 1;
    const courseHtml = parseHtml(infoStr);
    const courseName = this.parseCourseName(infoStr);

    // 提取老师（title="老师"）
    const teacher = courseHtml.getElementsByAttributeValue("title", "老师")
      .map(e => e.text()).join("").trim();

    // 提取教室（title="教室"）+ 分组（title="分组"）
    const room = (
      courseHtml.getElementsByAttributeValue("title", "教室")
        .map(e => e.text()).join("").trim() +
      courseHtml.getElementsByAttributeValue("title", "分组")
        .map(e => e.text()).join("").trim()
    );

    // 提取周次字符串（title="周次(节次)"，去掉 "(周)" 后缀）
    const weekStr = courseHtml.getElementsByAttributeValue("title", "周次(节次)")
      .map(e => e.text()).join("")
      .split("(周)")[0];

    // 按逗号分隔多个周次段（支持英文逗号、中文逗号、分号）
    const weekList: string[] = weekStr.split(/[,，;；]/);

    let startWeek = 0;
    let endWeek = 0;
    let type = 0;

    for (const weekItem of weekList) {
      const item = weekItem.trim();
      if (item.length === 0) {
        continue;
      }

      if (item.indexOf('-') >= 0) {
        const weeks = item.split('-');
        if (weeks.length > 0) {
          startWeek = parseToInt(weeks[0].trim(), 1);
        }
        if (weeks.length > 1) {
          // 检测单/双周标记：type 0=每周 1=单周 2=双周
          if (weeks[1].indexOf('单') >= 0) {
            type = 1;
          } else if (weeks[1].indexOf('双') >= 0) {
            type = 2;
          } else {
            type = 0;
          }
          // 兼容 "1-16周"、"1-16周(单)"、"1-16(单)"、"1-16" 等格式
          endWeek = parseToInt(
            weeks[1].replace(/周/g, "").replace(/\(/g, "").replace(/\)/g, "").trim(),
            startWeek
          );
        }
      } else {
        // 单周模式：如 "5周"
        const v = parseToInt(
          item.replace(/周/g, "").split('(')[0].trim(),
          1
        );
        startWeek = v;
        endWeek = v;
      }

      courseList.push(createJwCourse(
        courseName, day, node, node + 1, startWeek, endWeek, type, room, teacher
      ));
    }
  }

  override generateCourseList(): JwCourse[] {
    const courseList: JwCourse[] = [];
    const doc = parseHtml(this.source);
    const kbTable = doc.getElementById("kbtable");
    if (kbTable === null) {
      return courseList;
    }

    const trs = kbTable.getElementsByTag("tr");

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
        const divs = td.getElementsByTag("div");
        for (const div of divs) {
          const courseElements = div.getElementsByClass(this.tableName);
          // 检查是否有文本内容
          const textContent = courseElements.map(ce => ce.text()).join("");
          if (textContent.trim().length === 0) {
            continue;
          }
          // 合并所有 kbcontent 元素的 inner HTML
          const courseHtml = courseElements.map(ce => ce.html()).join("");

          let startIndex = 0;
          let splitIndex = courseHtml.indexOf("-----");
          while (splitIndex !== -1) {
            this.convert(day, nodeCount, courseHtml.substring(startIndex, splitIndex), courseList);
            const brIdx = courseHtml.indexOf("<br>", splitIndex);
            startIndex = brIdx >= 0 ? brIdx + 4 : splitIndex + 5;
            splitIndex = courseHtml.indexOf("-----", startIndex);
          }
          this.convert(day, nodeCount, courseHtml.substring(startIndex, courseHtml.length), courseList);
        }
      }
    }
    return courseList;
  }
}

// ─── 字符串工具函数 ────────────────────────────────────────

/** 安全解析整数，失败返回 defaultVal */
function parseToInt(s: string, defaultVal: number): number {
  const n = parseInt(s, 10);
  return isNaN(n) ? defaultVal : n;
}