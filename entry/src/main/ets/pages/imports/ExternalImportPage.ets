/**
 * ExternalImportPage — 外部 app 打开课表文件时的落地页(对齐 Android ImportReceiverActivity)
 *
 * Android 通路:
 *   外部 app(文件管理器 / 邮件附件 / 别的课表 app)用 ACTION_VIEW 打开 json 课表
 *   → ImportReceiverActivity 读 URI 内容 → 挂到 MainActivity.pendingImportText
 *   → MainActivity 里的 ImportSheet 读到文本就自动弹导入预览 → 用户一键确认
 *
 * 鸿蒙通路:
 *   外部 app 用 ohos.want.action.viewData 打开课表文件 → want.uri 进 entryability/ExternalImport.ets
 *   的 URI 槽; 系统分享面板用 ohos.want.action.sendData 分享课表文本 → Share Kit SharedRecord
 *   的 content/uri 进同一模块的文本槽/URI 槽(两条通道见 ExternalImport.ets 头注释)。
 *   → EntryAbility 推本页 → 本页按「文本优先、URI 其次」取走内容 → 交给 ImportSheet 弹导入预览
 *
 * 读文件/读分享的活儿在 ExternalImport.ets 里(对应 Android ImportReceiverActivity 读 URI),
 * 本页只负责: 取内容 → (URI 时读文本) → 交给 ImportSheet → 处理完成/失败后的导航。
 */
import { common } from '@kit.AbilityKit';
import { router, promptAction } from '@kit.ArkUI';
import { ImportSheet } from '../../components/ImportSheet';
import { colors, STORAGE_KEY_IS_DARK } from '../../theme/Theme';
import { WidgetUpdater } from '../../widgets/WidgetUpdater';
import { takePendingExternalImportText, takePendingExternalImportUri, readExternalImportText } from '../../entryability/ExternalImport';

/** 教务直连页的路由地址 — 外部导入弹窗里点「教务直连」要跳过去 */
const JW_IMPORT_PAGE_URL: string = 'pages/imports/JwImportPage';

@Entry
@Component
struct ExternalImportPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  /** 深色模式 — 导入弹窗要跟随全局主题 */
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  /** 读到的课表文本 — 交给 ImportSheet 后由它弹导入预览 */
  @State externalText: string = '';
  /** 读文件失败时的提示 */
  @State errorMsg: string = '';
  /** 是否还在读文件 */
  @State reading: boolean = true;
  /** 导入面板登记的返回键处理: 先关面板里的弹窗, 没有弹窗才退页 */
  private sheetBackHandler: (() => boolean) | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      // 分享面板直接送来的文本优先, 其次「打开方式」给到的文件 URI
      const sharedText: string = takePendingExternalImportText();
      if (sharedText.length > 0) {
        // Android ImportSheet.kt:1653-1663 — WakeUP 分享口令窄窗判别 + 在线拉取:
        // looksLikeShareCode(JSON/ICS/HTML 等离线形态不可能命中) → 两段官方请求 →
        // WakeUp JSON → 喂既有 ScheduleParser.parseWakeUpJson 离线分支。
        // 口令、签名与 token 不落日志。
        this.externalText = sharedText;
        return;
      }
      const uri: string = takePendingExternalImportUri();
      if (uri.length === 0) {
        this.errorMsg = getContext(this).resourceManager.getStringSync($r('app.string.pg_no_import_content'));
        this.reading = false;
        return;
      }
      const text: string = await readExternalImportText(uri);
      this.externalText = text;
    } catch (e) {
      console.error('[ExternalImportPage] read external file failed: ' + String(e));
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally {
      this.reading = false;
    }
  }

  onBackPress(): boolean {
    return this.sheetBackHandler !== null && this.sheetBackHandler();
  }

  /** 返回上一页 — 回到课表首页 */
  private goBack(): void {
    try {
      this.getUIContext().getRouter().back();
    } catch (e) {
      console.error('[ExternalImportPage] go back failed: ' + String(e));
    }
  }

  /** 导入完成 — 刷新小组件后回上一页(课表页靠数据观察者自动刷新) */
  private onImported(): void {
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error('[ExternalImportPage] refresh widgets failed: ' + e.message);
    });
    this.goBack();
  }

  /** 弹窗里点了「教务直连」 — 关掉本页, 去教务直连页 */
  private onJwImport(): void {
    // 先退页再延时推页会赶在退场动画里, 有时两步都落空; 直接替换当前页
    router.replaceUrl({ url: JW_IMPORT_PAGE_URL }).catch((e: Error): void => {
      console.error('[ExternalImportPage] open jw import page failed: ' + e.message);
    });
  }

  build() {
    Column() {
      if (this.reading) {
        Column({ space: 12 }) {
          LoadingProgress().width(48).height(48).color(colors(this.isDark).primary);
          Text($r('app.string.pg_reading_file')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
        }.width('100%').height('100%').justifyContent(FlexAlign.Center);
      } else if (this.errorMsg.length > 0) {
        // 读不出来就不弹任何导入框, 只提示一句(对齐 Android ImportReceiverActivity 的容错姿态)
        Column({ space: 16 }) {
          Text($r('app.string.pg_cannot_open_file')).fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface);
          Text(this.errorMsg).fontSize(13).textAlign(TextAlign.Center)
            .fontColor(colors(this.isDark).onSurfaceVariant);
          Button($r('app.string.back')).backgroundColor(colors(this.isDark).primary).fontColor(colors(this.isDark).onPrimary)
            .onClick(() => { this.goBack(); });
        }.width('100%').height('100%').justifyContent(FlexAlign.Center).padding(24);
      } else {
        Row() {
          Stack() {
            Image($r('app.media.ic_arrow_back')).width(24).height(24).fillColor(colors(this.isDark).onBackground);
          }.width(48).height(48).onClick((): void => { this.goBack(); });
          Text($r('app.string.create_table_title')).fontSize(22).fontWeight(FontWeight.Normal)
            .fontColor(colors(this.isDark).onBackground).layoutWeight(1).margin({ left: 8 })
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
        }.width('100%').height(64).padding({ left: 4, right: 4 });
        // 文本交给 ImportSheet — 它读到 externalText 变化就自动弹导入预览
        ImportSheet({
          visible: true,
          isDark: this.isDark,
          externalText: this.externalText,
          // 新建课表语义 — 对齐 Android AddTableScreen 的 addingCourses = false
          addingCourses: false,
          registerBackHandler: (handler: () => boolean): void => { this.sheetBackHandler = handler; },
          onDismiss: () => { this.goBack(); },
          onCreateNewTable: () => {
            router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: 0 } }).catch((e: Error): void => {
              console.error('[ExternalImportPage] open table page failed: ' + e.message);
            });
          },
          onJwImport: () => { this.onJwImport(); },
          onImported: () => { this.onImported(); }
        }).layoutWeight(1);
      }
    }
    .width('100%')
    .height('100%').backgroundColor(colors(this.isDark).background);
  }
}
