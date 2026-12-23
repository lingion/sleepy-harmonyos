/**
 * ThemeRevision — 主题内容版本号
 *
 * 界面元素取色时通常只读 isDark, 主题键存在 SleepyThemeContext 的静态字段里,
 * 状态框架看不见它的变化: 换一套主题色而深浅不变时, 已经建好的页面不会重绘。
 * 自定义主题编辑后键不变、颜色变, 同样没有任何状态变量改变。
 *
 * colors() 每次取色都读一次 value, 读取发生在元素自己的更新函数里,
 * 框架据此把元素登记为依赖方; 主题键或自定义主题内容变化时 bump() 一次,
 * 所有取过色的元素随之重绘。组件不需要各自声明订阅。
 */
@ObservedV2
class ThemeRevisionState {
  @Trace value: number = 0;
}

const state: ThemeRevisionState = new ThemeRevisionState();

/** 取色时登记依赖 */
export function trackThemeRevision(): number {
  return state.value;
}

/** 主题内容变化时调用, 触发所有取过色的元素重绘 */
export function bumpThemeRevision(): void {
  state.value = state.value + 1;
}
