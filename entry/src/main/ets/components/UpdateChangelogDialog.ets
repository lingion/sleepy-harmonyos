/**
 * UpdateChangelogDialog — 更新日志对话框
 * 对齐 Android ui/screen/mine/UpdateChangelogDialog.kt (292 行)
 *
 * Android 侧用 sealed class UpdateUiState 表达五种状态, 本文件用枚举
 * UpdateDialogPhase 表达同一组状态:
 *   IDLE / CHECKING / NO_UPDATE      → 不弹窗(Android 里这三个状态什么都不渲染)
 *   UPDATE_AVAILABLE                 → 标题 + 更新日志 + 「取消」/「下载」
 *   DOWNLOADING                      → 标题(带进度) + 进度条 + 「取消」
 *   INSTALLING                       → 标题 + 无按钮(等系统安装器)
 *   FAILED                           → 标题 + 错误文案 + 「取消」/「重试」
 *
 * 平台差异(必须说清):
 *   Android 的 Downloading/Installing 来自「下载 APK → 拉起系统安装器」。
 *   HarmonyOS 无 APK 分发(经 AppGallery 更新), 鸿蒙端没有真正的下载通道,
 *   所以这两个状态由调用方驱动, 本组件只负责渲染 + 把按钮事件回调出去。
 *
 * 更新日志正文由调用方通过 changelog 传入; 本文件同时内置一份 EMBEDDED_CHANGELOG
 * (与 Android GitHub Release body 同源), 供没有联网更新通道的鸿蒙端直接展示。
 */
import { colors } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';

// ─── 内置更新日志正文 ─────────────────────────────────────────
// 来源: Android 仓库 docs/release-notes-v1.0.68.md
// (.github/workflows/release.yml 把该文件原文作为 GitHub Release body 上传,
//  Android 端运行时从 GitHub Releases API 取 release.body)
// 格式与 Android 完全一致: 英文在前中文在后, ### 标题 / - 列表 / **粗体** / `代码`。
export const EMBEDDED_CHANGELOG_VERSION: string = '1.0.68';

