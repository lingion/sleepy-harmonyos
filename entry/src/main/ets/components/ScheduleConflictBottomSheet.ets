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
import { colors, SleepyTypography } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { DialogActionButtons } from './DialogActionButtons';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import { sheetGlassOuterInset, sheetTopRadius, sheetBottomRadius, sheetScrim, sheetBackground, dialogBlurOptions } from './GlassDialogShell';
import { SettingsLayout } from './SettingsLayout';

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

/** 选项卡参数 — 单对象传参, 名称与数量变化时才会刷新 */
interface ConflictOptionParams {
  title: string;
  subtitle: string;
  onClick: () => void;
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
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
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
      : rm.getStringSync($r('app.string.schedule_conflict_dialog_summary_other_count').id, this.otherCount());
  }

  /** 同步选项的副标题 */
  private syncSub(): string {
    const rm = getContext(this).resourceManager;
    return this.otherCount() === 0
      ? rm.getStringSync($r('app.string.schedule_conflict_option_sync_sub_only'))
      : rm.getStringSync($r('app.string.schedule_conflict_option_sync_sub_other').id, this.otherCount());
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

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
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
          // 横屏或大字号时放不下, 要能滚到取消按钮
          Scroll() {
            Column() {
              // M3 BottomSheetDefaults.DragHandle: 32×4, extraLarge28, onSurfaceVariant@0.4, 上下 22
              Column() {
                Row()
                  .width(32).height(4)
                  .borderRadius(28)
                  .backgroundColor(withAlpha(colors(this.isDark).onSurfaceVariant, 0.4));
              }
              .width('100%')
              .padding({ top: 22, bottom: 22 })
              .alignItems(HorizontalAlign.Center);
              // kt:80-84 title = titleMedium16 SemiBold
              Text($r('app.string.schedule_conflict_dialog_title'))
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontWeight(FontWeight.Normal)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%');

              Text(getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_dialog_summary').id, this.periodTableName, this.summaryTail()))
                .fontSize(14)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
                .margin({ top: 8 });

              // ── 三个选项始终显示, 影响数量只做提示, 不改变可选项 ──
              this.ConflictOptionBuilder({
                title: getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_detach_title')),
                subtitle: getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_detach_sub')),
                onClick: (): void => { this.select(SchedulePolicy.DETACH_COPY); }
              });

              this.ConflictOptionBuilder({
                title: getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_create_title')),
                subtitle: getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_create_sub')),
                onClick: (): void => { this.select(SchedulePolicy.CREATE_NEW); }
              });

              this.ConflictOptionBuilder({
                title: getContext(this).resourceManager.getStringSync($r('app.string.schedule_conflict_option_sync_title').id, this.periodTableName),
                subtitle: this.syncSub(),
                onClick: (): void => { this.select(SchedulePolicy.SYNC); }
              });

              // 「取消」= 撤销本次作息改动, 其他字段草稿保留
              // kt:120-127 glass = DialogActionButtons 单键 (原生 inset16 组); classic = tonal Row
              if (this.glass()) {
                DialogActionButtons({
                  confirmText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
                  onConfirm: (): void => { this.cancel(); },
                  isDark: this.isDark
                })
                  .width('100%')
                  // kt:118 Spacer20 → 组自带 inset16, 外补 4 合计 20
                  .margin({ top: 4 });
              } else {
                Row() {
                  Text($r('app.string.cancel'))
                    .fontSize(14).fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onSecondaryContainer);
                }
                .width('100%')
                .padding({ top: 14, bottom: 14 })
                .justifyContent(FlexAlign.Center)
                .borderRadius(16)
                .backgroundColor(colors(this.isDark).secondaryContainer)
                .margin({ top: 20 })
                .onClick(() => { this.cancel(); });
              }
            }
            .width('100%')
            .padding({
              left: 16, right: 16,
              // kt:78 内容 bottom 恒 32; glass 外 margin8 是光学载体之外的独立层 (kt:390)
              bottom: 32
            });
          }
          .width('100%')
          .constraintSize({ maxHeight: '100%' })
          .scrollBar(BarState.Off)
          // GlassModalBottomSheet glass: 容器透明 (kt:398) / classic surfaceContainerLow
          .backgroundColor(sheetBackground(this.glass(), this.isDark))
          .backgroundBlurStyle(this.glass() ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE, dialogBlurOptions(this.isDark))
          // glass NativeGlassSheetShape 顶36底20 (kt:412-415) / classic ExpandedShape 顶28底0
          .borderRadius({
            topLeft: sheetTopRadius(this.glass()), topRight: sheetTopRadius(this.glass()),
            bottomLeft: sheetBottomRadius(this.glass()), bottomRight: sheetBottomRadius(this.glass())
          })
          // 点卡片空白处不能穿到遮罩上当成取消
          .onClick((): void => {});
        }
        .width('100%')
        .constraintSize({ maxHeight: '100%' })
        // glass 外 padding start/end/bottom 8 (kt:390); 满宽再加外边距会超出屏幕, 所以放在外层内边距
        .padding({
          left: sheetGlassOuterInset(this.glass()), right: sheetGlassOuterInset(this.glass()),
          bottom: sheetGlassOuterInset(this.glass())
        });
      }
    }
    .width('100%').height('100%')
    .backgroundColor(sheetScrim(this.glass(), this.isDark));
  }

  @Builder
  ConflictOptionBuilder($$: ConflictOptionParams) {
    Column() {
      Text($$.title)
        .fontSize(SettingsLayout.itemStyle.fontSize)
        .lineHeight(SettingsLayout.itemStyle.lineHeight)
        .fontColor(colors(this.isDark).onSurface)
        .width('100%');

      Text($$.subtitle)
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%')
        .margin({ top: 2 });
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    // kt ConflictOption:158 — glass FlClashGlassShape(26) / classic shapes.large 16
    .borderRadius(this.glass() ? 26 : 16)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .margin({ top: 8 })
    .onClick($$.onClick);
  }
}
