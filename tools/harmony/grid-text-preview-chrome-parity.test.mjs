// 卡片文字设置页预览的外观与容器 — 对齐安卓 GridTextSettingsScreen.kt 的 GridTextPreview
// (932c0c43c/#576「卡片文字」设置页): 预览卡片直接取真实课程卡的底色/文字色/内边距,
// 容器横向可滚动并居中, 不是中性的 surfaceContainerLow 方块。
// 用静态源码走查(字符串/正则), 不跑 ArkUI 渲染。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const source = fs.readFileSync(`${ROOT}/entry/src/main/ets/pages/GridTextSettingsPage.ets`, 'utf8');

/** 取出一个成员方法/@Builder 的完整源码 (到下一个同缩进 "  @Builder"/"  private"/"  build()" 为止) */
function member(src, startMarker, endMarkers) {
  const at = src.indexOf(startMarker);
  assert.ok(at >= 0, `找不到: ${startMarker}`);
  let end = src.length;
  for (const marker of endMarkers) {
    const idx = src.indexOf(marker, at + startMarker.length);
    if (idx >= 0 && idx < end) end = idx;
  }
  return src.slice(at, end);
}

test('Preview() 容器横向可滚动并居中, 不是固定不可滚的 Row', () => {
  const preview = member(source, '  Preview() {', ['\n  /**', '\n  private previewMetrics']);
  assert.match(preview, /Scroll\(\)\s*\{/);
  assert.match(preview, /\.scrollable\(ScrollDirection\.Horizontal\)/);
  assert.match(preview, /\.justifyContent\(FlexAlign\.Center\)/);
});

test('Preview() 卡片底色/文字色来自真实取色结果 (previewMetrics().backgroundColor/textColor), 不是中性 surfaceContainerLow/onSurface', () => {
  const preview = member(source, '  Preview() {', ['\n  /**', '\n  private previewMetrics']);
  assert.match(preview, /\.backgroundColor\(this\.previewMetrics\(periods\)\.backgroundColor\)/);
  assert.doesNotMatch(preview, /GridCardTextView\(\{[\s\S]*?color: colors\(this\.isDark\)\.onSurface/);
  // 容器自身(非卡片)仍允许用 surfaceContainerLow 当底板色, 但卡片不能再用它
  const cardBlock = preview.slice(preview.indexOf('Column() {'),
    preview.indexOf('.backgroundColor(this.previewMetrics(periods).backgroundColor)'));
  assert.doesNotMatch(cardBlock, /surfaceContainerLow/);
});

test('Preview() 卡片应用与真实课程卡同一份内边距 4×scale, 否则 innerH/innerW 换算出的文字位置会错位', () => {
  const preview = member(source, '  Preview() {', ['\n  /**', '\n  private previewMetrics']);
  assert.match(preview, /\.padding\(4 \* this\.previewMetrics\(periods\)\.scale\)/);
});

test('previewMetrics 底色/文字色走与真实周视图 courseBg/courseFg 相同的取色函数', () => {
  const metrics = member(source, '  private previewMetrics(periods: number): PreviewCardMetrics {', ['\n  @Builder']);
  assert.match(metrics, /pickCourseColorWithGroupRows\(/);
  assert.match(metrics, /textColorOnHex\(/);
  assert.match(metrics, /CourseHueStore\.hueFor\(/);
  assert.match(metrics, /this\.courseColorless/);
});

test('两张样例卡各自独立的 groupId, 颜色不会被当成同一门课', () => {
  const metrics = member(source, '  private previewMetrics(periods: number): PreviewCardMetrics {', ['\n  @Builder']);
  assert.match(metrics, /`grid-text-preview-\$\{periods - 1\}`/);
});

test('ForEach 的界面生成函数里没有直接声明局部变量, 改为内联调用带缓存的 previewMetrics()', () => {
  const preview = member(source, '  Preview() {', ['\n  /**', '\n  private previewMetrics']);
  const generator = preview.slice(preview.indexOf('ForEach([1, 2], (periods: number) => {'),
    preview.indexOf("}, (periods: number): string => `grid-text-preview-${periods}`);"));
  assert.doesNotMatch(generator, /\n\s*const |\n\s*let /, 'ForEach 界面生成函数内不得直接声明 const/let');
  assert.match(generator, /this\.previewMetrics\(periods\)/);
});

test('previewMetrics() 按输入缓存, 不会为同一张卡在多个属性里各自重算一遍', () => {
  const metrics = member(source, '  private previewMetrics(periods: number): PreviewCardMetrics {', ['\n  @Builder']);
  assert.match(metrics, /this\.previewMetricsCacheKey/);
  assert.match(metrics, /this\.previewMetricsCache\b/);
});
