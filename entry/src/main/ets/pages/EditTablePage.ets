/**
 * EditTablePage — 编辑课表
 * 完整翻译 EditTableScreen.kt (369L)
 * 保留：CardSection、OutlinedTextField、TimeSlotEditor、SmartPeriodConfig
 * 保留：折叠节次时间表、保存验证、删除确认对话框
 */
import { router } from '@kit.ArkUI';
import { TimeTableEntity, SmartPeriodConfig, TimeSlotRow, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { DateUtils } from '../utils/DateUtils';
import { AppPrefs } from "../utils/AppPrefs";
import { WakeUpColorScheme, SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

@Entry
@Component
struct EditTablePage {
  @State name: string = '';
  @State startDate: string = DateUtils.fullDate(new Date());
  @State maxWeekText: string = '20';
  @State timeRows: TimeSlotRow[] = [];
  @State timeSlotsExpanded: boolean = false;
  @State error: string = '';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private currentThemeKey: string = 'default';

  @State showDeleteConfirm: boolean = false;
  @State showDiscardConfirm: boolean = false;
  @State hasChanges: boolean = false;

  private tableId: number = 0;
  private isNew: boolean = true;
  private repo: ScheduleRepository | null = null;
  private table: TimeTableEntity | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      const params = router.getParams() as Record<string, Object>;
      this.tableId = (params?.['tableId'] as number) ?? 0;

      await AppPrefs.init(getContext(this));

      this.currentThemeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, this.currentThemeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);

      if (this.tableId > 0) {
        this.isNew = false;
        this.table = await this.repo.getTable(this.tableId);
        if (this.table) {
          this.name = this.table.name;
          this.startDate = this.table.startDate;
          this.maxWeekText = `${this.table.maxWeek}`;
          this.timeRows = TimeTableUtils.parseTimeSlotRows(this.table.timeJson);
        } else {
          this.error = `找不到课表（ID: ${this.tableId}）`;
        }
      } else {
        // 新建模式
        this.isNew = true;
        this.timeRows = TimeTableUtils.parseTimeSlotRows(DEFAULT_TIME_JSON);
      }
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  // ── 保存 ──
  async save(): Promise<void> {
    try {
      if (!this.repo) throw new Error('课表数据尚未加载');

      const maxWeek = parseInt(this.maxWeekText);
      if (isNaN(maxWeek) || maxWeek <= 0) {
        this.error = '总周数格式不正确';
        return;
      }

      // 验证日期格式
      const dateRegex = /^\d{4}-\d{2}-\d{2}$/;
      if (!dateRegex.test(this.startDate)) {
        this.error = '起始日期格式不正确（应为 yyyy-MM-dd）';
        return;
      }

      // 验证时间 slot
      const validSlots = this.timeRows.length > 0 &&
        this.timeRows.every(r =>
          /^\d{2}:\d{2}$/.test(r.start) && /^\d{2}:\d{2}$/.test(r.end) && r.start < r.end
        );
      if (!validSlots) {
        this.error = '节次时间格式不正确，请检查每个节次的开始和结束时间';
        return;
      }

      this.error = '';

      if (this.isNew) {
        const newTable = new TimeTableEntity({
          name: this.name.trim() || '新课表',
          startDate: this.startDate,
          maxWeek: maxWeek,
          timeJson: TimeTableUtils.buildTimeJsonFromRows(this.timeRows),
          isDefault: await this.repo.tableCount() === 0
        });
        await this.repo.insertTable(newTable);
      } else {
        if (!this.table) return;
        // 构建更新后的课表（不可变替换）
        const updated = new TimeTableEntity({
          id: this.table.id,
          name: this.name.trim() || this.table.name,
          startDate: this.startDate,
          maxWeek: maxWeek,
          nodesPerDay: this.table.nodesPerDay,
          timeJson: TimeTableUtils.buildTimeJsonFromRows(this.timeRows),
          color: this.table.color,
          isDefault: this.table.isDefault,
          smartConfigJson: this.table.smartConfigJson,
          createdAt: this.table.createdAt
        });
        await this.repo.updateTable(updated);
      }

      router.back();
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  // ── 删除 ──
  async deleteTable(): Promise<void> {
    try {
      if (!this.repo || !this.table) throw new Error('当前课表不可删除');
      await this.repo.deleteTable(this.table.id);
      this.showDeleteConfirm = false;
      router.back();
    } catch (e) {
      console.error('EditTablePage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  build() {
    Stack() {
      Column() {
      // ── TopAppBar ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => { this.handleBack(); });
        Text(this.isNew ? '新建课表' : '编辑课表')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      // ── 主体内容 ──
      Scroll() {
        Column({ space: 14 }) {
          Row().height(2);

          // ── 基础信息 ──
          Column() {
            Text('基础信息')
              .fontSize(16).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface);
            Row().height(4);
            Column() {
              // 名称
              TextInput({ text: this.name, placeholder: '课表名称' })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .padding(16)
                .onChange((v: string) => { this.name = v; this.hasChanges = true; });

              // 起始日期
              TextInput({ text: this.startDate, placeholder: 'yyyy-MM-dd 学期起始日期' })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .padding(16)
                .onChange((v: string) => { this.startDate = v; this.hasChanges = true; });

              // 总周数
              TextInput({ text: this.maxWeekText, placeholder: '20' })
                .fontSize(15).fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .padding(16)
                .type(InputType.Number)
                .onChange((v: string) => {
                  // 仅允许数字
                  this.maxWeekText = v.replace(/[^0-9]/g, '');
                  this.hasChanges = true;
                });
            };
          }
          .width('100%')
          .padding(16)
          .borderRadius(22)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 节次时间表（可折叠）─
          Column() {
            // 折叠标题栏
            Row() {
              Column() {
                Text('节次时间表')
                  .fontSize(16).fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onSurface);
                Text(`${this.timeRows.length} 节 · ${this.timeSlotsExpanded ? '收起' : '展开'}`)
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant);
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);

              Text(this.timeSlotsExpanded ? '▲' : '▼')
                .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
            }
            .width('100%')
            .padding(16)
            .onClick(() => { this.timeSlotsExpanded = !this.timeSlotsExpanded; });

            // 展开的编辑区
            if (this.timeSlotsExpanded) {
              Column({ space: 6 }) {
                ForEach(this.timeRows, (r: TimeSlotRow, i: number) => {
                  Row() {
                    Text(`${r.node}`)
                      .fontSize(13).fontWeight(FontWeight.Bold)
                      .fontColor(colors(this.isDark).primary)
                      .width(28).textAlign(TextAlign.Center);

                    TextInput({ text: r.start, placeholder: '08:00' })
                      .fontSize(13).fontColor(colors(this.isDark).onSurface)
                      .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                      .borderRadius(10)
                      .width(72).padding({ left: 8, right: 8, top: 6, bottom: 6 })
                      .onChange((v: string) => {
                        this.hasChanges = true;
                        this.timeRows = this.timeRows.map((row: TimeSlotRow, index: number): TimeSlotRow => {
                          if (index !== i) return row;
                          const next = new TimeSlotRow();
                          next.node = row.node;
                          next.start = v;
                          next.end = row.end;
                          return next;
                        });
                      });

                    Text('~').fontSize(13).fontColor(colors(this.isDark).onSurfaceVariant)
                      .margin({ left: 4, right: 4 });

                    TextInput({ text: r.end, placeholder: '08:45' })
                      .fontSize(13).fontColor(colors(this.isDark).onSurface)
                      .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                      .borderRadius(10)
                      .width(72).padding({ left: 8, right: 8, top: 6, bottom: 6 })
                      .onChange((v: string) => {
                        this.hasChanges = true;
                        this.timeRows = this.timeRows.map((row: TimeSlotRow, index: number): TimeSlotRow => {
                          if (index !== i) return row;
                          const next = new TimeSlotRow();
                          next.node = row.node;
                          next.start = row.start;
                          next.end = v;
                          return next;
                        });
                      });

                    Blank();

                    Text('✕')
                      .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
                      .padding(4)
                      .onClick(() => {
                        this.hasChanges = true;
                        this.timeRows = TimeTableUtils.removeAndRenumber(this.timeRows, r.node);
                      });
                  }.width('100%');
                }, (r: TimeSlotRow) => `${r.node}`);

                // 添加一节
                Row() {
                  Text('+ 添加一节')
                    .fontSize(13).fontColor(colors(this.isDark).primary)
                    .fontWeight(FontWeight.Medium);
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 10, bottom: 10 })
                .borderRadius(12)
                .backgroundColor(colors(this.isDark).primaryContainer)
                .onClick(() => {
                  this.hasChanges = true;
                  this.timeRows = TimeTableUtils.appendEmptyRow(this.timeRows);
                });
              }.padding({ left: 16, right: 16, bottom: 16 });
            }
          }
          .width('100%')
          .borderRadius(22)
          .backgroundColor(colors(this.isDark).surfaceContainer);

          // ── 错误信息 ──
          if (this.error) {
            Text(this.error)
              .fontSize(13).fontColor(colors(this.isDark).error)
              .padding({ left: 4 });
          }

          // ── 保存按钮 ──
          Row() {
            Text('✓').fontSize(18).fontColor('#FFF').fontWeight(FontWeight.Bold);
            Text('  保存').fontSize(15).fontColor('#FFF').fontWeight(FontWeight.Medium);
          }
          .width('100%').height(54)
          .justifyContent(FlexAlign.Center)
          .borderRadius(18)
          .backgroundColor(colors(this.isDark).primary)
          .onClick(() => this.save());

          // ── 删除按钮（非新建时显示） ──
          if (!this.isNew) {
            Row() {
              Text('🗑').fontSize(16).fontColor(colors(this.isDark).onErrorContainer);
              Text('  删除课表').fontSize(15).fontColor(colors(this.isDark).onErrorContainer).fontWeight(FontWeight.Medium);
            }
            .width('100%').height(48)
            .justifyContent(FlexAlign.Center)
            .borderRadius(18)
            .backgroundColor(colors(this.isDark).errorContainer)
            .onClick(() => { this.showDeleteConfirm = true; });
          }

          Row().height(28);
        }.width('100%').padding({ left: 16, right: 16 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);

      // ── 删除确认对话框 (AlertDialog) ──
      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }

      // ── 放弃更改确认对话框 ──
      if (this.showDiscardConfirm) {
        this.DiscardConfirmDialog();
      }
    }
  }

  // ── handleBack (带未保存提醒) ──
  handleBack(): void {
    if (this.hasChanges) {
      this.showDiscardConfirm = true;
    } else {
      router.back();
    }
  }

  // ── onBackPress 系统返回键拦截 ──
  onBackPress(): boolean | void {
    if (this.hasChanges) {
      this.showDiscardConfirm = true;
      return true; // 拦截系统返回
    }
    // 无更改时允许默认返回行为
    return false;
  }

  // ── DiscardConfirmDialog ──
  @Builder DiscardConfirmDialog() {
    Column() {
      Column() {
        Text('放弃更改')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        Text('您有未保存的更改，确定要放弃并返回吗？')
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ top: 12, left: 24, right: 24 })
          .maxLines(3);

        Row({ space: 12 }) {
          Button('继续编辑')
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDiscardConfirm = false; });

          Button('放弃')
            .fontSize(14).fontColor('#FFF')
            .backgroundColor(colors(this.isDark).error)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => {
              this.showDiscardConfirm = false;
              router.back();
            });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('80%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.showDiscardConfirm = false; });
  }

  // ── DeleteConfirmDialog (Kotlin: AlertDialog) ──
  @Builder DeleteConfirmDialog() {
    // 全屏遮罩
    Column() {
      Column() {
        Text('确认删除')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ top: 24, left: 24, right: 24 });

        Text(`确定要删除课表「${this.name}」吗？此操作不可撤销。`)
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ top: 12, left: 24, right: 24 })
          .maxLines(3);

        Row({ space: 12 }) {
          Button('取消')
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDeleteConfirm = false; });

          Button('删除')
            .fontSize(14).fontColor('#FFF')
            .backgroundColor(colors(this.isDark).error)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => this.deleteTable());
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('80%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#00000040')
    .onClick(() => { this.showDeleteConfirm = false; });
  }
}