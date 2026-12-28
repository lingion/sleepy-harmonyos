# Sleepy HarmonyOS 功能基线 — v1.1.3 (2026-12-28)

## 1.1.3 教务导入、课表网格设置与导入覆盖 (versionName 1.1.3 / versionCode 10105, 2026-12-28)

- **教务导入**: 新增 Ellucian Banner、Stud.IP 两种协议; 超星学生端增加备用接口, 覆盖教务站点拒绝学生账号访问正课接口、需改走学生端接口的情况; 金智导入补齐节次时间与换教师周次, 选校列表每所学校新增只抓取不保存的排错入口。
- **课表网格设置**: 新增「卡片文字」设置页, 课程名与副信息的字号、最多显示行数、上下与左右位置可调; 节次表头设置新增字号与宽度两个滑杆; 两处设置页预览改用真实网格尺寸、课程卡取色与网格共用的计算, 不再用屏幕无关的近似值。
- **导入草稿与覆盖导入**: 草稿记录目标课表编号, 首次保存失败可重试, 已删除的草稿不会被写回; 导入新增"覆盖当前课表"选项 (默认关闭), 只删目标课表自己的课程, 保留颜色与课表提醒设置, 备份与删除放进同一事务可一次撤回, 并清掉该课表在系统日历排的第一节课闹钟 (撤回时恢复)。
- **表格导入**: CSV 表头没有教师列时也能识别, 分号和全角分隔符按首行结构判别; HTML 表格读取课程自带的起止时间列。
- **备份与分享**: 备份恢复覆盖今日小组件外观与大尺寸周视图的节次列位置; 绑定独立作息表的课表, 原生格式导出、分享文本与课表页分享面板改用当前生效的节次时间; JSON/ICS 导出再导入保留学期起始日、总周数、备注、简称与课程分组。
- **未保存修改保护**: 加课与编辑课页在有未保存改动时点返回会先弹"放弃更改"确认框, 保存成功或删除课程后仍直接离开。
- **季节作息**: 带季节版本的节次表新增课前课后节次时, 只把相对加载快照新增或改过的行并入原始基准, 不再把当季生效的钟点固化成全年基准。
- **统一字号与间距**: 主标签页大标题、子页与弹层标题、分组与卡片标题、设置项正文与说明文字的字号、字重与主次配色在各页面统一; 设置卡内固定为标题、说明、控件的顺序; 切换栏独占一行并撑满宽度。
- **提醒与系统日历**: 应用没有被华为开放代理提醒权益 (手机、平板、2in1 的普通应用需另行申请) 时, 提醒页说明课前提醒、每日摘要和第 1 节闹钟都不会响, 并提供改用系统日历提醒的入口 (经导出页的日历导入, 需先授权日历读写权限)。
- **版本号**: AppScope/app.json5 = 1.1.3 / 10105; versionCode 不再套用按版本名换算的公式 (那样算出 10103, 低于已用过的 10104), 改为按提交顺序继续顺延; VersionUtils 四处回落值同步; 契约测试 UC10 断言同步。
- **发布说明**: docs/release-notes-v1.1.3.md (英前中后, 恰好两个 H1)。
- **已知限制**: 小组件、通知、教务登录未在鸿蒙真机上验证; Ellucian Banner、Stud.IP 与超星备用接口未用真实账号验证。
- **构建**: 本次版本号与文档改动不含打包、签名与送审, 由另一方用线上构建完成, 产物大小与 SHA-256 待其回填进发布说明。

## 1.1.0.3 复审反馈修复 (versionName 1.1.0.3 / versionCode 10104, 2026-12-24)

