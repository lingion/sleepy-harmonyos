/**
 * AddTablePage — 新建课表导入入口。对齐 Android AddTableScreen 的全屏路由页形态。
 */
import { router } from '@kit.ArkUI';
import { SleepySubpageScaffold } from '../../components/SleepySubpageScaffold';
import { ImportSheet } from '../../components/ImportSheet';
import { WidgetUpdater } from '../../widgets/WidgetUpdater';
import { colors, STORAGE_KEY_IS_DARK } from '../../theme/Theme';
import { ScheduleRepository } from '../../model/ScheduleRepository';
import { SleepyDatabase } from '../../database/SleepyDatabase';
import { ImportDraftSheet } from '../../components/ImportDraftSheet';
import { STORAGE_KEY_JW_IMPORT_WRITTEN } from '../../jw/JwImportDraft';
import {
  STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS
} from '../../components/DockThemeSelector';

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
  @State private showDrafts: boolean = false;
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  private draftBackHandler: (() => boolean) | null = null;
  private draftImportLaunched: boolean = false;
  /** 导入面板登记的返回键处理: 先关面板里的弹窗, 没有弹窗才退页 */
  private sheetBackHandler: (() => boolean) | null = null;
  private jwImportLaunched: boolean = false;
  private initialTableCount: number = 0;
  private initialCourseCount: number = 0;

  aboutToAppear(): Promise<void> {
    return this.readRouterParams();
  }

  onPageShow(): void {
    if (this.finishDraftImport()) {
      return;
    }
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
    if (this.showDrafts && this.draftBackHandler !== null) {
      return this.draftBackHandler();
    }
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

  private restoreDraft(id: string): void {
    this.showDrafts = false;
    // 草稿可能写进另一张课表, 只按导入页写回的结果关闭, 不用数量判断
    this.jwImportLaunched = false;
    this.draftImportLaunched = true;
    AppStorage.setOrCreate(STORAGE_KEY_JW_IMPORT_WRITTEN, false);
    router.pushUrl({ url: JW_IMPORT_PAGE_URL, params: { draftId: id } })
      .catch((e: Error): void => {
        this.draftImportLaunched = false;
        console.error('[AddTablePage] open draft import page failed: ' + e.message);
      });
  }

  /** 从草稿导入页返回: 课程已写入就关闭本页 */
  private finishDraftImport(): boolean {
    if (!this.draftImportLaunched) {
      return false;
    }
    this.draftImportLaunched = false;
    const written: boolean = AppStorage.get<boolean>(STORAGE_KEY_JW_IMPORT_WRITTEN) === true;
    AppStorage.setOrCreate(STORAGE_KEY_JW_IMPORT_WRITTEN, false);
    if (written) {
      this.onImported();
    }
    return written;
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: this.addingCourses ? $r('app.string.add_course_title') : $r('app.string.create_table_title'),
          onBack: (): void => { this.goBack(); },
          content: (): void => { this.PageBody(); },
          actions: (): void => { this.DraftAction(); }
        })
      }
      .width('100%')
      .height('100%')
      if (this.showDrafts) {
        ImportDraftSheet({
          isDark: this.isDark,
          onRestore: (id: string): void => { this.restoreDraft(id); },
          onDismiss: (): void => { this.showDrafts = false; },
          registerBackHandler: (handler: () => boolean): void => { this.draftBackHandler = handler; }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  /** 草稿入口: 没有草稿时也显示, 保留下来的草稿只能从这里继续或删除 */
  @Builder
  DraftAction() {
    Stack() {
      Image(this.dockTheme === DOCK_THEME_LIQUID_GLASS
        ? $r('app.media.ic_inventory_2_rounded') : $r('app.media.ic_inventory_2'))
        .width(24).height(24)
        .fillColor(this.dockTheme === DOCK_THEME_LIQUID_GLASS
          ? colors(this.isDark).onSurfaceVariant : colors(this.isDark).onBackground);
    }
    .width(48).height(48)
    .borderRadius(18)
    .accessibilityText($r('app.string.import_drafts'))
    .onClick((): void => { this.showDrafts = true; });
  }

  @Builder
  PageBody() {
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
}
