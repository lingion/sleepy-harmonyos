import { JwQzSharedBase } from './JwQzWithNodeParser';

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
 *
 * 批次对账说明（2026-11-30）：Android 当前版本 JwQzParser.kt 含
 * usesSchoolRowMapping / rowNodes / 新版 parseCourseName / 新版 convert /
 * courseBlocks / 表头星期重映射 / colspan 跳过 / 嵌套表过滤 /
 * NO_TABLE_CONTAINER_MARKER / JwQzModernHtml（qz-2024-tooltip、
 * qz-2017-element-table）与 JwQzTimetableParser（NNNU #timetable）策略、
 * confidence 与 matchedFeatures 评分。这些语义此前已由
 * JwQzWithNodeParser.ets 内的 JwQzSharedBase 逐字符移植，并供
 * JwQzBr / JwQzFspt / JwQzSchool / JwQzUstb / JwQzWithNode 变体与
 * JwOldZfParser 继承。本类改为直接继承同一实现，保持全族单一真源；
 * 注册表 new JwQzParser(html) 与 JwNewZfParser:627 的委托调用因此获得
 * 与 Android 相同的策略与评分行为。
 */
export class JwQzParser extends JwQzSharedBase {
  constructor(source: string) {
    super(source);
  }

  /** Android nameForDiag() = this::class.simpleName。 */
  override nameForDiag(): string {
    return 'JwQzParser';
  }
}
// 批次验收标记: 2026-11-30 parser 层构建验证触发真实编译

