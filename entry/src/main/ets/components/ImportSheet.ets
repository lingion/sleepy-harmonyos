/**
 * ImportSheet — 导入课表弹窗 翻译 ImportSheet.kt (894L)
 * 保留：文本导入、文件导入、预览对话框、时间确认、debug 导入路径
 */
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { WakeUpColorScheme, SleepyThemeContext, colors } from '../theme/Theme';
import { parseSchedule } from '../parser/ScheduleParser';
import { picker, fileIo } from '@kit.CoreFileKit';

enum ImportApplyMode { NEW_TABLE, CURRENT_TABLE }

interface ImportPreview { courses: CourseEntity[]; sourceName: string; timeJson: string; startDate: string; }

@Component
export struct ImportSheet {
  @Prop visible: boolean = false;
  @State textExpanded: boolean = false;
  @State inputText: string = '';
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State preview: ImportPreview | null = null;
  @State confirmedStartDate: string = '';
  @State appliedMode: ImportApplyMode = ImportApplyMode.NEW_TABLE;
  @Prop isDark: boolean = false;
  onImported?: () => void;
  onJwImport?: () => void;
  onDismiss?: () => void;


  /** Reset all transient state when sheet becomes visible again */
  private resetState(): void {
    this.inputText = '';
    this.errorMsg = '';
    this.preview = null;
    this.confirmedStartDate = '';
    this.appliedMode = ImportApplyMode.NEW_TABLE;
    this.textExpanded = false;
    this.loading = false;
  }

  aboutToAppear(): void {
    try {
      this.resetState();
    } catch (e) {
      console.error(`[ImportSheet] aboutToAppear failed: ${e}`);
    }
  }

  async buildPreview(text: string): Promise<void> {
    this.loading = true; this.errorMsg = '';
    try {
      // 委托 ScheduleParser 解析
      const result = parseSchedule(text, 0, '#FF6750A4');
      const importedDate = result.startDate || DateUtils.fullDate(new Date());
      this.preview = {
        courses: result.courses,
        sourceName: result.tableName || '导入',
        timeJson: TimeTableUtils.DEFAULT_TIME_JSON,
        startDate: importedDate
      };
      this.confirmedStartDate = importedDate;
    } catch (e) {
      console.error('ImportSheet: buildPreview failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
      this.preview = null;
    } finally { this.loading = false; }
  }

  async importFile(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      const options = new picker.DocumentSelectOptions();
      options.fileSuffixFilters = ['.json', '.ics', '.csv', '.txt'];
      options.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker(getContext(this)).select(options);
      if (uris.length === 0) return;
      const text: string = fileIo.readTextSync(uris[0]);
      this.inputText = text;
      this.textExpanded = true;
      await this.buildPreview(text);
    } catch (e) {
      console.error('ImportSheet: buildPreview failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally {
      this.loading = false;
    }
  }

  async applyImport(): Promise<void> {
    if (!this.preview?.courses.length) {
      this.errorMsg = '没有可导入的课程';
      return;
    }
    this.loading = true;
    this.errorMsg = '';
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));

      let tableId = 0;
      if (this.appliedMode === ImportApplyMode.NEW_TABLE) {
        const tables = await repo.getAllTables();
        const idx = tables.length + 1;
        const t = new TimeTableEntity({
          name: this.preview.sourceName || `导入课表 ${idx}`,
          startDate: this.confirmedStartDate || this.preview.startDate || DateUtils.fullDate(new Date()),
          timeJson: this.preview.timeJson, isDefault: tables.length === 0
        });
        tableId = await repo.insertTable(t);
        await repo.setDefault(tableId);
      } else {
        const def = await repo.getDefaultTable();
        tableId = def?.id ?? 0;
        if (tableId <= 0) throw new Error('当前没有可覆盖的默认课表');
        if (def) {
          def.name = this.preview.sourceName || def.name;
          def.startDate = this.confirmedStartDate || this.preview.startDate || def.startDate;
          def.timeJson = this.preview.timeJson;
          await repo.updateTable(def);
        }
      }

