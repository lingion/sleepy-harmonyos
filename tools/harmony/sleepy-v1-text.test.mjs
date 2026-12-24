// sleepy-v1 格式说明、AI 提示词与解析器。
// 检查复制动作真正写进剪贴板的文字，并用真实解析器导入其中的示例。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');
const RES = path.join(ROOT, 'entry/src/main/resources');

// base 是简体回退；每种语言取一段只在该语言里出现的文字
const LOCALES = {
  base: '把我发给你的课表',
  zh_CN: '把我发给你的课表',
  zh_TW: '#未列入：軍事理論',
  en_US: '#Not included: Military Theory',
  es_ES: '#No incluido: Teoría militar',
  ja_JP: '#未収録：軍事理論',
};

const items = (locale, type) => JSON.parse(
  fs.readFileSync(path.join(RES, locale, `element/${type}.json`), 'utf8'))[type];
const string = (locale, name) => items(locale, 'string').find((x) => x.name === name)?.value;
const array = (locale, name) => items(locale, 'strarray').find((x) => x.name === name).value.map((x) => x.value);

const transpile = (source) => ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
}).outputText;

function loadParser(locale) {
  const ctx = { resourceManager: { getStringByNameSync: (key, ...args) => {
    const value = string(locale, key);
    assert.ok(value !== undefined, `${locale} 缺少 ${key}`);
    return value.replace(/%(\d)\$[ds]/g, (_m, i) => String(args[i - 1]));
  } } };
  const stubs = { '@kit.AbilityKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => ctx }, './AppPrefs': { prefsContextOrNull: () => ctx } };
  const cache = new Map();
  const load = (file) => {
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    const requireLocal = (id) => {
      if (stubs[id]) return stubs[id];
      assert.ok(id.startsWith('.'), `缺少替身: ${id}`);
      return load(`${path.resolve(path.dirname(file), id)}.ets`);
    };
    vm.runInThisContext(`(function(require,module,exports){${transpile(fs.readFileSync(file, 'utf8'))}\n})`,
      { filename: file })(requireLocal, module, module.exports);
    return module.exports;
  };
  return load(path.join(ETS, 'parser/ScheduleParser.ets')).parseSchedule;
}

/** 执行 ImportSheet 里的 copyAiPrompt，返回写进剪贴板的文字 */
async function copiedPrompt(locale) {
  const source = fs.readFileSync(path.join(ETS, 'components/ImportSheet.ets'), 'utf8');
  const start = source.indexOf('  private async copyAiPrompt()');
  assert.ok(start >= 0);
  const method = source.slice(start, source.indexOf('\n  }\n', start) + 5);
  const compiled = transpile(`class Sheet {\n${method}\n}`);
  let copied;
  const pasteboard = {
    MIMETYPE_TEXT_PLAIN: 'text/plain',
    createData: (_type, text) => text,
    getSystemPasteboard: () => ({ setData: async (text) => { copied = text; } }),
  };
  const Sheet = new Function('getContext', '$r', 'pasteboard', `${compiled}\nreturn Sheet;`)(
    () => ({ resourceManager: { getStringSync: (name) => string(locale, name) } }),
    (id) => id.replace('app.string.', ''), pasteboard);
  await new Sheet().copyAiPrompt();
  return copied;
}

function assertCleanImport(result, label) {
  assert.equal(result.courses.length, 6, label);
  assert.deepEqual(result.droppedLines, [], label);
  assert.deepEqual(result.warnings, [], label);
  assert.equal(result.courses.find((c) => c.day === 4).selectedWeeks, '3,5,7,8,9,12', label);
}

for (const [locale, phrase] of Object.entries(LOCALES)) {
  test(`${locale}: 复制出的提示词没有残留转义，示例能完整导入`, async () => {
    const prompt = await copiedPrompt(locale);
    assert.doesNotMatch(prompt, /&(lt|gt|amp);/);
    assert.doesNotMatch(prompt, /\\[nt]/);
    assert.ok(prompt.includes('\\|'));
    assert.ok(prompt.includes(phrase));
    for (const form of ['PDF', 'HTML', 'Excel', 'CSV', 'ICS']) assert.ok(prompt.includes(form), form);
    assert.ok(prompt.includes('\n#sleepy-v1\n'));
    assertCleanImport(loadParser(locale)(prompt.slice(prompt.lastIndexOf('#sleepy-v1')), 1), locale);
  });

  test(`${locale}: 格式详情的示例能完整导入，识别要求共 10 条`, () => {
    assertCleanImport(loadParser(locale)(string(locale, 'format_plain_example'), 1), locale);
    const spec = array(locale, 'format_plain_spec');
    assert.equal(spec.length, 10);
    assert.ok(spec.some((line) => line.includes('\\|')));
    assert.ok(spec.some((line) => line.includes('3,5,7-9定')));
  });

  test(`${locale}: 缺星期或节次时按周一第 1 节导入，并各给一条提醒`, () => {
    const parse = loadParser(locale);
    for (const [day, node, key] of [['', '3-4', 'parse_warn_no_day'], ['2', '', 'parse_warn_no_node'], ['', '', 'parse_warn_no_day_node']]) {
      const { courses, droppedLines, warnings } = parse(`#sleepy-v1\nCJava|${day}|${node}|1-16||||||`, 1);
      assert.equal(courses.length, 1, key);
      assert.equal(courses[0].day, day === '' ? 1 : 2, key);
      assert.equal(courses[0].startNode, node === '' ? 1 : 3, key);
      assert.deepEqual(droppedLines, [], key);
      const template = string(locale, key);
      assert.ok(template?.includes('%1$s'), `${locale} ${key}`);
      assert.deepEqual(warnings, [template.replace('%1$s', 'Java')], key);
    }
  });
}

test('没有导入的课程行不提醒缺星期', () => {
  const { courses, droppedLines, warnings } = loadParser('base')('#sleepy-v1\nCA|1|1|1-16||||||\nCB||1|乱写||||||', 1);
  assert.equal(courses.length, 1);
  assert.equal(droppedLines.length, 1);
  assert.deepEqual(warnings, []);
});

test('周次后缀接受繁体的單、雙', () => {
  const { courses, droppedLines } = loadParser('base')('#sleepy-v1\nCA|1|1|1-15單||||||\nCB|1|2|2-16雙||||||', 1);
  assert.deepEqual(droppedLines, []);
  assert.deepEqual(courses.map((c) => [c.startWeek, c.endWeek, c.type]), [[1, 15, 1], [2, 16, 2]]);
});

test('标识行之后的代码围栏静默忽略，其他带反引号的行照常上报', () => {
  const parse = loadParser('base');
  for (const fence of ['```', '````', '```text', '``` text']) {
    const { courses, droppedLines } = parse(`${fence}\n#sleepy-v1\n${fence}\nCA|1|1|1-16||||||\n${fence}`, 1);
    assert.equal(courses.length, 1, fence);
    assert.deepEqual(droppedLines, [], fence);
  }
  for (const line of ['``', '```两个 单词', '```a b', '```CA|1|1']) {
    assert.deepEqual(parse(`#sleepy-v1\nCA|1|1|1-16||||||\n${line}`, 1).droppedLines, [line], line);
  }
});

for (const span of ['5,6', '3x', '5-6x', '1-2-3']) {
  test(`节次 ${span} 不合规时整行上报，不猜读`, () => {
    const line = `CB|1|${span}|1-16||||||`;
    const { courses, droppedLines } = loadParser('base')(`#sleepy-v1\nCA|1|1|1-16||||||\n${line}`, 1);
    assert.deepEqual(courses.map((c) => c.courseName), ['A']);
    assert.deepEqual(droppedLines, [line]);
  });
}

test('节次接受短横线 U+2013，课名里的短横线保持原样', () => {
  const { courses, droppedLines } = loadParser('base')('#sleepy-v1\nCA–B|1|5–6|1-16||||||\nCC|1|5-6|1-16||||||\nCD|1|10|1-16||||||', 1);
  assert.deepEqual(droppedLines, []);
  assert.deepEqual(courses.map((c) => [c.courseName, c.startNode, c.step]), [['A–B', 5, 2], ['C', 5, 2], ['D', 10, 1]]);
});

for (const date of ['2026-02-30', '2026/03/04']) {
  test(`单次日期 ${date} 无效时按周次导入并上报该行`, () => {
    const line = `CA|1|1|1-16||||||||${date}`;
    const { courses, droppedLines } = loadParser('base')(`#sleepy-v1\n${line}`, 1);
    assert.deepEqual(courses.map((c) => [c.fixedDate, c.startWeek, c.endWeek]), [[null, 1, 16]]);
    assert.deepEqual(droppedLines, [line]);
  });
}

test('有效或留空的单次日期不上报', () => {
  const { courses, droppedLines } = loadParser('base')('#sleepy-v1\nCA|1|1|1-16||||||||2026-03-04\nCB|1|2|1-16||||||||', 1);
  assert.deepEqual(droppedLines, []);
  assert.deepEqual(courses.map((c) => c.fixedDate), ['2026-03-04', null]);
});
