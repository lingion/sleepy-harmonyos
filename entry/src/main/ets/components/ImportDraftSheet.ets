/**
 * ImportDraftSheet — 导入草稿箱列表弹层 (平台专有 UI: 7eacabfde 中无对应 Android Composable)
 *
 * Android 端草稿是数据层能力 (import_drafts 表 / ImportDraftDao / ImportDraftRepository,
 * issue#39), 没有独立的草稿列表弹层 UI; 因此本组件不对照 Android UI 结构, 仅保留数据语义。
 *
 * UI-only 表示: 每行 草稿名 + 详情(课程数) + 恢复/删除两图标钮。
 * 持久化属于调用方 (ImportSheet 经 ScheduleRepository 读写 import_drafts 表)。
 */
import { colors } from '../theme/Theme';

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
  @Prop isDark: boolean = false;
  onRestore?: (id: string) => void;
  onDelete?: (id: string) => void;
  onDismiss?: () => void;

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          Column() {
            // 标题 — import_drafts
            Text($r('app.string.import_drafts')).fontSize(20).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%').padding({ left: 20, top: 20, bottom: 16 });
            if (this.drafts.length === 0) {
              // 空态 — import_drafts_empty (minHeight 160 居中, 对齐 Android)
              Column() {
                Text($r('app.string.import_drafts_empty')).fontSize(15)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%').height(160).justifyContent(FlexAlign.Center);
            } else {
              List({ space: 8 }) {
                ForEach(this.drafts, (draft: ImportDraftItem) => {
                  ListItem() {
                    Row() {
                      Column() {
                        Text(draft.name).fontSize(15).fontWeight(FontWeight.Medium)
                          .fontColor(colors(this.isDark).onSurface);
                        Text(draft.details).fontSize(13)
                          .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1);

                      // 恢复 — import_draft_restore (primary)
                      Image($r('app.media.ic_refresh')).width(22).height(22).fillColor(colors(this.isDark).primary)
                        .onClick(() => { if (this.onRestore) this.onRestore(draft.id); });
                      // 删除 — import_draft_delete (error)
                      Image($r('app.media.ic_delete')).width(22).height(22)
                        .fillColor(colors(this.isDark).error)
                        .margin({ left: 16 })
                        .onClick(() => { if (this.onDelete) this.onDelete(draft.id); });
                    }
                    .width('100%').padding({ left: 16, top: 12, bottom: 12, right: 8 })
                    .borderRadius(16)
                    .backgroundColor(colors(this.isDark).surfaceContainer);
                  }
                }, (draft: ImportDraftItem) => draft.id)
              }
              .width('100%').constraintSize({ maxHeight: 420 });
            }
          }
          .width('92%').padding({ bottom: 20 })
          .backgroundColor(colors(this.isDark).surface)
          .borderRadius({ topLeft: 24, topRight: 24 })
          .alignItems(HorizontalAlign.Start);
        }
        .width('100%').alignItems(HorizontalAlign.Center)
        .onClick(() => { if (this.onDismiss) this.onDismiss(); });
      }
    }
    .width('100%').height('100%')
    .backgroundColor(this.visible ? '#40000000' : Color.Transparent)
    .alignContent(Alignment.Bottom)
    .hitTestBehavior(this.visible ? HitTestMode.Default : HitTestMode.None);
  }
}