export const EMBEDDED_CHANGELOG_LINES: string[] = [
  '# Sleepy v1.0.68',
  '',
  'Choose Today as your startup page, import timetables from Qingdao City University, and resize quick-add courses in Liquid Glass mode.',
  '',
  '## What\'s New',
  '',
  '### Open Sleepy on Today',
  '',
  'Choose **Today** in **Settings > Schedule Display > Default schedule view** to open the app on the Today page after launch. Grid remains the default for new installations, and the Schedule tab keeps its grid layout when Today is selected as the startup page (PR #478).',
  '',
  '### Two more verified school entries',
  '',
  '- **Tongji University (Graduate)** is now listed as supported. A successful import report covered 19 courses (PR #477).',
  '- **Qingdao City University** is now listed as supported. A successful import report covered 53 courses (PR #480).',
  '',
  '## Fixes',
  '',
  '- **Qingdao City University timetable import:** Sleepy now uses the timetable response already received by the school page after its verification step. This avoids sending the same request again when the portal rejects it. The same fallback is available for other newer Zhengfang portals when direct fetching is blocked, including WebVPN and `/kbcx/` entry paths. Open the timetable page and wait for the courses to load before tapping Import. Contributor @z2bguoguo (PR #479).',
  '- **Quick-add resizing in Liquid Glass:** The top and bottom handles of a quick-add course capsule now resize the selected period range instead of triggering the glass drag effect. Tapping the middle of the capsule still confirms the course (PR #481).',
  '- **Timetable script parsing:** Sleepy now reads course names assembled from static strings and variable aliases, ignores timetable-like text inside regular-expression examples, and locates the course list in UCAS responses even when unrelated data appears first (PR #464).',
  '',
  '## Known Limitations',
  '',
  '- For newer Zhengfang portals that use the page-response fallback, complete the school\'s verification and wait for the timetable to appear before tapping Import. If you change the semester or filters, query the timetable again before importing.',
  '- The script-parsing changes passed automated regression tests, but PR #464 did not include a live authenticated-account or Android WebView import test.',
  '- Full Liquid Glass refraction requires Android 13 or later. Earlier Android versions use the supported fallback appearance.',
  '',
  '## Verification',
  '',
  '- User-facing changes: PR #464, #477, #478, #479, #480 and #481.',
  '- CI: main-branch run `45951633890` passed all 8 jobs for commit `f69402e4d163774dd4c01d22e8a416c4ec6b1108`: commit lint, release-notes consumer checks, school catalog check, collector tests, academic fetch-script tests, Android lint, Android assemble and Android unit tests. The Android unit-test job passed `:app:testDebugUnitTest`, `:liquid-glass-runtime:testAndroidHostTest` and the release-console lifecycle test; the assemble job passed `:app:assembleRelease`. The Actions log does not expose a single aggregate test count.',
  '- School import reports: Tongji University (Graduate), 19 courses; Qingdao City University, 53 courses.',
  '- Release version: `1.0.68 / 10068`.',
  '- The tag-triggered Release workflow reruns unit tests, builds production-signed APKs, verifies their signing certificates against the configured release keystore, and attaches `sha256sums.txt` with the final APK fingerprints.',
  '- Contributors this release: @z2bguoguo (Qingdao City University timetable import fix, PR #479).',
  '',
  '# Sleepy v1.0.68',
  '',
  '启动时可直接进入「今日」页，青岛城市学院课表现已支持导入，液态玻璃模式下也能正常调整快速加课的节次。',
  '',
  '## 新增功能',
  '',
  '### 启动时进入「今日」页',
  '',
  '在**设置 > 课表显示 > 默认课表视图**中选择「今日」，下次启动 Sleepy 时就会直接进入今日页。新安装仍默认使用网格视图；选择今日页作为启动页面后，课表页内部也继续保持网格布局（PR #478）。',
  '',
  '### 新增两所已验证支持的学校',
  '',
  '- **同济大学（研究生）**现已标记为已支持。成功导入报告包含 19 门课程（PR #477）。',
  '- **青岛城市学院**现已标记为已支持。成功导入报告包含 53 门课程（PR #480）。',
  '',
  '## 修复',
  '',
  '- **修复青岛城市学院课表导入：**教务页面完成校方验证并显示课表后，Sleepy 会直接使用页面已经收到的课表响应，避免再次请求被校方拒绝的接口。新版正方门户在主动抓取受阻时也会使用这一回退方式，兼容 WebVPN 和裸 `/kbcx/` 入口。导入前请先打开课表页面，完成验证并等待课程加载。贡献者 @z2bguoguo（PR #479）。',
  '- **修复液态玻璃下快速加课无法调整节次：**现在拖动课程胶囊顶部或底部的把手即可调整起止节次，不会再被玻璃拖拽效果抢占；点击胶囊中间区域仍可确认加课（PR #481）。',
  '- **改进教务脚本解析：**现在可以识别由静态字符串拼接或变量别名组成的课程名称，不会把正则表达式示例文本误识别成课程；解析中国科学院大学（UCAS）课表时，也能跳过前置无关数据并找到实际课程列表（PR #464）。',
  '',
  '## 已知限制',
  '',
  '- 对使用页面响应回退方式的新版正方门户，需要先完成校方验证并等待课表显示，再点击导入。切换学期或筛选条件后，请重新查询课表。',
  '- 本版教务脚本解析改动已通过自动化回归测试；PR #464 未进行真实账号登录或 Android WebView 在线导入验证。',
  '- 完整液态玻璃折射效果需要 Android 13 或更新版本。更早版本的 Android 继续使用兼容外观。',
  '',
  '## 验证',
  '',
  '- 用户可感知变更对应 PR：#464、#477、#478、#479、#480、#481。',
  '- CI：主线 CI `45951633890` 在提交 `f69402e4d163774dd4c01d22e8a416c4ec6b1108` 上的 8 项任务全部通过：提交规范检查、官网更新日志消费检查、学校目录检查、采集器测试、教务抓取脚本测试、Android Lint、Android 构建和 Android 单元测试。Android 单元测试任务通过了 `:app:testDebugUnitTest`、`:liquid-glass-runtime:testAndroidHostTest` 和 Release 控制台生命周期测试；构建任务通过了 `:app:assembleRelease`。Actions 日志没有提供统一的测试总数。',
  '- 学校导入报告：同济大学（研究生）19 门课；青岛城市学院 53 门课。',
  '- 发布版本：`1.0.68 / 10068`。',
  '- 标签触发的 Release 工作流会重新运行单元测试、构建正式签名 APK、校验 APK 签名证书与项目配置的 Release 密钥一致，并将包含最终 APK 指纹的 `sha256sums.txt` 附加到 GitHub Release。',
  '- 本版贡献者：@z2bguoguo（修复青岛城市学院课表导入，PR #479）。'
];

