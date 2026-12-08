# Android 与 HarmonyOS 图标映射现状

日期：2026-12-06。安卓基线：`/Users/lingion_k/sleepy-readme-refresh` @ `e1b61c5c0a7d4162177ecf142d0217c814e4eb49`。

## 当前结果

- `entry/src/main/resources/base/media` 中 60 个 `ic_*.svg` 已按当前代码引用核对。
- 全部 SVG 均带 `xmlns`，几何来源为官方 `@material-design-icons/svg@0.14.15`。
- 应用内无 PNG 功能图标；`ic_launcher.png` 仅作启动图标。
- 历史文档中的 “PRESENT_NAME_CUSTOM_GEOMETRY / 需人工确认” 结论已过时，不再代表当前文件状态。
- 代码引用集中在共享组件内，`pages` 与 `components` 目录没有硬编码图标引用。

## 验证命令

```bash
rg -n 'Image\($r\(app\.media\.ic_' entry/src/main/ets
rg -n 'xmlns=' entry/src/main/resources/base/media/ic_*.svg
```

## 图标映射

| HarmonyOS 资源 | Material 图标 | 使用场景 |
| --- | --- | --- |
| `ic_access_time.svg` | access_time | 时间选择与提醒 |
| `ic_class.svg` | class | 课程列表时间行 |
| `ic_add.svg` | add | 新增课表、课程、小组件 |
| `ic_arrow_back.svg` | arrow_back | 子页返回 |
| `ic_arrow_drop_down.svg` | arrow_drop_down | 下拉选择 |
| `ic_arrow_forward.svg` | arrow_forward | 前进与日期导航 |
| `ic_check.svg` | check | 选中态 |
| `ic_chevron_down.svg` | expand_more | 折叠展开 |
| `ic_chevron_up.svg` | expand_less | 折叠收起 |
| `ic_close.svg` | close | 关闭弹层 |
| `ic_delete.svg` | delete | 删除操作 |
| `ic_edit.svg` | edit | 编辑操作 |
| `ic_refresh.svg` | refresh | 刷新小组件与数据 |
| `ic_remove_circle_outline.svg` | remove_circle_outline | 课时时间槽删除 |
| `ic_settings.svg` | settings | 设置入口 |
| `ic_share.svg` | share | 分享入口 |
| `ic_widgets.svg` | widgets | 小组件入口 |
| 其余 59 个 | 同名 Material 官方图形 | 按语义对应 |
