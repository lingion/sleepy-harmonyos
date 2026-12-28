/**
 * JwErrorText — 教务采集与解析失败原因的多语言显示。
 *
 * 注入脚本和解析器里的失败原因是简体中文原文, 诊断与分类也依赖原文, 所以不改原文,
 * 只在显示前按关键词归成少量几类。简体中文下仍显示原来的详细文字。
 * 全部同步且不抛错。
 */

import { localizedText } from '../utils/LocalizedText';

interface ReasonRule {
  pattern: RegExp;
  key: string;
  /** 与简体资源逐字相同: 取到的文字等于它, 说明当前是简体或取不到资源 */
  simplified: string;
}

const HAN: RegExp = new RegExp('[\\u4e00-\\u9fff]');
const HTTP_CODE: RegExp = new RegExp('HTTP[ _]?([0-9]{3})');
const UNSUPPORTED: RegExp = new RegExp('^协议 (.+) 暂不支持$');
const PARSER_PREFIX: string = 'parser 解析异常: Error: ';

/** 从上到下取第一条命中的 */
const RULES: ReasonRule[] = [
  { pattern: new RegExp('登录态|会话已过期|登录已过期|登录状态|登录会话|重新登录'), key: 'jw_reason_login',
    simplified: '登录已失效，请重新登录后再试' },
  { pattern: new RegExp('超时'), key: 'jw_reason_timeout', simplified: '读取超时，请稍后重试' },
  { pattern: new RegExp('WakeUP|至少包含 5 个部分'), key: 'jw_reason_share_code',
    simplified: '无法读取 WakeUP 分享内容，请重新获取分享码' },
  { pattern: new RegExp('采集期间|已变化|已改变'), key: 'jw_reason_changed',
    simplified: '采集期间页面或学期已改变，请重新导入' },
  { pattern: new RegExp('采集已结束|session 已结束|重新加载页面|无法打开导入交互窗口|未完成的导入选择'), key: 'jw_reason_stopped',
    simplified: '本次采集已结束，请重新加载页面后再导入' },
  { pattern: new RegExp('数据过多|上限|响应过大'), key: 'jw_reason_too_large', simplified: '课表数据过多，无法完整导入' },
  { pattern: new RegExp('第一周'), key: 'jw_reason_first_week',
    simplified: '请核对第一周的日期，它必须覆盖全部已采集课程' },
  { pattern: new RegExp('多个课表|多个不同|仅打开|嵌套过深|控件过多|只保留|冲突的'), key: 'jw_reason_single_page',
    simplified: '请只打开一个需要导入的课表页面' },
  { pattern: new RegExp('课表为空|没有课程|列表为空'), key: 'jw_reason_empty',
    simplified: '所选学期没有课程，请确认学期后重试' },
  { pattern: new RegExp('选择学期|学期不在|选择.*学期|学期选择|(多个|冲突|唯一确定|未确定|未取.*|未找到.*|无法识别.*|识别|可用|没有.*)学期|学期.*(不一致|无法识别|不同)'),
    key: 'jw_reason_semester', simplified: '请在课表页明确选择一个学期后再导入' },
  { pattern: new RegExp('格式|无效|无法识别|无法确认|尚未提供|缺 |异常|不完整|未完整|缺少|未返回|没有返回|返回|响应|不是|没有|未包含|不一致|重复|未取|未找到|必须|同源|离开|失败|未结束|多个|没有有效'),
    key: 'jw_reason_bad_data', simplified: '教务返回的课表数据不完整或格式异常，请刷新页面后重试' },
];

/** 引导用户登录或打开页面的说法, 比数据类优先, 比学期类靠后 */
const OPEN_PAGE: ReasonRule = {
  pattern: new RegExp('请先|请登录|请打开|导航到|打开课表|打开学习进度|停留|点击查询|重新打开个人课表|未能从课表页|确认已|页面缺少|等待.*加载|门户|无可读|未检测到课表'),
  key: 'jw_reason_open_page', simplified: '请先登录教务并打开课表页，等课表显示后再导入'
};

/** 当前语言显示的文字; 简体或取不到资源时返回原文 */
function show(raw: string, key: string, simplified: string, arg: string): string {
  const text: string = localizedText(key, simplified, arg);
  return text === simplified ? raw : text;
}

/**
 * 把采集或解析失败的原文换成可以显示的文字。
 * 没有汉字的原文原样返回; 认不出的说明(例如学校服务器返回的话)附在通用提示后面。
 */
export function jwErrorText(raw: string): string {
  if (raw.startsWith(PARSER_PREFIX)) {
    const detail: string = raw.substring(PARSER_PREFIX.length);
    if (HAN.test(detail)) {
      const text: string = jwErrorText(detail);
      return text === detail ? raw : text;
    }
    return show(raw, 'jw_reason_other', `课表读取失败：${detail}`, detail);
  }
  if (!HAN.test(raw)) {
    return raw;
  }
  const unsupported: RegExpMatchArray | null = raw.match(UNSUPPORTED);
  if (unsupported !== null) {
    return show(raw, 'jw_reason_unsupported', `暂不支持这种教务系统（${unsupported[1]}）`, unsupported[1]);
  }
  const code: RegExpMatchArray | null = raw.match(HTTP_CODE);
  for (const rule of RULES) {
    // 登录失效之外, 带状态码的一律显示状态码
    if (code !== null && rule.key !== 'jw_reason_login') {
      return show(raw, 'jw_reason_http', `服务器拒绝了请求（HTTP ${code[1]}）`, code[1]);
    }
    if (rule.key === 'jw_reason_bad_data' && OPEN_PAGE.pattern.test(raw)) {
      return show(raw, OPEN_PAGE.key, OPEN_PAGE.simplified, '');
    }
    if (rule.pattern.test(raw)) {
      return show(raw, rule.key, rule.simplified, '');
    }
  }
  return show(raw, 'jw_reason_other', `课表读取失败：${raw}`, raw);
}

/** 拾光交互窗口的校验提示: 只换应用内置的几句, 适配脚本自己写的说明原样显示 */
export function sgInputErrorText(raw: string): string {
  if (raw === '输入内容无效' || raw === '输入校验未通过') {
    return show(raw, 'jw_reason_input_invalid', '输入内容无效，请检查后重试', '');
  }
  if (raw === '请选择有效选项' || raw === '请确认或取消') {
    return show(raw, 'jw_reason_input_choose', '请选择有效选项', '');
  }
  if (raw === '输入校验函数不存在' || raw === '输入校验失败，请重试') {
    return show(raw, 'jw_reason_input_check', '暂时无法校验输入，请重试', '');
  }
  return raw;
}