/** 内置更新日志全文 */
export const EMBEDDED_CHANGELOG: string = EMBEDDED_CHANGELOG_LINES.join('\n');

// ─── 更新状态 ─────────────────────────────────────────────────

/** 对齐 Android sealed class UpdateUiState 的状态集合 */
export enum UpdateDialogPhase {
  /** 无事发生 — 不渲染 */
  IDLE = 0,
  /** 正在检查更新 — 不渲染 */
  CHECKING = 1,
  /** 已是最新 — 不渲染 */
  NO_UPDATE = 2,
  /** 有新版本 — 渲染 + 「下载」 */
  UPDATE_AVAILABLE = 3,
  /** 下载中 — 渲染 + 进度条 + 「取消」 */
  DOWNLOADING = 4,
  /** 正在打开安装器 — 渲染 + 无按钮 */
  INSTALLING = 5,
  /** 失败 — 渲染 + 错误文案 + 「重试」 */
  FAILED = 6
}

// ─── Markdown 解析 ────────────────────────────────────────────
// 移植自 Android util/MarkdownBlocks.kt (122 行)。
// 覆盖 release notes 实际用到的语法: # 标题、- 列表、**粗体**、`代码`、
// [文字](链接)、普通段落; 其余语法按普通文本原样显示。

/** 块级元素类型 */
export enum MarkdownBlockKind {
  HEADING = 0,
  BULLET = 1,
  PARAGRAPH = 2
}

/** 一个块级元素 */
export class MarkdownBlock {
  kind: MarkdownBlockKind = MarkdownBlockKind.PARAGRAPH;
  /** 标题层级 1-6 */
  level: number = 0;
  /** 标题文本 / 段落文本 */
  text: string = '';
  /** 列表项 */
  items: string[] = [];
}

/** 行内元素类型 */
export enum MarkdownInlineKind {
  TEXT = 0,
  BOLD = 1,
  CODE = 2,
  LINK = 3
}

/** 一个行内元素 */
export class MarkdownInline {
  kind: MarkdownInlineKind = MarkdownInlineKind.TEXT;
  text: string = '';
  url: string = '';
}

const RAW_HTML_TAG: RegExp = new RegExp('</?[A-Za-z][^>]*>', 'g');
const TRAILING_CR: RegExp = new RegExp('\\r$');
const TRAILING_SPACE: RegExp = new RegExp('[ \\t]+$');
const HEADING_RE: RegExp = new RegExp('^(#{1,6})\\s+(.*)$');
const BULLET_RE: RegExp = new RegExp('^[-*+]\\s+(.*)$');
const BOLD_RE: RegExp = new RegExp('\\*\\*(.+?)\\*\\*');
const CODE_RE: RegExp = new RegExp('`([^`]+)`');
const LINK_RE: RegExp = new RegExp('\\[([^\\]]+)]\\(([^)]+)\\)');

/** 去掉裸 HTML 标签 — 对齐 Android MarkdownBlocks.stripRawHtmlTags */
export function stripRawHtmlTags(text: string): string {
  return text.replace(RAW_HTML_TAG, '');
}

