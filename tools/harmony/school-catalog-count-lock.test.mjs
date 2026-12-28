// 学校目录数量锁与一致性 — 对齐安卓 Schools179CrossValidationTest / SchoolsJsonConsistencyTest
// 的意图（本端此前完全没有这类锁, 这里补上）。
//
// 背景：安卓 PR #579/#580 新增 McGill、Saint Mary's University (Banner) 与
// Leibniz Universität Hannover、University of Oldenburg (Stud.IP) 四所候选学校。
// 本端 schools.json 此前只有 2890 条、缺这四所；用一次性脚本（未提交）与安卓
// app/src/main/assets/schools.json 逐校逐字段比对后补齐，现与安卓总数一致。
// 南宁师范大学的统一登录地址两端比对结果完全一致，未发现差异，未作改动。
// 城市资料：安卓自己对这四所新学校也没有城市证据（docs/catalog/README.md 原文：
// "新增条目只有当前公开页面具备教务入口证据...未进行账户登录或真实课表导入，
// 新增条目均不标为已支持"，city 坐标同样留白不编造），因此本端也不补。搜索索引
// 是运行时从 schools.json 的 aliases 字段现算的 (SchoolSearchIndex.ets)，不是
// 独立静态文件，schools.json 补完后天然同步，无需额外改动。
//
// 运行：node --test tools/harmony/school-catalog-count-lock.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const root = new URL('../../', import.meta.url).pathname;
const schoolsPath = path.resolve(root, 'entry/src/main/resources/rawfile/schools.json');
const schools = JSON.parse(fs.readFileSync(schoolsPath, 'utf8'));

// 数量锁：有意保留的精确基准，新增/删除学校时必须显式改这个数字，不能悄悄漂移。
const EXPECTED_TOTAL = 2894;

test(`学校目录总数精确等于 ${EXPECTED_TOTAL}（数量锁）`, () => {
  assert.equal(schools.length, EXPECTED_TOTAL,
    '学校总数变了：新增/删除学校时必须显式复核这个数量锁，而不是让测试默默适配新数字');
});

test('catalogId 全局唯一', () => {
  const ids = schools.map((s) => s.catalogId);
  assert.equal(new Set(ids).size, ids.length, '存在重复的 catalogId');
});

for (const [catalogId, type, status] of [
  ['L_Leibniz Universität Hannover', 'studip', 'unverified'],
  ['M_McGill University', 'banner', 'unverified'],
  ["S_Saint Mary's University (Halifax, Canada)", 'banner', 'unverified'],
  ['U_University of Oldenburg', 'studip', 'unverified'],
]) {
  test(`候选学校 ${catalogId} 字段与安卓一致`, () => {
    const entry = schools.find((s) => s.catalogId === catalogId);
    assert.ok(entry, `缺少 ${catalogId}`);
    assert.equal(entry.type, type);
    assert.equal(entry.status, status, '新增候选学校在未实测登录导入前不能标为 supported');
    assert.equal(entry.enableFetch, false, '新增独立候选默认关闭自动抓取');
  });
}

test('南宁师范大学统一登录地址两端一致（核实结论：无差异，未改动）', () => {
  const entry = schools.find((s) => s.catalogId === 'N_南宁师范大学');
  assert.ok(entry);
  assert.equal(entry.url, 'https://sso.nnnu.edu.cn/login?service=http://jw.nnnu.edu.cn/sso.jsp');
});
