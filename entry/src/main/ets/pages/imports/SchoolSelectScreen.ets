/**
 * 学校选择页 — 教务直连第一步 — 重写自 SchoolSelectScreen.kt (522L)
 *
 * 数据来自 rawfile/schools.json（与 Android 目录完全一致：4140 条）
 * 右侧字母索引栏可点击/滑动跳转到对应分组
 *
 * 所有函数完整保留：
 *   - looksLikeUrl / normalizeUrl
 *   - schoolSortKey / groupByLetter
 *   - SchoolSelectScreen (struct, 用作子组件)
 *   - SectionHeader / AlphabetIndexBar / SchoolRow / UrlDirectRow / EmptyState
 */

import { JwSchoolInfo, createJwSchoolInfo, JwSchoolInfoConstants, isSchoolSupported, isSchoolUnverified, isSchoolPending, isSchoolGrad, schoolStableKey } from '../../jw/JwSchoolInfo';
import { JwProtocol } from '../../jw/JwProtocol';
import { JwImportViewModel } from '../../jw/JwImportViewModel';
import { match as pinyinMatch } from '../../utils/PinyinMatcher';
import { LightScheme, SleepyThemeContext, WakeUpColorScheme, SleepyTypography } from '../../theme/Theme';

// ─── URL 检测工具函数（完整保留 Kotlin looksLikeUrl / normalizeUrl）─────

function looksLikeUrl(s: string): boolean {
  const t = s.trim();
  if (t.startsWith("http://") || t.startsWith("https://")) return true;
  if (/^[a-zA-Z0-9][-a-zA-Z0-9]{0,62}\.[a-zA-Z]{2,}([/:].*)?$/.test(t)) return true;
  if (/^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}(:\d+)?(\/.*)?$/.test(t)) return true;
  return false;
}

function normalizeUrl(s: string): string {
  const t = s.trim();
  return (t.startsWith("http://") || t.startsWith("https://")) ? t : `https://${t}`;
}

// ─── 学校首字母分组数据结构（完整保留 Kotlin SchoolSection data class）───

class SchoolSection {
  letter: string;
  schools: JwSchoolInfo[];

  constructor(letter: string, schools: JwSchoolInfo[]) {
    this.letter = letter;
    this.schools = schools;
  }
}

/**
 * 生成学校的完整拼音排序键。
 * 使用 schools.json 中的 sortKeyFull 字段（完整拼音，如 "haerbingongchengdaxue"），
 * 保证同首字母内严格按拼音字典序排列（ha < hai < hang < he ... < hua < huanan）。
 * 完整保留 Kotlin schoolSortKey()
 */
function schoolSortKey(s: JwSchoolInfo): string {
  const firstLetter = (s.sortKey.length > 0 && /[a-zA-Z]/.test(s.sortKey[0]))
    ? s.sortKey[0].toUpperCase()
    : "★";
  // sortKeyFull 由 pypinyin 预生成，如 "haerbingongchengdaxue"
  // 缺失时 fallback 到 name（自定义 URL 场景）
  return `${firstLetter}|${s.sortKeyFull || s.name}`;
}

/** 把扁平学校列表按完整拼音排序后，按首字母分组 — 完整保留 Kotlin groupByLetter() */
function groupByLetter(schools: JwSchoolInfo[]): SchoolSection[] {
  if (schools.length === 0) return [];
  // 1. 按完整拼音排序
  const sorted = [...schools].sort((a, b) => {
    const ka = schoolSortKey(a);
    const kb = schoolSortKey(b);
    return ka.localeCompare(kb, 'zh');
  });
  // 2. 按首字母分组
  const groups = new Map<string, JwSchoolInfo[]>();
  for (const s of sorted) {
    const letter = (s.sortKey.length > 0 && /[a-zA-Z]/.test(s.sortKey[0]))
      ? s.sortKey[0].toUpperCase()
      : "★";
    if (!groups.has(letter)) {
      groups.set(letter, []);
    }
    groups.get(letter)!.push(s);
  }
  const result: SchoolSection[] = [];
  groups.forEach((schoolsInGroup, letter) => {
    result.push(new SchoolSection(letter, schoolsInGroup));
  });
  return result;
}

// ─── 主组件（子组件，被 JwImportPage 使用）─────────────────────────────

@Component
export struct SchoolSelectScreen {
  @Prop viewModel: JwImportViewModel = new JwImportViewModel();
  onSchoolSelected: (school: JwSchoolInfo) => void = () => {};
  onBack: () => void = () => {};
  @State query: string = "";
  @State schools: JwSchoolInfo[] = [];
  @State private activeLetter: string = "";
  private scroller: Scroller = new Scroller();
  // AlphabetIndexBar 触摸坐标映射用
  @State private barHeight: number = 0;

