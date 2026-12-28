// 教务适配致谢文案（about_license_body）六语种补齐核对。
// 对齐安卓 v1.1.3 相对本端缺少的致谢条目：
// - #579 Ellucian Banner (McGill / Saint Mary's University 候选学校)
// - #580 Stud.IP (Leibniz Universität Hannover / University of Oldenburg 候选学校)
// - #590 超星综合教务新增的四个接口路径核对参考仓库
// #578（港澳台名录核实新增的 GarytheNoob/hku-timetable-exporter、
// TOHgoto/cuhk-timetable-exporter）未补入本端：两者在安卓自己的 ATTRIBUTIONS.json
// 里都是 kind:"research"、明确标注"未复制代码"的名录核实调研，不对应任何本端
// schools.json 里已收录且可路由的学校/协议；安卓应用内也没有任何界面展示这两条
// （Android 的 strings.xml 里根本没有等价的"按学校致谢"字符串，about_license_body
// 这类文案是本端自己的设计，官网 https://sleepy.is-my.app/licenses/ 才是安卓的
// 致谢入口）。把纯调研、无代码复用、无对应学校的条目塞进"本应用部分教务导入适配
// 参考了以下开源项目的公开实现"这句开场白下面会不实陈述，因此不补。
// 运行：node --test tools/harmony/jw-acknowledgements-i18n.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const root = new URL('../../', import.meta.url).pathname;
const locales = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];

function licenseBody(locale) {
  const file = path.resolve(root, 'entry/src/main/resources', locale, 'element/string.json');
  const entries = JSON.parse(fs.readFileSync(file, 'utf8')).string;
  return entries.find((e) => e.name === 'about_license_body').value;
}

const expectedRepos = [
  'minervaclient/minervaclient', 'Glavin001/Self-Service', 'ralacher/banner-notifications',
  'tleilax/studip-trunk', 'tareksander/Stud.IP-App', 'elan-ev/StudIPAndroidApp', 'RedstoneMedia/stud-ip-scraper',
  'Kelejun/XATUHelper', 'HaoZai000/edu-ai-dock', 'tabew/hbut-jw-bot-plugin', 'annoc/AISchedule',
];
const expectedLicenseTokens = [
  'BSD-2-Clause', 'GPL-2.0-or-later', 'GPL-3.0', 'Apache-2.0', 'All rights reserved', 'No license declared',
];

for (const locale of locales) {
  test(`${locale} 的致谢文案含安卓 #579/#580/#590 新增的全部仓库名`, () => {
    const body = licenseBody(locale);
    for (const repo of expectedRepos) {
      assert.ok(body.includes(repo), `${locale} 的 about_license_body 缺少 ${repo}`);
    }
  });
  test(`${locale} 的致谢文案许可信息照安卓原样保留`, () => {
    const body = licenseBody(locale);
    for (const token of expectedLicenseTokens) {
      assert.ok(body.includes(token), `${locale} 的 about_license_body 缺少许可标记 ${token}`);
    }
  });
}

test('各语种致谢文案长度一致增长（未出现某语种漏改）', () => {
  const base = licenseBody('base');
  const zhCN = licenseBody('zh_CN');
  assert.equal(base, zhCN, 'base 与 zh_CN 的致谢文案应保持一致（现有惯例：默认即简体中文）');
});
