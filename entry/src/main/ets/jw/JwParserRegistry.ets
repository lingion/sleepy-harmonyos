/**
 * JwParserRegistry — 统一解析分发与兜底裁决。
 *
 * 单一来源：协议 type → parser 工厂；type 为空时跑全部候选按 confidence/课程数裁决。
 * ParserAttempt 快照供诊断消费。
 *
 * 由 generateRegistry.py 从 Android JwParserRegistry.kt 机械翻译生成，勿手改。
 */
import { JwParser } from './JwParser';
import { JwCourse } from './JwCourse';
import { JwProtocol } from './JwProtocol';
import { JwAhmuParser } from './JwAhmuParser';
import { JwAicParser } from './JwAicParser';
import { JwBannerParser } from './JwBannerParser';
import { JwStudIpParser } from './JwStudIpParser';
import { JwBfaParser } from './JwBfaParser';
import { JwBjtuParser } from './JwBjtuParser';
import { JwBnuzParser } from './JwBnuzParser';
import { JwBoyaPpParser } from './JwBoyaPpParser';
import { JwBuaaParser } from './JwBuaaParser';
import { JwCcibeParser } from './JwCcibeParser';
import { JwCdutParser } from './JwCdutParser';
import { JwCfNewParser } from './JwCfNewParser';
import { JwChaoxingLegacyParser } from './JwChaoxingLegacyParser';
import { JwChaoxingParser } from './JwChaoxingParser';
import { JwChaoxingShareParser } from './JwChaoxingShareParser';
import { JwChengFangParser } from './JwChengFangParser';
import { JwClassicEamsParser } from './JwClassicEamsParser';
import { JwCnuParser } from './JwCnuParser';
import { JwCppuParser } from './JwCppuParser';
import { JwCquParser } from './JwCquParser';
import { JwCtguParser } from './JwCtguParser';
import { JwCumtbParser } from './JwCumtbParser';
import { JwDeclaredJinZhiParser } from './JwDeclaredJinZhiParser';
import { JwDhuParser } from './JwDhuParser';
import { JwEams5Parser } from './JwEams5Parser';
import { JwEcjtuParser } from './JwEcjtuParser';
import { JwEcuplParser } from './JwEcuplParser';
import { JwEcuplScriptParser } from './JwEcuplScriptParser';
import { JwEcuplSuperParser } from './JwEcuplSuperParser';
import { JwFduParser } from './JwFduParser';
import { JwFstvcParser } from './JwFstvcParser';
import { JwGdbhParser } from './JwGdbhParser';
import { JwGdeiParser } from './JwGdeiParser';
import { JwGlietParser } from './JwGlietParser';
import { JwGzhuyjsParser } from './JwGzhuyjsParser';
import { JwHbmzuParser } from './JwHbmzuParser';
import { JwHitParser } from './JwHitParser';
import { JwHniuparser } from './JwHniuParser';
import { JwHnustParser } from './JwHnustParser';
import { JwHomeParser } from './JwHomeParser';
import { JwHustParser } from './JwHustParser';
import { JwJluPostParser } from './JwJluPostParser';
import { JwJxauParser } from './JwJxauParser';
import { JwJzParser } from './JwJzParser';
import { JwKingoParser } from './JwKingoParser';
import { JwKingoZxParser } from './JwKingoZxParser';
import { JwKingosoftParser } from './JwKingosoftParser';
import { JwKustParser } from './JwKustParser';
import { JwNeuParser } from './JwNeuParser';
import { JwNewUrpParser } from './JwNewUrpParser';
import { JwNewUrpSuperParser } from './JwNewUrpSuperParser';
import { JwNewZfParser } from './JwNewZfParser';
import { JwNuaParser } from './JwNuaParser';
import { JwNuitParser } from './JwNuitParser';
import { JwNwpuPostParser } from './JwNwpuPostParser';
import { JwNyistParser } from './JwNyistParser';
import { JwOldQzParser } from './JwOldQzParser';
import { JwOldQzSuperParser } from './JwOldQzSuperParser';
import { JwOldZfParser } from './JwOldZfParser';
import { JwPekingParser } from './JwPekingParser';
import { JwPostgradSchoolParser } from './JwPostgradSchoolParser';
import { JwQzAppParser } from './JwQzAppParser';
import { JwQzBrParser } from './JwQzBrParser';
import { JwQzCrazyParser } from './JwQzCrazyParser';
import { JwQzFsptParser } from './JwQzFsptParser';
import { JwQzIeasParser } from './JwQzIeasParser';
import { JwQzParser } from './JwQzParser';
import { JwQzSchoolParser } from './JwQzSchoolParser';
import { JwQzUstbParser } from './JwQzUstbParser';
import { JwQzWithNodeParser, qzModernFeatures } from './JwQzWithNodeParser';
import { parseHtml, SimpleHtmlElement } from './SimpleHtml';
import { attr, selectAll } from './JwExplicitScheduleBounds';
import { JwRucParser } from './JwRucParser';
import { JwScauParser } from './JwScauParser';
import { JwSchoolGridParser } from './JwSchoolGridParser';
import { JwSchoolTableParser } from './JwSchoolTableParser';
import { JwScuParser } from './JwScuParser';
import { JwSduParser } from './JwSduParser';
import { JwSeigParser } from './JwSeigParser';
import { JwSeuParser } from './JwSeuParser';
import { JwSgAssetParser } from './JwSgAssetParser';
import { JwShccParser } from './JwShccParser';
import { JwShtu2024Parser } from './JwShtu2024Parser';
import { JwShuweiParser } from './JwShuweiParser';
import { JwSimcParser } from './JwSimcParser';
import { JwSouthSoftParser } from './JwSouthSoftParser';
import { JwStumParser } from './JwStumParser';
import { JwSudaParser } from './JwSudaParser';
import { JwSuesParser } from './JwSuesParser';
import { JwThuparser } from './JwThuparser';
import { JwUcasParser } from './JwUcasParser';
import { JwUmoocParser } from './JwUmoocParser';
import { JwUndergradBGridParser } from './JwUndergradBGridParser';
import { JwUndergradBHtmlParser } from './JwUndergradBHtmlParser';
import { JwUndergradCParser } from './JwUndergradCParser';
import { JwUndergradClockParser } from './JwUndergradClockParser';
import { JwUndergradHtmlParser } from './JwUndergradHtmlParser';
import { JwUndergradLegacyParser } from './JwUndergradLegacyParser';
import { JwUndergradSchoolParser } from './JwUndergradSchoolParser';
import { JwUrpParser } from './JwUrpParser';
import { JwUstcParser } from './JwUstcParser';
import { JwWhutParser } from './JwWhutParser';
import { JwWiseduParser } from './JwWiseduParser';
import { JwXbellsoftParser } from './JwXbellsoftParser';
import { JwXjuParser } from './JwXjuParser';
import { JwYethanParser } from './JwYethanParser';
import { JwYlParser } from './JwYlParser';
import { JwZfClassParser } from './JwZfClassParser';
import { JwZjuParser } from './JwZjuParser';
import { JwZptcParser } from './JwZptcParser';
import { JwZtvtitParser } from './JwZtvtitParser';

