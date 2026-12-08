# 01 — 主题间距网格 + 二级子页脚手架

对齐 Android `e1b61c5c0` (PR #519) 的第一部分:全局 4/8dp 间距网格与二级至四级子页统一脚手架。

## 改动文件

| 文件 | 动作 | 说明 |
|------|------|------|
| `entry/src/main/ets/theme/Theme.ets` | 修改 | 新增 `SleepySpacingData` 接口与 `SleepySpacing` 常量(+20 行) |
| `entry/src/main/ets/components/SleepySubpageScaffold.ets` | 新增 | 159 行,子页脚手架组件 |

未触碰 Android 仓库。

## 1. Spacing 间距网格

Android 源(`app/src/main/java/com/lingion/sleepy/ui/theme/Theme.kt`):

```kotlin
object Spacing {
    val xxs = 4.dp
    val xs = 8.dp
    val sm = 12.dp
    val md = 16.dp
    val lg = 24.dp
    val xl = 32.dp
}
```

ArkTS 实现(`entry/src/main/ets/theme/Theme.ets`):

```ts
export interface SleepySpacingData {
  xxs: number; xs: number; sm: number; md: number; lg: number; xl: number;
}
export const SleepySpacing: SleepySpacingData = {
  xxs: 4,
  xs: 8,
  sm: 12,
  md: 16,
  lg: 24,
  xl: 32,
};
```

设计取舍:

- **命名与数值与 Android 逐一对应**(xxs/xs/sm/md/lg/xl),便于设置页与子页脚手架跨端对照。
- **单位用 vp**:ArkTS 长度单位 vp 对应 Android 的 dp,数值直接 1:1 迁移。
- **组织风格跟随项目现有惯例**:与同文件的 `SleepyShapes` / `SleepyTypography` 一样,采用 `export interface XxxData` + `export const Xxx` 的模式,而不是 Android 的嵌套 `object`。这样 import 方式是 `import { SleepySpacing } from '../theme/Theme'`,与全项目现有 import 风格一致。
- Android 侧是 `SleepyTheme.Spacing.md` 嵌套访问;ArkTS 侧为 `SleepySpacing.md` 扁平访问。这是语言层面的必然差异,不影响语义。

## 2. SleepySubpageScaffold 脚手架

### Android 源签名

```kotlin
fun SleepySubpageScaffold(
    title: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    backDbgTag: String? = null,
    snackbarHost: @Composable () -> Unit = {},
    bottomBar: @Composable () -> Unit = {},
    actions: @Composable RowScope.() -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
)
```

### ArkTS 实际签名

```ts
@Component
export struct SleepySubpageScaffold {
  title: ResourceStr = '';
  onBack: () => void = (): void => {};
  @BuilderParam content: () => void = defaultContentBuilder;
  @BuilderParam bottomBar: () => void = defaultEmptyBuilder;
  @BuilderParam actions: () => void = defaultEmptyBuilder;

  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @State private barScrolled: boolean = false;

  onContentScrolled(offsetY: number): void;
}
```

### 逐项对应关系

| Android 要素 | ArkTS 对应 | 数值/依据 |
|---|---|---|
| `title: String` | `title: ResourceStr` | 放宽为 `ResourceStr`,同时接受字符串与 `$r()` 资源引用。项目内 `AppearancePage` / `ExportPage` / `GeneralSettingsPage` 的 Builder 已统一用 `ResourceStr`,这样各子页可以直接传 `$r('app.string.xxx')`,与现有 29 个子页的调用习惯一致 |
| `onBack: () -> Unit` | `onBack: () => void` | 1:1 |
| `bottomBar` | `@BuilderParam bottomBar` | 1:1 |
| `actions: RowScope.() -> Unit` | `@BuilderParam actions` | ArkUI 的 `Row({ space })` 已提供 `Arrangement.spacedBy` 等价能力,内部自动 8vp 间距 |
| `content: (PaddingValues) -> Unit` | `@BuilderParam content: () => void` | ArkUI 没有 Compose 的 `PaddingValues` 注入机制,改为内容区自行处理内边距 |
| `containerColor = colors.background` | 顶栏底色 `colors(this.isDark).background` | 1:1,走项目现有 theme token |
| `scrolledContainerColor = colors.surfaceContainer` | `barScrolled ? surfaceContainer : background` | 1:1 |
| 标题/返回图标/actions 图标 `= colors.onBackground` | `colors(this.isDark).onBackground` | 1:1 |
| `TopAppBarDefaults.pinnedScrollBehavior()` + `nestedScroll` | `@State barScrolled` + `onContentScrolled(offsetY)` | 见下方「平台差异」 |
| `Arrangement.spacedBy(Spacing.xs)` (actions) | `Row({ space: SleepySpacing.xs })` | 8vp |
| `maxLines = 1` + `TextOverflow.Ellipsis` | `.maxLines(1)` + `.textOverflow({ overflow: TextOverflow.Ellipsis })` | 1:1 |
| 返回按钮 48dp 触控区 / 36dp 图标圆盘 | `BACK_TOUCH_TARGET = 48` / `BACK_ICON_DISC = 36` | 取自 Android `GlassControlLayout.touchTarget` / `iconDisc` 实测值 |
| 标题字号 | `TITLE_FONT_SIZE = 18` | 与现有 29 个子页手写顶栏一致 |

### 深色模式处理

采用与全项目一致的 `@StorageProp` 订阅模式,零硬编码颜色:

```ts
@StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
@StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
```

- 颜色一律经 `colors(this.isDark).xxx` 取,与 `AboutPage` / `AllTablesPage` / `AppearancePage` / `BackupPage` 等现有子页完全同构。
- `STORAGE_KEY_THEME` 订阅的作用是:主题预设切换时触发重渲染,让 `colors()` 重新解析到新预设色。组件本身不读该值,故声明为 `private`。
- 不使用 `SleepyThemeContext` 静态字段直读,因为那是非响应式的;`@StorageProp` 才能在深浅色切换时自动重渲染。

### 默认 Builder 写法

```ts
@Builder
function defaultContentBuilder(): void {
  Stack();
}

@Builder
function defaultEmptyBuilder(): void {
  Stack();
}
```

与项目现有 `TabPage.ets` (`emptyTabContent`) / `FloatDragLayer.ets` (`emptyLayerContent`) 完全同惯例:默认 builder 内放一个 `Stack()` 占位,而不是空函数体,避免空容器渲染问题。

## 3. 平台差异(无法 1:1 对应之处)

### 3.1 pinnedScrollBehavior / nestedScroll —— 需调用方配合

Android 版通过 `TopAppBarDefaults.pinnedScrollBehavior()` + `Modifier.nestedScroll(scrollBehavior.nestedScrollConnection)` 自动接线,内容区滚动时顶栏自动变色,调用方无需额外代码。

ArkUI 没有等价的自动接线机制。本实现改为显式回调:

```ts
onContentScrolled(offsetY: number): void
```

**调用方需要在内容区滚动容器里主动上报偏移量**,例如:

```ts
Scroll() {
  // ...
}
.onDidScroll((xOffset: number, yOffset: number): void => {
  this.scaffoldRef.onContentScrolled(yOffset);
})
```

阈值 `SCROLL_COLOR_THRESHOLD = 8`(vp),超过后顶栏底色由 `background` 切到 `surfaceContainer`,对应 Android `collapsedFraction > 0`。

这是一个**行为等价但需要调用方配合**的差异,后续迁移各子页时必须一并接上滚动上报,否则顶栏变色不会生效(但页面功能不受影响,仅视觉)。

### 3.2 液态玻璃(Glasmio)分支未实现

Android 版在 `glasmioChromeEnabled()` 为真时走 `GlasmioIsolatedIconButton`(液态玻璃返回按钮),否则走 `GlassIconButton` / `MaterialIconButton`。

HarmonyOS 侧**完全没有液态玻璃顶栏能力**:全项目 grep `backdropBlur` / `backgroundBlurStyle` / `blur` 零命中。因此本组件只实现 Material 路径,视觉与现有 29 个子页手写顶栏保持一致。

这不是遗漏,是当前 HarmonyOS 侧尚未接入玻璃底板能力的如实反映。玻璃分支留待后续玻璃底板能力接入后补齐。

### 3.3 backDbgTag 参数未提供

Android 的 `backDbgTag: String?` 用于 console debug 解锁弹窗的 UI 自动化定位(`Modifier.dbgTag(it, role = "button")`)。

HarmonyOS 侧没有对应的调试标签机制,故不提供该参数。若后续 HarmonyOS 侧引入类似的 UI 自动化定位需求,再补。

### 3.4 snackbarHost 参数未提供

Android 的 `snackbarHost: @Composable () -> Unit` 在本项目中所有调用点均未使用(默认值 `{}`)。

HarmonyOS 侧的 toast 走 `promptAction.showToast`,与 Compose `SnackbarHost` 语义不同,且项目现有 29 个子页均未使用 snackbar host。故未提供该参数,避免引入未被使用的 API。若后续有子页确实需要,可按需补充。

## 4. 编译验证

```
./hvigorw assembleHap --mode module -p productMode=debug
```

结果:**BUILD SUCCESSFUL in 3 min 2 s 993 ms**

- 新增的 `SleepySubpageScaffold.ets` 与修改的 `Theme.ets` **零错误、零警告**。
- 构建输出中的 WARN 全部为项目既有问题(`getContext` / `pushUrl` / `showToast` 废弃告警、`AddCoursePage.ets:1637` 组件 id 重复、`generateRegistry.py` 被打包),无一条指向本次改动文件。
- UTF-8 BOM 已确认(`efbbbf`),符合 SKILL 第 80 条要求。

## 5. 后续工作(不在本 worker 范围内)

本 worker 只交付基础设施。真正让 29 个子页「迁移到脚手架」属于 UI 线的后续任务,需注意:

1. 各子页替换手写 `Row` 顶栏为 `SleepySubpageScaffold`。
2. 迁移时**必须一并接上 `onContentScrolled` 滚动上报**,否则顶栏滚动变色不生效。
3. Android `SettingsLayout` 的间距 token 已全部改为消费 `SleepyTheme.Spacing.*`,HarmonyOS 侧设置页组件迁移时需同步改用 `SleepySpacing.*`,否则间距口径会与 Android 漂移。
