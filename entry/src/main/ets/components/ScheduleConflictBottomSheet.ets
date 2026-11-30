/**
 * ScheduleConflictBottomSheet — 甲案 (设计文档 §4.1) 三选项 BottomSheet
 * 对齐 Android ui/screen/mine/ScheduleConflictBottomSheet.kt
 *
 * 绑定了共享作息表时改作息内容, 弹窗决定写入作用域。三个选项始终显示:
 *   1. 脱离并复制 (DETACH_COPY) — 只改本课表作息
 *   2. 新建一张   (CREATE_NEW)  — 新建独立作息表并绑定
 *   3. 同步到共享表 (SYNC)       — 同步更改共享作息表
 *
 * 不变量 (Android 注释里写死的, 此处照搬):
 *   - 三个选项始终显示(影响数量仅提示, 不改变可选项)
 *   - 数据源 = 当前实际生效作息 + 用户本次编辑 (不回退导入快照)
 *   - 点选仅记录待执行策略, 不写库; 下次保存才执行
 *   - 弹窗外点按 / 「取消」= 仅撤销本次作息改动, 其他字段草稿保留
 */
import { colors } from '../theme/Theme';

/**
 * 作息改动作用域策略 — 等同 Android
 * ui/screen/schedule/ScheduleEditPolicyState.kt 的 SchedulePolicy 枚举。
 *
 * NONE        未发生 / 已清空 (默认态, 也用于「取消」和「选择后再次改作息」)
 * DETACH_COPY 改本表作息: 用草稿写本表内置作息 + 解绑共享表
 * CREATE_NEW  以草稿新建同名独立作息表 + 改绑到新表
 * SYNC        把草稿写回共享作息表 (影响所有绑定它的课表)
 */
export enum SchedulePolicy {
  NONE,
  DETACH_COPY,
  CREATE_NEW,
  SYNC
}

@Component
export struct ScheduleConflictBottomSheet {
  /** 共享作息表名称 */
  @Prop periodTableName: string = '';
  /** 绑定到该作息表的全部课表数 (含当前表本身)。<2 = 仅有当前表 */
  @Prop boundTableCount: number = 0;
  /** 是否显示 */
  @Prop visible: boolean = false;
  /** 深色模式 */
  @Prop isDark: boolean = false;
  /** 选择策略回调 — 只登记策略, 不写库 */
  onSelect?: (policy: SchedulePolicy) => void;
  /** 取消回调 — 撤销本次作息改动, 其他字段草稿保留 */
  onCancel?: () => void;

  /** 另有几张课表绑定(不含当前表) */
  private otherCount(): number {
    return Math.max(this.boundTableCount - 1, 0);
  }

  /** 摘要尾部文案 */
  private summaryTail(): string {
    const rm = getContext(this).resourceManager;
    return this.otherCount() === 0
      ? rm.getStringSync($r('app.string.schedule_conflict_dialog_summary_only_this'))
      : rm.getStringSync($r('app.string.schedule_conflict_dialog_summary_other_count', this.otherCount()));
  }

  /** 同步选项的副标题 */
  private syncSub(): string {
    const rm = getContext(this).resourceManager;
    return this.otherCount() === 0
      ? rm.getStringSync($r('app.string.schedule_conflict_option_sync_sub_only'))
      : rm.getStringSync($r('app.string.schedule_conflict_option_sync_sub_other', this.otherCount()));
  }

  private select(policy: SchedulePolicy): void {
    if (this.onSelect) {
      this.onSelect(policy);
    }
  }

  private cancel(): void {
    if (this.onCancel) {
      this.onCancel();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (!this.visible) {
        Blank();
      } else {
        // 遮罩在最底层 — 点击空白 = 「取消」(仅撤销本次作息改动)
        Column()
          .width('100%').height('100%')
          .onClick(() => { this.cancel(); });

        // 弹层内容
        Column() {
          Text($r('app.string.schedule_conflict_dialog_title'))
            .fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%');

          Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_dialog_summary', this.periodTableName, this.summaryTail())))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%')
            .margin({ top: 8 });

          // ── 三个选项始终显示, 影响数量只做提示, 不改变可选项 ──
          this.ConflictOptionBuilder(
            getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_detach_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_detach_sub')),
            () => { this.select(SchedulePolicy.DETACH_COPY); });

          this.ConflictOptionBuilder(
            getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_create_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_create_sub')),
            () => { this.select(SchedulePolicy.CREATE_NEW); });

          this.ConflictOptionBuilder(
            getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_sync_title', this.periodTableName)),
            this.syncSub(),
            () => { this.select(SchedulePolicy.SYNC); });

          // 「取消」= 撤销本次作息改动, 其他字段草稿保留
          Row() {
            Text($r('app.string.cancel'))
              .fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSecondaryContainer);
          }
          .width('100%')
          .height(48)
          .justifyContent(FlexAlign.Center)
          .borderRadius(16)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .margin({ top: 20 })
          .onClick(() => { this.cancel(); });
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 20, bottom: 32 })
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 });
      }
    }
    .width('100%').height('100%')
    .backgroundColor('#40000000');
  }

  @Builder
  ConflictOptionBuilder(title: string, subtitle: string, onClick: () => void) {
    Column() {
      Text(title)
        .fontSize(15)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%');

      Text(subtitle)
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%')
        .margin({ top: 2 });
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .borderRadius(16)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .margin({ top: 8 })
    .onClick(onClick);
  }
}