  aboutToAppear(): void {
    try {
      this.viewModel.onSchoolsChanged(() => {
        this.schools = [...this.viewModel.schools];
      });
      // 触发初始加载
      if (this.viewModel.schools.length > 0) {
        this.schools = [...this.viewModel.schools];
      }
    } catch (e) {
      console.error(`[SchoolSelectScreen] aboutToAppear failed: ${e}`);
    }
  }

  // ─── 计算属性 ──────────────────────────────────────────────────────
  // 注意：ArkTS 编译器会剥离 @Component struct 上的 get 访问器（编译产物中
  // 定义消失，调用点残留 → undefined 崩溃）。因此全部用普通方法替代。
  private safeColors(): WakeUpColorScheme {
    const candidate = SleepyThemeContext.colors;
    // Previewer 的主题上下文可能在页面首次渲染时尚未完成初始化。
    // 不能让颜色对象为空导致整个导入页渲染崩溃。
    if (candidate && typeof candidate.background === 'string' && typeof candidate.onSurface === 'string') {
      return candidate;
    }
    return LightScheme;
  }

  // 完整保留 Kotlin filtered (remember(schools, query))
  private getFiltered(): JwSchoolInfo[] {
    const q = this.query;
    if (!q.trim()) return this.schools;
    const qLower = q.trim().toLowerCase();
    const matched = this.schools.filter(s =>
      pinyinMatch(s.name, s.sortKey, q, s.aliases)
    );
    // 别名精确匹配的排前面（完整保留 Kotlin sortedByDescending 逻辑）
    return matched.sort((a, b) => {
      const aMatch = a.aliases.some((al: string) => al.toLowerCase() === qLower) ? 1 : 0;
      const bMatch = b.aliases.some((al: string) => al.toLowerCase() === qLower) ? 1 : 0;
      return bMatch - aMatch;
    });
  }

  private filtered(): JwSchoolInfo[] { return this.getFiltered(); }
  private isUrl(): boolean { return looksLikeUrl(this.query); }

  // 完整保留 Kotlin urlProtocol (detectProtocolFromUrl)
  private urlProtocol(): string | null {
    if (this.isUrl()) return this.viewModel.detectProtocolFromUrl(this.query);
    return null;
  }

  // 按字母分组（仅无搜索时显示分组+索引栏）— 完整保留 Kotlin sections
  private sections(): SchoolSection[] {
    return groupByLetter(this.filtered());
  }

  private showIndexBar(): boolean {
    return !this.query.trim() && this.sections().length > 1;
  }

  // section letter → list index 映射 — 完整保留 Kotlin letterToIndex
  // (LazyColumn item index: section header 占 1 位, schools 紧跟其后)
  private getLetterToIndex(): Map<string, number> {
    const map = new Map<string, number>();
    let idx = 0;
    for (const sec of this.sections()) {
      map.set(sec.letter, idx);
      idx++; // header
      idx += sec.schools.length; // schools
    }
    return map;
  }

  // 滚动到指定字母分组 — 完整保留 Kotlin animateScrollToItem
  private scrollToLetter(letter: string): void {
    const letterToIndex = this.getLetterToIndex();
    const targetIdx = letterToIndex.get(letter);
    if (targetIdx !== undefined) {
      this.scroller.scrollToIndex(targetIdx);
    }
  }

  // 通过触摸 Y 坐标映射到字母 — 完整保留 Kotlin AlphabetIndexBar pointerInput 逻辑
  private mapTouchYToLetter(touchY: number, letters: string[]): void {
    if (this.barHeight <= 0 || letters.length === 0) return;
    const ratio = Math.max(0, Math.min(0.999, touchY / this.barHeight));
    const idx = Math.floor(ratio * letters.length);
    if (idx >= 0 && idx < letters.length) {
      this.activeLetter = letters[idx];
      this.scrollToLetter(letters[idx]);
    }
  }

