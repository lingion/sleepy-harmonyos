/**
 * LicensePage — 开源许可与致谢子页 (v1.0.46 用户令: 从关于页长卡分离; v1.0.50 用户令:
 * 致谢按"学校 / 跨校项目"两类组织, 单校卡展开看明细)。
 *
 * 完整翻译 Android ui/screen/mine/LicenseScreen.kt:
 *   - 关于页留一行入口 (标题+副题+右箭头), 本页承载全部内容
 *   - 顶层卡分三类: 贡献者卡(不可展开) / 跨校项目卡(不可展开) / 单校卡(默认收起, 点击展开)
 *   - 致谢导语卡可折叠: 默认收起, 展开看 about_license_body 全文
 *   - 展开/收起状态 @State 维护, 进入页面不重置 (Android mutableStateMapOf 同语义)
 *   - 布局与 AboutPage 同款: 顶栏返回 + Scroll 单列卡片流
 */
import { router } from '@kit.ArkUI';
import { colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';

/**
 * 顶层致谢条目 — Android AttributionEntry / PerSchoolEntry / ContributorEntry 三型合一
 * (字段同构: meta 仅贡献者/跨校卡有值 = license 或 handle, 单校卡为空串)。
 * 项目名 / 作者 / license 名是通用标识不翻译, 描述文本沿用 Android 硬编码中文的既有模式。
 */
class LicenseEntry {
  id: string;
  title: string;
  meta: string;
  usage: string;

  constructor(id: string, title: string, meta: string, usage: string) {
    this.id = id;
    this.title = title;
    this.meta = meta;
    this.usage = usage;
  }
}

/** 贡献者 — 直接向本项目提交代码并合入的开发者 (与上游参考仓库致谢是两回事) */
const CONTRIBUTOR_ENTRIES: LicenseEntry[] = [
  new LicenseEntry('contributor-jim139129', 'jim139129', 'GitHub @jim139129',
    '已合并多项 PR 并持续反馈 issue — 全部提交与讨论记录见 github.com/jim139129'),
  new LicenseEntry('contributor-YYiChen', 'YYiChen', 'GitHub @YYiChen',
    '已合并 PR #43 课表自适应高度、PR #48 前一晚明日预告 — 全部提交与讨论记录见 github.com/YYiChen'),
  new LicenseEntry('contributor-LzBsA', 'LzBsA', 'GitHub @LzBsA',
    '已合并 PR #30 燕山大学研究生平台 boya_pp 协议适配 (贡献者保留式 merge) — 全部提交与讨论记录见 github.com/LzBsA'),
  new LicenseEntry('contributor-Cold577', '冷冷冷 Cold577', 'GitHub @Cold577',
    '已合并 PR #79 小组件选择器预览图修复 (运行时位图容器 previewLayout 摘除) — 全部提交与讨论记录见 github.com/Cold577'),
  new LicenseEntry('contributor-X-art-hash', 'X-art-hash', 'GitHub @X-art-hash',
    '已合并的代码贡献 — 全部提交与讨论记录见 github.com/X-art-hash'),
  new LicenseEntry('contributor-echo0731', 'echo0731', 'GitHub @echo0731',
    '已合并的代码贡献 — 全部提交与讨论记录见 github.com/echo0731'),
  new LicenseEntry('contributor-Kerry1020', 'Kerry1020', 'GitHub @Kerry1020',
    '已合并 PR #115 Room schema 导出与迁移门禁 (本仓库 v10 schema 真值 + v9→v10 instrumented 迁移测试 + schema 漂移契约测试) — 全部提交与讨论记录见 github.com/Kerry1020')
];

/** 跨校普适项目 (单卡, 不可展开) — attributionEntries */
const FOUNDATIONAL_ENTRIES: LicenseEntry[] = [
  new LicenseEntry('foundational-wakeup', 'WakeUp 课程表 (YZune)', 'Apache-2.0',
    'JwCourse / JwParser 中间结构语义与强智系 HTML 解析的参考实现'),
  new LicenseEntry('foundational-wakeup-bupt', 'WakeupSchedule_BUPT (dIT8Zv)', 'Apache-2.0',
    '十二个教务解析器的上游: 强智全家族 (qz/qz_with_node/qz_br/qz_crazy/qz_old)、老版正方、URP、青果、新正方、HNUST 与 Parser 设计'),
  new LicenseEntry('foundational-wakeup-kotlin', 'WakeupSchedule_Kotlin (YZune)', 'Apache-2.0',
    '经典金智 EAMS 导入实现 (TaskActivity 位图解析) 的参考'),
  new LicenseEntry('foundational-cqu-js', '时光课程表 cqu.js', '',
    '重庆大学门户 REST 协议 (session / 课表 / 作息三接口) 的分析依据'),
  new LicenseEntry('foundational-shiguang', 'shiguang_warehouse (XingHeYuZhuan)', 'MIT',
    '武汉理工大学 kcbcxby 协议、经典金智 EAMS (hunnu/uestc/hpu) 与新正方网格视图 (zhengfang_01) 的协议形态参考'),
  new LicenseEntry('foundational-zfn', 'zfn_api (openschoolcn)', 'MPL-2.0',
    '新正方 jwglxt kbList 接口形态交叉验证'),
  new LicenseEntry('foundational-flow', 'FlowCourse (jiaweiyaya)', 'GPL-3.0',
    '新正方 kbList 主流形态与 jc 多形态交叉验证'),
  new LicenseEntry('foundational-iwut', 'iwut (TokenTeam)', 'AGPL-3.0 · 仅参考协议形态',
    '武汉理工大学节次 DM 映射的协议佐证 (未引用代码)'),
  new LicenseEntry('foundational-shangkeschedule', '「上课」shangkeschedule (qiqqqqq517)', 'Apache-2.0',
    '1776 校学校登记表在名单交叉复核中的对照数据源')
];

/**
 * 按学校聚合: 每校一条卡, 展开后看到该校所参考的所有 GitHub 项目 (perSchoolEntries)。
 * 用法: \n 分隔的字符串, 每行 = 一个仓库 + (作者, license)。
 */
const PER_SCHOOL_ENTRIES: LicenseEntry[] = [
  new LicenseEntry('school-hfut', '合肥工业大学 HFUT',
    '',
    'HFUT-Schedule (Chiu-xaH, MIT)\n' +
    'HfutOpenApi (BoynChan, MIT)\n' +
    'hfut_schedule_hacker (Aoi-cn)\n' +
    'django-hfut-auth (elonzh, MIT)\n' +
    'hfut-api (hfut-soft-ware)\n' +
    'hfut-api (SnowingFox)\n' +
    'hfut_api_service (onlineG2)\n' +
    'HFUTer (BrikerMan)\n' +
    'HFUTICS (ssyu0808)\n' +
    'AiSchedule-for-hfut (imnuke, GPL-3.0)\n' +
    'AISchedule (HualiNox)\n' +
    'classduck (luyishui)'),
  new LicenseEntry('school-seu', '东南大学 SEU', '',
    'SEUTimetable (sakimidare, Apache-2.0)\nAetik-yue/hormone (SEU SSO 入口)\nluzy99/SEUAutoLogin'),
  new LicenseEntry('school-zju', '浙江大学 ZJU', '',
    'zju-ical-py (Xecades, LGPL-2.1)'),
  new LicenseEntry('school-ustc', '中国科学技术大学 USTC', '',
    'USTC-timetable-to-ics (1970633640)\nustc-course-timetable (HowardZorn, GPL-3.0)\nustc-timetable (kirsh1, AGPL-3.0)'),
  new LicenseEntry('school-scu', '四川大学 SCU', '',
    'ScuTimetable (Z-P-J)'),
  new LicenseEntry('school-neu', '东北大学 NEU', '',
    'neu_wisedu2wakeup (CreamPig233)\nPopulusYang/NeuTimetable\nneucn/elise\nRekaYOO/NEU-JWXT-Toolkit\nPeterPtroc/neu-jwxt-to-wakeup\nleavesvv-source/NEU-Timetable'),
  new LicenseEntry('school-cqu', '重庆大学 CQU', '',
    '时光课程表 cqu.js (茵符草)\n321CQU/pymycqu\nBillYang2016/CQU-class2ics\nhaowang02/CourseMonitor\nLengerHu/CQU_classtabletoics\nHagb/cqu_timetable_new\nVayneDuan/CQU-Grade-Monitor\nweearc/cm-http-api\nbarryZZJ/course_to_calander_converter'),
  new LicenseEntry('school-whut', '武汉理工大学 WHUT', '',
    'courseTable (acm910)'),
  new LicenseEntry('school-uestc', '电子科技大学 UESTC', '',
    'MilLoong/UESTC-EAMS-Helper-App\nMilLoong/UESTC-EAMS-Helper-Python\nKaranocaVe/UESTCJWCWatchdog\nwhtsky/uestc-eams-cleartimeout-userscript\nSunmxt/UESTC-EAMS'),
  new LicenseEntry('school-gdut', '广东工业大学 GDUT', '',
    'N0tExpectErr0r/GDUT-ClassTimeTable\nRichard-Zheng/GDUT-Schedule-ng\nStarArchive/gdut-course-frontend\nStarArchive/gdut-course-backend\nHoneQ7/GDUT_iOS_Timetable'),
  new LicenseEntry('school-gdufe', '广东财经大学 GDUFE', '',
    'jkgeekJack/Android-GDUFE-JWC-SDK-1.0.0\nKiteio/GDUFE-wrapper'),
  new LicenseEntry('school-gduf', '广东金融学院 GDUf', '',
    'Kiteio/Punica\ngduf-finmind'),
  new LicenseEntry('school-gdufs', '广东外语外贸大学 GDUFS', '',
    'yongjianzheng/Gdufszhushou\nCrazioker/agency'),
  new LicenseEntry('school-gdmu', '广东医科大学 GDMU', '',
    '用户采集包实锤 zf_new 协议形态 (新正方 zftal-ui-v5 裸 /kbcx/ 路径), 参见 docs/release-notes-v1.0.49.md'),
  new LicenseEntry('school-csust', '长沙理工大学 CSUST', '',
    'zHElEARN/CSUSTKit\nCreaMakers/EduSpider\ntimeisthe/CSUSTDataGet\nJulius-lq/EduAdminSystem\nJS-CAUTION/csust-course-schedule'),
  new LicenseEntry('school-bupt', '北京邮电大学 BUPT', '',
    'helium777/bupt-course-grab\nJmPotato/BUPT-Grader\nSeizzzz/Auto-Login-BUPT'),
  new LicenseEntry('school-pku', '北京大学 PKU', '',
    'zhongxinghong/PKUAutoElective\nthezzisu/pku-elective\nHovennnnn/PKUAutoElective2023\nLihhan/AutoElective_4_PKU\nAuYang261/PKU_Elective_Toolset'),
  new LicenseEntry('school-buct', '北京化工大学 BUCT', '',
    'MarkYangKp/ZhengFangJY'),
  new LicenseEntry('school-ucas', '中国科学院大学 UCAS', '',
    'ldiex/UCAS_Course_Schedule_Convertor\nHurray0/UCAS_GET_Course\ncld378632668/ucas_course_tool\nGentleCP/UCAS-Helper\nwirsbf/TraintimePda-UCAS\ntbjuechen/sep-api'),
  new LicenseEntry('school-bjfu', '北京林业大学 BJFU', '',
    'Bloomberg2000/bjfu_course_ics_generator\nBloomberg2000/bjfu_util.py'),
  new LicenseEntry('school-ahu', '安徽大学 AHU', '',
    'Tonyseth/AHU_JW_GPA_Calculator\nAhu_Plus (abydym, GPL-3.0)'),
  new LicenseEntry('school-nefu', '东北林业大学 NEFU', '',
    'bboy-xp/nefu-crawler\nheyMahalo/crouse_select'),
  new LicenseEntry('school-dhu', '东华大学 DHU', '',
    'tk.dcmmcc\nBad-086/DHU_CourseMonitor'),
  new LicenseEntry('school-ynufe', '云南财经大学 YNUFE', '',
    'NINIYOYYO/ynufe-campus-app\nMiaoWuNYA/ynufeRealLogin'),
  new LicenseEntry('school-bit', '北京理工大学 BIT', '',
    'BIT-Login (BIT101-dev)'),
  new LicenseEntry('school-bistu', '北京信息科技大学 BISTU', '',
    'iBistu (ProjektMing)'),
  new LicenseEntry('school-ahujz', '安徽建筑大学 AHU-JZ', '',
    'JdaAssist (CH4019, MIT)'),
  new LicenseEntry('school-cqytu', '重庆邮电大学移通学院 CQYTU', '',
    'CQYTZFCheckScores (xM3GAN, Apache-2.0)'),
  new LicenseEntry('school-scau', '华南农业大学 SCAU', '',
    'ScheduleXParser_SCAU (greyovo)'),
  new LicenseEntry('school-qlu', '齐鲁工业大学 QLU', '',
    'JW-spider (Zhy423310825)'),
  new LicenseEntry('school-bhu', '渤海大学 BHU', '',
    'BohaiServiceDome (joun233)'),
  new LicenseEntry('school-nepu', '东北石油大学 NEPU', '',
    'WeNEPU (cutiechi)'),
  new LicenseEntry('school-nust', '南京理工大学 NUST', '',
    'HeraldStudentCurriculum (idailylife)'),
  new LicenseEntry('school-bjtu', '北京交通大学 BJTU', '',
    'bjtu_mis_Android (wan300, MIT)\n' +
    'BJTU-MIS-HarmonyOS (Anyes666, MIT)\n' +
    'BJTUselfService (HFDLYS, MIT)\n' +
    'bjtu-cli (fish2lab)\n' +
    'BJTUselfService-macOS (fish2lab)\n' +
    'BJTU-course-assistant (s1y4x1)\n' +
    'ZiuChen/userscript (MIT)\n' +
    'BJTU-iCalendar-Generator (ymzhang-cs, MIT)\n' +
    'bjtu-timetable (Moliseeee)\n' +
    'BJTU-course-autoget-program (hyskr)\n' +
    'BjtuCoursePlatform (57Darling02)\n' +
    'bjtuDean (jlytwhx, MIT)\n' +
    'bjtubox_python (jlytwhx)\n' +
    'Campus-Mate (Orien233)\n' +
    'BJTU-STU-MCP (ymzhang-cs)\n' +
    'CourseRobber (xschur)\n' +
    'Futuremind-BJTU\n' +
    'BJTU_ezRate (Yukikasu, MIT)\n' +
    'bjtu_teaching_assessment (xxxand, MIT)\n' +
    'BJTU-script (Coconut00)\n' +
    'BJTU-CC (aooxin)\n' +
    'CourseTable (etherealviator, MIT)\n' +
    'ZF-Assistant (mcdona1d)\n' +
    'Greasy Fork 430918 北交大iCalender课表生成'),
  new LicenseEntry('school-jou', '江苏海洋大学 JOU', '',
    '酱海带 jianghaidai (sunjingquan, 闭源参考, 仅协议分析未复用)\n' +
    'JOU-Campus-Guide (sunjingquan)\n' +
    'jou_course_bot (brodamndamn)\n' +
    'Wehhit-server (dengjj)\n' +
    'Wehhit (zqy1)\n' +
    'Grain (LeeReindeer, 浙江海洋大学, GPL-3.0)\n' +
    '家庭记账系统 finance (GeorgeLeoo)\n' +
    'finance-server (GeorgeLeoo)\n' +
    'JStore (GeorgeLeoo)\n' +
    'RSSHub jou 路由 (RSSHub, MIT)'),
  new LicenseEntry('school-ysu', '燕山大学 YSU', '',
    'LzBsA (github.com/LzBsA, boya_pp 协议适配原始提交, PR 复活)\n' +
    'qnxg/hnu_query (qnxg, AGPL-3.0)\n' +
    'qnxg/weihuda_backend (qnxg)\n' +
    'heriec/suda-yjs-shedule (heriec)\n' +
    'dlutor/chaoxingbook (dlutor, MIT)'),
  new LicenseEntry('school-swjtu', '西南交通大学 SWJTU', '',
    'AmaneSuzuha000/SWJTU_Login (YHXT CAS + ytoken cookie + common API 直接证据)\n' +
    '1-nuo/swjtu-course-grabber (ytoken 请求头 + JWT sub 学号 + SM2 选课加密)\n' +
    'Arex-lbb/auto-course-grabber (JWT + SM2 + A0422 失效码)\n' +
    '1837634311/SWJTU-Course-Management-Script (GPL-3.0, TMS/vatuu 反向证据)\n' +
    'HackSwjtu/Postime (MIT, 老教务网反向证据)\n' +
    'lpzams/swjtu-course-crawler (旧 vatuu 反向证据)\n' +
    '949144093/SWJTU-JiaoWuAutoLogin (旧 vatuu 反向证据)\n' +
    'kakasearch/course_download (旧 vatuu 反向证据)\n' +
    'zx1411057234/VatuuSpider (旧 vatuu 反向证据)\n' +
    'kashaku/no-vatuu-evaluation (旧 vatuu 反向证据)\n' +
    'Joe-create-star/swjtu-dektx-reminder (MIT, OCW/YETHAN 多租户旁证)'),
  new LicenseEntry('school-wakeup-family', 'WakeUp 兼容协议族调研', '',
    'Dawn-Course (HF-CYGG, GPL-3.0)\n' +
    'WakeUp_SHU (ershiyidian)\n' +
    'CourseHelper (jiangyiqi99, GPL-3.0)\n' +
    'aischedule-lit-kingosoft (icepie, MIT)\n' +
    'XiaoAISchedule_hebust (web1n)\n' +
    'ai-schedule-chaoxing (moeshin, MIT)\n' +
    'tzvcst-schedule-chaoxing (Sittymin, AGPL-3.0)\n' +
    'xiaoai-shuwei-course (ZKJJaker, 反向证据)\n' +
    'jxufe-auto-evaluate (wzj1122, MIT)\n' +
    'KINGOSOFT-LOGIN (52funny)\n' +
    'xiaoaiSchedule (xiaxiaoyu8)\n' +
    'mi-schedule (Kou-JunHao, MIT)\n' +
    'AISchedule-xjsf (ltxhhz, MIT)\n' +
    'AIScheduleSCAU (greyovo)\n' +
    'MI_AI_Course_Schedule (ceresOPA)\n' +
    'AISchedule-QiangZhi (MyLikeGirl)\n' +
    'classpush (sungithub270, GPL-3.0)\n' +
    'XiaoAiScheduleOfSUOT (trueWangSyutung)\n' +
    'XiaoAiCurriculumSchedule (LukeJean)\n' +
    'getICS (Konata09)\n' +
    'WITClassScheduleToCalendar (DOROMOLLL, MIT)\n' +
    'CrawlerCourseTable (canliture)\n' +
    'SYU_KINGGOClassSel (XTAI9)\n' +
    'hait_AICourseTable (zzzsq1)\n' +
    'AIShedule_cqwu (cqwu-ehall, AGPL-3.0)\n' +
    'WakeUpSchedule (Daydream357, MIT)\n' +
    'shike-android (sw7943604-del)\n' +
    'shiguang_Tester (XingHeYuZhuan, MIT)\n' +
    'dutsso (yuanyuanzijin)\n' +
    'pub-docs (zfman, 青果接口文档)\n' +
    'eduData-GoBack (huhu415)\n' +
    'SCAU-Grad-Automatically-Fill-Evaluation-Form-JS (jiefing, Gwork 族控件命名旁证)\n' +
    'NUISTTable (zyc-816)'),
  new LicenseEntry('school-four-school-jw', '四校教务协议交叉验证（2026-09）', '',
    'NWUPL: dream2333/NWUPL-Pure-EMS (间接协议旁证)\n' +
    'LIXIN: classic EAMS 采集形态（未复制代码）\n' +
    'KMUST: linling-zy/kust-schedule (间接协议旁证, Apache-2.0)\n' +
    'NUIT: 3056810551/nuit-class-schedule (直接字段旁证, 未复制代码)'),
  new LicenseEntry('school-thu', '清华大学 THU (2026-10 SOP cross-verified)', '',
    'WakeUp THUParser.java (YZune, Apache-2.0, 主参考 - 节次↔大节映射 + gridColumns/gridData)\n' +
    'Starrah/THUCourseHelper (MIT, strHTML1 += 状态机 + blue_red_none PAT_C2)\n' +
    'piggyham/thu_timetable (HarmonyOS ArkTS, 跨语言旁证)\n' +
    'BistuSchedule (THU 协议移植参考)\n' +
    'AdoreCN (THU 协议微调旁证)'),
  new LicenseEntry('school-hzcu', '浙大城市学院 HZCU', '',
    '用户采集包实锤 zf_new 协议 (新正方 zftal-ui-v5 裸 /kbcx/ 路径, SSO /sso/ddlogin 专用入口, issue #90)\n' +
    'qiqqqqq517/shangkeschedule (Apache-2.0, 该校 zhengfang_new 条目互证)\n' +
    'Xu-Jack11/MySchedule (MIT, 同端点直接旁证)\n' +
    'LanternCX/HZCUCourseChoose (MIT, 选课端点旁证)'),
  new LicenseEntry('school-hbsm', '湖北商贸学院 HBSM', '',
    '用户采集包实锤 zf_new 协议 (新正方 zftal-ui-v5 裸 /kbcx/ 路径, xskbcx_cxXsgrkb kbList JSON)\n' +
    'qiqqqqq517/shangkeschedule (Apache-2.0, 该校 zhengfang_new 条目互证)\n' +
    'LonelyMarch/OpenWakeUp (AGPL-3.0, 该校 type=zf 伞型收录同域旁证, 未复用代码)')
];

@Entry
@Component
struct LicensePage {
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  /** 致谢导语卡展开态 — Android expanded['__body__'] */
  @State bodyExpanded: boolean = false;
  /** 单校卡展开态集合 — Android mutableStateMapOf 按 id 维护, 进页不重置 */
  @State expandedIds: string[] = [];

  private toggle(id: string): void {
    if (this.expandedIds.indexOf(id) >= 0) {
      this.expandedIds = this.expandedIds.filter((x: string): boolean => x !== id);
    } else {
      this.expandedIds = this.expandedIds.concat([id]);
    }
  }

  private isExpanded(id: string): boolean {
    return this.expandedIds.indexOf(id) >= 0;
  }

  build() {
    Column() {
      // ── TopAppBar — AboutPage 同款 ──
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.license_page_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      Scroll() {
        Column({ space: 12 }) {
          // ---- 许可证区块 (LicenseScreen license_gpl_section + license_gpl_body) ----
          Column() {
            Text($r('app.string.license_gpl_section'))
              .fontSize(16).fontWeight(FontWeight.Bold)
              .fontColor(colors(this.isDark).onSurface);
            Text($r('app.string.pg_about_license_detail'))
              .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 8 })
              .lineHeight(20);
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer)
          .alignItems(HorizontalAlign.Start);

          // ---- 贡献者区块 (直接向本项目提交代码并合入的开发者) ----
          this.sectionHeader($r('app.string.license_contributor_section'));
          ForEach(CONTRIBUTOR_ENTRIES, (entry: LicenseEntry): void => {
            this.simpleCard(entry);
          }, (entry: LicenseEntry): string => entry.id);

          // ---- 致谢导语区块 (可折叠: 默认收起, 展开看 about_license_body 全文) ----
          Column() {
            Row() {
              Column() {
                Text($r('app.string.license_attribution_section'))
                  .fontSize(16).fontWeight(FontWeight.Bold)
                  .fontColor(colors(this.isDark).onSurface);
                Text($r('app.string.license_attribution_note'))
                  .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
                  .margin({ top: 8 })
                  .lineHeight(20);
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Image(this.bodyExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .width(24).height(24)
                .fillColor(colors(this.isDark).onSurfaceVariant);
            }
            .width('100%')
            .onClick((): void => { this.bodyExpanded = !this.bodyExpanded; })

            if (this.bodyExpanded) {
              Text($r('app.string.about_license_body'))
                .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
                .margin({ top: 8 })
                .lineHeight(18);
            }
          }
          .width('100%').padding(16).borderRadius(20)
          .backgroundColor(colors(this.isDark).surfaceContainer)
          .alignItems(HorizontalAlign.Start);

          // ---- 跨校普适项目 (Foundational, 单卡不可展开) ----
          this.sectionHeader($r('app.string.license_foundational_section'));
          ForEach(FOUNDATIONAL_ENTRIES, (entry: LicenseEntry): void => {
            this.simpleCard(entry);
          }, (entry: LicenseEntry): string => entry.id);

          // ---- 按学校致谢 (PerSchool, 可展开) ----
          this.sectionHeader($r('app.string.license_perschool_section'));
          ForEach(PER_SCHOOL_ENTRIES, (entry: LicenseEntry): void => {
            this.expandableCard(entry);
          }, (entry: LicenseEntry): string => entry.id);
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 32 });
      }
      .layoutWeight(1).scrollBar(BarState.Off);
    }
    .width('100%').height('100%')
    .backgroundColor(colors(this.isDark).background);
  }

  /** 区块标题 — SectionHeader (LicenseScreen): primary titleSmall 加粗, 左 4 上 8 下 4 */
  @Builder
  sectionHeader(title: ResourceStr) {
    Text(title)
      .fontSize(14).fontWeight(FontWeight.Bold)
      .fontColor(colors(this.isDark).primary)
      .padding({ left: 4, top: 8, bottom: 4 });
  }

  /** 不可展开卡 — AttributionCard collapsed 形态: 标题 + license 副题(primary) + 说明 */
  @Builder
  simpleCard(entry: LicenseEntry) {
    Column() {
      Text(entry.title)
        .fontSize(14).fontWeight(FontWeight.Bold)
        .fontColor(colors(this.isDark).onSurface);
      if (entry.meta.length > 0) {
        Text(entry.meta)
          .fontSize(12).fontColor(colors(this.isDark).primary)
          .margin({ top: 2 });
      }
      if (entry.usage.length > 0) {
        Text(entry.usage)
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant)
          .margin({ top: 6 })
          .lineHeight(20);
      }
    }
    .width('100%').padding(16).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .alignItems(HorizontalAlign.Start);
  }

  /**
   * 单校可展开卡 — AttributionCard expandedContent 形态: 标题行点击展开/收起,
   * 展开区逐行渲染 usage (\n 分隔, Android split("\\n") 同构), 收起时不显示说明。
   */
  @Builder
  expandableCard(entry: LicenseEntry) {
    Column() {
      Row() {
        Text(entry.title)
          .fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .layoutWeight(1);
        Image(this.isExpanded(entry.id) ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .width(24).height(24)
          .fillColor(colors(this.isDark).onSurfaceVariant);
      }
      .width('100%')
      .onClick((): void => { this.toggle(entry.id); });

      if (this.isExpanded(entry.id)) {
        Column() {
          ForEach(entry.usage.split('\n'), (line: string): void => {
            Text(line)
              .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
              .padding({ top: 2, bottom: 2 });
          }, (line: string): string => entry.id + '_' + line);
        }
        .width('100%')
        .margin({ top: 6 })
        .alignItems(HorizontalAlign.Start);
      }
    }
    .width('100%').padding(16).borderRadius(20)
    .backgroundColor(colors(this.isDark).surfaceContainer)
    .alignItems(HorizontalAlign.Start);
  }
}