/** 一次 parser 尝试的快照（供诊断分类消费） */
export class ParserAttempt {
  parserName: string = '';
  type: string = '';
  courseCount: number = 0;
  confidence: number = 0;
  matchedFeatures: string[] = [];
  exception: string = '';

  constructor(parserName: string, type: string, courseCount: number,
             confidence: number, matchedFeatures: string[], exception: string) {
    this.parserName = parserName;
    this.type = type;
    this.courseCount = courseCount;
    this.confidence = confidence;
    this.matchedFeatures = matchedFeatures;
    this.exception = exception;
  }
}

export class JwParseException extends Error {
  attempts: ParserAttempt[] = [];

  constructor(message: string, attempts: ParserAttempt[] = []) {
    super(message);
    this.attempts = attempts;
  }
}

export class JwParserRegistry {
  // ── 协议优先级（数值越小越优先，对齐 Android TYPE_PRIORITY）──
  static readonly TYPE_PRIORITY: Map<string, number> = new Map<string, number>();

  // ── 协议 → parser 工厂 ──
  static readonly FACTORIES: Map<string, (html: string) => JwParser> = new Map<string, (html: string) => JwParser>();

  // ── 强智 HTML 家族（modern QZ 判定后只保留这些候选）──
  static readonly QZ_HTML_TYPES: Set<string> = new Set<string>();

  // ── 声明即唯一（这些协议不做兜底裁决）──
  static readonly DECLARED_ONLY_TYPES: Set<string> = new Set<string>();

