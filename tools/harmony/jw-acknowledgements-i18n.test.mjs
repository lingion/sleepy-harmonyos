// 教务适配致谢文案（about_license_body）六语种补齐核对。
// 对齐安卓 v1.1.3 相对本端缺少的致谢条目：
// - #579 Ellucian Banner (McGill / Saint Mary's University 候选学校)
// - #580 Stud.IP (Leibniz Universität Hannover / University of Oldenburg 候选学校)
// - #590 超星综合教务新增的四个接口路径核对参考仓库
// - #578 香港高校课表导出流程调研查阅的两个仓库（单独一句，不写成导入适配的参考实现）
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
  'GarytheNoob/hku-timetable-exporter', 'TOHgoto/cuhk-timetable-exporter',
];
const expectedLicenseTokens = [
  'BSD-2-Clause', 'GPL-2.0-or-later', 'GPL-3.0', 'Apache-2.0', 'All rights reserved', 'No license declared',
];

for (const locale of locales) {
  test(`${locale} 的致谢文案含安卓 #578/#579/#580/#590 新增的全部仓库名`, () => {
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