/** 解析 markdown → 块结构 — 对齐 Android MarkdownBlocks.parse */
export function parseMarkdownBlocks(markdown: string): MarkdownBlock[] {
  const blocks: MarkdownBlock[] = [];
  let listItems: string[] = [];
  let paragraphLines: string[] = [];

  const flushList = (): void => {
    if (listItems.length > 0) {
      const block = new MarkdownBlock();
      block.kind = MarkdownBlockKind.BULLET;
      block.items = listItems.slice();
      blocks.push(block);
      listItems = [];
    }
  };
  const flushParagraph = (): void => {
    if (paragraphLines.length > 0) {
      const block = new MarkdownBlock();
      block.kind = MarkdownBlockKind.PARAGRAPH;
      block.text = paragraphLines.join(' ').trim();
      blocks.push(block);
      paragraphLines = [];
    }
  };
  const flushAll = (): void => {
    flushList();
    flushParagraph();
  };

  const rawLines: string[] = markdown.split('\n');
  for (const rawLine of rawLines) {
    const line: string = rawLine.replace(TRAILING_CR, '').replace(TRAILING_SPACE, '');
    const t: string = stripRawHtmlTags(line.trim()).trim();
    if (t === '') {
      // 空行 = 块边界
      flushAll();
    } else if (HEADING_RE.test(t)) {
      flushAll();
      const m: RegExpExecArray | null = HEADING_RE.exec(t);
      if (m !== null) {
        const block = new MarkdownBlock();
        block.kind = MarkdownBlockKind.HEADING;
        block.level = m[1].length;
        block.text = m[2].trim();
        blocks.push(block);
      }
    } else if (BULLET_RE.test(t)) {
      flushParagraph();
      let v: string = t;
      if (v.startsWith('-')) v = v.substring(1);
      if (v.startsWith('*')) v = v.substring(1);
      if (v.startsWith('+')) v = v.substring(1);
      listItems.push(v.trim());
    } else {
      flushList();
      paragraphLines.push(t);
    }
  }
  flushAll();
  return blocks;
}

/** 从 offset 起找该正则的第一个匹配 */
function findFrom(pattern: RegExp, text: string, from: number): RegExpExecArray | null {
  const re: RegExp = new RegExp(pattern.source, 'g');
  re.lastIndex = from;
  return re.exec(text);
}

/** 解析行内语法 → span 列表 — 对齐 Android MarkdownBlocks.parseInline */
export function parseMarkdownInline(text: string): MarkdownInline[] {
  const spans: MarkdownInline[] = [];
  const patterns: RegExp[] = [BOLD_RE, CODE_RE, LINK_RE, RAW_HTML_TAG];
  let i: number = 0;
  while (i < text.length) {
    let bestMatch: RegExpExecArray | null = null;
    let bestKind: number = -1;
    for (let kind: number = 0; kind < patterns.length; kind++) {
      const m: RegExpExecArray | null = findFrom(patterns[kind], text, i);
      if (m !== null && (bestMatch === null || m.index < bestMatch.index)) {
        bestMatch = m;
        bestKind = kind;
      }
    }
    if (bestMatch === null) {
      const span = new MarkdownInline();
      span.kind = MarkdownInlineKind.TEXT;
      span.text = text.substring(i);
      spans.push(span);
      break;
    }
    if (bestMatch.index > i) {
      const span = new MarkdownInline();
      span.kind = MarkdownInlineKind.TEXT;
      span.text = text.substring(i, bestMatch.index);
      spans.push(span);
    }
    const hit = new MarkdownInline();
    if (bestKind === 0) {
      hit.kind = MarkdownInlineKind.BOLD;
      hit.text = bestMatch[1];
    } else if (bestKind === 1) {
      hit.kind = MarkdownInlineKind.CODE;
      hit.text = bestMatch[1];
    } else if (bestKind === 2) {
      hit.kind = MarkdownInlineKind.LINK;
      hit.text = bestMatch[1];
      hit.url = bestMatch[2];
    } else {
      // 裸 HTML 标签不产生文本
      hit.kind = MarkdownInlineKind.TEXT;
      hit.text = '';
    }
    if (hit.text !== '') {
      spans.push(hit);
    }
    i = bestMatch.index + bestMatch[0].length;
  }
  return spans;
}

// ─── 组件 ─────────────────────────────────────────────────────

@Component
export struct UpdateChangelogDialog {
  /** 当前状态 — 决定标题/进度条/按钮 */
  @Prop phase: UpdateDialogPhase = UpdateDialogPhase.IDLE;
  /** 新版本号 */
  @Prop version: string = '';
  /** 更新日志正文(markdown) */
  @Prop changelog: string = EMBEDDED_CHANGELOG;
  /** 下载地址 */
  @Prop downloadUrl: string = '';
  /** 下载进度 0-100; 负数 = 不显示进度条 */
  @Prop progress: number = -1;
  /** 失败原因 */
  @Prop failMessage: string = '';
  /** 深色模式 */
  @Prop isDark: boolean = false;

