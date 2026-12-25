/**
 * ImportDraftSheet — 导入草稿箱列表弹层 (平台专有 UI: 7eacabfde 中无对应 Android Composable)
 *
 * Android 端草稿是数据层能力 (import_drafts 表 / ImportDraftDao / ImportDraftRepository,
 * issue#39), 没有独立的草稿列表弹层 UI; 因此本组件不对照 Android UI 结构, 仅保留数据语义。
 * 壳统一用 M3 ModalBottomSheet 三件套 (与 ShareScheduleSheet/CourseDetailSheet 同款,
 * M3 rc01 字节码): scrim 0.32 (#52000000) + surfaceContainerLow + 顶角 extraLarge28
 * + DragHandle 32×4 r28 onSurfaceVariant@0.4 上下 22。
 * 排版 token: 标题 titleMedium(16/24) SemiBold600 (同 ShareScheduleSheet 标题行),
 * 行标题 bodyLarge(16/24)、行详情 bodySmall(12/16)、空态 bodyMedium(14/20)。
 *
 * UI-only 表示: 每行 草稿名 + 详情(课程数) + 恢复/删除两图标钮。
 * 持久化属于调用方 (ImportSheet 经 ScheduleRepository 读写 import_drafts 表)。
 */
import { colors, SleepyTypography } from '../theme/Theme';
import { withAlpha } from '../utils/HolidayGrey';
import { SettingsLayout } from './SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from './DockThemeSelector';
import {
  sheetScrim, sheetBackground, sheetBottomRadius, sheetGlassOuterInset, sheetTopRadius
} from './GlassDialogShell';

/** 草稿行 UI 表示 — 对齐 Android ImportDraft data class */
export interface ImportDraftItem {
  id: string;
  name: string;
  details: string;
}

@Component
export struct ImportDraftSheet {
  @Prop visible: boolean = false;
  @Prop drafts: ImportDraftItem[] = [];
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  @Prop isDark: boolean = false;
  onRestore?: (id: string) => void;
  onDelete?: (id: string) => void;
  onDismiss?: () => void;

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (!this.visible) {
        Blank();
      } else {
        // 遮罩在底层 (点击关闭); 内容层 Block 吞掉点击, 全屏透明层不会盖住条目
        Column()
          .width('100%').height('100%')
          .backgroundColor(sheetScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
          .onClick(() => { if (this.onDismiss) this.onDismiss(); });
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
          Row() {
            // 弹层标题 — import_drafts, 22 常规
            Text($r('app.string.import_drafts'))
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .lineHeight(SleepyTypography.titleLarge.lineHeight)
              .fontWeight(FontWeight.Normal)
              .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
          }.padding({ left: 16, right: 16, top: 12, bottom: 12 });
          if (this.drafts.length === 0) {
            // 空态 — import_drafts_empty, bodyMedium(14/20), minHeight 160 居中
            Column() {
              Text($r('app.string.import_drafts_empty'))
                .fontSize(SleepyTypography.bodyMedium.fontSize)
                .lineHeight(SleepyTypography.bodyMedium.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            }
            .width('100%').height(160).justifyContent(FlexAlign.Center);
          } else {
            List({ space: 8 }) {
              ForEach(this.drafts, (draft: ImportDraftItem) => {
                ListItem() {
                  Row() {
                    Column({ space: 4 }) {
                      // 行标题 14 常规, 详情 12
                      Text(draft.name)
                        .fontSize(SettingsLayout.itemStyle.fontSize)
                        .lineHeight(SettingsLayout.itemStyle.lineHeight)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .fontColor(colors(this.isDark).onSurface);
                      Text(draft.details)
                        .fontSize(SleepyTypography.bodySmall.fontSize)
                        .lineHeight(SleepyTypography.bodySmall.lineHeight)
                        .fontColor(colors(this.isDark).onSurfaceVariant);
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1);

                    // 恢复 — import_draft_restore (primary), 48 触达盒 + 24 图标
                    Stack() {
                      Image($r('app.media.ic_refresh')).width(24).height(24)
                        .fillColor(colors(this.isDark).primary);
                    }
                    .width(48).height(48)
                    .accessibilityText($r('app.string.import_draft_restore'))
                    .onClick(() => { if (this.onRestore) this.onRestore(draft.id); });
                    // 删除 — import_draft_delete (error), 48 触达盒 + 24 图标
                    Stack() {
                      Image($r('app.media.ic_delete')).width(24).height(24)
                        .fillColor(colors(this.isDark).error);
                    }
                    .width(48).height(48)
                    .accessibilityText($r('app.string.import_draft_delete'))
                    .onClick(() => { if (this.onDelete) this.onDelete(draft.id); });
                  }
                  .width('100%').padding({ left: 16, top: 12, bottom: 12, right: 8 })
                  .borderRadius(16)
                  .backgroundColor(colors(this.isDark).surfaceContainer);
                }
              }, (draft: ImportDraftItem) => `${draft.id}|${draft.name}|${draft.details}`)
            }
            .width('100%').constraintSize({ maxHeight: 420 })
            .padding({ left: 16, right: 16 })
            .scrollBar(BarState.Off);
          }
        }
        // 液态玻璃主题: 透明模糊载体、四周留边、顶 36 底 20; 经典主题保持 surfaceContainerLow 顶角 28
        .width(`calc(100% - ${sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) * 2}vp)`)
        .margin({ bottom: sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) })
        .clip(true)
        .backgroundColor(sheetBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
        .borderRadius({
          topLeft: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), topRight: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS),
          bottomLeft: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), bottomRight: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS)
        })
        .padding({ bottom: 24 })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%');
  }
}
