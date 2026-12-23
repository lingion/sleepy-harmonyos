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
import { colors, SleepyTypography, SleepyShapes } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import {
  dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleGap, dialogBodyFontSize, dialogBodyLineHeight,
  dialogShellBackground, dialogShellBlur
} from './GlassDialogShell';

// ─── 内置更新日志正文 ─────────────────────────────────────────
// 来源: Android 仓库 docs/release-notes-v1.1.0.md (v1.1.0 = 对齐基线 github/main 2821323d2, 含 d9386b204 致谢修订)
// (.github/workflows/release.yml 把该文件原文作为 GitHub Release body 上传,
//  Android 端运行时从 GitHub Releases API 取 release.body)
// 格式与 Android 完全一致: 英文在前中文在后, ### 标题 / - 列表 / **粗体** / `代码`。
export const EMBEDDED_CHANGELOG_VERSION: string = '1.1.0';

export const EMBEDDED_CHANGELOG_LINES: string[] = [
  '# Sleepy v1.1.0',
  '',
  'Widgets can now be styled per instance, schedules can be shared as encrypted web previews, and this release fixes course editing, settings navigation, and week changes.',
  '',
  '## What\'s New',
  '',
  '### Per-widget appearance controls',
  '',
  'Each of the 15 registered widget variants can now have its own background opacity and color. Widgets follow the app theme by default; you can also choose a preset or custom color and preview it while editing. Today and Two-Day widgets also let you choose between course bars and color markers and show or hide the remaining-course capsule. The per-instance background opacity control originated in contributor @PE884818\'s Today-widget implementation (PR #505); this release carries that original commit forward and extends the appearance controls to every widget variant (PR #510).',
  '',
  '### Encrypted timetable web previews',
  '',
  'Create a web-preview link from the schedule share sheet or export page. The timetable data is compressed and encrypted with AES-128-GCM before it goes into the link. The URL carries an encoded token, not readable timetable text. Open the link in a browser to preview the shared timetable.',
  '',
  '### Restore automatic group colors',
  '',
  'If you have assigned a custom group color to a course, you can now restore its default automatic color from the course editor. The change is applied when you save the course; leaving without saving discards the draft.',
  '',
  '## Improvements and Fixes',
  '',
  '- **Smoother week navigation.** Gesture-based week changes now synchronize the selected week after the page transition settles. Arrow navigation uses a 300 ms easing animation without the old edge stretch.',
  '- **Cross-week dragging survives a cancelled page turn.** A course card stays with your finger while crossing a week boundary. If the edge gesture is cancelled, the floating card returns to its original position so you can keep dragging.',
  '- **Course action menus no longer get clipped.** Long-press menus measure their full button width before expanding. In the rightmost visible course column, the edit and delete actions are stacked vertically to stay inside the column.',
  '- **Widget editor preview stays in view.** The live widget preview now appears above its editing controls.',
  '- **Settings are easier to scan.** The Mine page groups its entries under Appearance & Display, Reminders & Schedule, General & Data, and About, with a status summary for each group. The 29 Schedule Display controls now use expandable sections, with shared explanations kept in one place. Subpages also share consistent top-bar and scrolling behavior.',
  '- Opening an existing period table now shows an "Edit period table" title. The About page no longer repeats its "Version information" heading.',
  '',
  '## Known Limitations',
  '',
  '- Widget appearance has not been verified across a physical-launcher matrix covering different wallpapers, launchers, and device sizes. Actual rendering can vary by launcher and Android version.',
  '- Opening a web-preview link requires a browser and an internet connection.',
  '',
  '## Verification',
  '',
  '- Mainline baseline includes PR #518, #519, #520, #521, #522, #523, #524, #525, #526, #527, #528, #529, #530, #531, #510, and #533.',
  '- The tag-triggered Release workflow reruns unit tests, builds production-signed APKs, verifies their signing certificates against the release keystore, and attaches `sha256sums.txt`.',
  '- Release version: `versionName 1.1.0`, `versionCode 10100`, derived from tag `v1.1.0`.',
  '- APK SHA-256 values are listed in `sha256sums.txt` attached to this release.',
  '- Contributors this release: @PE884818 (first-time contributor; Today-widget background opacity PR #505, original commit carried forward in PR #510) and @jim139129 (About-page cleanup PR #523, settings-row alignment PR #524, period-table editor title PR #525, iOS README and license links PR #526, JDK update PR #527, repository documentation cleanup PR #528, course-menu clipping fix PR #529, week-navigation and cross-week drag fixes PR #530, and settings/test cleanup PR #531).',
  '',
  '# Sleepy v1.1.0',
  '',
  '小组件新增独立外观配置，课表分享新增加密网页预览链接，课程编辑、设置布局和翻周交互也有调整。',
  '',
  '## 新增功能',
  '',
  '### 小组件支持独立外观配置',
  '',
  '15种已注册小组件变体现在都可以分别设置背景不透明度和底色。默认跟随应用主题，也可以选择预设色或自定义颜色，并在编辑时预览。今日和双日小组件还可以选择课程条或颜色标记样式，并控制是否显示剩余课程胶囊。按实例调节背景不透明度的能力源自贡献者 @PE884818 的今日小组件实现（PR #505）；本版本保留其原始提交，并把外观配置扩展到全部小组件变体（PR #510）。',
  '',
  '### 加密课表网页预览',
  '',
  '现在可以从课表分享弹窗或导出页面生成网页预览链接。课表内容会先压缩，再使用 AES-128-GCM 加密后编码进链接。URL 中是编码后的令牌，不会直接出现可读的课表文本。用浏览器打开链接即可预览分享的课表。',
  '',
  '### 恢复课程组色的默认自动配色',
  '',
  '如果曾为课程设置自定义组色，现在可以在课程编辑页恢复系统默认自动配色。修改会在保存课程时生效；不保存直接离开，草稿会被丢弃。',
  '',
  '## 改进与修复',
  '',
  '- **翻周更顺畅。** 手势翻周会等页面切换动画稳定后再同步选中周；箭头翻周使用300毫秒缓动，并取消原有的边界拉伸效果。',
  '- **取消边缘翻页后仍可继续拖课。** 课程卡片跨越周边界时会继续跟随手势；如果边缘翻页手势被取消，浮动课程卡会回到原位置，拖动操作可以接着进行。',
  '- **课程长按菜单不再被裁切。** 展开前会按按钮的实际总宽度测量操作菜单；当课程位于最右侧可见列时，「调整本次」和「删除本次」改为上下排列，避免超出课程列。',
  '- **小组件编辑预览保持在上方。** 实时小组件预览现在始终显示在编辑控件之前。',
  '- **设置页更容易查找。** 「我的」页按「外观与显示」「提醒与日程」「通用与数据」「关于」四组整理入口，每组旁边显示当前状态摘要。「课表显示」页的29项设置改为分组折叠，公共说明集中放在页脚。各级子页也统一了顶栏和滚动行为。',
  '',
  '- 从「所有作息表」打开已有作息表时，页面标题现在显示「编辑作息表」；关于页移除了重复的「版本信息」标题。',
  '',
  '## 已知限制',
  '',
  '- 本版尚未完成覆盖不同壁纸、启动器和设备尺寸的真实桌面矩阵验收。小组件实际显示效果可能因启动器和 Android 版本而异。',
  '- 打开网页预览链接需要浏览器和网络连接。',
  '',
  '## 验证',
  '',
  '- 本次主线基线包含 PR #518、#519、#520、#521、#522、#523、#524、#525、#526、#527、#528、#529、#530、#531、#510 和 #533。',
  '- 标签触发的 Release 工作流会重新运行单元测试、构建正式签名 APK、核对 APK 签名证书与发布密钥，并附带 `sha256sums.txt`。',
  '- 版本号：`versionName 1.1.0`，`versionCode 10100`，由标签 `v1.1.0` 派生。',
  '- 各 APK 的 SHA-256 写在随本版本附带的 `sha256sums.txt` 中。',
  '- 本版贡献者：@PE884818（初次贡献；今日小组件背景不透明度 PR #505，原始提交经 PR #510 保留延续）与 @jim139129（关于页整理 PR #523、设置行对齐 PR #524、作息表编辑标题 PR #525、iOS README 下载入口与许可链接 PR #526、JDK 更新 PR #527、仓库文档清理 PR #528、课程菜单裁切修复 PR #529、翻周与跨周拖课修复 PR #530、设置和测试清理 PR #531）。'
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
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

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
      // kt:92 update_downloading (Android 同键, 非 cmp_ 鸿蒙旧键)
      return getContext(this).resourceManager.getStringSync($r('app.string.update_downloading').id, this.progress);
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.update_found_title').id, this.version);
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

  private glass(): boolean {
    return this.dockTheme === DOCK_THEME_LIQUID_GLASS;
  }

  /**
   * 按钮组 — kt:135-190 confirmButton 槽:
   * glass(nativeActions) = DialogActionButtons(update_download|update_retry / update_cancel);
   * classic = 等宽 Row 双钮 Buttons.shape(large16) + secondaryContainer 取消 / primary 确认
   * (kt:150-172/190-212, weight(1f) + spacedBy8)。
   * 下载中 = 全宽单钮两态同形: glass 胶囊 secondaryContainer / classic large16 tonal (kt:174-186)。
   */
  @Builder
  ActionsBlock() {
    if (this.phase === UpdateDialogPhase.UPDATE_AVAILABLE) {
      if (this.glass()) {
        DialogActionButtons({
          confirmText: getContext(this).resourceManager.getStringSync($r('app.string.update_download')),
          onConfirm: (): void => { this.download(); },
          dismissText: getContext(this).resourceManager.getStringSync($r('app.string.update_cancel')),
          onDismiss: (): void => { this.dismiss(); },
          isDark: this.isDark
        })
          .width('100%');
      } else {
        Row({ space: 8 }) {
          Button($r('app.string.update_cancel'))
            .constraintSize({ minHeight: 40 })
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(SleepyShapes.large)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .layoutWeight(1)
            .onClick(() => { this.dismiss(); });
          Button($r('app.string.update_download'))
            .constraintSize({ minHeight: 40 })
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(SleepyShapes.large)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .layoutWeight(1)
            .onClick(() => { this.download(); });
        }
        .width('100%');
      }
    } else if (this.phase === UpdateDialogPhase.DOWNLOADING) {
      // kt:174-186 全宽取消钮: glass shape=null → 胶囊 secondaryContainer; classic large16 tonal
      if (this.glass()) {
        Button($r('app.string.update_cancel'))
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(20)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .width('100%')
          .onClick(() => { this.cancelDownload(); });
      } else {
        Button($r('app.string.update_cancel'))
          .constraintSize({ minHeight: 40 })
          .fontSize(SleepyTypography.labelLarge.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSecondaryContainer)
          .backgroundColor(colors(this.isDark).secondaryContainer)
          .borderRadius(SleepyShapes.large)
          .padding({ left: 24, right: 24, top: 8, bottom: 8 })
          .width('100%')
          .onClick(() => { this.cancelDownload(); });
      }
    } else if (this.phase === UpdateDialogPhase.FAILED) {
      if (this.glass()) {
        DialogActionButtons({
          confirmText: getContext(this).resourceManager.getStringSync($r('app.string.update_retry')),
          onConfirm: (): void => { this.retry(); },
          dismissText: getContext(this).resourceManager.getStringSync($r('app.string.update_cancel')),
          onDismiss: (): void => { this.dismiss(); },
          isDark: this.isDark
        })
          .width('100%');
      } else {
        Row({ space: 8 }) {
          Button($r('app.string.update_cancel'))
            .constraintSize({ minHeight: 40 })
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onSecondaryContainer)
            .backgroundColor(colors(this.isDark).secondaryContainer)
            .borderRadius(SleepyShapes.large)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .layoutWeight(1)
            .onClick(() => { this.dismiss(); });
          Button($r('app.string.update_retry'))
            .constraintSize({ minHeight: 40 })
            .fontSize(SleepyTypography.labelLarge.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(SleepyShapes.large)
            .padding({ left: 24, right: 24, top: 8, bottom: 8 })
            .layoutWeight(1)
            .onClick(() => { this.retry(); });
        }
        .width('100%');
      }
    }
    // INSTALLING: 无按钮, 等系统安装器
  }

  @Builder
  BodyContent() {
    if (this.phase === UpdateDialogPhase.FAILED) {
      Text(getContext(this).resourceManager.getStringSync($r('app.string.update_download_failed').id, this.failMessage))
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
      Text(getContext(this).resourceManager.getStringSync($r('app.string.update_downloading').id, this.progress))
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%')
        .margin({ bottom: 8 });
    }
    if (this.changelog.trim() !== '') {
      this.MarkdownView();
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
    // kt:246-252 titleLarge22 / titleMedium16 / titleSmall14
    if (level === 1) return SleepyTypography.titleLarge.fontSize;
    if (level === 2) return SleepyTypography.titleMedium.fontSize;
    return SleepyTypography.titleSmall.fontSize;
  }

  /** 标题层级行高 — 与字号同一 token 映射 */
  private headingLineHeight(level: number): number {
    if (level === 1) return SleepyTypography.titleLarge.lineHeight;
    if (level === 2) return SleepyTypography.titleMedium.lineHeight;
    return SleepyTypography.titleSmall.lineHeight;
  }

  @Builder
  MarkdownBlockView(block: MarkdownBlock) {
    if (block.kind === MarkdownBlockKind.HEADING) {
      Text(block.text)
        .fontSize(this.headingFontSize(block.level))
        .lineHeight(this.headingLineHeight(block.level))
        .fontWeight(FontWeight.Bold)
        .fontColor(this.textColor())
        .width('100%')
        .margin({ top: 10, bottom: 2 });
    } else if (block.kind === MarkdownBlockKind.BULLET) {
      Column() {
        ForEach(block.items, (item: string, index: number) => {
          // kt:255-266 Row padding(start6,v2) + 圆点 bodySmall accent + Spacer(8) + 正文 weight(1)
          Row({ space: 8 }) {
            Text('•')
              .fontSize(12)
              .fontColor(this.accentColor());
            Column() {
              this.InlineText(item);
            }
            .layoutWeight(1);
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .padding({ left: 6, top: 2, bottom: 2 });
        }, (item: string, index: number) => `bullet-${index}`);
      }
      .width('100%');
    } else {
      // kt:268-272 Paragraph padding(v2)
      Column() {
        this.InlineText(block.text);
      }
      .width('100%')
      .padding({ top: 2, bottom: 2 });
    }
  }

  @Builder
  MarkdownView() {
    Column() {
      ForEach(parseMarkdownBlocks(this.changelog), (block: MarkdownBlock, index: number) => {
        this.MarkdownBlockView(block);
      }, (block: MarkdownBlock, index: number) => `block-${index}-${JSON.stringify(block)}`);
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
        // 遮罩 — 点击等同关闭(下载中不关); glass Black@0.2|0.48 / classic M3 scrim 0.6
        Column()
          .width('100%').height('100%')
          .backgroundColor(dialogShellScrim(this.glass(), this.isDark))
          .onClick(() => { this.dismiss(); });

        if (this.glass()) {
          // glass 壳 — NativeGlassAlertContent: h30 top22 bottom4, 标题显式 titleLarge22/28 Bold
          // (kt:95 caller ProvideTextStyle 覆盖), 标题→正文 Spacer7, actions 在 confirm 槽 (kt:135)
          Column() {
            Column() {
              Column() {
                // ── 标题 ──
                Text(this.titleText())
                  .fontSize(SleepyTypography.titleLarge.fontSize)
                  .lineHeight(SleepyTypography.titleLarge.lineHeight)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).onSurface)
                  .width('100%');
                // ── 正文 ──
                Scroll() {
                  Column() {
                    this.BodyContent();
                  }
                  .width('100%');
                }
                .align(Alignment.TopStart)
                .width('100%')
                .constraintSize({ maxHeight: 320 })
                .scrollBar(BarState.Off)
                .margin({ top: dialogTitleGap(true) });
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 30, right: 30, top: 22, bottom: 4 });
              this.ActionsBlock();
            }
            .width('100%')
            .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
            .borderRadius(dialogShellRadius(true))
            .backgroundColor(dialogShellBackground(true, this.isDark))
            .backgroundBlurStyle(dialogShellBlur(true))
            // 面板自己接住点击, 否则点正文会落到遮罩上直接关掉弹窗
            .onClick((): void => {});
          }
          .width('100%')
          .padding({ left: 24, right: 24 })
          .onClick(() => { this.dismiss(); });
        } else {
          Column() {
            // ── 标题 ──
            Text(this.titleText())
              // kt:95 titleLarge.copy(Bold) = 22/28 Bold (非 headlineSmall — 本弹窗显式覆盖标题样式)
              .fontSize(SleepyTypography.titleLarge.fontSize)
              .lineHeight(SleepyTypography.titleLarge.lineHeight)
              .fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .padding({ top: 24, left: 24, right: 24 });

            // ── 正文 ──
            Scroll() {
              Column() {
                this.BodyContent();
              }
              .width('100%')
              .padding({ top: 14, left: 24, right: 24 });
            }
            .align(Alignment.TopStart)
            .width('100%')
            .constraintSize({ maxHeight: 320 })
            .scrollBar(BarState.Off);

            // ── 按钮 ── (kt:135 confirmButton 槽: classic = 等宽 Row 双钮 / tonal 单钮)
            Column() {
              this.ActionsBlock();
            }
            .width('100%')
            .padding({ left: 24, right: 24, top: 20, bottom: 24 });
          }
          .width('84%')
          .borderRadius(28)
          .backgroundColor(colors(this.isDark).surfaceContainerHigh)
          .onClick((): void => {});
        }
      }
      .width('100%').height('100%');
    }
  }
}
