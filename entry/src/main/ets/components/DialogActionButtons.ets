/**
 * DialogActionButtons — 弹窗动作按钮行 (全 app 弹窗 confirm/dismiss 唯一入口)
 * 1:1 翻译 ui/component/DialogActionButtons.kt (302L 布局分支)
 * 布局策略翻译 util/DialogButtonsLayoutPolicy.kt (68L) + 桥接默认字号 (:74-83)
 *
 * 语义与 Kotlin 一致: 确认键 primary 色块 (destructive -> errorContainer),
 * 取消/第三键 secondaryContainer 色块 (thirdDestructive -> errorContainer)
 * (DialogActionButtons.kt:49-51 与 :116-149); 布局自适应: 行宽够 -> 一行(按必需宽比例
 * 分配权重, 短键少占长键多占), 不够 -> 整组降级竖排全宽, 任何情况不截断文字 (kt:53-55)。
 * 按钮顺序: 取消 -> 第三 -> 确认 (kt:152)。
 *
 * Android 消费方 (grep 实测, 18 处): CopyNameDialog / ColorPickerDialog / DateTimePickers /
 * WidgetEditScrollSection / ImportSheet / ExitDraftState / JwImportActivity /
 * OccurrenceSaveDialogs / AddCourseScreen / OccurrenceEditor / CalendarImportDialog(:119) /
 * CustomThemeEditorScreen / ScheduleConflictBottomSheet / PeriodTableEditScreen /
 * EditTableScreen / HolidaySettingsScreen / ReminderScreen / UpdateChangelogDialog(:136/:183)。
 * 鸿蒙端本次接线: UpdateChangelogDialog.ets / CalendarImportDialog.ets / CourseDetailSheet.ets。
 *
 * 平台差异 (如实记录):
 *   - LiquidGlass 原生分支 (kt:89-96/197-251) 为 Android 玻璃形态专属, 鸿蒙无该形态, 不移植。
 *   - Compose BoxWithConstraints 同步量宽; ArkUI 用 onAreaChange 异步取宽, 首帧按
 *     "放得下"(横排) 处理, 避免常见两短键场景闪竖排。
 *   - 按钮高度/形状走 Android 全局按钮档: regularHeight 48dp (Theme.kt:410),
 *     形状 shapes.large = 16 (Theme.kt:344, :412-413), 字号 labelLarge 14 + Medium (kt:296-297)。
 */
import { colors } from '../theme/Theme';

/** M3 Button 默认水平 contentPadding = 24dp×2 + 余量 (DialogButtonsLayoutPolicy.kt:16) */
const BUTTON_H_PADDING_DP: number = 32;
/** 按钮间距 (DialogButtonsLayoutPolicy.kt:19) */
export const ROW_GAP_DP: number = 8;
/** labelLarge 14sp -> CJK 单字约 14dp (DialogActionsLayoutPolicyBridge.kt:75) */
const LABEL_LARGE_FONT_DP_PER_CJK_CHAR: number = 14;

/** 单键文字宽估算 = 字符数 × 单字宽 + 水平内边距 (DialogButtonsLayoutPolicy.kt:22-23) */
function buttonTextWidth(label: string): number {
  return label.length * LABEL_LARGE_FONT_DP_PER_CJK_CHAR + BUTTON_H_PADDING_DP;
}

/** 行宽够不够容纳整组按钮 (DialogButtonsLayoutPolicy.kt:29-40) */
export function dialogButtonsFitInRow(labels: string[], availableWidthDp: number): boolean {
  if (labels.length === 0) {
    return true;
  }
  let totalNeeded: number = 0;
  for (let i = 0; i < labels.length; i++) {
    totalNeeded += buttonTextWidth(labels[i]);
  }
  totalNeeded += (labels.length - 1) * ROW_GAP_DP;
  return totalNeeded <= availableWidthDp;
}

/** 归一化权重 = 必需宽 / 总必需宽, 权重比必须等于宽度需求比 (DialogButtonsLayoutPolicy.kt:58-67) */
export function dialogButtonWeights(labels: string[]): number[] {
  const widths: number[] = [];
  let total: number = 0;
  for (let i = 0; i < labels.length; i++) {
    const w: number = buttonTextWidth(labels[i]);
    widths.push(w);
    total += w;
  }
  const out: number[] = [];
  if (total <= 0 || widths.length === 0) {
    const even: number = 1.0 / Math.max(widths.length, 1);
    for (let i = 0; i < widths.length; i++) {
      out.push(even);
    }
    return out;
  }
  for (let i = 0; i < widths.length; i++) {
    out.push(widths[i] / total);
  }
  return out;
}

/** 色块按钮 (kt:269-302 BlockButton): 高度/形状/字号全部走全局按钮档 */
@Component
struct DialogBlockButton {
  @Prop text: string = '';
  @Prop container: string = '';
  @Prop content: string = '';
  /** 命名避开 ArkUI 内建 enabled 属性 (属性名与通用属性方法冲突会编译失败) */
  @Prop btnEnabled: boolean = true;
  onTap?: () => void;

  build() {
    Button(this.text)
      .height(48)                    // SleepyTheme.Buttons.regularHeight = 48dp (Theme.kt:410)
      .fontSize(14)                  // labelLarge 14 (kt:296)
      .fontWeight(FontWeight.Medium) // kt:297
      .fontColor(this.content)
      .backgroundColor(this.container)
      .borderRadius(16)              // SleepyTheme.Buttons.shape = shapes.large = 16 (Theme.kt:344/412)
      .enabled(this.btnEnabled)
      .onClick((): void => {
        if (this.onTap) {
          this.onTap();
        }
      })
  }
}

