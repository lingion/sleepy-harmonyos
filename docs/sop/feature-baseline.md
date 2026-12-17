# Sleepy HarmonyOS 功能基线 — v1.1.0 (2026-12-14)

> 本文件用户私有,不入库 (对齐 Android 仓 release-sop §1.7a 惯例)。基线真源 = 线上 GitHub Releases (上一版 v1.0.68, 2026-12-01)。

## v1.1.0 增量 (对照 Android v1.1.0, 2026-12-12 线上版)

- **小组件独立外观 (#510)**: 15 变体逐个背景不透明度/底色; 预设+自定义色板 (上限 12); 今日/双日课程条 vs 色标、剩余课程胶囊开关; 编辑页预览置顶; TodayWidgetAppearance 键域与 Android SharedPreferences 一致。
- **加密网页预览**: 分享弹窗/导出页生成链接, AES-128-GCM (12B IV, 16B tag, AAD=sleepy-share-v1), URL 只含编码令牌。
- **恢复自动组色**: 课程编辑页三态 (自定义/跟随主题/自动), 保存生效, 离开丢草稿。
- **小爱课程表导出**: 深链含节次时间, 未安装提示 export_xiaoai_not_installed。
- **教务诊断**: 报告弹窗 (错误分类/复制/QQ 群三级回退), 九段诊断全量包 ZIP 导出; JwDiagMapper 逐条移植; 27 fetch JS 模板逐字一致。
- **目标课表导入/更新**: 真实目标表日历与有效作息构建预览, 更新差异同源; 草稿全字段+phase 恢复, 仅草稿退出三选。
- **翻周/拖课**: 手势翻周动画稳定后同步选中周; 箭头 300ms 缓动无边界拉伸; 跨周拖课取消回原位。
- **末列菜单竖排 (#533)**: 最右可见列编辑/删除上下排列, 展开前实测总宽。
- **文案闭包**: 六语言全部被引用键可解析 (含动态键/plural); base=中文 default; en/es 学校位置复数。
- **开关即时刷新**: @Builder 全部对象字面量引用传参 ($$: Params)+@Prop; PrefsMirror 写 AppStorage; MinePage 摘要回页签刷新。
- **100001 修复**: AddCourse/DailyAgenda/HolidaySettings/WidgetEdit 路由参数在首个 await 前同步捕获。
- **原子写入**: 课程组替换/单次课编辑/草稿保存/撤回恢复/元数据/换绑/共享作息单事务; 新建课表放弃回滚+保存锁。
- **设置布局**: Mine 三分组+关于带摘要; ScheduleDisplay 29 项分组折叠; 子页统一顶栏滚动; Material 日期/时间选择器、填充输入框、区间滑条、对话框壳。
- **假期设置重写**: 年份数据源卡/调休映射折叠/日期管理/孤儿清理; 灰显与提醒开关归位到显示页与提醒页。
- **WakeUp/ICS**: WakeUp 保留作息/周数/来源/fixedDate/ownTime; ICS 学期周一锚点/UNTIL 对齐/同课合并。
- **首页无更新横幅**: 更新提示走 Mine/About 链路。
- **杂项**: 编辑作息表标题; About 去重复标题; 小组件编辑预览置顶。
- **签名**: AGC 发布证书+Profile (material/release/, gitignored), signed HAP 31,446,028 B, SHA-256 71629fcb2868c231477abc7473b530edabf2ce393a8b7a0d1314af945fa89563。

## 1.1.0 AGC 审核整改重提 (versionCode 10101, 2026-12-16, 分支 fix/agc-review-1.1.1)

- **应用名**: 显示名改为「Sleepy 课程表」, 与 AGC 提交名一致。
- **关于页作者**: 改为开发者实名「孔令今」(六语言); 隐私政策链接统一为 https://sleepy.qdp.qzz.io/privacy。
- **首次启动隐私同意弹窗**: 版本化同意 (privacy_consent_version=1); 同意前不初始化 AGConnect、不排通知、不申请权限、不刷新实况卡、不处理外部导入; 拒绝即退出。
- **智能作息**: 自动模式关闭小课间后分组越界读取导致的闪退已修复。
- **作息表编辑页**: 分享弹窗按需挂载, 修复新增作息表后整页无法点击。
- **分享网页链接 (2026-12-17 复审)**: ParamsSpec.algName 用 'GcmParamsSpec' (OpenHarmony cryptoFramework 只认 Iv/Gcm/CcmParamsSpec, 原写 'GCM' 必抛 401, 推定为「复制失败」根因; 源码推得, 真机未验证), authTag 传 16 字节占位, 线缆格式不变。
- **「我的」页计数 (2026-12-17 复审)**: 数据速览 StatItem 改 `$$: MineStatItemParams` 对象字面量按引用传参 (位置参数按值传递, 异步回填的计数不再刷进 Text, 推定为「数据一直显示 0」根因; 真机未验证); 宽屏切回时重读计数 (MainPage) 保留; 「关于」行版本号在首个 await 前同步写入。
- **时间/日期选择弹窗 (2026-12-17 复审)**: MaterialTimePickerDialog / MaterialCalendarDialog 为 @CustomDialog, TimePickerField (作息表编辑/智能作息/添加课程/课表显示页)、每日提醒时间弹窗与 DatePickerField (编辑课表/导入/教务导入/假期设置) 直接实例化; CustomDialogController.builder 不得写 this.XxxBuilder() (构造时当场求值为 undefined, open() 静默无效), 修复作息表手动模式点时间字段、各日期字段无反应 (源码推得, 真机未验证)。
- **教务导入配置确认弹窗 (2026-12-17 复审)**: 经 BuilderDialogHost (@CustomDialog + @BuilderParam content) 承载页内 ConfigDialogBuilder, 避免 builder 当场求值为 undefined; 本轮唯一偏非常规写法, 真机优先验。
- **图标**: 1024×1024 分层图标 (layered_image: 白底 + 前景)。
- **构建**: assembleApp release BUILD SUCCESSFUL; signed .app 8,125,470 B, SHA-256 574720fec6a13163770c1f337c854591cb46f7412d6aff86841540495dc1ae29。
- **待用户**: APP 备案需在开发者中心完成; 真机验证 (分享复制、我的页计数、同意弹窗、作息表手动模式时间字段、日期字段、教务导入配置弹窗) 未做 (本机无 hdc)。

## 本版本功能面 (逐条)

- **教务协议**: Android 端已适配教务协议族的鸿蒙移植 (parser 层对齐线上 Android v1.0.68 基线; 6 协议仍在追赶,见 ledger)。
- **课表主界面**: 今日/周视图/全局主题/液态玻璃导航 dock、宽屏双栏、分享长图。
- **课程编辑**: 添加/编辑课程、自定义单周时间、别名、颜色模式 (经典/跟随主题/自定义)、改组色三态管线 (v1.0.68 后 master 增补, commit 3479c3c) 与保存管线 (行级 RowKey diff 保存、预期快照并发校验、草稿过期提示, commit a76d987)。
- **小组件 (Form Kit)**: 5 卡 13 档 — 今日课程 (2x2/2x4/4x4)、最近两天 (2x2/2x4/4x4)、周网格 (2x2 最小档/2x4 宽档双排布/4x4)、本周列表 (2x2 紧凑窗口/2x4/4x4 彩色胶囊)、本周课表 (2x2 紧凑窗口/4x4);FIXED 窗口逐列预算 + 列底「+N」;学期外状态行;compact 三天真实日期窗口 (方向偏好 compact_window_today_first)。
- **提醒与通知**: 课程提醒波次、双波次并档、假期日历联动 (HolidayManager 双级缓存)。
- **假期**: 静态表 + 网络源双级取数,调休换课映射 (HolidayTransferOps),灰置与删除线样式。
- **系统日历**: 课程写日历 (SystemCalendarManager, 调休映射同源)。
- **数据**: 备份/恢复、iCal 导出、深链导入。
- **设置**: 六语言、主题、竖排标点、别名、分隔线、滚动开关、紧凑窗口方向。

## 已知缺口 (不入本版范围)

- WeekGrid 2x4 宽档已移植 (commit b1d99f3): WeekGridWideWidgetCard/WeekGridWideHWidgetCard 双 face, Android WeekGridWideRenderer 竖排 (7 天横排+左节次轨, capacity 时间窗滚当前节) 与横排 (今日起 3 天纵排+顶部节次表头+日期标签列) 双排布, gridDayLanes 泳道引擎同构, 标签侧全局一档设置 + 已放置宽卡即时重推。
- iOS 侧 6 协议与本仓 6 协议落后 Android v1.0.68 (另一条移植线)。

## §12 核对表

- [x] 本版本功能面逐条同步 (v1.1.0 增量节 + 原功能面节)
- [x] 已知缺口明示 (真机小组件矩阵未验收; 网页预览需浏览器+网络)
- [x] 基线真源 = 线上 Releases (gh release list: v1.0.68 Latest; 远端无 v1.1.0 tag/release, 双查重通过)
- [x] 门禁: 582/582 契约测试, ArkTS EXIT 0, 162 键六语言, 27 路由/27 JS/15 变体全 PASS
- [x] 构建: assembleHap BUILD SUCCESSFUL, 签名成功 (Sign Hap success)
- [x] 外部贡献者盘点: 本仓 PR 仅 #1 (lingion 本人), 外部贡献者 0; 上游移植致谢 @PE884818/@jim139129 已写入 Release Notes

baseline synced
