/**
 * ExportPage — 导出课表
 * 完整翻译 ExportScreen.kt (326L)
 * 保留: 顶部信息卡 + 3 个导出格式选项 (JSON / 分享文本 / ICS)
 * 平台差异: Android 用 MediaStore 写公共 Downloads + 系统分享面板; HarmonyOS 写沙箱目录 + 剪贴板。
 */
import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { exportWakeUpJson, exportWakeUpShareText, exportIcs } from '../parser/ScheduleExporter';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';

@Entry
@Component
struct ExportPage {
  @State table: TimeTableEntity | null = null;
  @State courses: CourseEntity[] = [];
  @State courseCount: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @State errorMessage: string = '';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      const tables = await this.repo.getAllTables();
      this.table = tables.find(t => t.isDefault) ?? tables[0] ?? null;
      if (this.table) {
        this.courses = await this.repo.getCourses(this.table.id);
        this.courseCount = new Set(this.courses.map(c => c.courseName)).size;
      }
    } catch (e) {
      console.error('ExportPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  /** Android ExportScreen stamp() — yyyyMMdd_HHmmss */
  private exportStamp(): string {
    const d = new Date();
    const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
  }

  private async saveExportFile(fileName: string, content: string): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const dir = ctx.filesDir;
      const path = `${dir}/Sleepy_${fileName}`;
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      fileIo.closeSync(file.fd);
      promptAction.showToast({ message: `已保存: Sleepy_${fileName}` });
    } catch (e) {
      console.error('ExportPage: saveExportFile failed', e);
      promptAction.showToast({ message: '导出失败，请重试' });
    }
  }

  private copyExportText(content: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content);
      pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: '已调起分享面板' });
    } catch (e) {
      console.error('ExportPage: copy failed', e);
      promptAction.showToast({ message: '导出失败，请重试' });
    }
  }

  build() {
    Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text('导出课表')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      if (!this.table) {
        Column() {
          Text('暂无可导出的课表')
            .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else {
        Scroll() {
          Column({ space: 12 }) {
            // ── 顶部信息卡 ──
            Column() {
              Text(this.table!.name)
                .fontSize(16).fontWeight(FontWeight.Bold)
                .fontColor(colors(this.isDark).onPrimaryContainer);
              Text(`${this.courseCount} 门课程 · 开学 ${this.table!.startDate}`)
                .fontSize(14).fontColor(colors(this.isDark).onPrimaryContainer)
                .margin({ top: 4 });
            }
            .width('100%').padding(20).borderRadius(20)
            .backgroundColor(colors(this.isDark).primaryContainer)
            .alignItems(HorizontalAlign.Start);

            // ── 格式选项 ──
            Column() {
              this.ExportItem('code', 'WakeUp 兼容 JSON', '完整课表结构，可被 WakeUp 课表等同类 App 直接导入', () => {
                if (this.table) {
                  this.saveExportFile(`sleepy_${this.table.name}_${this.exportStamp()}.json`, exportWakeUpJson(this.table, this.courses));
                }
              });
              Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
              this.ExportItem('share', '分享文本', '短文本格式，可粘贴到任何聊天工具', () => {
                if (this.table) {
                  this.copyExportText(exportWakeUpShareText(this.table, this.courses));
                }
              });
              Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
              this.ExportItem('calendar', 'ICS 日历', '标准 iCalendar 格式，可导入系统日历 / Google / Apple Calendar', () => {
                if (this.table) {
                  this.saveExportFile(`sleepy_${this.table.name}_${this.exportStamp()}.ics`, exportIcs(this.table, this.courses));
                }
              });
            }
            .width('100%').borderRadius(20)
            .backgroundColor(colors(this.isDark).surfaceContainer);
          }
          .width('100%').padding({ left: 16, right: 16, bottom: 32 });
        }
        .layoutWeight(1).width('100%').scrollBar(BarState.Off);
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder ExportItem(icon: string, title: string, subtitle: string, onClick: () => void) {
    Row() {
      Row() {
        if (icon === 'code') {
          Image($r('sys.symbol.doc_text')).width(20).height(20).fillColor(colors(this.isDark).primary);
        } else if (icon === 'share') {
          Image($r('sys.symbol.share')).width(20).height(20).fillColor(colors(this.isDark).primary);
        } else {
          Image($r('sys.symbol.calendar')).width(20).height(20).fillColor(colors(this.isDark).primary);
        }
      }.width(44).height(44).borderRadius(12)
       .backgroundColor(colors(this.isDark).primary)
       .opacity(0.12)
       .justifyContent(FlexAlign.Center);

      Column() {
        Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }.layoutWeight(1).margin({ left: 16 }).alignItems(HorizontalAlign.Start);
    }
    .width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
    .onClick(onClick);
  }
}