@Component
export struct DialogActionButtons {
  @Prop confirmText: string = '';
  onConfirm?: () => void;
  /** 空串 = 无取消键 (kt:71 dismissText 可空) */
  @Prop dismissText: string = '';
  onDismiss?: () => void;
  /** 空串 = 无第三键 (kt:73 thirdText 可空) */
  @Prop thirdText: string = '';
  onThird?: () => void;
  /** 危险确认 -> 确认键 errorContainer (kt:50) */
  @Prop destructive: boolean = false;
  /** 第三键破坏性 -> errorContainer (kt:51) */
  @Prop thirdDestructive: boolean = false;
  @Prop confirmEnabled: boolean = true;
  @Prop dismissEnabled: boolean = true;
  @Prop thirdEnabled: boolean = true;
  @Prop isDark: boolean = false;

  @State private containerWidth: number = 0;

  private labels(): string[] {
    const out: string[] = [];
    if (this.dismissText.length > 0) {
      out.push(this.dismissText);
    }
    if (this.thirdText.length > 0) {
      out.push(this.thirdText);
    }
    out.push(this.confirmText);
    return out;
  }

  private horizontal(): boolean {
    // 首帧宽度未知按"放得下"处理 (头注释平台差异)
    if (this.containerWidth <= 0) {
      return true;
    }
    return dialogButtonsFitInRow(this.labels(), this.containerWidth);
  }

  private dismissWeight(): number {
    if (this.dismissText.length === 0) {
      return 1;
    }
    return dialogButtonWeights(this.labels())[0];
  }

  private thirdWeight(): number {
    if (this.thirdText.length === 0) {
      return 1;
    }
    return dialogButtonWeights(this.labels())[this.dismissText.length > 0 ? 1 : 0];
  }

  private confirmWeight(): number {
    return dialogButtonWeights(this.labels())[this.labels().length - 1];
  }

  build() {
    Column() {
      if (this.horizontal()) {
        Row({ space: ROW_GAP_DP }) {
          if (this.dismissText.length > 0) {
            DialogBlockButton({
              text: this.dismissText,
              container: colors(this.isDark).secondaryContainer,
              content: colors(this.isDark).onSecondaryContainer,
              btnEnabled: this.dismissEnabled,
              onTap: (): void => {
                if (this.onDismiss) {
                  this.onDismiss();
                }
              }
            })
              .layoutWeight(this.dismissWeight())
          }
          if (this.thirdText.length > 0) {
            DialogBlockButton({
              text: this.thirdText,
              container: this.thirdDestructive
                ? colors(this.isDark).errorContainer
                : colors(this.isDark).secondaryContainer,
              content: this.thirdDestructive
                ? colors(this.isDark).onErrorContainer
                : colors(this.isDark).onSecondaryContainer,
              btnEnabled: this.thirdEnabled,
              onTap: (): void => {
                if (this.onThird) {
                  this.onThird();
                }
              }
            })
              .layoutWeight(this.thirdWeight())
          }
          DialogBlockButton({
            text: this.confirmText,
            container: this.destructive
              ? colors(this.isDark).errorContainer
              : colors(this.isDark).primary,
            content: this.destructive
              ? colors(this.isDark).onErrorContainer
              : colors(this.isDark).onPrimary,
            btnEnabled: this.confirmEnabled,
            onTap: (): void => {
              if (this.onConfirm) {
                this.onConfirm();
              }
            }
          })
            .layoutWeight(this.confirmWeight())
        }
        .width('100%')
      } else {
        // 竖排降级: 全宽按钮上下堆叠, 文字必然完整; 顺序 = 取消 -> 第三 -> 确认 (kt:152-191)
        Column({ space: ROW_GAP_DP }) {
          if (this.dismissText.length > 0) {
            DialogBlockButton({
              text: this.dismissText,
              container: colors(this.isDark).secondaryContainer,
              content: colors(this.isDark).onSecondaryContainer,
              btnEnabled: this.dismissEnabled,
              onTap: (): void => {
                if (this.onDismiss) {
                  this.onDismiss();
                }
              }
            })
              .width('100%')
          }
          if (this.thirdText.length > 0) {
            DialogBlockButton({
              text: this.thirdText,
              container: this.thirdDestructive
                ? colors(this.isDark).errorContainer
                : colors(this.isDark).secondaryContainer,
              content: this.thirdDestructive
                ? colors(this.isDark).onErrorContainer
                : colors(this.isDark).onSecondaryContainer,
              btnEnabled: this.thirdEnabled,
              onTap: (): void => {
                if (this.onThird) {
                  this.onThird();
                }
              }
            })
              .width('100%')
          }
          DialogBlockButton({
            text: this.confirmText,
            container: this.destructive
              ? colors(this.isDark).errorContainer
              : colors(this.isDark).primary,
            content: this.destructive
              ? colors(this.isDark).onErrorContainer
              : colors(this.isDark).onPrimary,
            btnEnabled: this.confirmEnabled,
            onTap: (): void => {
              if (this.onConfirm) {
                this.onConfirm();
              }
            }
          })
            .width('100%')
        }
        .width('100%')
      }
    }
    .width('100%')
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      this.containerWidth = newArea.width as number;
    })
  }
}
