// 液态玻璃主题教务网页顶部不被状态栏遮挡 — 回归测试（对齐安卓 43e56822c / PR #590 的玻璃主题修复）。
//
// 结论：本端不需要安卓那样的"网页下移到状态栏下沿"修复。依据：
// - entry/src/main/ets/entryability/EntryAbility.ets 的 onWindowStageCreate
//   只调用 windowStage.loadContent + startSystemBarSync，全仓不存在任何
//   setWindowLayoutFullScreen(true) 调用 —— 主窗口从未进入沉浸式/全屏布局，
//   ArkUI 默认窗口内容区本来就不含状态栏区域。
// - entry/src/main/ets/utils/SystemBarSync.ets 的 startSystemBarSync 只调用
//   setWindowSystemBarProperties（状态栏文字色）与 setWindowBackgroundColor
//   （窗口底色），不涉及任何布局/安全区 API。
// - entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets 的 build() 里
//   Web() 组件所在的 Stack/Column 没有使用 expandSafeArea 等会让内容越过
//   系统安全区的 API，网页视口本来就止于状态栏下沿。
// 因此安卓那条"玻璃取样层与网页一起下移到状态栏下沿"的修复在本端没有对应
// 问题要修；这里只补一条回归测试，锁定上述三处事实，防止未来有人引入全屏/
// 沉浸式窗口配置却忘了同步给网页补安全区内边距。
// 运行：node --test tools/harmony/jw-webview-statusbar.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const root = new URL('../../', import.meta.url).pathname;
const entryAbilityPath = path.resolve(root, 'entry/src/main/ets/entryability/EntryAbility.ets');
const systemBarSyncPath = path.resolve(root, 'entry/src/main/ets/utils/SystemBarSync.ets');
const webViewLoginScreenPath = path.resolve(root, 'entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets');

test('主窗口从不进入全屏/沉浸式布局 (EntryAbility.ets 无 setWindowLayoutFullScreen)', () => {
  const source = fs.readFileSync(entryAbilityPath, 'utf8');
  assert.match(source, /onWindowStageCreate/, 'onWindowStageCreate 必须存在');
  assert.doesNotMatch(source, /setWindowLayoutFullScreen/,
    '一旦主窗口改为全屏/沉浸式布局, 教务网页就可能被状态栏遮挡, 需要同步补安全区内边距');
});

test('状态栏同步只改颜色, 不改布局/安全区 (SystemBarSync.ets)', () => {
  const source = fs.readFileSync(systemBarSyncPath, 'utf8');
  assert.match(source, /setWindowSystemBarProperties/);
  assert.match(source, /setWindowBackgroundColor/);
  assert.doesNotMatch(source, /setWindowLayoutFullScreen|expandSafeArea/,
    '状态栏同步模块不应该越权改布局, 布局安全性由窗口本身的非全屏默认态保证');
});

test('教务网页所在页面不越过安全区绘制到状态栏下 (JwWebViewLoginScreen.ets build())', () => {
  const source = fs.readFileSync(webViewLoginScreenPath, 'utf8');
  assert.match(source, /build\(\)\s*{/, 'build() 必须存在');
  assert.doesNotMatch(source, /expandSafeArea/,
    '一旦页面声明 expandSafeArea 把内容扩展到状态栏下, Web() 需要同步补 windowInsetsPadding 等价的顶部内边距, 否则重现安卓 43e56822c 的浮层/网页顶部菜单被状态栏遮挡问题');
});
