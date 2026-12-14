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
 *
 * LiquidGlass 分支 (kt:89-96 → NativeDialogActionButtons kt:197-251):
 *   dockTheme === liquid_glass 时走原生 alert 动作组几何:
 *   NativeGlassAlertActionMetrics (GlassOverlayContent.kt:85-91): inset 16 / gap 8 /
 *   minHeight 48 / hContentPadding 12 / vContentPadding 8;
 *   文字 labelLarge.copy(17sp/21lh/Medium/Center) (nativeGlassAlertActionTextStyle :93-96);
 *   单键 = NativeGlassAlertActionButton (:331-377): CircleShape 胶囊,
 *   容器 actionColor@0.12 / 字 actionColor (destructive → error, 否则 primary);
 *   布局 = labels>2 或任一实测文字宽 > (maxWidth−32−8×(n−1))/n−24 → 全宽竖排,
 *   否则两短键等宽横排 (kt:216-227); 组自带 inset 16 (kt:262-325)。
 *
 * 平台差异 (如实记录):
 *   - Compose BoxWithConstraints 同步量宽; ArkUI 用 onAreaChange 异步取宽, 首帧按
 *     "放得下"(横排) 处理, 避免常见两短键场景闪竖排。
 *   - Material 按钮高度/形状走 Android 全局按钮档: regularHeight 48dp (Theme.kt:410),
 *     形状 shapes.large = 16 (Theme.kt:344, :412-413), 字号 labelLarge 14 + Medium (kt:296-297)。
 */
import { colors } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';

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
  /** kt:88 growWithContent: min48 可换行长高; false = 定高 48 单行 */
  @Prop grow: boolean = false;
  onTap?: () => void;

  build() {
    if (this.grow) {
      Button(this.text)
        .constraintSize({ minHeight: 48 }) // heightIn(min = regularHeight) (kt:283-284)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.content)
        .backgroundColor(this.container)
        .borderRadius(16)
        .enabled(this.btnEnabled)
        .onClick((): void => {
          if (this.onTap) {
            this.onTap();
          }
        })
    } else {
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
}

/** glass 单键 (NativeGlassAlertActionButton kt:331-377): 胶囊 + actionColor@0.12 底 + 17/21 Medium */
@Component
struct NativeGlassBlockButton {
  @Prop text: string = '';
  @Prop actionColor: string = '';
  @Prop btnEnabled: boolean = true;
  onTap?: () => void;

  build() {
    Button() {
      Text(this.text)
        .fontSize(17)
        .lineHeight(21)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.actionColor)
    }
    .constraintSize({ minHeight: 48 })       // NativeGlassAlertActionMetrics.minHeight
      .backgroundColor(withAlpha(this.actionColor, 0.12))
      .borderRadius(24)                        // CircleShape 胶囊 (min48 → r=h/2=24)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 }) // h12 v8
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
  /** kt:88 growWithContent — 命名等自适应表单允许换行长高 (min48), 既有弹窗保持定高 */
  @Prop growWithContent: boolean = false;

  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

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

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  private glassActionColor(destructive: boolean): string {
    return destructive ? colors(this.isDark).error : colors(this.isDark).primary;
  }

  /**
   * glass 竖排判定 (kt:216-227): labels>2 或任一标签实测 shaped 宽 >
   * (maxWidth − inset×2 − gap×(n−1))/n − hContentPadding×2。
   * 首帧宽度未知按横排处理 (同 Material 分支平台差异口径)。
   */
  private glassStacked(): boolean {
    const labels: string[] = this.labels();
    if (labels.length > 2) {
      return true;
    }
    if (this.containerWidth <= 0) {
      return false;
    }
    // onAreaChange 回传的是含 padding 的外框宽; 组内容可用宽 = 外框 − inset×2
    const contentWidth: number = this.containerWidth - 16 * 2;
    const labelSpace: number =
      (contentWidth - 8 * (labels.length - 1)) / labels.length - 12 * 2;
    const mu = this.getUIContext().getMeasureUtils();
    for (let i = 0; i < labels.length; i++) {
      const measured: SizeOptions = mu.measureTextSize({
        textContent: labels[i],
        fontSize: 17,
        fontWeight: FontWeight.Medium
      });
      if (px2vp(Number(measured.width)) > labelSpace) {
        return true;
      }
    }
    return false;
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
      if (this.glass()) {
        // 原生 alert 动作组: 组自带 inset16 / gap8 (NativeGlassAlertActionGroup kt:262-325)
        if (this.glassStacked()) {
          Column({ space: 8 }) {
            if (this.dismissText.length > 0) {
              NativeGlassBlockButton({
                text: this.dismissText,
                actionColor: colors(this.isDark).primary,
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
              NativeGlassBlockButton({
                text: this.thirdText,
                actionColor: this.glassActionColor(this.thirdDestructive),
                btnEnabled: this.thirdEnabled,
                onTap: (): void => {
                  if (this.onThird) {
                    this.onThird();
                  }
                }
              })
                .width('100%')
            }
            NativeGlassBlockButton({
              text: this.confirmText,
              actionColor: this.glassActionColor(this.destructive),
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
        } else {
          // 两短键等宽横排 (equalCells kt:288-299): cellWidth = (w−32−8)/n
          Row({ space: 8 }) {
            if (this.dismissText.length > 0) {
              NativeGlassBlockButton({
                text: this.dismissText,
                actionColor: colors(this.isDark).primary,
                btnEnabled: this.dismissEnabled,
                onTap: (): void => {
                  if (this.onDismiss) {
                    this.onDismiss();
                  }
                }
              })
                .layoutWeight(1)
            }
            if (this.thirdText.length > 0) {
              NativeGlassBlockButton({
                text: this.thirdText,
                actionColor: this.glassActionColor(this.thirdDestructive),
                btnEnabled: this.thirdEnabled,
                onTap: (): void => {
                  if (this.onThird) {
                    this.onThird();
                  }
                }
              })
                .layoutWeight(1)
            }
            NativeGlassBlockButton({
              text: this.confirmText,
              actionColor: this.glassActionColor(this.destructive),
              btnEnabled: this.confirmEnabled,
              onTap: (): void => {
                if (this.onConfirm) {
                  this.onConfirm();
                }
              }
            })
              .layoutWeight(1)
          }
          .width('100%')
        }
      } else if (this.horizontal()) {
        Row({ space: ROW_GAP_DP }) {
          if (this.dismissText.length > 0) {
            DialogBlockButton({
              text: this.dismissText,
              container: colors(this.isDark).secondaryContainer,
              content: colors(this.isDark).onSecondaryContainer,
              btnEnabled: this.dismissEnabled,
              grow: this.growWithContent,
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
              grow: this.growWithContent,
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
            grow: this.growWithContent,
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
              grow: this.growWithContent,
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
              grow: this.growWithContent,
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
            grow: this.growWithContent,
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
    .padding(this.glass() ? 16 : 0)
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      this.containerWidth = newArea.width as number;
    })
  }
}
