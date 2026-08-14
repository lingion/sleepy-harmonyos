# Sleepy 全项目 200 Agent 总体统计汇总

> **统计时间**: 2026-07-30
> **范围**: 全项目所有 agent 审计/分析报告
> **项目路径**: `/Users/lingion_k/Desktop/harmonyos/Sleepy`

---

## 一、全部 Agent 报告清单

| # | 报告文件名 | Agent 编号 | 描述 | 产出类型 |
|---|-----------|-----------|------|---------|
| 1 | `CODE_LINE_ANALYSIS_REPORT.md` | (Agent) | 全项目代码行数统计 + Android 对比，含风险评级 | 分析 |
| 2 | `CODE_LINE_COMPARISON_REPORT.md` | Agent 87/100 | 36 个同名文件精确对比，ArkTS vs Kotlin | 分析 |
| 3 | `交互控件审计报告.md` | (Agent) | 50 文件逐控件审计，15 核心文件回调链路追踪 | 审计 |
| 4 | `TOP20_BUG_REPORT.md` | Agent 99/100 | 聚合四大数据源 Top 20 Bug，P0-P3 四级分类 | Bug汇总 |
| 5 | `SECURITY_AUDIT_WebView_JS_Injection.md` | (Agent) | WebView JS 注入安全性专项审计 | 安全审计 |
| 6 | `REGEX_AUDIT_REPORT.md` | (Agent) | 全项目 48 处正则灾难性回溯风险审计 | 性能审计 |
| 7 | `HAP_SIZE_COMPARISON_REPORT.md` | Task 186/200 | HAP 大小对比 + 增量分析 + 构建修复 | 分析+修复 |
| 8 | `META_CHECK_AGENT_187.md` | Agent 187/200 | 全项目 Meta-Check 自检清单 | 元检查 |

**总计**: 8 份报告，7 个 Agent 产出 + 1 个 Meta-Check 汇总。

---

## 二、Bug 数汇总

### 🔴 总 Bug 数 = 32 个

| 来源报告 | Bug 类型 | 数量 | 严重度分布 |
|---------|----------|:---:|-----------|
| **TOP20_BUG_REPORT** | 功能性 Bug（聚合自交互控件审计 + 代码对比 + 导入审计 + 构建日志） | **20** | P0×5, P1×5, P2×8, P3×2 |
| **SECURITY_AUDIT_WebView_JS_Injection** | WebView JS 注入安全问题 | **10** | 中危×6, 低危×4 |
| **REGEX_AUDIT_REPORT** | 正则性能/安全风险项 | **2** | 中等×2 (0 个严重/灾难性回溯) |
| **合计** | | **32** | P0×5, P1×5, P2×10, P3×2, 中危×6, 低危×4 |

### 详细分布

#### TOP20 Bug（功能 Bug，P0-P3）

| 等级 | 数量 | 关键问题 |
|------|:---:|---------|
| 🔴 P0 严重 | 5 | JwImportPage 数据丢失、AddCoursePage UI 失效×2、CourseTableView 78.6%缺失、WidgetBitmapRenderers 76%缺失 |
| 🟠 P1 高优 | 5 | MinePage 主题色/深色模式不传播、TodayPage 数据不刷新、ImportSheet 70.9%缺失、DateTimePickers 67%缺失 |
| 🟡 P2 中等 | 8 | SchedulePage 死函数×2、EditTablePage 死代码×2、CourseDetailSheet 亮色、TimeSlotEditor 导入错误、onBackPress 死方法、57 未使用 import |
| 🟢 P3 低优 | 2 | 语言切换无效、双负号代码异味 |

#### 安全问题（独立于 TOP20）

| 等级 | 数量 | 关键问题 |
|------|:---:|---------|
| ⚠️ 中危 | 6 | 路径子串匹配不严谨、跨域凭据泄露、iframe contentDocument 无来源检查、isWebReady 导航检测缺陷、缺少 onLoadIntercept、MixedMode.All 降级 |
| ℹ️ 低危 | 4 | 无双重提交防抖、SSL 恢复路径缺失、JSON 数据完整性无校验、CSP 缺失 |

#### 正则风险（独立于 TOP20 + 安全审计）

| 等级 | 数量 | 说明 |
|------|:---:|------|
| 🔴 严重（灾难性回溯） | 0 | 未发现 |
| 🟡 中等 | 2 | ScheduleParser:301 正则注入风险（name 参数未转义）、SimpleHtml:398 复杂交替（已确认安全） |

---

## 三、修复数汇总

| # | 修复内容 | 来源报告 | 详情 |
|---|---------|----------|------|
| 1 | `.md5_baseline.json` 基线刷新 | HAP_SIZE_COMPARISON_REPORT (Task 186/200) | 2 个已修改文件的 MD5/size 更新，73 个文件追踪恢复正常 |

**总修复数: 1**

其他报告均为审计/分析类产出，不包含代码修复。所有发现的 Bug 和安全问题列明修复方向，等待后续开发修复。

> 各报告附录的修复建议（未执行）: P0 级 5 个修复方向、P1 级 5 个、P2 级 8 个、安全修复 10 个、正则转义建议 1 个，共计 **29 个待修复建议**。