- **小组件**: 15 张卡片全部为动态卡, 点击可打开应用; 数据库读取失败保留原内容并重试, 不再显示「请先创建课表」; 应用内课表或设置变化后向每张卡片推送完整数据; 卡片进程取数前重读磁盘设置; 翻页和回今天按钮用 SVG 图标。
- **分享与复制**: 网页预览链接改用纯 ArkTS 压缩, 不再恒定失败; 导出页、分享弹窗、关于页、教务报告的复制都区分成功和失败提示。
- **周视图与首页**: 同时段课程并排显示, 去掉撑开的空白和乱折行; 网格表头与列对齐; 顶栏三个控件按实测宽度定位, 不重叠; 切换当前课表后首页立即跟随。
- **课程与作息编辑**: 拖拽只改所选周; 绑定作息的课表可改单次课; 自选周可单独修改; 弹窗点内容区不误关; 返回键先关浮层。
- **设置**: 液态玻璃和节假日灰显冷启动后保持; 选中对勾、分段文字、提醒页行距与外观页标题排版修正。
- **提醒**: 实时课程卡片在界面上统一称为实况窗, 文案不出现其他手机品牌。撤回删除课表后已排的闹钟不会自动恢复, 属已知限制。
- **多语言**: 导入、教务、冲突、节次表头、节日名等提示跟随应用语言。
- **教务导入**: 只导入勾选的课程; 登录抓课桥在浏览器控制器绑定后注册。
- **自动检查**: tools/harmony/forbidden-patterns.test.mjs 全仓拦截已造成故障的写法。
- **验证范围**: 契约测试和预览器画面在本机完成; 桌面添加、点击、刷新小组件, 系统剪贴板, 通知和闹钟只能在真机确认, 步骤见 docs/appgallery-device-checklist.md。
- **检查更新**: 启动检查与「获取更新」改走应用市场 updateManager (checkAppUpdate / showUpdateDialog), 不再查 Android 仓库 Releases; 自动检查开关、关于页横幅、按版本忽略、同意隐私政策后才查, 均不变。
- **版本号**: AppScope/app.json5 = 1.1.0.3 / 10104; VersionUtils 四处回落值同步; 契约测试 UC10 断言同步。
- **发布说明**: docs/release-notes-v1.1.0.3.md (英前中后, 恰好两个 H1)。
- **构建**: 清掉旧产物后 assembleApp release BUILD SUCCESSFUL in 13 min 6 s (提交 d567e86); verify-app 通过; signed .app 8,337,884 B, SHA-256 fd48f7eee98a4d694e62a4a7215bca15518580b313feb1909d120c125556186c; signed HAP 22,187,057 B, SHA-256 b445eb8ae86dc2b32c3ac6b71c8f1630f277bc8907a6d1edf259b946af2da833。
- **门禁**: 855/855 契约测试 (对照 Android v1.1.0); ArkTS 静态检查 EXIT 0; struct-getter 363 文件; resource-keys 152 键六语言; key-closure 1691 string + 8 strarray + 2 plural; route 26 页 / 7 form 页覆盖 33 @Entry; icon 76 媒体 / 67 SVG; theme 19 令牌; 小组件 15 变体。
- **尚未跟进的安卓主线改动**: 金智教务节次时间提取、南宁师范大学登录入口。
- **核对**: 线上 Release 最新为 v1.1.0.1, 无 v1.1.0.3 标签; 1.1.0.2 之后合入的 PR 为 2 和 3, 作者均为仓库所有者, 无外部贡献者。baseline synced。

## 1.1.0.2 AGC 升级审核不通过后重提 (versionName 1.1.0.2 / versionCode 10103, 2026-12-18)

- **背景**: AGC 侧 1.1.0.1 (versionId 2107961107426637952) releaseState=8「升级审核不通过」, updateTime 2026-12-18 11:51; 线上仍在架版本为 1.1.0 / 10101 (onShelfVersionId 2098860646018874432)。本轮递增版本号重提, 由华为测试员实际运行验证。
- **小组件偏好上下文 (本轮修复)**: 唯一注册的 FormExtensionAbility ScheduleWidget 的 onAddForm / onUpdateForm 从未落定 AppPrefs.context, 导致扩展进程内所有 *WithoutContext 偏好读取退化到 AbilityDelegator 兜底 — 该 API 仅在测试工具托管下非空, 生产环境必抛 TypeError (旧包 hilog 采样 56 次 AppPrefs: prefsContextOrNull failed)。两个方法开头各落一次 GlobalAppPrefs.init(this.context) (ScheduleWidget 同时从 WidgetData 导入同名本地包装类 AppPrefs, 故用别名导入), context 就绪后不再触碰该分支。
- **主题解析孪生缺陷 (本轮修复)**: theme/ThemeResolver.appContext() 同款反模式, resolveSchemePublic 以 context=null 调用它, 自定义主题 (custom:<id>) 下同样抛 TypeError; 改为优先取 AppPrefs.context, 取不到才退 AbilityDelegator。
- **EntryAbility 小组件刷新 (本轮修复)**: refreshAllWidgets 原用 formProvider.getFormsInfo(), 该接口只返回 form_config.json 声明的表单定义、不含真实 formId, fid 恒为空串, 每次 updateForm 报 "the formId is invalid"; 改用 getPublishedRunningFormInfos() 取已放置实例的真实 formId。
- **版本号**: AppScope/app.json5 = 1.1.0.2 / 10103; VersionUtils 四处回落值同步; 契约测试 UC10 断言改为 1.1.0.2 / 10103。
- **发布说明**: docs/release-notes-v1.1.0.2.md (英前中后, 恰好两个 H1), 在 1.1.0.1 全量条目上新增小组件修复一条。
- **构建 (HEAD, 未提交)**: assembleApp product=default BUILD SUCCESSFUL in 3 min 20 s, SignHap / SignApp 成功; signed .app 8,126,932 B, SHA-256 7b4fc7d2a7bbd39825926694b340a5b13926230cf80b561e116dfe0c55c7a0bf; signed HAP 21,617,836 B, SHA-256 13c38c7917c0faeb5135f437596391d0770302339dcdc8cbd2864b5979857b16, 包内 module.json versionName 1.1.0.2 / versionCode 10103 已回读确认。
- **门禁**: 596/596 契约测试; ArkTS 静态检查 EXIT 0 (352 文件); key-closure 1622 string + 8 strarray + 2 plural; resource-keys 162 键六语言; route 26 页 / 7 form 页覆盖 33 @Entry; icon 71 媒体 / 62 SVG; theme 19 令牌; struct-getter 352 文件无访问器; jw-widget 15 变体; fetchjs 27 模板逐字一致。
- **待用户**: 发布说明「已知限制」保留真机未验证表述; AGC 提交需用户批准; 本机 hdc 无设备, 模拟器 (SleepyDev AVD) 镜像签名校验失败无法启动, 云测试无公开 API, 运行时验证由华为测试员承担。