  build() {
    Column() {
      // ── Top Bar（完整保留 Kotlin TopAppBar）───────────────────────
      Row() {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(22)
            .fontColor([this.safeColors().onBackground])
        }
        .width(40).height(40)
        .backgroundColor(Color.Transparent)
        .onClick(() => this.onBack())

        Text("选择学校")
          .fontSize(SleepyTypography.titleMedium.fontSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.safeColors().onBackground)
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
          .margin({ left: 8 })
      }
      .width('100%')
      .height(56)
      .padding({ left: 4, right: 16 })
      .alignItems(VerticalAlign.Center)

      // ── Search Input（完整保留 Kotlin OutlinedTextField）──────────
      Column() {
        TextInput({ placeholder: "搜索学校名称/拼音首字母/URL", text: this.query })
          .width('100%')
          .height(48)
          .backgroundColor(this.safeColors().surfaceContainerHigh)
          .borderRadius(12)
          .padding({ left: 12, right: 12 })
          .fontColor(this.safeColors().onSurface)
          .placeholderColor(this.safeColors().onSurfaceVariant)
          .onChange((value: string) => {
            this.query = value;
          })

        Text("支持中文、拼音、缩写搜索，也可直接粘贴教务网址")
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .padding({ left: 4, top: 4 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      // ── 计数行（完整保留 Kotlin Row with school count）───────────
      Row() {
        Text(`目录 ${this.schools.length} · 已支持 ${this.schools.filter((s: JwSchoolInfo) => isSchoolSupported(s)).length} · 待验证 ${this.schools.filter((s: JwSchoolInfo) => isSchoolUnverified(s)).length}`)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)

        if (this.query.trim()) {
          Text(`匹配 ${this.filtered().length}`)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().primary)
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)
      .padding({ left: 20, right: 20, top: 4, bottom: 4 })

      // ── URL 直接登录行（完整保留 Kotlin UrlDirectRow）────────────
      if (this.isUrl()) {
        this.UrlDirectRowBuilder(this.query.trim(), this.urlProtocol(), () => {
          const school = createJwSchoolInfo(
            '', '自定义教务',
            normalizeUrl(this.query.trim()),
            this.urlProtocol(),
            JwSchoolInfoConstants.STATUS_SUPPORTED
          );
          this.onSchoolSelected(school);
        })
      }

      // ── 空状态 / 列表（完整保留 Kotlin EmptyState / LazyColumn）───
      if (this.filtered().length === 0 && !this.isUrl()) {
        this.EmptyStateBuilder(this.schools.length === 0)
      } else if (!this.isUrl() || this.filtered().length > 0) {
        // ── 学校列表 + 字母索引栏 ──────────────────────────────────
        Row() {
          // 学校列表（完整保留 Kotlin LazyColumn with sections + items）
          List({ scroller: this.scroller }) {
            ForEach(this.sections(), (section: SchoolSection) => {
              // Section header
              ListItem() {
                this.SectionHeaderBuilder(section.letter)
              }

              // Schools
              ForEach(section.schools, (school: JwSchoolInfo) => {
                ListItem() {
                  Column() {
                    this.SchoolRowBuilder(school, () => {
                      this.onSchoolSelected(school);
                    })
                    Divider()
                      .strokeWidth(0.5)
                      .color(this.safeColors().outlineVariant)
                  }
                }
              }, (school: JwSchoolInfo) => schoolStableKey(school))
            }, (section: SchoolSection) => `header_${section.letter}`)
          }
          .layoutWeight(1)
          .height('100%')
          .divider({ strokeWidth: 0 })
          .scrollBar(BarState.Off)

          // 字母索引栏（完整保留 Kotlin AlphabetIndexBar + 触摸滑动）
          if (this.showIndexBar()) {
            this.AlphabetIndexBarBuilder(
              this.sections().map(s => s.letter)
            )
          }
        }
        .layoutWeight(1)
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.safeColors().background)
  }

  // ── SectionHeader Builder（完整保留 Kotlin SectionHeader）────────
  @Builder
  SectionHeaderBuilder(letter: string) {
    Row() {
      Text(letter)
        .fontSize(SleepyTypography.titleSmall.fontSize)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.safeColors().primary)
        .backgroundColor(this.safeColors().primaryContainer)
        .borderRadius(6)
        .padding({ left: 10, right: 10, top: 2, bottom: 2 })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 8, bottom: 8 })
  }

