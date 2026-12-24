/** 仅排错抓取的结果：只用来给用户核对，不写入课表、草稿或最近学校。 */
import { JwCourse } from './JwCourse';
import { JwSchoolInfo } from './JwSchoolInfo';

export class JwDiagnosticCapture {
  school: JwSchoolInfo;
  courses: JwCourse[];
  /** 教务提供了起止时间的节次数量 */
  periodCount: number;

  constructor(school: JwSchoolInfo, courses: JwCourse[], periodCount: number) {
    this.school = school;
    this.courses = courses;
    this.periodCount = periodCount;
  }
}

/** 结果列表里的一条课程，字段已经换成可以直接显示的文字。 */
export class JwDiagnosticCourseRow {
  name: string = '';
  day: string = '';
  startNode: number = 0;
  endNode: number = 0;
  weeks: string = '';
  teacher: string = '';
  room: string = '';
}

/** 把解析结果逐条换成显示用的文字；缺少的教师或教室写明未提供。 */
export function diagnosticCourseRows(courses: JwCourse[], dayNames: string[], oddWeek: string, evenWeek: string,
  missing: string): JwDiagnosticCourseRow[] {
  return courses.map((course: JwCourse): JwDiagnosticCourseRow => {
    const row: JwDiagnosticCourseRow = new JwDiagnosticCourseRow();
    row.name = course.name;
    row.day = course.day >= 1 && course.day <= dayNames.length ? dayNames[course.day - 1] : String(course.day);
    row.startNode = course.startNode;
    row.endNode = course.endNode;
    const parity: string = course.type === 1 ? ` ${oddWeek}` : (course.type === 2 ? ` ${evenWeek}` : '');
    row.weeks = `${course.startWeek}-${course.endWeek}${parity}`;
    row.teacher = course.teacher.trim().length > 0 ? course.teacher : missing;
    row.room = course.room.trim().length > 0 ? course.room : missing;
    return row;
  });
}
