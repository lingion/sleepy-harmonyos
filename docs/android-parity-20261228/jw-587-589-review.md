# 安卓 #587 / #589 复核结论（2026-12-28）

本轮核对安卓 e0953451a（#587）与 47e30c94a（#589）两笔提交里，凡是涉及
教务解析、学校名录、致谢的内容，判断对本端（HarmonyOS）移植是否有影响。

## e0953451a（#587）chore(repo): 清理过时代码、测试与 SDK 桩

统计范围内的改动：`JwImportViewModel.kt` 删除未被引用的私有函数
`tryAllParsers`（已被 `JwParserRegistry` 分发取代、无调用点的死代码）及
两处过时注释；`ScheduleParser.kt` 删除未使用的常量 `BEGIN_MARKER` /
`END_MARKER` 与未使用的扩展函数 `longOrZero`。其余改动（小组件、
liquidglass、OPPO 桩、测试 fixture、Gradle 依赖别名、README 技术栈表）
与教务解析/学校名录/致谢三类均无关。

**结论：不适用。** 这些都是安卓侧纯粹的死代码清理，删除前就没有任何行为
依赖它们、本端移植时也从未照抄过这些未使用符号。没有需要同步到本端的
教务解析/名录/致谢内容，未作改动。

## 47e30c94a（#589）docs: 同步 v1.1.2 使用说明、学校目录与构建验证指南

本次是纯文档改动（README/FAQ/VERSIONING/CI 文档/供应商文档），不含任何
源码文件。与"教务解析、学校名录、致谢"相关的是 `docs/adding-school-city.md`
与 `docs/catalog/README.md` 的更新，内容是对 schools.json 生成流程与字段
语义的文档化说明，不是数据或代码改动本身：

- `schools.json` 新字段文档化：`catalogId`（稳定唯一标识，用于关联来源
  和核验记录）、`enableFetch`（新增独立候选默认关闭自动抓取，`false`）。
- `status` 语义明确：公开入口证据只能支持 `unverified` / `grad_unverified`；
  要升级为 `supported` / `grad_supported` 必须有登录导入的实测记录。
- 致谢相关的待验证学校反馈闭环文档化（`JwImportReport` 报告生成器只接触
  公开目录字段、课程数、版本和日期，不接触账号/口令/会话）。

**结论：无需本端代码改动，但其中关于 `catalogId`/`enableFetch`/`status`
字段语义与"新增候选默认 unverified + enableFetch:false"的说明，被直接
用作本轮学校名录补齐工作（McGill / Saint Mary's / Hannover / Oldenburg
四所候选学校）的依据**，取代了单纯从 schools.json 数据反推字段含义的
做法。具体改动见学校名录补齐提交。

## 核对方法

`git show e0953451a` / `git show 47e30c94a` 逐文件过了一遍完整 diff，
确认改动范围与上述一致；未发现遗漏需要移植到本端的教务解析/名录/致谢
相关源码改动。