  // ── AlphabetIndexBar Builder（完整保留 Kotlin 原版触摸+滑动跳转逻辑）─
  // 使用 onTouch (TouchEvent) 获取绝对 Y 坐标映射到字母，
  // 完全复制 Kotlin awaitPointerEventScope(Press/Move) 的行为。
  @Builder
  AlphabetIndexBarBuilder(letters: string[]) {
    Column() {
      ForEach(letters, (letter: string) => {
        Text(letter)
          .fontSize(SleepyTypography.labelSmall.fontSize)
          .fontColor(this.activeLetter === letter ? this.safeColors().primary : this.safeColors().onSurfaceVariant)
          .fontWeight(this.activeLetter === letter ? FontWeight.Bold : FontWeight.Normal)
          .backgroundColor(this.activeLetter === letter ? this.safeColors().primaryContainer : Color.Transparent)
          .borderRadius(4)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .width('100%')
          .textAlign(TextAlign.Center)
      }, (letter: string) => letter)
    }
    .width(32)
    .height('100%')
    .justifyContent(FlexAlign.SpaceEvenly)
    .alignItems(HorizontalAlign.Center)
    .padding({ right: 4 })
    .onAreaChange((oldArea: Area, newArea: Area) => {
      // 记录 bar 高度和全局 Y 起始位置，用于 onTouch 坐标映射
      this.barHeight = newArea.height as number;
    })
    .hitTestBehavior(HitTestMode.Default)
    .onTouch((event: TouchEvent) => {
      if (this.barHeight <= 0 || letters.length === 0) return;
      // 完整保留 Kotlin 逻辑：Press 或 Move 时，获取绝对 Y → 计算比例 → 映射字母
      // 注意：event.touches 给出的是相对于被触摸组件的坐标（含父组件变换）
      // 但我们用的是 Column 的局部坐标，SpaceEvenly 分布下直接用触摸 Y/barHeight
      if (event.type === TouchType.Down || event.type === TouchType.Move) {
        const touch = event.touches[0];
        // change.touches[0].y 是相对当前组件的 y 坐标
        if (touch) {
          // 触摸点在 Column 内部的局部 Y 坐标
          const localY = touch.y;
          this.mapTouchYToLetter(localY, letters);
        }
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.activeLetter = "";
      }
      // 不消费事件，让点击也能生效
    })
  }

  // ── SchoolRow Builder（完整保留 Kotlin SchoolRow）────────────────
  @Builder
  SchoolRowBuilder(school: JwSchoolInfo, onClick: () => void) {
    Row() {
      // Icon box（完整保留 Kotlin Icons.Outlined.School）
      Row() {
        SymbolGlyph($r('sys.symbol.book'))
          .fontSize(20)
          .fontColor([this.safeColors().onPrimaryContainer])
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(this.safeColors().primaryContainer)
      .justifyContent(FlexAlign.Center)

      // School info（完整保留 Kotlin column with name + url subtitle）
      Column() {
        Row() {
          if (school.status !== JwSchoolInfoConstants.STATUS_SUPPORTED && !isSchoolUnverified(school)) {
            Text(isSchoolPending(school) ? "待适配" : isSchoolGrad(school) ? "研究生" : "旧版")
              .fontSize(SleepyTypography.labelSmall.fontSize)
              .fontColor(this.safeColors().onSurfaceVariant)
              .backgroundColor(this.safeColors().surfaceContainerHigh)
              .borderRadius(4)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .margin({ right: 6 })
          }
          Text(school.name)
            .fontSize(SleepyTypography.bodyLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.safeColors().onSurface)
        }

        if (school.url) {
          Text(`${JwProtocol.displayName(school.type)} · ${school.url.replace('https://', '').replace('http://', '').replace(/\/$/, '')}`)
            .fontSize(SleepyTypography.bodySmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 14, bottom: 14 })
    .onClick(() => onClick())
  }

  // ── UrlDirectRow Builder（完整保留 Kotlin UrlDirectRow）──────────
  @Builder
  UrlDirectRowBuilder(url: string, protocolType: string | null, onClick: () => void) {
    Row() {
      // Icon box（完整保留 Kotlin Icons.Outlined.Link）
      Row() {
        SymbolGlyph($r('sys.symbol.link'))
          .fontSize(20)
          .fontColor([this.safeColors().onPrimary])
      }
      .width(36)
      .height(36)
      .borderRadius(10)
      .backgroundColor(this.safeColors().primary)
      .justifyContent(FlexAlign.Center)

      // Info（完整保留 Kotlin column with url + protocol detection）
      Column() {
        Text("URL 直接登录")
          .fontSize(SleepyTypography.bodyLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.safeColors().primary)

        Text(url)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(this.safeColors().onSurfaceVariant)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        // 完整保留 Kotlin protocolType 显示逻辑
        if (protocolType) {
          Text(`已检测: ${JwProtocol.displayName(protocolType || "")}`)
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().primary)
        } else {
          Text("自动检测协议")
            .fontSize(SleepyTypography.labelSmall.fontSize)
            .fontColor(this.safeColors().onSurfaceVariant)
        }
      }
      .layoutWeight(1)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding({ left: 16, right: 4, top: 14, bottom: 14 })
    .onClick(() => onClick())
  }

  // ── EmptyState Builder（完整保留 Kotlin EmptyState）──────────────
  @Builder
  EmptyStateBuilder(isLoading: boolean) {
    Column() {
      Text(isLoading ? "加载中..." : "未找到学校")
        .fontSize(SleepyTypography.bodyMedium.fontSize)
        .fontColor(this.safeColors().onSurfaceVariant)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}