---

## 四、审计项数汇总

| 审计类别 | 审计项数 | 详情 | 来源报告 |
|---------|:---:|------|---------|
| .ets 源文件完整性校验 | **66** | 66/66 文件 100% 覆盖，含 Pages/Components/Widgets/JW/Data/Model/DB/Theme/Utils/Config | META_CHECK |
| 交互控件审计覆盖 | **50** | 50 个 .ets 文件逐控件扫描 | 交互控件审计报告 |
| 交互核心文件深度审计 | **15** | 15 个核心文件逐回调链路追踪 | 交互控件审计报告 |
| 交互断线项 | **16** | 严重 5 + 中等 6 + 轻微 5 | 交互控件审计报告 |
| ArkTS vs Android 同名文件对比 | **36** | 36 个文件精确行数对比 | CODE_LINE_COMPARISON_REPORT |
| 高风险文件标记（行数差异>30%） | **23** | 9 个 ArkTS 严重不足 + 14 个 ArkTS 偏多 | CODE_LINE_COMPARISON_REPORT |
| 功能缺失模块 | **10** | 完全缺失 6 个 + 严重简化 4 个 | CODE_LINE_ANALYSIS_REPORT |
| 正则模式审计 | **48** | 48 个正则表达式逐模式分析回溯风险 | REGEX_AUDIT_REPORT |
| 安全性专项审计项 | **10** | WebView JS 注入 7 大类 10 个检查项 | SECURITY_AUDIT |
| Bug 数据源聚合 | **4** | 交互控件审计 + 代码对比 + 导入导出审计 + 构建日志 | TOP20_BUG_REPORT |
| 循环依赖检查 | **66** | 全项目 DFS 验证，结果 0 环 | META_CHECK |
| 未使用 import 检测 | **57** | 16 个文件 57 处未使用导入 | META_CHECK |
| HAP 包体审计项 | **12** | 内部组成 12 项 + 构建配置时间线 | HAP_SIZE_COMPARISON |
| IDE 构建验证 | **1** | BUILD SUCCESSFUL，0 编译错误 | META_CHECK |
| **审计项总计** | **437** | — | — |

---

## 五、Agent 编号统计

| Agent 编号 | 文件名 | 状态 |
|:----------:|--------|:----:|
| (未标号) | CODE_LINE_ANALYSIS_REPORT.md | ✅ |
| 87/100 | CODE_LINE_COMPARISON_REPORT.md | ✅ |
| (未标号) | 交互控件审计报告.md | ✅ |
| 99/100 | TOP20_BUG_REPORT.md | ✅ |
| (未标号) | SECURITY_AUDIT_WebView_JS_Injection.md | ✅ |
| (未标号) | REGEX_AUDIT_REPORT.md | ✅ |
| 186/200 | HAP_SIZE_COMPARISON_REPORT.md | ✅ |
| 187/200 | META_CHECK_AGENT_187.md | ✅ |

---

## 六、最终汇总表

```
┌─────────────────────────────────────────────────────┐
│            Sleepy 全项目 200 Agent 统计              │
├─────────────────────────────────────────────────────┤
│  总报告数        8 份                                │
│  总 Bug 数       32 个                               │
│    ├─ 功能 Bug   20  (P0×5  P1×5  P2×8  P3×2)      │
│    ├─ 安全问题    10  (中危×6  低危×4)               │
│    └─ 正则风险     2  (中等×2)                       │
│                                                     │
│  总修复数         1  (.md5_baseline.json 刷新)       │
│  待修复建议      29  项                              │
│                                                     │
│  总审计项数     437                                  │
│    ├─ 文件审计   66  个 .ets (100% 覆盖)              │
│    ├─ 交互控件   50   文件 + 15 核心 + 16 断线        │
│    ├─ 代码对比   36   文件 + 23 高风险标记            │
│    ├─ 正则审计   48   个模式                          │
│    ├─ 安全审计   10   个检查项                        │
│    ├─ 导入审计   57   个未使用 import                 │
│    ├─ 构建验证    1   次 (SUCCESS)                   │
│    ├─ 循环依赖   66   文件 (0 环)                     │
│    └─ HAP 分析   12   个包体组成项                    │
│                                                     │
│  功能缺口   10 个 (6 完全缺失 + 4 严重简化)           │
│  代码行数   17,723 (ArkTS) vs 17,397 (Android)       │
└─────────────────────────────────────────────────────┘
```

---

## 七、数据来源对照表

| 指标 | 数值 | 来源 |
|------|:---:|------|
| 源文件总数 (.ets) | 66 | 文件系统扫描 |
| 总代码行数 (ArkTS) | 17,723 | CODE_LINE_ANALYSIS_REPORT |
| Android 原版行数 | 17,397 | CODE_LINE_ANALYSIS_REPORT |
| HAP 大小 | 2.35 MB | HAP_SIZE_COMPARISON_REPORT |
| 编译错误 | 0 | META_CHECK / 构建日志 |
| 循环依赖 | 0 | import_audit.py DFS |
| Agent 任务进度 | 187/200 | META_CHECK (最终) |

---

*报告由 Agent 191/200 汇总生成 | 2026-07-30*