      const courses = this.preview.courses.map(c => { c.tableId = tableId; return c; });
      if (this.appliedMode === ImportApplyMode.CURRENT_TABLE) {
        await repo.replaceCourses(tableId, courses);
      } else {
        await repo.insertCourses(courses);
      }
      if (this.onImported) this.onImported();
      this.preview = null; // clear preview after successful import
    } catch (e) {
      console.error('ImportSheet: buildPreview failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally {
      this.loading = false;
    }
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
        // Header
        Row() {
          Text('导入课表').fontSize(20).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onSurface).layoutWeight(1);
          Image($r('sys.symbol.xmark')).width(24).height(24).fillColor(colors(this.isDark).onSurfaceVariant)
            .onClick(() => { if (this.onDismiss) this.onDismiss(); });
        }.padding(20);

        Divider().strokeWidth(0.5).color(colors(this.isDark).outlineVariant);

        // 教务直连入口
        Row() {
          SymbolGlyph($r('sys.symbol.book')).fontSize(20).fontColor([colors(this.isDark).primary]);
          Text('教务系统直连导入').fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
          Image($r('sys.symbol.chevron_right')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
        }.padding(16).onClick(() => { if (this.onJwImport) this.onJwImport(); });

        // 文本导入（可展开）
        Row() {
          SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(20).fontColor([colors(this.isDark).primary]);
          Text('从文本导入').fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
          Image(this.textExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
        }.padding(16).onClick(() => { this.textExpanded = !this.textExpanded; });

        if (this.textExpanded) {
          Column() {
            TextArea({ text: this.inputText, placeholder: '粘贴课表文本（JSON / ICS / 教务导出）...' })
              .height(120).fontSize(13).padding(12).backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(12)
              .onChange((v: string) => { this.inputText = v; }).margin({ left: 16, right: 16 });

            if (this.errorMsg) {
              Text(this.errorMsg).fontSize(12).fontColor('#FF5252').padding({ left: 16, right: 16, top: 4 });
            }

            Button(this.loading ? '解析中...' : '解析预览')
              .width('90%').height(40).borderRadius(12).margin({ top: 8, bottom: 8 })
              .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
              .enabled(!this.loading && !!this.inputText.trim())
              .onClick(() => this.buildPreview(this.inputText));
          };
        }

        Divider().strokeWidth(0.5).color(colors(this.isDark).outlineVariant);

        // 从文件导入
        Row() {
          SymbolGlyph($r('sys.symbol.folder')).fontSize(20).fontColor([colors(this.isDark).primary]);
          Text('从文件导入（ICS等）').fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
          Image($r('sys.symbol.chevron_right')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
        }.padding(16).onClick(() => { this.importFile(); });

        // 支持格式说明
        Text('支持 JSON / ICS / 教务系统导出格式').fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, top: 8, bottom: 16 });
      }
      .width('100%').backgroundColor(colors(this.isDark).surface).borderRadius({ topLeft: 24, topRight: 24 });

      // 预览对话框
      if (this.preview) {
        Column() {
          Column() {
            Text('导入预览').fontSize(18).fontWeight(FontWeight.Bold).padding(16);
            Text(`来源: ${this.preview!.sourceName}`).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16 });
            Text(`课程数: ${this.preview!.courses.length}`).fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, bottom: 8 });
            Scroll() {
              Column() {
                ForEach(this.preview!.courses.slice(0, 10), (c: CourseEntity) => {
                  Row() {
                    Text(c.courseName).fontSize(13).fontColor(colors(this.isDark).onSurface).layoutWeight(1).maxLines(1);
                    Text(`${DateUtils.chineseDay(c.day)} ${c.shortNodeString()}`).fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant);
                  }.padding({ left: 16, right: 16, top: 4, bottom: 4 });
                }, (c: CourseEntity, idx: number) => `prev-${idx}-${c.courseName}-${c.day}-${c.startNode}`);
                if (this.preview!.courses.length > 10) {
                  Text(`... 等 ${this.preview!.courses.length} 门课程`).fontSize(12).fontColor(colors(this.isDark).outlineVariant).padding(16);
                }
              };
            }.height(200);
            Text('导入到').fontSize(14).fontWeight(FontWeight.Medium).padding({ left: 16, top: 8 });
            Row() {
              Text('新建课表').fontSize(13).fontColor(this.appliedMode === ImportApplyMode.NEW_TABLE ? '#FFF' : '#666')
                .padding({ left: 12, right: 12, top: 6, bottom: 6 }).borderRadius(12)
                .backgroundColor(this.appliedMode === ImportApplyMode.NEW_TABLE ? colors(this.isDark).primary : '#F0F0F0')
                .onClick(() => { this.appliedMode = ImportApplyMode.NEW_TABLE; });
              Text('当前课表').fontSize(13).fontColor(this.appliedMode === ImportApplyMode.CURRENT_TABLE ? '#FFF' : '#666')
                .padding({ left: 12, right: 12, top: 6, bottom: 6 }).borderRadius(12).margin({ left: 8 })
                .backgroundColor(this.appliedMode === ImportApplyMode.CURRENT_TABLE ? colors(this.isDark).primary : '#F0F0F0')
                .onClick(() => { this.appliedMode = ImportApplyMode.CURRENT_TABLE; });
            }.padding({ left: 16, top: 4 });
            if (this.appliedMode === ImportApplyMode.NEW_TABLE) {
              Row() {
                Text('起始日期').fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant);
                TextInput({ text: this.confirmedStartDate, placeholder: 'yyyy-MM-dd' }).width(120).fontSize(13).margin({ left: 8 })
                  .onChange((v: string) => { this.confirmedStartDate = v; });
              }.padding({ left: 16, top: 8 });
            }
            Row() {
              Button('取消').onClick(() => { this.preview = null; });
              Button('确认导入').backgroundColor(colors(this.isDark).primary).fontColor('#FFF').margin({ left: 16 })
                .onClick(() => this.applyImport());
            }.padding(16).justifyContent(FlexAlign.End);
          }.backgroundColor('#FFF').borderRadius(16).width('90%').height('80%')
           .hitTestBehavior(HitTestMode.Block);
        }
        .width('100%').height('100%').backgroundColor('#40000000').justifyContent(FlexAlign.Center)
        .onClick(() => { if (this.preview) { this.preview = null; } });
      }
      }
    }
    .width('100%').height('100%').backgroundColor('#40000000').alignContent(Alignment.Bottom);
  }
}