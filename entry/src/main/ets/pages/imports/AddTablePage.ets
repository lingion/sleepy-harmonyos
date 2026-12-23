/**
 * AddTablePage — 新建课表导入入口。对齐 Android AddTableScreen 的全屏路由页形态。
 */
import { router } from '@kit.ArkUI';
import { ImportSheet } from '../../components/ImportSheet';
import { WidgetUpdater } from '../../widgets/WidgetUpdater';
import { colors, STORAGE_KEY_IS_DARK } from '../../theme/Theme';
import { ScheduleRepository } from '../../model/ScheduleRepository';
import { SleepyDatabase } from '../../database/SleepyDatabase';

const JW_IMPORT_PAGE_URL: string = 'pages/imports/JwImportPage';

@Entry
@Component
struct AddTablePage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @State addingCourses: boolean = false;
  @State targetTableId: number = 0;
  /** 导入面板登记的返回键处理: 先关面板里的弹窗, 没有弹窗才退页 */
  private sheetBackHandler: (() => boolean) | null = null;
  private jwImportLaunched: boolean = false;
  private initialTableCount: number = 0;
  private initialCourseCount: number = 0;

  aboutToAppear(): Promise<void> {
    return this.readRouterParams();
  }

  onPageShow(): void {
    this.readRouterParams().catch((error: Error): void => {
      console.error('[AddTablePage] read router params failed: ' + error.message);
    });
  }

  private async readRouterParams(): Promise<void> {
    const params: Record<string, Object> = (router.getParams() as Record<string, Object> | undefined) ?? {};
    if (typeof params.addingCourses === 'boolean') {
      this.addingCourses = params.addingCourses;
    }
    if (typeof params.targetTableId === 'number') {
      this.targetTableId = params.targetTableId;
    }
    const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
    const tables = await repo.getAllTables();
    const courses = this.targetTableId > 0 ? await repo.getCourses(this.targetTableId) : [];
    if (this.jwImportLaunched && ((!this.addingCourses && tables.length > this.initialTableCount)
      || (this.addingCourses && courses.length > this.initialCourseCount))) {
      this.jwImportLaunched = false;
      this.onImported();
      return;
    }
    if (!this.jwImportLaunched) {
      this.initialTableCount = tables.length;
      this.initialCourseCount = courses.length;
    }
  }

  onBackPress(): boolean {
    return this.sheetBackHandler !== null && this.sheetBackHandler();
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private onImported(): void {
    WidgetUpdater.refreshAll().catch((e: Error): void => {
      console.error('[AddTablePage] refresh widgets failed: ' + e.message);
    });
    this.goBack();
  }

  private onJwImport(): void {
    this.jwImportLaunched = true;
    router.pushUrl({ url: JW_IMPORT_PAGE_URL, params: { targetTableId: this.addingCourses ? this.targetTableId : 0 } })
      .catch((e: Error): void => {
        this.jwImportLaunched = false;
        console.error('[AddTablePage] open jw import page failed: ' + e.message);
      });
  }

  build() {
    Column() {
      Row() {
        Stack() {
          Image($r('app.media.ic_arrow_back'))
            .width(24)
            .height(24)
            .fillColor(colors(this.isDark).onBackground);
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .onClick((): void => { this.goBack(); });

        Text(this.addingCourses ? $r('app.string.add_course_title') : $r('app.string.create_table_title'))
          .fontSize(22)
          .fontWeight(FontWeight.Normal)
          .fontColor(colors(this.isDark).onBackground)
          .layoutWeight(1)
          .margin({ left: 8 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis });
      }
      .width('100%')
      .height(64)
      .padding({ left: 4, right: 4 })
      .alignItems(VerticalAlign.Center);

      Column() {
        ImportSheet({
          visible: true,
          isDark: this.isDark,
          addingCourses: this.addingCourses,
          targetTableId: this.targetTableId,
          registerBackHandler: (handler: () => boolean): void => { this.sheetBackHandler = handler; },
          onDismiss: (): void => { this.goBack(); },
          onCreateNewTable: (): void => {
            if (this.addingCourses) {
              router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: this.targetTableId } }).catch((e: Error): void => {
                console.error('[AddTablePage] open course page failed: ' + e.message);
              });
            } else {
              router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: 0 } }).catch((e: Error): void => {
                console.error('[AddTablePage] open table page failed: ' + e.message);
              });
            }
          },
          onJwImport: (): void => { this.onJwImport(); },
          onImported: (): void => { this.onImported(); }
        });
      }
      .width('100%')
      .layoutWeight(1);
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }
}
