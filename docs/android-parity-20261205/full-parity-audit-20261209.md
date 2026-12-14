# Sleepy HarmonyOS 全页面续审

## 对照版本与范围

- Android 对照基线为 `github/main`，SHA `61375a64a5e4ae3007e257391144c706760bfa31`。
- Harmony 工作区保留全部既有未提交改动；本次没有 reset、stash、commit 或 push。
- 复核范围包括 Android 路由闭包、页面入口、设置与课表流程、教务导入、小组件绑定，以及代码门禁和 HAP 构建。

## 修复与静态验证

- 独立流程审计发现“新建课表后返回留下空课表”：新建入口现在把临时课表、待创建标记和此前默认表 ID 传给编辑页；按钮返回和系统返回都会删除未保存记录，并恢复此前默认表；此前默认表不存在时回退到剩余默认表或首表。
- 编辑页保存期间阻止重复保存及返回；新增 `edit-table-save-parity.test.mjs` 覆盖待创建路由参数、回滚和保存锁定。
- ArkTS 检查通过；154 个字面量资源键在 6 个语言均解析；24 项 Node 测试通过；27 条 Android 路由映射到 26 个注册页且 33 个 Harmony `@Entry` 页面被覆盖。
- 主题检查覆盖 19 个排版 token；教务/小组件检查通过；27 个教务 JavaScript 模板与 Android 对照逐字一致；`git diff --check` 通过。
- 最新 `clean assembleHap --mode module -p product=default` 成功。unsigned HAP 为 27,722,727 字节，SHA-256 `fa419f4964d2efef16f38c0e3e248fb2cdcd1f4a12c5cce464258d0d54230926`。

## 未完成验收

- 以上证据不能证明所有层级页面已完成运行时 1:1 复刻。源码闭包和静态契约测试不等于逐屏像素对照或完整交互验收。
- 本轮桌面截图显示 macOS 登录/锁屏界面，HDC 没有在线 target。虽然 DevEco Previewer 进程在运行，仍未能逐页进行 Previewer 交互和截图对照。
- 构建日志显示 `No signingConfig found for product default`；当前 unsigned HAP 不能上架。发布签名及 Profile 仍需配置后重新构建并验证。
