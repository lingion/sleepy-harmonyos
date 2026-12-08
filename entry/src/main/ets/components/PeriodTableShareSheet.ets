/**
 * PeriodTableShareSheet — 作息表分享格式选择底部弹窗
 *
 * 对齐 Android ui/component/PeriodTableShareSheet.kt (100 行)
 *
 * Android 端两个条目, 选完走系统分享面板 (Intent.ACTION_SEND + createChooser):
 *   1. Sleepy 原生格式 — 纯 P 区块文本, 其他 Sleepy 粘贴导入 → T9 纯作息路径吃回
 *   2. JSON 格式 — 节次时间数据通用形态 (WakeUp timeList 语义), 同样可被吃回
 * 条目视觉复用 ExportScreen.ExportItem; 选完即走系统分享, 弹窗保持展开
 * (与 ShareScheduleSheet 行为一致, 由用户返回键/点外部关闭)。
 *
 * 鸿蒙端的分享通道:
 *   Android 的 ACTION_SEND 文本分享在鸿蒙对应 @kit.ShareKit 的 systemShare
 *   (ShareController.show 拉起系统分享面板)。本组件用 systemShare.SharedRecord
 *   带 general.plain-text 类型 + content 文本 + title 作息表名, 交给系统面板。
 *   若设备不支持 systemShare (SystemCapability.Collaboration.SystemShare 缺失),
 *   降级到剪贴板 — 与 ExportPage.copyExportText 的口径一致, 并如实提示。
 */
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { PeriodTableExport, exportPeriodTableShareText, exportPeriodTableJson } from '../parser/SleepyNativeExporter';
import { colors } from '../theme/Theme';

@Component
export struct PeriodTableShareSheet {
  /** 目标作息表 */
  @Prop periodTable: PeriodTableExport | null = null;
  /** 是否显示 */
  @Prop visible: boolean = false;
  /** 深色模式 */
  @Prop isDark: boolean = false;
  /** 关闭回调 */
  onDismiss?: () => void;

  private busy: boolean = false;

  /** 关闭弹窗 */
  private hide(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  /** 降级通道 — 复制到系统剪贴板 */
  private async copyToClipboard(content: string, successMsg: string): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createPlainTextData(content);
      await pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: successMsg });
    } catch (e) {
      console.error('[PeriodTableShareSheet] copyToClipboard failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_copy_failed')) });
    }
  }

  /**
   * 调起系统分享面板 — 对齐 Android shareText() 的 ACTION_SEND。
   * systemShare 不可用时降级到剪贴板, 不谎称已调起分享面板。
   */
  private async shareText(content: string, title: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const record: systemShare.SharedRecord = {
        utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
        content: content,
        title: title
      };
      const sharedData: systemShare.SharedData = new systemShare.SharedData(record);
      const controller: systemShare.ShareController = new systemShare.ShareController(sharedData);
      await controller.show(ctx, {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DETAIL
      });
    } catch (e) {
      console.error('[PeriodTableShareSheet] shareText failed', e);
      await this.copyToClipboard(content, getContext(this).resourceManager.getStringSync($r('app.string.cmp_copied_clipboard')));
    } finally {
      this.busy = false;
    }
  }

  /** 1. Sleepy 原生格式 — 纯作息分享文本 */
  private async shareNative(): Promise<void> {
    if (this.periodTable === null) {
      return;
    }
    await this.shareText(exportPeriodTableShareText(this.periodTable), this.periodTable.name);
  }

  /** 2. JSON 格式 — 节次时间数据通用形态 */
  private async shareJson(): Promise<void> {
    if (this.periodTable === null) {
      return;
    }
    await this.shareText(exportPeriodTableJson(this.periodTable), this.periodTable.name);
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          Text($r('app.string.period_table_share_sheet_title'))
            .fontSize(14).fontWeight(600)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 });

          this.ExportItem($r('app.media.ic_star'), getContext(this).resourceManager.getStringSync($r('app.string.period_table_share_native_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.period_table_share_native_sub')), () => { this.shareNative(); });
          this.Divider();
          this.ExportItem($r('app.media.ic_code'), getContext(this).resourceManager.getStringSync($r('app.string.period_table_share_json_title')),
            getContext(this).resourceManager.getStringSync($r('app.string.period_table_share_json_sub')), () => { this.shareJson(); });
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 })
        .padding({ bottom: 24 });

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

  @Builder
  Divider() {
    Row() {
    Row() {
      Row().width('100%').height(0.5)
        .backgroundColor(colors(this.isDark).outlineVariant).opacity(0.3);
    }
    }
    .width('100%').padding({ left: 16, right: 16 });
  }

  @Builder
  ExportItem(icon: Resource, title: string, subtitle: string, onClick: () => void) {
    Row() {
      Row() {
        Image(icon).width(23).height(23).fillColor(colors(this.isDark).onPrimaryContainer);
      }
      .width(44).height(44).borderRadius(12)
      .backgroundColor(colors(this.isDark).primaryContainer)
      .justifyContent(FlexAlign.Center);

      Column() {
          Text(title).fontSize(14).fontWeight(600)
          .fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }
      .layoutWeight(1).margin({ left: 12 }).alignItems(HorizontalAlign.Start);
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .onClick(onClick);
  }
}
