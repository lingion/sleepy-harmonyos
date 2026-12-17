/**
 * BuilderDialogHost — 让 CustomDialogController 承载「页面内 @Builder」弹窗内容
 *
 * CustomDialogController 的 builder 只认 @CustomDialog 组件调用: ets-loader 仅在这种写法下把它改写成函数,
 * 每次 open() 才求值。写成 `builder: this.XxxBuilder()` 会在构造控制器时当场执行 Builder 并得到 undefined,
 * js_custom_dialog_controller.cpp 的 JsOpenDialog 见 jsBuilderFunction_ 为空直接 return —
 * open() 静默无效、点了没反应 (AGC 1.1.0「无法填写时间」同源)。
 *
 * 页面内的大块弹窗内容 (如 JwImportPage.ConfigDialogBuilder) 依赖页面的几十个状态与方法,
 * 抽成独立 @CustomDialog 要整体透传, 所以用本宿主 + @BuilderParam 承载:
 *
 *   this.dialogController = new CustomDialogController({
 *     builder: BuilderDialogHost({ content: (): void => { this.XxxBuilder(); } }),
 *     autoCancel: true, alignment: DialogAlignment.Center, customStyle: true
 *   });
 *
 * content 用箭头函数包一层, 保证 Builder 内的 this 固定为调用页面。
 * 弹窗的关闭仍由调用方持有的 CustomDialogController.close() 完成。
 */

/** 空内容默认 builder — @BuilderParam 缺省 (与 SettingsLayout / FloatDragLayer 同款兜底) */
@Builder
function builderDialogHostEmpty(): void {
}

@CustomDialog
export struct BuilderDialogHost {
  /** CustomDialogController 注入位 — ets-loader 要求 @CustomDialog 声明该成员 */
  controller?: CustomDialogController;
  @BuilderParam content: () => void = builderDialogHostEmpty;

  build() {
    this.content();
  }
}