> 本文件用户私有,不入库 (对齐 Android 仓 release-sop §1.7a 惯例)。基线真源 = 线上 GitHub Releases (上一版 v1.1.0, 2026-12-14; 再上一版 v1.0.68, 2026-12-01)。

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

## 1.1.0.1 AGC 复审整改 (versionName 1.1.0.1 / versionCode 10102, 2026-12-18, 分支 fix/agc-review-runtime)

- **版本号**: AppScope/app.json5 = 1.1.0.1 / 10102; VersionUtils 四处回落值同步; compareVersion 本就按四段数字比较 (不改代码); EMBEDDED_CHANGELOG 仍钉 Android v1.1.0 说明 (UC9), UpdateChangelogDialog 不动; UC10 版本真值断言改为 1.1.0.1 / 10102。
- **复审三问题**: 分享网页链接复制失败 / 「我的」页计数恒为 0 / 作息表手动模式无法填写时间, 修复已在上节 2026-12-17 条目 (ba1a6d1 bdd4dac 15099a8 81e49d8 e90c657 6fdb970 4bd50bb 229944c), 本节只递增版本号; 契约测试 tools/harmony/agc-runtime-contract.test.mjs 10 条 + smart-period-foreach-key.test.mjs。
- **发布说明**: docs/release-notes-v1.1.0.1.md (英前中后, 恰好两个 H1, 10 条改进与修复), 覆盖 v1.1.0..HEAD 全部用户可感知提交, 含 10101 包期间从未发过 GitHub Release 的隐私同意弹窗 / 应用名 / 作者 / 图标 / 闪退 / 整页无法点击。
- **构建 (HEAD 34e1b12)**: assembleApp release BUILD SUCCESSFUL in 1 min 50 s, SignHap / SignApp 成功; signed .app 8,126,906 B, SHA-256 4462b45b2e6317a1baab2f667bbf88249ecc792152b03baab3bf06a381d73ef9; signed HAP 21,617,936 B, SHA-256 89a49697d7811cf4aa1644e17a4d699a67de24940ee5ee52f177b4685d1a7a17, module.json debug:false。旧输出备份在 material/release/artifacts (gitignored)。
- **门禁**: 596/596 契约测试, ArkTS EXIT 0, 162 键六语言, 27 路由→26 页, 27 JS 模板逐字一致, 15 变体全 PASS。
- **待用户**: 同意发布前不 push / tag / GitHub Release / 上传资产 / AGC 提交; 真机验证 (分享复制、我的页计数、同意弹窗、手动模式时间字段、日期字段、教务导入配置弹窗) 仍未做 (hdc 在 DevEco SDK toolchains 里, 但没有设备接入), 发布说明「已知限制」已如实写明。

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

- [x] 本版本功能面逐条同步 (v1.1.0 增量节 + 1.1.0 AGC 整改节 + 1.1.0.1 复审整改节 + 原功能面节)
- [x] 已知缺口明示 (真机验证未做, 没有设备接入; 真机小组件矩阵未验收; 网页预览需浏览器+网络)
- [x] 基线真源 = 线上 Releases (gh release list: v1.1.0 Latest 2026-12-14; 远端无 v1.1.0.1 tag/release, 双查重通过; Android 上游线上最新仍是 v1.1.0)
- [x] 门禁: 596/596 契约测试, ArkTS EXIT 0, 162 键六语言, 27 路由/27 JS/15 变体全 PASS
- [x] 构建: assembleApp release BUILD SUCCESSFUL, 签名成功 (SignHap / SignApp success), HAP debug:false
- [x] 外部贡献者盘点: 本仓 PR 仅 #1 (lingion 本人), 外部贡献者 0; 本版本未移植上游新功能, Release Notes 无致谢条目

baseline synced
