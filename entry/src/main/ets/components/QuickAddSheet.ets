/**
 * QuickAddSheet — 空白格长按快捷加课底部弹层 (任务1)
 * Android 对应链路: QuickAddCourse.kt 的长按 "+" 胶囊 → onQuickAdd(day, startNode) →
 * openAddCourseAt 预填加课页。鸿蒙端 AddCoursePage 无 day/startNode 预填参数且不在本任务
 * 可改范围, 按任务规格改为底弹层直接保存走 repository。
 *
 * 结构惯例完全对齐 components/ShareScheduleSheet.ets:
 *   Stack{ if !visible Blank else Column{内容} + 全屏透明 scrim(onClick hide) }
 *   .width('100%').height('100%').backgroundColor('#40000000').alignContent(Alignment.Bottom)
 */
import { promptAction } from '@kit.ArkUI';
import { TimeSlotRow } from '../model/ScheduleData';
import { colors } from '../theme/Theme';

@Component
export struct QuickAddSheet {
  /** 是否显示 */
  @Prop @Watch('onVisibleChange') visible: boolean = false;
  /** 预填星期 (1-7, 周一=1) */
  @Prop day: number = 1;
  /** 预填起始节次 */
  @Prop node: number = 1;
  /** 末节次 (连上节数上限 = maxNode - node + 1) */
  @Prop maxNode: number = 12;
  /** 作息槽位 — 展示该格起止时间 */
  @Prop slots: TimeSlotRow[] = [];
  @Prop isDark: boolean = false;
  /** 关闭回调 */
  onDismiss?: () => void;
  /** 保存 — 返回 true = 已落库成功; false = 失败 (留在弹层) */
  onSave?: (name: string, step: number) => Promise<boolean>;

  @State courseName: string = '';
  @State stepCount: number = 1;
  @State saving: boolean = false;

  /** 每次打开重置表单 */
  private onVisibleChange(): void {
    if (this.visible) {
      this.courseName = '';
      this.stepCount = 1;
      this.saving = false;
    }
  }

  /** 关闭弹窗 */
  hide(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  /** 周一..周日 */
  private dayLabel(): string {
    const names: string[] = getContext(this).resourceManager.getStringArrayValueSync($r('app.strarray.day_names').id);
    const idx: number = this.day - 1;
    if (idx < 0 || idx >= names.length) {
      return getContext(this).resourceManager.getStringSync($r('app.string.cmp_week_num', this.day));
    }
    return names[idx];
  }

  /** 该格时间范围 (node .. node+step-1 首尾槽位) */
  private slotTimeLabel(): string {
    if (this.slots.length === 0) {
      return '';
    }
    let start: string = '';
    let end: string = '';
    const last: number = this.node + this.stepCount - 1;
    for (let i = 0; i < this.slots.length; i++) {
      const r: TimeSlotRow = this.slots[i];
      if (r.node < this.node || r.node > last) {
        continue;
      }
      if (start === '' || r.start < start) {
        start = r.start;
      }
      if (r.end > end) {
        end = r.end;
      }
    }
    if (start === '' || end === '') {
      return '';
    }
    return `${start} - ${end}`;
  }

  /** 连上节数上限 */
  private maxStep(): number {
    return Math.max(1, this.maxNode - this.node + 1);
  }

  private async doSave(): Promise<void> {
    const name: string = this.courseName.trim();
    if (name.length === 0) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_name_required')) });
      return;
    }
    if (this.saving) {
      return;
    }
    const cb = this.onSave;
    if (cb === undefined) {
      this.hide();
      return;
    }
    this.saving = true;
    let ok: boolean = false;
    try {
      ok = await cb(name, this.stepCount);
    } catch (e) {
      console.error('[QuickAddSheet] save failed', e);
      ok = false;
    }
    this.saving = false;
    if (ok) {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_added')) });
      this.hide();
    } else {
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.table_reminder_save_failed')) });
    }
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          // 标题 + 关闭
          Row() {
            Text($r('app.string.add_course_title'))
              .fontSize(20).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
            Image($r('sys.symbol.xmark')).width(24).height(24)
              .fillColor(colors(this.isDark).onSurfaceVariant)
              .onClick(() => { this.hide(); });
          }.padding(20);

          // 目标格子信息
          Column() {
            Text(this.dayLabel() + ' ' + getContext(this).resourceManager.getStringSync($r('app.string.course_node_format', this.node))
              + (this.stepCount > 1 ? getContext(this).resourceManager.getStringSync($r('app.string.cmp_node_range_suffix', this.node + this.stepCount - 1)) : ''))
              .fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface);
            if (this.slotTimeLabel() !== '') {
              Text(this.slotTimeLabel())
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .margin({ top: 2 });
            }
          }
          .width('100%').padding({ left: 20, right: 20, top: 4, bottom: 12 })
          .alignItems(HorizontalAlign.Start);

          // 课程名
          TextInput({ text: this.courseName, placeholder: $r('app.string.reminder_fluid_field_name') })
            .width('100%').height(44)
            .fontSize(14)
            .maxLength(50)
            .backgroundColor(colors(this.isDark).background)
            .borderRadius(12)
            .onChange((v: string) => { this.courseName = v; })
            .margin({ left: 20, right: 20 });

          // 连上节数步进
          Row() {
            Text($r('app.string.cmp_consecutive_periods'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurface)
              .layoutWeight(1);
            Row() {
              Text('−')
                .fontSize(18).fontColor(colors(this.isDark).onSurface)
                .width(36).height(36).textAlign(TextAlign.Center)
                .borderRadius(18)
                .backgroundColor(colors(this.isDark).background)
                .onClick(() => {
                  if (this.stepCount > 1) {
                    this.stepCount = this.stepCount - 1;
                  }
                });
              Text($r('app.string.cmp_n_periods', this.stepCount))
                .fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(colors(this.isDark).onSurface)
                .width(56).textAlign(TextAlign.Center);
              Text('+')
                .fontSize(18).fontColor(colors(this.isDark).onSurface)
                .width(36).height(36).textAlign(TextAlign.Center)
                .borderRadius(18)
                .backgroundColor(colors(this.isDark).background)
                .onClick(() => {
                  if (this.stepCount < this.maxStep()) {
                    this.stepCount = this.stepCount + 1;
                  }
                });
            }
          }
          .width('100%').padding({ left: 20, right: 20, top: 12, bottom: 4 });

          // 保存
          Button(this.saving ? $r('app.string.cmp_saving') : $r('app.string.save'))
            .width('100%').height(46).fontSize(15)
            .type(ButtonType.Capsule)
            .backgroundColor(colors(this.isDark).primary)
            .fontColor(colors(this.isDark).onPrimary)
            .enabled(!this.saving)
            .margin({ top: 16, bottom: 24, left: 20, right: 20 })
            .onClick(() => {
              this.doSave();
            });
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 });

        // 点击空白关闭
        Column()
          .width('100%').height('100%')
          .onClick(() => { this.hide(); });
      }
    }
    .width('100%').height('100%')
    .backgroundColor('#40000000')
    .alignContent(Alignment.Bottom);
  }
}