  static init(): void {
    if (JwParserRegistry.FACTORIES.size > 0) {
      return;
    }
    const p: Map<string, number> = JwParserRegistry.TYPE_PRIORITY;
    p.set(JwProtocol.TYPE_KINGO_NEW, 8);
    p.set(JwProtocol.TYPE_JZ, 9);
    p.set(JwProtocol.TYPE_SOUTH_SOFT, 10);
    p.set(JwProtocol.TYPE_CHAOXING_LEGACY, 11);
    p.set(JwProtocol.TYPE_SHUWEI, 12);
    p.set(JwProtocol.TYPE_UMOOC, 13);
    p.set(JwProtocol.TYPE_YL, 13);
    p.set(JwProtocol.TYPE_SUDA_POST, 13);
    p.set(JwProtocol.TYPE_CUMTB, 14);
    p.set(JwProtocol.TYPE_XJU_POST, 15);
    p.set(JwProtocol.TYPE_ECUPL, 16);
    p.set(JwProtocol.TYPE_ECUPL_SCRIPT, 17);
    p.set(JwProtocol.TYPE_ECUPL_SUPER, 18);
    p.set(JwProtocol.TYPE_NEW_URP_SUPER, 16);
    p.set(JwProtocol.TYPE_THU, 16);
    p.set(JwProtocol.TYPE_NWPU_POST, 16);
    p.set(JwProtocol.TYPE_WISEDU, 20);
    p.set(JwProtocol.TYPE_CQU, 25);
    p.set(JwProtocol.TYPE_CHAOXING, 26);
    p.set(JwProtocol.TYPE_BOYA_PP, 27);
    p.set(JwProtocol.TYPE_EAMS5, 28);
    p.set(JwProtocol.TYPE_CLASSIC_EAMS, 29);
    p.set(JwProtocol.TYPE_NUIT, 30);
    p.set(JwProtocol.TYPE_KUST, 31);
    p.set(JwProtocol.TYPE_PKU, 30);
    p.set(JwProtocol.TYPE_SEU, 32);
    p.set(JwProtocol.TYPE_ZJU, 33);
    p.set(JwProtocol.TYPE_USTC, 34);
    p.set(JwProtocol.TYPE_SCU, 35);
    p.set(JwProtocol.TYPE_NEU, 36);
    p.set(JwProtocol.TYPE_BJTU, 37);
    p.set(JwProtocol.TYPE_YETHAN, 38);
    p.set(JwProtocol.TYPE_BNUZ, 40);
    p.set(JwProtocol.TYPE_CF_NEW, 45);
    p.set(JwProtocol.TYPE_CF, 50);
    p.set(JwProtocol.TYPE_HNUST, 60);
    p.set(JwProtocol.TYPE_HNIU, 65);
    p.set(JwProtocol.TYPE_ZF, 70);
    p.set(JwProtocol.TYPE_ZF_1, 75);
    p.set(JwProtocol.TYPE_URP, 80);
    p.set(JwProtocol.TYPE_URP_NEW, 85);
    p.set(JwProtocol.TYPE_ZF_NEW, 90);
    p.set(JwProtocol.TYPE_QZ, 100);
    p.set(JwProtocol.TYPE_QZ_CRAZY, 110);
    p.set(JwProtocol.TYPE_QZ_BR, 120);
    p.set(JwProtocol.TYPE_QZ_WITH_NODE, 130);
    p.set(JwProtocol.TYPE_QZ_IEAS, 140);
    p.set(JwProtocol.TYPE_QZ_APP, 141);
    p.set(JwProtocol.TYPE_UCAS, 142);
    p.set(JwProtocol.TYPE_QZ_OLD, 145);
    p.set(JwProtocol.TYPE_KINGO_ZX, 205);
    p.set(JwProtocol.TYPE_SCAU, 200);
    p.set(JwProtocol.TYPE_SG_ASSET, 210);
    p.set(JwProtocol.TYPE_BANNER, 220);
    p.set(JwProtocol.TYPE_STUDIP, 230);
    const f: Map<string, (html: string) => JwParser> = JwParserRegistry.FACTORIES;
    f.set(JwProtocol.TYPE_SHUWEI_M, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_XATU_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_SIAS_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_SNUT_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_UESTC_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_HUNNU_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_XSYU_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_NWPU, (html: string): JwParser => new JwEams5Parser(html));
    f.set(JwProtocol.TYPE_JMU, (html: string): JwParser => new JwEams5Parser(html));
    f.set(JwProtocol.TYPE_SHUWEI_NEW, (html: string): JwParser => new JwEams5Parser(html));
    f.set(JwProtocol.TYPE_AHNU, (html: string): JwParser => new JwCumtbParser(html));
    f.set(JwProtocol.TYPE_HFU, (html: string): JwParser => new JwCumtbParser(html));
    f.set(JwProtocol.TYPE_HUAT, (html: string): JwParser => new JwUndergradBHtmlParser(html, JwProtocol.TYPE_HUAT));
    f.set(JwProtocol.TYPE_SEU_2017, (html: string): JwParser => new JwUndergradBHtmlParser(html, JwProtocol.TYPE_SEU_2017));
    f.set(JwProtocol.TYPE_SHU2024, (html: string): JwParser => new JwUndergradBHtmlParser(html, JwProtocol.TYPE_SHU2024));
    f.set(JwProtocol.TYPE_TJU, (html: string): JwParser => new JwUndergradBHtmlParser(html, JwProtocol.TYPE_TJU));
    f.set(JwProtocol.TYPE_HQU, (html: string): JwParser => new JwUndergradBHtmlParser(html, JwProtocol.TYPE_HQU));
    f.set(JwProtocol.TYPE_CHANGZHOU, (html: string): JwParser => new JwUndergradBHtmlParser(html, JwProtocol.TYPE_CHANGZHOU));
    f.set(JwProtocol.TYPE_SICNU, (html: string): JwParser => new JwUndergradBGridParser(html, JwProtocol.TYPE_SICNU));
    f.set(JwProtocol.TYPE_NUIST, (html: string): JwParser => new JwUndergradBGridParser(html, JwProtocol.TYPE_NUIST));
    f.set(JwProtocol.TYPE_SIT, (html: string): JwParser => new JwUndergradBGridParser(html, JwProtocol.TYPE_SIT));
    f.set(JwProtocol.TYPE_SYSU, (html: string): JwParser => new JwUndergradBGridParser(html, JwProtocol.TYPE_SYSU));
    f.set(JwProtocol.TYPE_SUES, (html: string): JwParser => new JwSuesParser(html));
    f.set(JwProtocol.TYPE_JZ_1, (html: string): JwParser => new JwDeclaredJinZhiParser(html, JwProtocol.TYPE_JZ_1));
    f.set(JwProtocol.TYPE_JZ_X, (html: string): JwParser => new JwDeclaredJinZhiParser(html, JwProtocol.TYPE_JZ_X));
    f.set(JwProtocol.TYPE_WIST, (html: string): JwParser => new JwDeclaredJinZhiParser(html, JwProtocol.TYPE_WIST));
    f.set(JwProtocol.TYPE_XMU, (html: string): JwParser => new JwDeclaredJinZhiParser(html, JwProtocol.TYPE_XMU));
    f.set(JwProtocol.TYPE_SWJTU_POST, (html: string): JwParser => new JwDeclaredJinZhiParser(html, JwProtocol.TYPE_SWJTU_POST));
    f.set(JwProtocol.TYPE_KG_ZX, (html: string): JwParser => new JwKingoZxParser(html));
    f.set(JwProtocol.TYPE_HBUT, (html: string): JwParser => new JwSchoolTableParser(html, JwProtocol.TYPE_HBUT));
    f.set(JwProtocol.TYPE_HNJM, (html: string): JwParser => new JwSchoolTableParser(html, JwProtocol.TYPE_HNJM));
    f.set(JwProtocol.TYPE_LZ, (html: string): JwParser => new JwSchoolTableParser(html, JwProtocol.TYPE_LZ));
    f.set(JwProtocol.TYPE_NAU, (html: string): JwParser => new JwSchoolTableParser(html, JwProtocol.TYPE_NAU));
    f.set(JwProtocol.TYPE_NJU, (html: string): JwParser => new JwSchoolTableParser(html, JwProtocol.TYPE_NJU));
    f.set(JwProtocol.TYPE_CQUPT, (html: string): JwParser => new JwSchoolTableParser(html, JwProtocol.TYPE_CQUPT));
    f.set(JwProtocol.TYPE_XHTD, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_XHTD));
    f.set(JwProtocol.TYPE_XYTC, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_XYTC));
    f.set(JwProtocol.TYPE_CIDP, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_CIDP));
    f.set(JwProtocol.TYPE_SDPEI, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_SDPEI));
    f.set(JwProtocol.TYPE_SHU, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_SHU));
    f.set(JwProtocol.TYPE_JMPT, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_JMPT));
    f.set(JwProtocol.TYPE_LNGD, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_LNGD));
    f.set(JwProtocol.TYPE_VATUU, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_VATUU));
    f.set(JwProtocol.TYPE_YZZY, (html: string): JwParser => new JwUndergradCParser(html, JwProtocol.TYPE_YZZY));
    f.set(JwProtocol.TYPE_HIT, (html: string): JwParser => new JwHitParser(html));
    f.set(JwProtocol.TYPE_BUAA, (html: string): JwParser => new JwBuaaParser(html));
    f.set(JwProtocol.TYPE_GXIC, (html: string): JwParser => new JwSchoolGridParser(html, JwProtocol.TYPE_GXIC));
    f.set(JwProtocol.TYPE_GXNU, (html: string): JwParser => new JwSchoolGridParser(html, JwProtocol.TYPE_GXNU));
    f.set(JwProtocol.TYPE_JXNU, (html: string): JwParser => new JwSchoolGridParser(html, JwProtocol.TYPE_JXNU));
    f.set(JwProtocol.TYPE_NNUTC, (html: string): JwParser => new JwSchoolGridParser(html, JwProtocol.TYPE_NNUTC));
    f.set(JwProtocol.TYPE_SHSMU, (html: string): JwParser => new JwUndergradClockParser(html, JwProtocol.TYPE_SHSMU));
    f.set(JwProtocol.TYPE_YGU, (html: string): JwParser => new JwUndergradClockParser(html, JwProtocol.TYPE_YGU));
    f.set(JwProtocol.TYPE_XJTU_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_XJTU_POST));
    f.set(JwProtocol.TYPE_UESTC_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_UESTC_POST));
    f.set(JwProtocol.TYPE_BFA_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_BFA_POST));
    f.set(JwProtocol.TYPE_GDBYXY, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_GDBYXY));
    f.set(JwProtocol.TYPE_CUPL_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_CUPL_POST));
    f.set(JwProtocol.TYPE_YSU_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_YSU_POST));
    f.set(JwProtocol.TYPE_WHU_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_WHU_POST));
    f.set(JwProtocol.TYPE_HRBEU_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_HRBEU_POST));
    f.set(JwProtocol.TYPE_SHTU_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_SHTU_POST));
    f.set(JwProtocol.TYPE_USTC_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_USTC_POST));
    f.set(JwProtocol.TYPE_XAUAT_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_XAUAT_POST));
    f.set(JwProtocol.TYPE_ZJU_POST, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_ZJU_POST));
    f.set(JwProtocol.TYPE_CSV, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_CSV));
    f.set(JwProtocol.TYPE_SHUWEI_OLD, (html: string): JwParser => new JwPostgradSchoolParser(html, JwProtocol.TYPE_SHUWEI_OLD));
    f.set(JwProtocol.TYPE_JNU, (html: string): JwParser => new JwUndergradLegacyParser(html, JwProtocol.TYPE_JNU));
    f.set(JwProtocol.TYPE_SWUST, (html: string): JwParser => new JwUndergradLegacyParser(html, JwProtocol.TYPE_SWUST));
    f.set(JwProtocol.TYPE_JMUCY, (html: string): JwParser => new JwUndergradHtmlParser(html, JwProtocol.TYPE_JMUCY));
    f.set(JwProtocol.TYPE_NUAAJC, (html: string): JwParser => new JwUndergradHtmlParser(html, JwProtocol.TYPE_NUAAJC));
    f.set(JwProtocol.TYPE_QMU, (html: string): JwParser => new JwUndergradHtmlParser(html, JwProtocol.TYPE_QMU));
    f.set(JwProtocol.TYPE_JAVTC, (html: string): JwParser => new JwUndergradHtmlParser(html, JwProtocol.TYPE_JAVTC));
    f.set(JwProtocol.TYPE_HITSZ, (html: string): JwParser => new JwUndergradHtmlParser(html, JwProtocol.TYPE_HITSZ));
    f.set(JwProtocol.TYPE_KINGO_NEW, (html: string): JwParser => new JwKingoParser(html));
    f.set(JwProtocol.TYPE_KINGO_ZX, (html: string): JwParser => new JwKingoZxParser(html));
    f.set(JwProtocol.TYPE_JZ, (html: string): JwParser => new JwJzParser(html));
    f.set(JwProtocol.TYPE_SOUTH_SOFT, (html: string): JwParser => new JwSouthSoftParser(html));
    f.set(JwProtocol.TYPE_CHAOXING_LEGACY, (html: string): JwParser => new JwChaoxingLegacyParser(html));
    f.set(JwProtocol.TYPE_SHUWEI, (html: string): JwParser => new JwShuweiParser(html));
    f.set(JwProtocol.TYPE_UMOOC, (html: string): JwParser => new JwUmoocParser(html));
    f.set(JwProtocol.TYPE_YL, (html: string): JwParser => new JwYlParser(html));
    f.set(JwProtocol.TYPE_SUDA_POST, (html: string): JwParser => new JwSudaParser(html));
    f.set(JwProtocol.TYPE_CUMTB, (html: string): JwParser => new JwCumtbParser(html));
    f.set(JwProtocol.TYPE_XJU_POST, (html: string): JwParser => new JwXjuParser(html));
    f.set(JwProtocol.TYPE_ECUPL, (html: string): JwParser => new JwEcuplParser(html));
    f.set(JwProtocol.TYPE_ECUPL_SCRIPT, (html: string): JwParser => new JwEcuplScriptParser(html));
    f.set(JwProtocol.TYPE_ECUPL_SUPER, (html: string): JwParser => new JwEcuplSuperParser(html));
    f.set(JwProtocol.TYPE_NEW_URP_SUPER, (html: string): JwParser => new JwNewUrpSuperParser(html));
    f.set(JwProtocol.TYPE_THU, (html: string): JwParser => new JwThuparser(html));
    f.set(JwProtocol.TYPE_NWPU_POST, (html: string): JwParser => new JwNwpuPostParser(html));
    f.set(JwProtocol.TYPE_WISEDU, (html: string): JwParser => new JwWiseduParser(html));
    f.set(JwProtocol.TYPE_WHUT, (html: string): JwParser => new JwWhutParser(html));
    f.set(JwProtocol.TYPE_CQU, (html: string): JwParser => (html.trimStart().startsWith("<") && html.includes("print-schedule-table")) ? new JwUndergradCParser(html, JwProtocol.TYPE_CQU) : new JwCquParser(html));
    f.set(JwProtocol.TYPE_CHAOXING, (html: string): JwParser => new JwChaoxingParser(html));
    f.set(JwProtocol.TYPE_BOYA_PP, (html: string): JwParser => new JwBoyaPpParser(html));
    f.set(JwProtocol.TYPE_EAMS5, (html: string): JwParser => new JwEams5Parser(html));
    f.set(JwProtocol.TYPE_CLASSIC_EAMS, (html: string): JwParser => new JwClassicEamsParser(html));
    f.set(JwProtocol.TYPE_NUIT, (html: string): JwParser => new JwNuitParser(html));
    f.set(JwProtocol.TYPE_KUST, (html: string): JwParser => new JwKustParser(html));
    f.set(JwProtocol.TYPE_SEU, (html: string): JwParser => new JwSeuParser(html));
    f.set(JwProtocol.TYPE_ZJU, (html: string): JwParser => new JwZjuParser(html));
    f.set(JwProtocol.TYPE_USTC, (html: string): JwParser => new JwUstcParser(html));
    f.set(JwProtocol.TYPE_SCU, (html: string): JwParser => new JwScuParser(html));
    f.set(JwProtocol.TYPE_NEU, (html: string): JwParser => new JwNeuParser(html));
    f.set(JwProtocol.TYPE_BJTU, (html: string): JwParser => new JwBjtuParser(html));
    f.set(JwProtocol.TYPE_YETHAN, (html: string): JwParser => new JwYethanParser(html));
    f.set(JwProtocol.TYPE_URP_NEW, (html: string): JwParser => new JwNewUrpParser(html));
    f.set(JwProtocol.TYPE_URP_NEW_AJAX, (html: string): JwParser => new JwNewUrpParser(html));
    f.set(JwProtocol.TYPE_ZF_NEW, (html: string): JwParser => new JwNewZfParser(html));
    f.set(JwProtocol.TYPE_ZF, (html: string): JwParser => new JwOldZfParser(html, 0));
    f.set(JwProtocol.TYPE_ZF_1, (html: string): JwParser => new JwOldZfParser(html, 1));
    f.set(JwProtocol.TYPE_ZF_CLS, (html: string): JwParser => new JwZfClassParser(html));
    f.set(JwProtocol.TYPE_URP, (html: string): JwParser => new JwUrpParser(html));
    f.set(JwProtocol.TYPE_QZ, (html: string): JwParser => new JwQzParser(html));
    f.set(JwProtocol.TYPE_QZ_2017, (html: string): JwParser => new JwQzParser(html));
    f.set(JwProtocol.TYPE_QZ_2024, (html: string): JwParser => new JwQzParser(html));
    f.set(JwProtocol.TYPE_QZ_FSPT, (html: string): JwParser => new JwQzFsptParser(html));
    f.set(JwProtocol.TYPE_QZ_USTB, (html: string): JwParser => new JwQzUstbParser(html));
    f.set(JwProtocol.TYPE_QZ_CRAZY, (html: string): JwParser => new JwQzCrazyParser(html));
    f.set(JwProtocol.TYPE_QZ_BR, (html: string): JwParser => new JwQzBrParser(html));
    f.set(JwProtocol.TYPE_QZ_WITH_NODE, (html: string): JwParser => new JwQzWithNodeParser(html));
    f.set(JwProtocol.TYPE_QZ_SINGLE_NODE, (html: string): JwParser => new JwQzSchoolParser(html, JwProtocol.TYPE_QZ_SINGLE_NODE));
    f.set(JwProtocol.TYPE_QZ_NJUST, (html: string): JwParser => new JwQzSchoolParser(html, JwProtocol.TYPE_QZ_NJUST));
    f.set(JwProtocol.TYPE_QZ_WIT, (html: string): JwParser => new JwQzSchoolParser(html, JwProtocol.TYPE_QZ_WIT));
    f.set(JwProtocol.TYPE_QZ_ECUST, (html: string): JwParser => new JwQzSchoolParser(html, JwProtocol.TYPE_QZ_ECUST));
    f.set(JwProtocol.TYPE_QZ_AHUT, (html: string): JwParser => new JwQzSchoolParser(html, JwProtocol.TYPE_QZ_AHUT));
    f.set(JwProtocol.TYPE_QZ_BJFU, (html: string): JwParser => new JwQzSchoolParser(html, JwProtocol.TYPE_QZ_BJFU));
    f.set(JwProtocol.TYPE_SIMC, (html: string): JwParser => new JwSimcParser(html));
    f.set(JwProtocol.TYPE_SHTU_POST_2024, (html: string): JwParser => new JwShtu2024Parser(html));
    f.set(JwProtocol.TYPE_RUC, (html: string): JwParser => new JwRucParser(html));
    f.set(JwProtocol.TYPE_BFA, (html: string): JwParser => new JwBfaParser(html));
    f.set(JwProtocol.TYPE_HUST, (html: string): JwParser => new JwHustParser(html));
    f.set(JwProtocol.TYPE_AIC, (html: string): JwParser => new JwAicParser(html));
    f.set(JwProtocol.TYPE_HBMZU, (html: string): JwParser => new JwHbmzuParser(html));
    f.set(JwProtocol.TYPE_NUA, (html: string): JwParser => new JwNuaParser(html));
    f.set(JwProtocol.TYPE_STUM, (html: string): JwParser => new JwStumParser(html));
    f.set(JwProtocol.TYPE_AHMU, (html: string): JwParser => new JwAhmuParser(html));
    f.set(JwProtocol.TYPE_GDEI, (html: string): JwParser => new JwGdeiParser(html));
    f.set(JwProtocol.TYPE_JLU_POST, (html: string): JwParser => new JwJluPostParser(html));
    f.set(JwProtocol.TYPE_CCIBE, (html: string): JwParser => new JwCcibeParser(html));
    f.set(JwProtocol.TYPE_CPPU, (html: string): JwParser => new JwCppuParser(html));
    f.set(JwProtocol.TYPE_SHCC, (html: string): JwParser => new JwShccParser(html));
    f.set(JwProtocol.TYPE_FSTVC, (html: string): JwParser => new JwFstvcParser(html));
    f.set(JwProtocol.TYPE_GDBH, (html: string): JwParser => new JwGdbhParser(html));
    f.set(JwProtocol.TYPE_GLIET, (html: string): JwParser => new JwGlietParser(html));
    f.set(JwProtocol.TYPE_CNU, (html: string): JwParser => new JwCnuParser(html));
    f.set(JwProtocol.TYPE_XBELLSOFT, (html: string): JwParser => new JwXbellsoftParser(html));
    f.set(JwProtocol.TYPE_CDUT, (html: string): JwParser => new JwCdutParser(html));
    f.set(JwProtocol.TYPE_GZHUYJS, (html: string): JwParser => new JwGzhuyjsParser(html));
    f.set(JwProtocol.TYPE_DHU, (html: string): JwParser => new JwDhuParser(html));
    f.set(JwProtocol.TYPE_ECJTU, (html: string): JwParser => new JwEcjtuParser(html));
    f.set(JwProtocol.TYPE_ZPTC, (html: string): JwParser => new JwZptcParser(html));
    f.set(JwProtocol.TYPE_CTGU, (html: string): JwParser => new JwCtguParser(html));
    f.set(JwProtocol.TYPE_NYIST, (html: string): JwParser => new JwNyistParser(html));
    f.set(JwProtocol.TYPE_JXAU, (html: string): JwParser => new JwJxauParser(html));
    f.set(JwProtocol.TYPE_FDU, (html: string): JwParser => new JwFduParser(html));
    f.set(JwProtocol.TYPE_ZTVTIT, (html: string): JwParser => new JwZtvtitParser(html));
    f.set(JwProtocol.TYPE_SDU, (html: string): JwParser => new JwSduParser(html));
    f.set(JwProtocol.TYPE_SEIG, (html: string): JwParser => new JwSeigParser(html));
    f.set(JwProtocol.TYPE_KINGOSOFT, (html: string): JwParser => new JwKingosoftParser(html));
    f.set(JwProtocol.TYPE_CHAOXING_SHARE, (html: string): JwParser => new JwChaoxingShareParser(html));
    f.set(JwProtocol.TYPE_QZ_OLD, (html: string): JwParser => new JwOldQzParser(html));
    f.set(JwProtocol.TYPE_JLICT_QZ_OLD, (html: string): JwParser => new JwOldQzSuperParser(html, JwOldQzSuperParser.Form.JLICT));
    f.set(JwProtocol.TYPE_CCUT_QZ_OLD, (html: string): JwParser => new JwOldQzSuperParser(html, JwOldQzSuperParser.Form.CCUT));
    f.set(JwProtocol.TYPE_CCSU_QZ_OLD, (html: string): JwParser => new JwOldQzSuperParser(html, JwOldQzSuperParser.Form.CCSU));
    f.set(JwProtocol.TYPE_QZ_APP, (html: string): JwParser => new JwQzAppParser(html));
    f.set(JwProtocol.TYPE_QZ_IEAS, (html: string): JwParser => new JwQzIeasParser(html));
    f.set(JwProtocol.TYPE_UCAS, (html: string): JwParser => new JwUcasParser(html));
    f.set(JwProtocol.TYPE_CF_NEW, (html: string): JwParser => new JwCfNewParser(html));
    f.set(JwProtocol.TYPE_CF, (html: string): JwParser => new JwChengFangParser(html));
    f.set(JwProtocol.TYPE_PKU, (html: string): JwParser => new JwPekingParser(html));
    f.set(JwProtocol.TYPE_BNUZ, (html: string): JwParser => new JwBnuzParser(html));
    f.set(JwProtocol.TYPE_HNUST, (html: string): JwParser => new JwHnustParser(html));
    f.set(JwProtocol.TYPE_HNIU, (html: string): JwParser => new JwHniuparser(html));
    f.set(JwProtocol.TYPE_SUSTECH, (html: string): JwParser => new JwUndergradSchoolParser(html, JwProtocol.TYPE_SUSTECH));
    f.set(JwProtocol.TYPE_UIC, (html: string): JwParser => new JwUndergradSchoolParser(html, JwProtocol.TYPE_UIC));
    f.set(JwProtocol.TYPE_CITYU, (html: string): JwParser => new JwUndergradSchoolParser(html, JwProtocol.TYPE_CITYU));
    f.set(JwProtocol.TYPE_STU, (html: string): JwParser => new JwUndergradSchoolParser(html, JwProtocol.TYPE_STU));
    f.set(JwProtocol.TYPE_NFU, (html: string): JwParser => new JwUndergradSchoolParser(html, JwProtocol.TYPE_NFU));
    f.set(JwProtocol.TYPE_SCAU, (html: string): JwParser => new JwScauParser(html));
    f.set(JwProtocol.TYPE_SG_ASSET, (html: string): JwParser => new JwSgAssetParser(html));
    f.set(JwProtocol.TYPE_JW_HOME, (html: string): JwParser => new JwHomeParser(html));
    f.set(JwProtocol.TYPE_BANNER, (html: string): JwParser => new JwBannerParser(html));
    f.set(JwProtocol.TYPE_STUDIP, (html: string): JwParser => new JwStudIpParser(html));
    const q: Set<string> = JwParserRegistry.QZ_HTML_TYPES;
    q.add(JwProtocol.TYPE_QZ_2017);
    q.add(JwProtocol.TYPE_QZ_2024);
    q.add(JwProtocol.TYPE_QZ_FSPT);
    q.add(JwProtocol.TYPE_QZ_USTB);
    q.add(JwProtocol.TYPE_QZ);
    q.add(JwProtocol.TYPE_QZ_CRAZY);
    q.add(JwProtocol.TYPE_QZ_BR);
    q.add(JwProtocol.TYPE_QZ_WITH_NODE);
    q.add(JwProtocol.TYPE_QZ_SINGLE_NODE);
    q.add(JwProtocol.TYPE_QZ_NJUST);
    q.add(JwProtocol.TYPE_QZ_WIT);
    q.add(JwProtocol.TYPE_QZ_ECUST);
    q.add(JwProtocol.TYPE_QZ_AHUT);
    q.add(JwProtocol.TYPE_QZ_BJFU);
    const d: Set<string> = JwParserRegistry.DECLARED_ONLY_TYPES;
    d.add(JwProtocol.TYPE_THU);
    d.add(JwProtocol.TYPE_SHUWEI_M);
    d.add(JwProtocol.TYPE_XATU_SHUWEI);
    d.add(JwProtocol.TYPE_SIAS_SHUWEI);
    d.add(JwProtocol.TYPE_SNUT_SHUWEI);
    d.add(JwProtocol.TYPE_UESTC_SHUWEI);
    d.add(JwProtocol.TYPE_HUNNU_SHUWEI);
    d.add(JwProtocol.TYPE_XSYU_SHUWEI);
    d.add(JwProtocol.TYPE_NWPU);
    d.add(JwProtocol.TYPE_JMU);
    d.add(JwProtocol.TYPE_SHUWEI_NEW);
    d.add(JwProtocol.TYPE_AHNU);
    d.add(JwProtocol.TYPE_HFU);
    d.add(JwProtocol.TYPE_BNUZ);
    d.add(JwProtocol.TYPE_HUAT);
    d.add(JwProtocol.TYPE_SEU_2017);
    d.add(JwProtocol.TYPE_SHU2024);
    d.add(JwProtocol.TYPE_TJU);
    d.add(JwProtocol.TYPE_HQU);
    d.add(JwProtocol.TYPE_CHANGZHOU);
    d.add(JwProtocol.TYPE_SICNU);
    d.add(JwProtocol.TYPE_NUIST);
    d.add(JwProtocol.TYPE_SIT);
    d.add(JwProtocol.TYPE_SYSU);
    d.add(JwProtocol.TYPE_SUES);
    d.add(JwProtocol.TYPE_PKU);
    d.add(JwProtocol.TYPE_JZ_1);
    d.add(JwProtocol.TYPE_JZ_X);
    d.add(JwProtocol.TYPE_WIST);
    d.add(JwProtocol.TYPE_XMU);
    d.add(JwProtocol.TYPE_SWJTU_POST);
    d.add(JwProtocol.TYPE_KG_ZX);
    d.add(JwProtocol.TYPE_HBUT);
    d.add(JwProtocol.TYPE_HNJM);
    d.add(JwProtocol.TYPE_LZ);
    d.add(JwProtocol.TYPE_NAU);
    d.add(JwProtocol.TYPE_NJU);
    d.add(JwProtocol.TYPE_CQUPT);
    d.add(JwProtocol.TYPE_XHTD);
    d.add(JwProtocol.TYPE_XYTC);
    d.add(JwProtocol.TYPE_CIDP);
    d.add(JwProtocol.TYPE_SDPEI);
    d.add(JwProtocol.TYPE_SHU);
    d.add(JwProtocol.TYPE_JMPT);
    d.add(JwProtocol.TYPE_LNGD);
    d.add(JwProtocol.TYPE_VATUU);
    d.add(JwProtocol.TYPE_YZZY);
    d.add(JwProtocol.TYPE_CQU);
    d.add(JwProtocol.TYPE_HIT);
    d.add(JwProtocol.TYPE_BUAA);
    d.add(JwProtocol.TYPE_GXIC);
    d.add(JwProtocol.TYPE_GXNU);
    d.add(JwProtocol.TYPE_JXNU);
    d.add(JwProtocol.TYPE_NNUTC);
    d.add(JwProtocol.TYPE_SHSMU);
    d.add(JwProtocol.TYPE_YGU);
    d.add(JwProtocol.TYPE_XJTU_POST);
    d.add(JwProtocol.TYPE_UESTC_POST);
    d.add(JwProtocol.TYPE_BFA_POST);
    d.add(JwProtocol.TYPE_GDBYXY);
    d.add(JwProtocol.TYPE_CUPL_POST);
    d.add(JwProtocol.TYPE_YSU_POST);
    d.add(JwProtocol.TYPE_WHU_POST);
    d.add(JwProtocol.TYPE_HRBEU_POST);
    d.add(JwProtocol.TYPE_SHTU_POST);
    d.add(JwProtocol.TYPE_USTC_POST);
    d.add(JwProtocol.TYPE_XAUAT_POST);
    d.add(JwProtocol.TYPE_ZJU_POST);
    d.add(JwProtocol.TYPE_CSV);
    d.add(JwProtocol.TYPE_SHUWEI_OLD);
    d.add(JwProtocol.TYPE_JNU);
    d.add(JwProtocol.TYPE_SWUST);
    d.add(JwProtocol.TYPE_QZ_2017);
    d.add(JwProtocol.TYPE_QZ_2024);
    d.add(JwProtocol.TYPE_QZ_FSPT);
    d.add(JwProtocol.TYPE_QZ_USTB);
    d.add(JwProtocol.TYPE_ZF_CLS);
    d.add(JwProtocol.TYPE_JMUCY);
    d.add(JwProtocol.TYPE_NUAAJC);
    d.add(JwProtocol.TYPE_QMU);
    d.add(JwProtocol.TYPE_JAVTC);
    d.add(JwProtocol.TYPE_HITSZ);
    d.add(JwProtocol.TYPE_HNIU);
    d.add(JwProtocol.TYPE_SUSTECH);
    d.add(JwProtocol.TYPE_UIC);
    d.add(JwProtocol.TYPE_CITYU);
    d.add(JwProtocol.TYPE_STU);
    d.add(JwProtocol.TYPE_NFU);
    d.add(JwProtocol.TYPE_NYIST);
    d.add(JwProtocol.TYPE_JXAU);
    d.add(JwProtocol.TYPE_FSTVC);
    d.add(JwProtocol.TYPE_GDBH);
    d.add(JwProtocol.TYPE_GLIET);
    d.add(JwProtocol.TYPE_CNU);
    d.add(JwProtocol.TYPE_XBELLSOFT);
    d.add(JwProtocol.TYPE_CDUT);
    d.add(JwProtocol.TYPE_GZHUYJS);
    d.add(JwProtocol.TYPE_DHU);
    d.add(JwProtocol.TYPE_ECJTU);
    d.add(JwProtocol.TYPE_ZPTC);
    d.add(JwProtocol.TYPE_CTGU);
    d.add(JwProtocol.TYPE_CCIBE);
    d.add(JwProtocol.TYPE_CPPU);
    d.add(JwProtocol.TYPE_SHCC);
    d.add(JwProtocol.TYPE_AHMU);
    d.add(JwProtocol.TYPE_GDEI);
    d.add(JwProtocol.TYPE_JLU_POST);
    d.add(JwProtocol.TYPE_HBMZU);
    d.add(JwProtocol.TYPE_NUA);
    d.add(JwProtocol.TYPE_STUM);
    d.add(JwProtocol.TYPE_HUST);
    d.add(JwProtocol.TYPE_AIC);
    d.add(JwProtocol.TYPE_BFA);
    d.add(JwProtocol.TYPE_FDU);
    d.add(JwProtocol.TYPE_ZTVTIT);
    d.add(JwProtocol.TYPE_UCAS);
    d.add(JwProtocol.TYPE_RUC);
    d.add(JwProtocol.TYPE_SDU);
    d.add(JwProtocol.TYPE_SEIG);
    d.add(JwProtocol.TYPE_SHTU_POST_2024);
    d.add(JwProtocol.TYPE_KINGOSOFT);
    d.add(JwProtocol.TYPE_JLICT_QZ_OLD);
    d.add(JwProtocol.TYPE_CCUT_QZ_OLD);
    d.add(JwProtocol.TYPE_CCSU_QZ_OLD);
    d.add(JwProtocol.TYPE_URP_NEW_AJAX);
    d.add(JwProtocol.TYPE_SIMC);
    d.add(JwProtocol.TYPE_CHAOXING_SHARE);
    d.add(JwProtocol.TYPE_QZ_SINGLE_NODE);
    d.add(JwProtocol.TYPE_QZ_NJUST);
    d.add(JwProtocol.TYPE_QZ_WIT);
    d.add(JwProtocol.TYPE_QZ_ECUST);
    d.add(JwProtocol.TYPE_QZ_AHUT);
    d.add(JwProtocol.TYPE_QZ_BJFU);
  }

  /** 候选：(协议 type, parser 实例) */
  static allCandidates(html: string): Array<[string, JwParser]> {
    JwParserRegistry.init();
    const out: Array<[string, JwParser]> = [];
    JwParserRegistry.TYPE_PRIORITY.forEach((_v: number, type: string) => {
      const factory = JwParserRegistry.FACTORIES.get(type);
      if (factory !== undefined) {
        out.push([type, factory(html)]);
      }
    });
    return out;
  }

  /** 协议 → parser 实例；未注册则抛错 */
  static parserFor(type: string, html: string): JwParser {
    JwParserRegistry.init();
    const factory = JwParserRegistry.FACTORIES.get(type);
    if (factory === undefined) {
      throw new Error(`协议 ${type} 暂不支持`);
    }
    return factory(html);
  }

  /** 只查注册表，不构造 parser、不解析页面 */
  static supports(type: string | null): boolean {
    if (type === null || type.trim().length === 0) {
      return false;
    }
    JwParserRegistry.init();
    return JwParserRegistry.FACTORIES.has(type.trim());
  }

  /**
   * 统一入口：声明 type 时优先用它，否则跑全部候选按 confidence/课程数裁决。
   * 返回 [最佳课程列表, 尝试快照]。
   */
  static selectBest(html: string, declaredType: string | null = null): [JwCourse[], ParserAttempt[]] {
    JwParserRegistry.init();
    const candidates: Array<[string, JwParser]> = JwParserRegistry.allCandidates(html);
    if (declaredType !== null && declaredType.trim().length > 0) {
      const d: string = declaredType.trim();
      if (!candidates.some((c: [string, JwParser]): boolean => c[0] === d)) {
        const factory = JwParserRegistry.FACTORIES.get(d);
        if (factory !== undefined) {
          candidates.push([d, factory(html)]);
        }
      }
    }

    const rows: RegistryRow[] = [];
    for (const c of candidates) {
      const type: string = c[0];
      const parser: JwParser = c[1];
      let confidence: number = 0;
      try {
        confidence = parser.confidence();
      } catch (e) {
        confidence = 0;
      }
      let result: JwCourse[] = [];
      let exception: string = '';
      try {
        result = parser.generateCourseList();
      } catch (e) {
        // ArkTS 的 Object 上没有 .message, 先收窄成 Error 再取;
        // 非 Error 的抛出物退回 String(err)。
        // 对齐 Android selectBest: 首个 attempt 异常优先; 否则缺 #kbtable 标记; 否则 "Error: msg"(截 60)。
        // Harmony 的 QZ 解析器以 Error 文案携带 NO_TABLE_CONTAINER_MARKER (非 JwParseException), 两路都识别。
        const err: Error = e as Error;
        const msg: string = err.message ?? String(err);
        const first: ParserAttempt | undefined = (err instanceof JwParseException && err.attempts.length > 0)
          ? err.attempts[0] : undefined;
        if (first !== undefined && first.exception.length > 0) {
          exception = first.exception;
        } else if (msg.includes('#kbtable') || msg.includes('NO_TABLE_CONTAINER_MARKER')) {
          exception = 'NO_TABLE_CONTAINER_MARKER';
        } else {
          exception = 'Error: ' + msg.slice(0, 60);
        }
      }
      let features: string[] = [];
      try {
        features = parser.matchedFeatures();
      } catch (e) {
        features = [];
      }
      rows.push({
        type: type,
        result: result,
        attempt: new ParserAttempt(parser.nameForDiag(), type, result.length,
          confidence, features, exception)
      });
    }

    const attempts: ParserAttempt[] = rows.map((r: RegistryRow): ParserAttempt => r.attempt);

    // 声明即唯一：这些协议语义与通用页面不同，空结果不能回退到通用行/周约定
    const d: string = declaredType !== null ? declaredType.trim() : '';
    if (JwParserRegistry.DECLARED_ONLY_TYPES.has(d) || d === JwProtocol.TYPE_UMOOC ||
      (d === JwProtocol.TYPE_CF_NEW && html.includes('"requestedWeeks"'))) {
      const hit: RegistryRow | undefined = rows.find((r: RegistryRow): boolean => r.type === d);
      return [hit !== undefined ? hit.result : [], attempts];
    }

    // 现代强智表格自带标题字段；字段不全时别的族的位置化兜底不得凭空造课表
    const modernQz: boolean = JwParserRegistry.isModernQzHtml(html);
    const eligible: RegistryRow[] = modernQz
      ? rows.filter((r: RegistryRow): boolean => JwParserRegistry.QZ_HTML_TYPES.has(r.type))
      : rows;
    const declaredHit: RegistryRow | undefined = eligible.find((r: RegistryRow): boolean => r.type === d);
    const declaredResult: JwCourse[] = declaredHit !== undefined ? declaredHit.result : [];
    const best: JwCourse[] = declaredResult.length > 0 ? declaredResult : JwParserRegistry.adjudicate(eligible);
    return [best, attempts];
  }

  /**
   * 兜底裁决：
   *   1. 先取 confidence >= 80 的候选，按 confidence 再按协议优先级取最优；
   *   2. 否则按课程数最多 → confidence 最高 → 协议优先级取最优；
   *   3. 全空则返回空列表。
   */
  static adjudicate(rows: RegistryRow[]): JwCourse[] {
    let best: RegistryRow | null = null;
    for (const r of rows) {
      if (r.result.length === 0 || r.attempt.confidence < 80) {
        continue;
      }
      if (best === null || JwParserRegistry.compareByConfidence(best, r) < 0) {
        best = r;
      }
    }
    if (best !== null) {
      return best.result;
    }
    let fallback: RegistryRow | null = null;
    for (const r of rows) {
      if (r.result.length === 0) {
        continue;
      }
      if (fallback === null || JwParserRegistry.compareByCount(fallback, r) < 0) {
        fallback = r;
      }
    }
    return fallback !== null ? fallback.result : [];
  }

  /**
   * 对齐 Android maxWithOrNull(compareBy{confidence}.thenBy{priority})：
   * 返回值 < 0 表示 b 严格优于 a；同分时 Android 取协议优先级数值更大者。
   */
  private static compareByConfidence(a: RegistryRow, b: RegistryRow): number {
    if (a.attempt.confidence !== b.attempt.confidence) {
      return a.attempt.confidence - b.attempt.confidence;
    }
    return JwParserRegistry.priorityOf(a) - JwParserRegistry.priorityOf(b);
  }

  /**
   * 对齐 Android maxWithOrNull(compareBy{size}.thenByDescending{confidence}.thenBy{priority})：
   * 课程数优先；同数时置信度取较小者（thenByDescending 的反向语义）；再同分时取优先级数值更大者。
   */
  private static compareByCount(a: RegistryRow, b: RegistryRow): number {
    if (a.result.length !== b.result.length) {
      return a.result.length - b.result.length;
    }
    if (a.attempt.confidence !== b.attempt.confidence) {
      return b.attempt.confidence - a.attempt.confidence;
    }
    return JwParserRegistry.priorityOf(a) - JwParserRegistry.priorityOf(b);
  }

  private static priorityOf(r: RegistryRow): number {
    return JwParserRegistry.TYPE_PRIORITY.get(r.type) ?? 999;
  }

  /**
   * 现代强智 HTML 判定：
   *   - qz-2024-tooltip: td[name=kbDataTd] 下的 qz 提示条；
   *   - qz-2017-element-table: .el-table__header 里有七个星期且 .cell[style] 居中。
   */
  static isModernQzHtml(html: string): boolean {
    const doc: SimpleHtmlElement = parseHtml(html);
    if (qzModernFeatures(doc).length > 0) {
      return true;
    }
    const titles: Set<string> = new Set<string>(
      ['老师', '教师', '教室', '上课地点', '周次', '节次', '周次(节次)', '选课人数']);
    const selectors: string[] = [
      'table#kbtable .kbcontent [title]',
      'table#kbtable .kbcontent1 [title]',
      'table#timetable .kbcontent [title]',
      'table#timetable .kbcontent1 [title]',
    ];
    for (const selector of selectors) {
      for (const el of selectAll(doc, selector)) {
        if (titles.has(attr(el, 'title'))) {
          return true;
        }
      }
    }
    return false;
  }

  /**
   * 诊断用 parser 名。ArkTS 无反射，由 parser 自己给出。
   */
  static nameForDiag(parser: JwParser): string {
    const n: string = parser.nameForDiag();
    return n.length > 0 ? n : 'JwParser';
  }
}

/** 内部行结构 */
class RegistryRow {
  type: string = '';
  result: JwCourse[] = [];
  attempt: ParserAttempt = new ParserAttempt('', '', 0, 0, [], '');
}