  /** 关闭(Android onDismiss) */
  onDismiss?: () => void;
  /** 「下载」— 对齐 Android onDownload(version, changelog, url) */
  onDownload?: (version: string, changelog: string, url: string) => void;
  /** 「取消下载」— 对齐 Android onCancelDownload */
  onCancelDownload?: () => void;
  /** 「重试」— 对齐 Android onRetry(version, changelog, url) */
  onRetry?: (version: string, changelog: string, url: string) => void;

  // ── 标题 ──

  /** 对齐 Android 标题三分支 */
  private titleText(): string {
    if (this.phase === UpdateDialogPhase.INSTALLING) {
      return getContext(this).resourceManager.getStringSync($r('app.string.update_installing'));
    }
    if (this.phase === UpdateDialogPhase.DOWNLOADING) {
      return getContext(this).resourceManager.getStringSync($r('app.string.cmp_downloading_pct', this.progress));
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.update_found_title', this.version));
  }

  /** 是否允许点遮罩关闭 — 下载中不允许(对齐 Android onDismissRequest) */
  private dismissible(): boolean {
    return this.phase !== UpdateDialogPhase.DOWNLOADING;
  }

  private dismiss(): void {
    if (!this.dismissible()) {
      return;
    }
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  private cancelDownload(): void {
    if (this.onCancelDownload) {
      this.onCancelDownload();
    }
  }

  private download(): void {
    if (this.onDownload) {
      this.onDownload(this.version, this.changelog, this.downloadUrl);
    }
  }

  private retry(): void {
    if (this.onRetry) {
      this.onRetry(this.version, this.changelog, this.downloadUrl);
    }
  }

  // ── Markdown 渲染 ──

  private textColor(): string {
    return colors(this.isDark).onSurfaceVariant;
  }

  private accentColor(): string {
    return colors(this.isDark).primary;
  }

  /**
   * 行内 markdown → 富文本(Text + Span 子组件)。
   *
   * ArkUI 的 Text.setStyledString 只挂在 TextController 上, 不在 TextAttribute 上,
   * 因此这里用 Text { Span } 的原生富文本写法:
   *   粗体 → Span.fontWeight(Bold)
   *   代码 → Span.fontFamily('monospace')
   *   链接 → Span.fontColor(accent) + Span.decoration({type: Underline})
   */
  @Builder
  InlineText(text: string) {
    Text() {
      ForEach(parseMarkdownInline(text), (span: MarkdownInline, index: number) => {
        if (span.kind === MarkdownInlineKind.BOLD) {
          Span(span.text)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.textColor());
        } else if (span.kind === MarkdownInlineKind.CODE) {
          Span(span.text)
            .fontFamily('monospace')
            .fontColor(this.textColor());
        } else if (span.kind === MarkdownInlineKind.LINK) {
          Span(span.text)
            .fontColor(this.accentColor())
            .decoration({ type: TextDecorationType.Underline, color: this.accentColor() });
        } else {
          Span(span.text)
            .fontColor(this.textColor());
        }
      }, (span: MarkdownInline, index: number) => `span-${index}-${span.kind}`);
    }
    .fontSize(12)
    .fontColor(this.textColor())
    .width('100%');
  }

  /** 标题层级字号 — 对齐 Android MarkdownChangelog 的三级映射 */
  private headingFontSize(level: number): number {
    if (level === 1) return 20;
    if (level === 2) return 16;
    return 14;
  }

  @Builder
  MarkdownBlockView(block: MarkdownBlock) {
    if (block.kind === MarkdownBlockKind.HEADING) {
      Text(block.text)
        .fontSize(this.headingFontSize(block.level))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.textColor())
        .width('100%')
        .margin({ top: 10, bottom: 2 });
    } else if (block.kind === MarkdownBlockKind.BULLET) {
      Column() {
        ForEach(block.items, (item: string, index: number) => {
          Row() {
            Text('•')
              .fontSize(12)
              .fontColor(this.accentColor());
            this.InlineText(item);
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ left: 6, top: 2, bottom: 2 });
        }, (item: string, index: number) => `bullet-${index}`);
      }
      .width('100%');
    } else {
      this.InlineText(block.text);
    }
  }

  @Builder
  MarkdownView(markdown: string) {
    Column() {
      ForEach(parseMarkdownBlocks(markdown), (block: MarkdownBlock, index: number) => {
        this.MarkdownBlockView(block);
      }, (block: MarkdownBlock, index: number) => `block-${index}`);
    }
    .width('100%');
  }

  // ── 按钮 ── (旧 SecondaryButton/PrimaryButton 已替换为共享 DialogActionButtons)

  build() {
    if (this.phase === UpdateDialogPhase.IDLE ||
      this.phase === UpdateDialogPhase.CHECKING ||
      this.phase === UpdateDialogPhase.NO_UPDATE) {
      // Android: Idle/Checking/NoUpdate 不弹窗
    } else {
      Stack({ alignContent: Alignment.Center }) {
        // 遮罩 — 点击等同关闭(下载中不关)
        Column()
          .width('100%').height('100%')
          .backgroundColor('#00000040')
          .onClick(() => { this.dismiss(); });

        Column() {
          // ── 标题 ──
          Text(this.titleText())
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ top: 24, left: 24, right: 24 });

          // ── 正文 ──
          Scroll() {
            Column() {
              if (this.phase === UpdateDialogPhase.FAILED) {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.update_download_failed', this.failMessage)))
                  .fontSize(14)
                  .fontColor(colors(this.isDark).error)
                  .width('100%')
                  .margin({ bottom: 8 });
              }
              if (this.progress >= 0) {
                Progress({ value: this.progress, type: ProgressType.Linear })
                  .width('100%')
                  .height(3)
                  .color(colors(this.isDark).primary)
                  .style({ strokeWidth: 3 })
                  .margin({ bottom: 4 });
                Text(getContext(this).resourceManager.getStringSync($r('app.string.cmp_downloading_pct', this.progress)))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%')
                  .margin({ bottom: 8 });
              }
              if (this.changelog.trim() !== '') {
                this.MarkdownView(this.changelog);
              }
            }
            .width('100%')
            .padding({ top: 14, left: 24, right: 24 });
          }
          .width('100%')
          .constraintSize({ maxHeight: 320 })
          .scrollBar(BarState.Off);

          // ── 按钮 ──
          if (this.phase === UpdateDialogPhase.UPDATE_AVAILABLE) {
            // 按钮 — 对齐 Android UpdateChangelogDialog.kt:136-142 DialogActionButtons(下载/取消)
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.update_download')),
              onConfirm: (): void => { this.download(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.dismiss(); },
              isDark: this.isDark
            })
              .padding({ left: 24, right: 24, top: 20, bottom: 24 });
          } else if (this.phase === UpdateDialogPhase.DOWNLOADING) {
            Button($r('app.string.cancel'))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSecondaryContainer)
              .backgroundColor(colors(this.isDark).secondaryContainer)
              .borderRadius(12)
              .width('100%')
              .margin({ left: 24, right: 24, top: 20, bottom: 24 })
              .onClick(() => { this.cancelDownload(); });
          } else if (this.phase === UpdateDialogPhase.FAILED) {
            // 按钮 — 对齐 Android UpdateChangelogDialog.kt:183-189 DialogActionButtons(重试/取消)
            DialogActionButtons({
              confirmText: getContext(this).resourceManager.getStringSync($r('app.string.update_retry')),
              onConfirm: (): void => { this.retry(); },
              dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
              onDismiss: (): void => { this.dismiss(); },
              isDark: this.isDark
            })
              .padding({ left: 24, right: 24, top: 20, bottom: 24 });
          }
          // INSTALLING: 无按钮, 等系统安装器
        }
        .width('84%')
        .borderRadius(24)
        .backgroundColor(colors(this.isDark).surfaceContainerHighest)
        .shadow({ radius: 16, color: '#00000020' });
      }
      .width('100%').height('100%');
    }
  }
}
