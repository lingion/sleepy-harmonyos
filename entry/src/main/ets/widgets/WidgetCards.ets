/**
 * WidgetCards — Form Kit desktop cards (matches form_config.json registrations)
 *
 * 4 card component structs:
 *   TodayWidgetCard    (2×2) — today's course list
 *   WeekGridWidgetCard (4×4, 2×4) — 7-column time grid
 *   TwoDayWidgetCard   (2×4) — today + tomorrow
 *   WeekListWidgetCard (4×4) — 7-column capsule list
 *
 * Data is provided by ScheduleWidget (FormExtensionAbility)
 * via @LocalStorageProp bindings.
 *
 * Visuals 1:1 from Kotlin WidgetContent.kt / TodayWidget.kt / WeekListWidget.kt / etc.
 */

// ═══════════════════════════════════════════════════════
// TodayWidgetCard — 今日课程 (2×2)
// 复刻 WidgetContent.kt: WidgetContent / CourseRow / EmptyTableState / NoCourseState
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct TodayWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  @LocalStorageProp('date') date: string = '';
  @LocalStorageProp('dayName') dayName: string = '周一';
  @LocalStorageProp('dateLabel') dateLabel: string = '1/1';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('coursesJson') coursesJson: string = '[]';
  @LocalStorageProp('schemeBg') schemeBg: string = '#FDFCFF';
  @LocalStorageProp('schemePrimary') schemePrimary: string = '#6750A4';
  @LocalStorageProp('schemeOnSurface') schemeOnSurface: string = '#1C1B1F';
  @LocalStorageProp('schemeOnSurfaceVariant') schemeOnSurfaceVariant: string = '#79747E';
  @LocalStorageProp('schemePrimaryContainer') schemePrimaryContainer: string = '#EADDFF';
  @LocalStorageProp('schemeOnPrimaryContainer') schemeOnPrimaryContainer: string = '#1C1B1F';
  @LocalStorageProp('schemeSurfaceContainer') schemeSurfaceContainer: string = '#F3EDF7';
  @LocalStorageProp('schemeSurfaceVariant') schemeSurfaceVariant: string = '#E7E0EC';

  build() {
    Column() {
      Column() {
        // Title row: 今天 · 周X    M/d
        Row() {
          Text(`今天 · ${this.dayName}`)
            .fontSize('13fp')
            .fontWeight(FontWeight.Medium)
            .fontColor(this.schemePrimary)
            .layoutWeight(1)
          Text(this.dateLabel)
            .fontSize('12fp')
            .fontColor(this.schemeOnSurfaceVariant)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Blank(8)

        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable) {
          this.EmptyTableState()
        } else if (!this.coursesJson || this.coursesJson === '[]') {
          this.NoCourseState()
        } else {
          this.CourseList()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg)
      .borderRadius('20vp')
      .padding('14vp')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text('请先创建课表')
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface)
      Blank(4)
      Text('打开 Sleepy 创建课表')
        .fontSize('12fp')
        .fontColor(this.schemeOnSurfaceVariant)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder NoCourseState() {
    Column() {
      Text('今天没有课')
        .fontSize('16fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface)
      Blank(4)
      Text('好好休息吧')
        .fontSize('12fp')
        .fontColor(this.schemeOnSurfaceVariant)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder CourseList() {
    List() {
      ForEach(this.parseCourses(), (course: CourseCardData, index: number) => {
        ListItem() {
          this.CourseRow(course)
        }
        .margin({ bottom: '6vp' })
      }, (course: CourseCardData) => `${course.id}`)

      ListItem() {
        Text('上下滑动查看更多课程')
          .fontSize('10fp')
          .fontColor(this.schemeOnSurfaceVariant)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  @Builder CourseRow(course: CourseCardData) {
    Row() {
      Column() {
        Text(course.courseName)
          .fontSize('13fp')
          .fontWeight(FontWeight.Medium)
          .fontColor(this.schemeOnSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Blank(2)
        Text(course.metaText)
          .fontSize('10fp')
          .fontColor(this.schemeOnSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .backgroundColor(course.bgColor)
    .borderRadius('10vp')
    .padding('8vp')
    .alignItems(VerticalAlign.Center)
  }

  private parseCourses(): CourseCardData[] {
    try {
      const arr: CourseCardJson[] = JSON.parse(this.coursesJson) as CourseCardJson[];
      return arr.map((c: CourseCardJson): CourseCardData => ({
        id: c.id,
        courseName: c.courseName,
        timeStr: c.timeStr,
        bgColor: c.bgColor,
        metaText: this.buildMeta(c),
      }));
    } catch (e) {
      console.error('WidgetCards: TodayCard parseCourses failed', e);
      return [];
    }
  }

  private buildMeta(c: CourseCardJson): string {
    const timeStr = c.timeStr;
    const room = c.room;
    return timeStr + (room ? `  ·  ${room}` : '');
  }
}

// ═══════════════════════════════════════════════════════
// WeekListWidgetCard — 7列日列 (4×4)
// 复刻 WidgetContent.kt: WeekListContent
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct WeekListWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';

  build() {
    Column() {
      Column() {
        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable) {
          this.EmptyTableState()
        } else {
          this.WeekColumns()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg())
      .borderRadius('20vp')
      .padding('6vp')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text('请先创建课表')
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder WeekColumns() {
    Row() {
      ForEach(this.parseDays(), (day: WeekListDayItem) => {
        Column() {
          // Weekday label
          Text(day.dayLabel)
            .fontSize('12fp')
            .fontWeight(FontWeight.Bold)
            .fontColor(day.isToday ? this.schemeOnPrimaryContainer() : this.schemeOnSurface())
          Blank(6)

          if (day.courseCount > 0) {
            // Count chip
            Text(`${day.courseCount}门`)
              .fontSize('9fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemeOnSurfaceVariant())
              .backgroundColor(this.schemeSurfaceVariant())
              .borderRadius('50vp')
              .padding({ left: '6vp', right: '6vp', top: '2vp', bottom: '2vp' })
            Blank(4)

            // Course names
            ForEach(day.courses, (course: WeekListCourseItem, idx: number) => {
              Column() {
                Text(course.courseName)
                  .fontSize('9fp')
                  .fontColor(day.isToday ? this.schemeOnPrimaryContainer() : this.schemeOnSurfaceVariant())
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                if (idx < day.courses.length - 1) {
                  Blank(1)
                  Divider()
                    .width('100%')
                    .height('1vp')
                    .color('#5979747E')
                  Blank(1)
                }
              }
            }, (course: WeekListCourseItem) => `wlc-${course.id}`)
          }
        }
        .layoutWeight(1)
        .height('100%')
        .padding({ left: '2vp', right: '2vp', top: '6vp', bottom: '6vp' })
        .backgroundColor(day.isToday ? this.schemePrimaryContainer() : this.schemeSurfaceContainer())
        .borderRadius('14vp')
        .alignItems(HorizontalAlign.Center)
      }, (day: WeekListDayItem) => `wld-${day.dayOfWeek}`)
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Top)
  }

  private parseDays(): WeekListDayItem[] {
    try {
      const arr: WeekListDayJson[] = JSON.parse(this.daysJson) as WeekListDayJson[];
      return arr.map((d: WeekListDayJson): WeekListDayItem => ({
        dayOfWeek: d.dayOfWeek,
        dayLabel: d.dayLabel,
        isToday: d.isToday === 1,
        courseCount: d.courseCount,
        courses: JSON.parse(d.coursesJson || '[]') as WeekListCourseItem[],
      }));
    } catch (e) {
      console.error('WidgetCards: WeekListCard parseDays failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  private schemeBg(): string { return this.parseScheme()['bg'] || '#FDFCFF'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemePrimaryContainer(): string { return this.parseScheme()['primaryContainer'] || '#EADDFF'; }
  private schemeOnPrimaryContainer(): string { return this.parseScheme()['onPrimaryContainer'] || '#1C1B1F'; }
  private schemeSurfaceContainer(): string { return this.parseScheme()['surfaceContainer'] || '#F3EDF7'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }
}

// ═══════════════════════════════════════════════════════
// WeekGridWidgetCard — 7列时间网格 (4×4, 2×4)
// 复刻 WidgetContent.kt: WeekGridContent + WeekGridWidgetProvider renderBitmap
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct WeekGridWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('maxNode') maxNode: number = 12;
  @LocalStorageProp('dayCount') dayCount: number = 7;
  @LocalStorageProp('wDp') wDp: number = 320;
  @LocalStorageProp('hDp') hDp: number = 280;
  @LocalStorageProp('dayW') dayW: number = 36;
  @LocalStorageProp('slotH') slotH: number = 20;
  @LocalStorageProp('perNodeHeight') perNodeHeight: number = 40;
  @LocalStorageProp('headerH') headerH: number = 56;
  @LocalStorageProp('timeW') timeW: number = 40;
  @LocalStorageProp('outerPad') outerPad: number = 6;
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('slotsJson') slotsJson: string = '[]';

  build() {
    Column() {
      Column() {
        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable) {
          this.EmptyTableState()
        } else {
          this.GridContent()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeSurfaceContainer())
      .borderRadius('18vp')
      .padding('6vp')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text('请先创建课表')
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder GridContent() {
    Column() {
      // ── Header row ──
      Row() {
        Blank().width(`${this.timeW}vp`)

        ForEach(this.parseDays(), (day: WeekGridDayItem) => {
          Column() {
            Text(day.dayName)
              .fontSize('9fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(day.isToday ? this.schemeOnPrimaryContainer() : this.schemeOnSurface())
            if (day.dateStr) {
              Text(day.dateStr)
                .fontSize('7fp')
                .fontColor(this.schemeOnSurfaceVariant())
            } else {
              Text(day.courseCount > 0 ? `${day.courseCount}` : '—')
                .fontSize('7fp')
                .fontColor(this.schemeOnSurfaceVariant())
            }
          }
          .width(`${this.dayW}vp`)
          .height(`${this.headerH}vp`)
          .padding({ left: '1vp', right: '1vp' })
          .backgroundColor(day.isToday ? this.schemePrimaryContainer() : this.schemeSurface())
          .borderRadius('6vp')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }, (day: WeekGridDayItem) => `wgh-${day.dow}`)
      }
      .width('100%')
      .height(`${this.headerH}vp`)
      .alignItems(VerticalAlign.Center)

      // ── Body: time column + 7 day columns ──
      Row() {
        // Time column
        Column() {
          ForEach(this.parseSlots(), (slot: WeekGridSlotItem) => {
            Column() {
              Text(`${slot.period}`)
                .fontSize('9fp')
                .fontWeight(FontWeight.Bold)
                .fontColor(this.schemeOnSurface())
              Text(slot.start)
                .fontSize('6fp')
                .fontColor(this.schemeOnSurfaceVariant())
            }
            .width(`${this.timeW - 4}vp`)
            .height(`${this.slotH}vp`)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }, (slot: WeekGridSlotItem) => `wgs-${slot.node}`)
        }
        .width(`${this.timeW}vp`)
        .height('100%')
        .padding({ right: '4vp' })
        .alignItems(HorizontalAlign.Center)

        // 7 day columns
        ForEach(this.parseDays(), (day: WeekGridDayItem) => {
          Column() {
            Stack() {
              ForEach(this.buildCourseCards(day), (card: WeekGridCardItem) => {
                Column() {
                  Text(card.courseName)
                    .fontSize(`${this.autoFontSize(card.courseName, card.step)}fp`)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(card.isDarkOn ? '#FFFFFF' : '#1D1B20')
                    .maxLines(card.step * 2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width(`${this.dayW - 2}vp`)
                .height(`${card.cardHeight}vp`)
                .margin({ top: `${card.topOffset}vp` })
                .backgroundColor(card.bgColor)
                .borderRadius('4vp')
                .padding('2vp')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
              }, (card: WeekGridCardItem) => `wgc-${card.id}`)
            }
            .width('100%')
            .height('100%')
          }
          .width(`${this.dayW}vp`)
          .height('100%')
          .padding({ left: '1vp', right: '1vp' })
        }, (day: WeekGridDayItem) => `wgd-${day.dow}`)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(VerticalAlign.Top)
    }
  }

  private autoFontSize(name: string, step: number): number {
    const len = name.length;
    if (len === 0) return 7;
    let asciiCount = 0;
    for (const ch of name) if (ch.charCodeAt(0) < 128) asciiCount++;
    const charEm = (len - asciiCount) === len ? len : (asciiCount === len ? len * 0.55 : asciiCount * 0.55 + (len - asciiCount));
    let baseSp: number;
    if (charEm <= 2.5) baseSp = 11; else if (charEm <= 3.5) baseSp = 10;
    else if (charEm <= 5.0) baseSp = 9; else if (charEm <= 7.0) baseSp = 8;
    else if (charEm <= 10.0) baseSp = 7; else if (charEm <= 14.0) baseSp = 6; else baseSp = 5;
    const boost = Math.min(Math.max(step - 1, 0), 2);
    const unitCap = Math.max(Math.floor(this.slotH * 0.7), 6);
    return Math.min(Math.max(baseSp + boost, 6), Math.min(unitCap, 12));
  }

  private buildCourseCards(day: WeekGridDayItem): WeekGridCardItem[] {
    const cards: WeekGridCardItem[] = [];
    const courses = [...day.courses].sort((a, b) => a.startNode - b.startNode);
    let prevEndNode = 0;

    for (const c of courses) {
      const startIdx = Math.max(c.startNode - 1, 0);
      if (startIdx < prevEndNode) continue;

      const step = Math.min(Math.max(c.step, 1), this.maxNode - startIdx);
      const cardHeight = this.slotH * step;
      const topOffset = startIdx * this.slotH;

      cards.push({
        id: c.id,
        courseName: c.courseName,
        startNode: c.startNode,
        step: step,
        cardHeight: cardHeight,
        topOffset: topOffset,
        bgColor: c.bgColor,
        isDarkOn: c.isDarkOn === 1,
      });

      prevEndNode = c.startNode + step - 1;
    }
    return cards;
  }

  private parseDays(): WeekGridDayItem[] {
    try {
      const raw = JSON.parse(this.daysJson) as Record<string, Object>[];
      const result: WeekGridDayItem[] = [];
      for (let i = 0; i < raw.length; i++) {
        const d = raw[i];
        const coursesRaw = (d['coursesJson'] as string) || '[]';
        const day: WeekGridDayItem = {
          dow: (d['dow'] as number) ?? 0,
          isToday: (d['isToday'] as number) ?? 0,
          dayName: (d['dayName'] as string) ?? '',
          dateStr: (d['dateStr'] as string) ?? '',
          courseCount: (d['courseCount'] as number) ?? 0,
          courses: JSON.parse(coursesRaw) as WeekGridCourseItem[]
        };
        result.push(day);
      }
      return result;
    } catch (e) {
      console.error('WidgetCards: WeekGridCard parseDays failed', e);
      return [];
    }
  }

  private parseSlots(): WeekGridSlotItem[] {
    try {
      return JSON.parse(this.slotsJson) as WeekGridSlotItem[];
    } catch (e) {
      console.error('WidgetCards: WeekGridCard parseSlots failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  private schemeSurface(): string { return this.parseScheme()['surface'] || '#FFFBFE'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemeSurfaceContainer(): string { return this.parseScheme()['surfaceContainer'] || '#F3EDF7'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }
  private schemePrimaryContainer(): string { return this.parseScheme()['primaryContainer'] || '#EADDFF'; }
  private schemeOnPrimaryContainer(): string { return this.parseScheme()['onPrimaryContainer'] || '#1C1B1F'; }
}

// ═══════════════════════════════════════════════════════
// TwoDayWidgetCard — 今明两天 (2×4)
// 复刻 WidgetContent.kt: TwoDayContent / TwoDayDayHeader / TwoDayCourseRow
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct TwoDayWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';

  build() {
    Column() {
      Column() {
        Text('今明两天')
          .fontSize('13fp')
          .fontWeight(FontWeight.Medium)
          .fontColor(this.schemePrimary())
        Blank(8)

        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable) {
          this.EmptyTableState()
        } else {
          this.DayContent()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg())
      .borderRadius('20vp')
      .padding('12vp')
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text('请先创建课表')
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
      Blank(4)
      Text('打开 Sleepy 创建课表')
        .fontSize('12fp')
        .fontColor(this.schemeOnSurfaceVariant())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder DayContent() {
    List() {
      ForEach(this.parseDays(), (day: TwoDayItem, dayIdx: number) => {
        ListItem() {
          Column() {
            // Day header
            Row() {
              Text(day.title)
                .fontSize('12fp')
                .fontWeight(FontWeight.Bold)
                .fontColor(this.schemePrimary())
              Blank(6)
              Text(day.dayLabel)
                .fontSize('10fp')
                .fontColor(this.schemeOnSurfaceVariant())
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (day.courses.length === 0) {
              Blank(2)
              Text('无课')
                .fontSize('11fp')
                .fontColor(this.schemeOnSurfaceVariant())
            } else {
              ForEach(day.courses, (course: TwoDayCourseItem) => {
                Row() {
                  Column() {
                    Text(course.courseName)
                      .fontSize('11fp')
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.schemeOnSurface())
                      .maxLines(1)
                    Text(course.timeStr + (course.room ? `  ·  ${course.room}` : ''))
                      .fontSize('9fp')
                      .fontColor(this.schemeOnSurfaceVariant())
                      .maxLines(1)
                  }
                  .layoutWeight(1)
                }
                .width('100%')
                .backgroundColor(course.bgColor)
                .borderRadius('8vp')
                .padding('5vp')
                .margin({ top: '3vp' })
                .alignItems(VerticalAlign.Center)
              }, (course: TwoDayCourseItem) => `wtdc-${course.id}`)
            }
          }
        }

        if (dayIdx < this.parseDays().length - 1) {
          ListItem() {
            Divider()
              .width('100%')
              .height('1vp')
              .color('#3379747E')
              .margin({ top: '6vp', bottom: '6vp' })
          }
        }
      }, (day: TwoDayItem) => `wtd-${day.isToday ? 'today' : 'tomorrow'}`)
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  private parseDays(): TwoDayItem[] {
    try {
      const arr: TwoDayJson[] = JSON.parse(this.daysJson) as TwoDayJson[];
      return arr.map((d: TwoDayJson): TwoDayItem => ({
        title: d.title,
        dayLabel: d.dayLabel,
        isToday: d.isToday === 1,
        isTomorrow: d.isTomorrow === 1,
        courses: d.courses
      }));
    } catch (e) {
      console.error('WidgetCards: TwoDayCard parseDays failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  private schemeBg(): string { return this.parseScheme()['bg'] || '#FDFCFF'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
}

// ═══════════════════════════════════════════════════════
// Interfaces
// ═══════════════════════════════════════════════════════

interface CourseCardJson { id: number; courseName: string; room: string; timeStr: string; bgColor: string; }
interface WeekListDayJson { dayOfWeek: number; dayLabel: string; isToday: number; courseCount: number; coursesJson: string; }
interface TwoDayJson { title: string; dayLabel: string; isToday: number; isTomorrow: number; courses: TwoDayCourseItem[]; }

class CourseCardData {
  id: number = 0;
  courseName: string = '';
  timeStr: string = '';
  bgColor: string = '';
  metaText: string = '';
}
class WeekListCourseItem {
  id: number = 0;
  courseName: string = '';
  room: string = '';
  startNode: number = 0;
  step: number = 0;
}
class WeekListDayItem {
  dayOfWeek: number = 0;
  dayLabel: string = '';
  isToday: boolean = false;
  courseCount: number = 0;
  courses: WeekListCourseItem[] = [];
}
class TwoDayCourseItem {
  id: number = 0;
  courseName: string = '';
  room: string = '';
  timeStr: string = '';
  bgColor: string = '';
}
class TwoDayItem {
  title: string = '';
  dayLabel: string = '';
  isToday: boolean = false;
  isTomorrow: boolean = false;
  courses: TwoDayCourseItem[] = [];
}

interface WeekGridDayItem {
  dow: number; isToday: number; dayName: string; dateStr: string;
  courseCount: number; courses: WeekGridCourseItem[];
}
interface WeekGridCourseItem {
  id: number; courseName: string; room: string; startNode: number; step: number;
  bgColor: string; isDarkOn: number;
}
interface WeekGridCardItem {
  id: number; courseName: string; startNode: number; step: number;
  cardHeight: number; topOffset: number; bgColor: string; isDarkOn: boolean;
}
interface WeekGridSlotItem { node: number; start: string; period: number; }