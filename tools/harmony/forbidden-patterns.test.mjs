// 全仓检查: 能编译通过、但在设备上必定出错或布局失控的写法。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = process.env.SLEEPY_SCAN_ROOT || new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ETS = path.join(ROOT, 'entry/src/main/ets');
const walk = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (
  e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith('.ets') ? [path.join(d, e.name)] : []));
// 注释换成等长空白, 保持行号
const blank = (m) => m.replace(/[^\n]/g, ' ');
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, blank).replace(/(^|[^:'"])\/\/.*$/gm, (m, p) => p + blank(m.slice(p.length)));
const files = walk(ETS).map((f) => ({ name: path.relative(ETS, f), text: strip(fs.readFileSync(f, 'utf8')) }));
const lineOf = (text, at) => text.slice(0, at).split('\n').length;
const find = (re, keep = () => true) => files.flatMap(({ name, text }) => (
  [...text.matchAll(re)].filter((m) => keep(text, m, name)).map((m) => `${name}:${lineOf(text, m.index)}`)));

test('间隔不用带数字的 Blank: 参数是最小值, 实际会占满主轴剩余空间', () => {
  assert.deepEqual(find(/\bBlank\(\s*[\d.'"]/g), []);
});

test('图标一律用 SVG 资源, 不用 Path: Path 按 px 画且上色不生效', () => {
  assert.deepEqual(find(/\b(Path|Shape)\(/g), []);
});

test('不用测试框架的 AbilityDelegator 取上下文: 正式环境取不到', () => {
  assert.deepEqual(find(/abilityDelegatorRegistry|getAbilityDelegator/g), []);
});

test('Record 字面量的键要加引号: 不加引号 ArkTS 编译不过', () => {
  assert.deepEqual(find(/Record<string,[^=;{]*>\s*=\s*\{([^{}]*)\}/g, (t, m) => /(^|[,{\n])\s*[A-Za-z_]\w*\s*:/.test(m[1])), []);
});

test('同一个文件不重复导入同一行: 重复标识符编译不过', () => {
  assert.deepEqual(files.flatMap(({ name, text }) => {
    const lines = text.split('\n').filter((l) => /^import .* from /.test(l)).map((l) => l.trim());
    return lines.filter((l, i) => lines.indexOf(l) !== i).map((l) => `${name}: ${l}`);
  }), []);
});

test('不向卡片推空对象: 卡面不会因此重新取数', () => {
  assert.deepEqual(find(/createFormBindingData\(\s*(\{\s*\})?\s*\)/g), []);
});

test('生成链接不依赖异步压缩库的文件接口', () => {
  assert.deepEqual(find(/zlib\.(compressFile|decompressFile)\(/g, (t, m, name) => name.startsWith('parser/')), []);
});

test('用到的文案各语言都有翻译, 占位符与默认语言一致', () => {
  const res = path.join(ROOT, 'entry/src/main/resources');
  const load = (l) => new Map(JSON.parse(fs.readFileSync(path.join(res, l, 'element/string.json'), 'utf8')).string.map((s) => [s.name, s.value]));
  const marks = (v) => (v.match(/%(\d+\$)?[sd]/g) ?? []).map((x) => x.replace(/\d+\$/, '')).sort().join(',');
  const base = load('base');
  const bad = [];
  const manifest = fs.readFileSync(path.join(ROOT, 'entry/src/main/module.json5'), 'utf8');
  const used = new Set([...[manifest, ...files.map((f) => f.text)].join('\n')
    .matchAll(/(?:\$string:|app\.string\.|ByName(?:Sync)?\(\s*')(\w+)/g)].map((m) => m[1]).filter((k) => k !== 'module_desc' && k !== 'EntryAbility_desc'));
  for (const locale of fs.readdirSync(res).filter((l) => l !== 'base' && fs.existsSync(path.join(res, l, 'element/string.json')))) {
    const other = load(locale);
    for (const [k, v] of base) {
      if (!other.has(k)) { if (used.has(k)) bad.push(`${locale}/${k} 缺失`); }
      else if (marks(v) !== marks(other.get(k))) bad.push(`${locale}/${k} 占位符不同`);
    }
  }
  assert.deepEqual(bad, []);
});

test('代码引用的文案、图片、颜色资源都存在', () => {
  const base = path.join(ROOT, 'entry/src/main/resources/base');
  const names = { media: new Set(fs.readdirSync(path.join(base, 'media')).map((f) => f.replace(/\.[^.]+$/, ''))) };
  for (const f of fs.readdirSync(path.join(base, 'element'))) {
    for (const [type, list] of Object.entries(JSON.parse(fs.readFileSync(path.join(base, 'element', f), 'utf8')))) {
      names[type] ??= new Set();
      for (const e of list) names[type].add(e.name);
    }
  }
  const app = path.join(ROOT, 'AppScope/resources/base');
  if (fs.existsSync(path.join(app, 'media'))) fs.readdirSync(path.join(app, 'media')).forEach((f) => names.media.add(f.replace(/\.[^.]+$/, '')));
  if (fs.existsSync(path.join(app, 'element/string.json'))) JSON.parse(fs.readFileSync(path.join(app, 'element/string.json'), 'utf8')).string.forEach((s) => names.string.add(s.name));
  const missing = files.flatMap(({ name, text }) => [
    ...[...text.matchAll(/\$r\(\s*'app\.(\w+)\.(\w+)'/g)].map((m) => [m[1], m[2], m.index]),
    ...[...text.matchAll(/get(?:String|PluralString)ByName(?:Sync)?\(\s*'(\w+)'\s*[),]/g)].map((m) => ['string', m[1], m.index]),
  ].filter(([type, key]) => !(names[type]?.has(key) || names.plural?.has(key))).map(([type, key, at]) => `${name}:${lineOf(text, at)} ${type}.${key}`));
  assert.deepEqual(missing, []);
});

test('页面订阅的已保存设置在冷启动时都会发布到 AppStorage', () => {
  const ability = files.find((f) => f.name === 'entryability/EntryAbility.ets').text;
  const onCreate = ability.slice(ability.indexOf('onCreate('), ability.indexOf('onDestroy('));
  const defs = files.flatMap(({ text }) => [...text.matchAll(/export function (publish\w+Prefs?)\(context: Context\)[^{]*\{([\s\S]*?)\n\}/g)]);
  assert.ok(defs.length >= 9);
  // 发布函数一个都不能漏调
  assert.deepEqual(defs.map((d) => d[1]).filter((n) => !onCreate.includes(`${n}(this.context)`)), []);
  // 订阅的键要么由发布函数写入, 要么是不落盘的运行期状态
  const runtime = new Set(['IS_DARK', 'THEME', 'COURSE_HUE_VERSION', 'CONFLICT_TOP_LAST', 'CONFLICT_TOP_VERSION',
    'HOLIDAY_TRANSFERS', 'HOME_SHOWN', 'PRIVACY_CONSENT_PENDING', 'UNDO_CAN_REDO', 'UNDO_CAN_UNDO'].map((k) => `STORAGE_KEY_${k}`));
  const bodies = defs.map((d) => d[2]).join('\n');
  const keys = new Set(files.flatMap(({ text }) => [...text.matchAll(/@Storage(?:Prop|Link)\((STORAGE_KEY_\w+)\)/g)].map((m) => m[1])));
  assert.deepEqual([...keys].filter((k) => !runtime.has(k) && !new RegExp(`\\b${k}\\b`).test(bodies)), []);
});

test('弹窗卡片不声明点击穿透: 遮罩会同时收到点击, 点内容就把弹窗关掉', () => {
  // 唯一例外是冲突课簇的根容器, 它下面没有遮罩, 空白处要让课表格子收到点击
  const hits = files.flatMap(({ name, text }) => [...text.matchAll(/HitTestMode\.Transparent\b/g)].map(() => name));
  assert.deepEqual(hits, ['components/ConflictCards.ets']);
});

test('半透明黑的透明度写在最前面: 写在末尾会变成全透明', () => {
  const hits = files.flatMap(({ name, text }) => [...text.matchAll(/'#000000(?!00)[0-9A-Fa-f]{2}'/g)].map((m) => `${name}:${lineOf(text, m.index)} ${m[0]}`));
  assert.deepEqual(hits, []);
});

test('子组件字段收到会变的值时必须能刷新 (不能是普通字段)', () => {
  // 仓库对象和视图模型只在创建时交付一次, 不需要刷新
  const once = new Set(['repo', 'viewModel']);
  const plain = new Map();
  for (const { text: s } of files) {
    for (const m of s.matchAll(/@Component\n(?:export )?(?:default )?struct (\w+)[^{]*\{([\s\S]*?)\n\}/g)) {
      plain.set(m[1], [...m[2].matchAll(/\n  (?:public )?(\w+)\??: ([^=;\n]+)/g)].filter((x) => !x[2].includes('=>') && !/^on[A-Z]/.test(x[1]) && !once.has(x[1])).map((x) => x[1]));
    }
  }
  assert.ok(plain.size > 50, `只找到 ${plain.size} 个组件`);
  const bad = [];
  for (const { name: f, text: s } of files) {
    for (const m of s.matchAll(/(?<![\w.])(\w+)\(\{/g)) {
      const fields = plain.get(m[1]);
      if (!fields?.length) continue;
      let depth = 0; let end = m.index + m[0].length - 1;
      do { if ('({['.includes(s[end])) depth++; else if (')}]'.includes(s[end])) depth--; end++; } while (depth > 0);
      const args = s.slice(m.index, end);
      for (const k of fields) {
        const v = args.match(new RegExp(`[{,\\s]${k}:\\s*([^\\n]*)`));
        if (v && !/^\(.*=>/.test(v[1]) && /this\.|colors\(|\$\$/.test(v[1])) bad.push(`${f}: ${m[1]}.${k} <- ${v[1]}`);
      }
    }
  }
  assert.deepEqual(bad, []);
});

test('界面文案不出现其他手机品牌和它们的功能名', () => {
  const bad = [];
  for (const lang of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const file = path.join(ROOT, `entry/src/main/resources/${lang}/element/string.json`);
    for (const e of JSON.parse(fs.readFileSync(file, 'utf8')).string) {
      if (/小米|三星|魅族|(?<!en )vivo|OPPO|Xiaomi|Samsung|Meizu|流体云|流體雲|超级岛|超級島|Fluid Cloud|Super Island|Nube [Ff]luida/.test(e.value)) bad.push(`${lang}:${e.name}`);
    }
  }
  assert.deepEqual(bad, []);
});

/** 读取 at 处开始的链式调用文本 */
function chainAt(s, at) {
  const head = /\s*\.\w+\(/y;
  let out = '';
  for (let j = at; ;) {
    head.lastIndex = j;
    const m = head.exec(s);
    if (!m) return out;
    let k = head.lastIndex;
    for (let d = 1; d && k < s.length; k += 1) d += (s[k] === '(') - (s[k] === ')');
    out += s.slice(j, k);
    j = k;
  }
}

test('左对齐的内层 Column 要写宽度: 否则整组会被外层 Column 居中', () => {
  const hits = [];
  for (const { name, text } of files) {
    const stack = []; const nodes = [];
    for (let i = 0; i < text.length; i += 1) {
      if (text[i] === '{') {
        const h = /(?:^|[\s;{}])(Column|Row|Stack|ListItem|Scroll|List|Flex|Button|GridItem|RelativeContainer)\s*\([^;{}]*(\{[^{}]*\})?[^;{}]*\)\s*$/.exec(text.slice(Math.max(0, i - 160), i));
        stack.push({ kind: h ? h[1] : '', at: i, parent: stack.at(-1), chain: '' });
      } else if (text[i] === '}' && stack.length) {
        const n = stack.pop();
        n.chain = chainAt(text, i + 1);
        nodes.push(n);
      }
    }
    for (const n of nodes) {
      if (n.kind !== 'Column' || !n.chain.includes('HorizontalAlign.Start') || /\.(width|layoutWeight|constraintSize|alignSelf)\(/.test(n.chain)) continue;
      let p = n.parent;
      while (p && !p.kind) p = p.parent;
      if (p?.kind === 'Column' && !p.chain.includes('HorizontalAlign.Start')) hits.push(`${name}:${lineOf(text, n.at)}`);
    }
  }
  assert.deepEqual(hits, []);
});

test('星期表头在窄列里缩小字号, 不能把后一个字裁掉', () => {
  const src = files.find((f) => f.name === 'components/CourseTableView.ets').text;
  const heads = src.split(/Text\(dayName\(/).slice(1).map((part) => part.slice(0, 500));
  assert.equal(heads.length, 2);
  for (const head of heads) {
    assert.match(head, /\.width\('100%'\)/);
    assert.match(head, /\.maxLines\(1\)\s*\.minFontSize\(.*\)\s*\.maxFontSize\(/);
  }
});

test('繁体中文界面不混入简体文案', () => {
  const list = JSON.parse(fs.readFileSync(path.join(ROOT, 'entry/src/main/resources/zh_TW/element/string.json'), 'utf8')).string;
  // 两项例外: 致谢里的项目原名; CSV 报错引用的是文件里可能出现的简体列名。
  const skip = new Set(['about_license_body', 'parse_err_csv_no_node']);
  const bad = list.filter((e) => !skip.has(e.name) && /[个为开关课时间们导张书师认现无发录进这还应该显图择颜会]/.test(e.value));
  assert.deepEqual(bad.map((e) => e.name), []);
});

test('中文说明用全角逗号和分号, 导入格式示例除外', () => {
  const bad = [];
  for (const lang of ['base', 'zh_CN', 'zh_TW']) {
    const file = path.join(ROOT, `entry/src/main/resources/${lang}/element/string.json`);
    for (const e of JSON.parse(fs.readFileSync(file, 'utf8')).string) {
      if (e.name === 'about_license_body' || /课程名,|課程名,|\{|startDate/.test(e.value)) continue;
      if (/[一-龥」][,;][一-龥「]/.test(e.value)) bad.push(`${lang}:${e.name}`);
    }
  }
  assert.deepEqual(bad, []);
});

test('保存成功提示不写固定目录: 位置由系统选择器里的用户选择决定', () => {
  const bad = [];
  for (const lang of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const file = path.join(ROOT, `entry/src/main/resources/${lang}/element/string.json`);
    for (const e of JSON.parse(fs.readFileSync(file, 'utf8')).string) {
      if (/Download\/|to Downloads|下载目录|下載目錄/.test(e.value)) bad.push(`${lang}:${e.name}`);
    }
  }
  assert.deepEqual(bad, []);
});

test('加课胶囊与拖拽层共用同一列左缘, 不再另外扣边距', () => {
  const grid = files.find((f) => f.name === 'components/CourseTableView.ets').text;
  const left = grid.match(/private quickAddLeft\(\)[\s\S]*?\n  \}/)[0];
  assert.match(left, /return 16 \* s \+ this\.headerColWidth\(\) \+ dayIdx \* this\.dayColW;/);
  assert.match(grid, /m\.dayLeft = 16 \* this\.effScale\(\) \+ this\.headerColWidth\(\);/);
  const capsule = grid.slice(grid.search(/\n\s*QuickAddCapsule\(\{/));
  assert.match(capsule.match(/\.position\(\{[\s\S]*?\}\)/)[0], /x: this\.quickAddLeft\(\),/);
});

// build()/@Builder 不能直接声明局部变量: ArkTS 把这两者当声明式界面描述解析, 不是普通函数体,
// 直接写 const/let 编译不过。ForEach/LazyForEach 的界面生成函数(第二个参数, 产出界面的那个
// 回调)同样是声明式界面描述的一部分, 受同一条限制(GridTextSettingsPage 预览卡此前直接在这个
// 回调里写 const m 没能通过 master 的 ArkTS 编译, 后改成调用带缓存的私有方法); 它的键值生成
// 函数(通常紧随其后的第三个参数, 只返回一个字符串)不属于界面描述, 和事件回调、普通方法一样不
// 受限制, 不应误报。其余嵌套在事件回调等箭头函数里的局部变量是那个箭头函数自己的函数体, 同样
// 不受这条限制; if/else 分支和 ArkUI 组件的尾随闭包(如 Column() { ... })仍然是同一段声明式
// 界面描述的一部分, 没有另起一个函数作用域, 里面直接写 const/let 一样会被挡下来。

/** 找出 ForEach(...)/LazyForEach(...) 调用里, 界面生成函数(紧跟第一个顶层逗号之后的那个箭头
 *  函数)函数体的起始花括号位置 — 这些花括号后续要被当成"直接声明式作用域"(等同 build()/
 *  @Builder 自身), 而不是普通箭头函数体那样跳过检查。只认函数体带花括号的写法(本仓库写法
 *  一律如此); 键值生成函数通常是表达式体(没有花括号), 天然不会被收进来。 */
function findForEachItemGeneratorBraceStarts(text) {
  const starts = new Set();
  const callRe = /\b(?:ForEach|LazyForEach)\(/g;
  let m;
  while ((m = callRe.exec(text))) {
    const openParenAt = m.index + m[0].length - 1;
    let depth = 1;
    let i = openParenAt + 1;
    let firstTopLevelCommaAt = -1;
    for (; i < text.length && depth > 0; i++) {
      const c = text[i];
      if (c === '(' || c === '[' || c === '{') {
        depth++;
      } else if (c === ')' || c === ']' || c === '}') {
        depth--;
      } else if (c === ',' && depth === 1 && firstTopLevelCommaAt < 0) {
        firstTopLevelCommaAt = i;
      }
    }
    if (firstTopLevelCommaAt < 0) {
      continue; // 只有一个参数, 没有界面生成函数(不是本仓库写法, 跳过不当违规处理)
    }
    const callEnd = i; // 紧跟调用的右括号之后
    const segment = text.slice(firstTopLevelCommaAt + 1, callEnd);
    const arrow = segment.match(/=>\s*\{/);
    if (arrow) {
      starts.add(firstTopLevelCommaAt + 1 + arrow.index + arrow[0].length - 1);
    }
  }
  return starts;
}

function findDirectLocalDeclsInBuilders(text) {
  const violations = [];
  const starters = [
    ...text.matchAll(/\bbuild\(\)\s*\{/g),
    ...text.matchAll(/@Builder\b[^{(]*\([^)]*\)\s*\{/g),
  ].map((m) => m.index + m[0].length - 1);
  const itemGenStarts = findForEachItemGeneratorBraceStarts(text);
  for (const openAt of starters) {
    // stack[i] = 这一层 '{' 是否由紧邻的 "=>" 开启(箭头函数体, 是独立作用域, 跳过检查)
    const stack = [true];
    let i = openAt + 1;
    for (; i < text.length && stack.length > 0; i++) {
      const c = text[i];
      if (c === '{') {
        const before = text.slice(Math.max(0, i - 4), i).trimEnd();
        // ForEach/LazyForEach 的界面生成函数体即便紧跟 "=>" 也不跳过 — 它和 build() 自身
        // 一样是声明式界面描述, 直接 const/let 一样编译不过。
        stack.push(!before.endsWith('=>') || itemGenStarts.has(i));
      } else if (c === '}') {
        stack.pop();
      } else if ((c === 'c' || c === 'l') && stack.every((inDirectScope) => inDirectScope)) {
        // 只在"从 build()/@Builder 自身一路到当前位置, 没有经过任何箭头函数体"时才检查;
        // 用 every 避免把处于箭头函数体内部的 const/let 误判成直接语句。前一个字符必须是
        // 单词边界(行首/空白/分号/花括号), 避免 "direct"、"select" 这类词命中。
        const prev = i === 0 ? '\n' : text[i - 1];
        if (/[\s;{}(]/.test(prev) || prev === '\n') {
          if (/^const[\s(]/.test(text.slice(i, i + 6)) || /^let[\s(]/.test(text.slice(i, i + 4))) {
            violations.push(lineOf(text, i));
          }
        }
      }
    }
  }
  return violations;
}

test('build()/@Builder 不直接声明局部变量(const/let), 测量/定位等逻辑必须放进普通私有方法', () => {
  const bad = files.flatMap(({ name, text }) => findDirectLocalDeclsInBuilders(text).map((line) => `${name}:${line}`));
  assert.deepEqual(bad, []);
});

test('扫描函数自检: 能抓到 build() 里直接写的 const/let, 不误报键值生成函数/事件回调/普通方法里的局部变量', () => {
  const directConst = `
  build() {
    const spec = this.gridCardTextSpec();
    Text(spec.name)
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(directConst).length, 1);

  const directLetInIf = `
  @Builder
  Row2() {
    if (this.ok) {
      let x = 1;
      Text(String(x))
    }
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(directLetInIf).length, 1, 'if 分支内直接写的 let 仍要抓到');

  const foreachItemGenerator = `
  @Builder
  Preview() {
    ForEach([1, 2], (periods) => {
      const m = this.previewMetrics(periods);
      Text(String(m))
    }, (periods) => \`grid-text-preview-\${periods}\`);
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(foreachItemGenerator).length, 1,
    'ForEach 界面生成函数同样是声明式界面描述, 直接写的 const 要抓到(此前 GridTextSettingsPage 预览卡这样写没能通过 master 编译)');

  const lazyForeachItemGenerator = `
  build() {
    LazyForEach(this.dataSource, (item) => {
      let h = this.heightOf(item);
      Text(String(h))
    }, (item) => item.id);
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(lazyForeachItemGenerator).length, 1, 'LazyForEach 的界面生成函数同样要抓到');

  const keyGeneratorWithBraces = `
  build() {
    ForEach(this.items, (item) => {
      Text(item.name)
    }, (item) => {
      const key = \`item-\${item.id}\`;
      return key;
    });
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(keyGeneratorWithBraces).length, 0,
    '键值生成函数不是界面描述, 即便自己也带花括号函数体, 里面的局部变量不应误报');

  const eventCallbackInsideItemGenerator = `
  build() {
    ForEach(this.items, (item) => {
      Text(item.name).onClick(() => {
        const picked = item.id;
        this.onPick(picked);
      })
    }, (item) => item.id);
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(eventCallbackInsideItemGenerator).length, 0,
    '界面生成函数内部嵌套的事件回调仍然是独立函数作用域, 不应误报');

  const objectLiteralDataSourceDoesNotConfuseBoundary = `
  build() {
    ForEach(this.rows.map((r) => ({ id: r.id, label: r.label })), (row) => {
      const label = row.label;
      Text(label)
    }, (row) => row.id);
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(objectLiteralDataSourceDoesNotConfuseBoundary).length, 1,
    '第一个参数(数据源)里即便带对象字面量花括号, 也不应影响找到界面生成函数的边界');

  const onClickCallback = `
  build() {
    Text('x').onClick(() => {
      const y = 1;
      this.doIt(y);
    })
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(onClickCallback).length, 0, '事件回调里的局部变量不应误报');

  const normalMethod = `
  private helper(): number {
    const z = 1;
    return z;
  }
`;
  assert.equal(findDirectLocalDeclsInBuilders(normalMethod).length, 0, '普通方法(不是 build()/@Builder)里的局部变量不应误报');
});

// 组件里访问的 this.成员 必须在该组件自己身上有声明: 名字打错、字段改名漏改引用点, 这类问题
// ArkTS 编译器只在"访问方找不到任何同名声明"时才报错, 一旦组件里凑巧另有一个同名但类型不对
// 的东西(或者压根没人覆盖到这条分支), 编译能过, 真机运行时才会在对应交互路径上崩溃或读到
// undefined(PeriodHeaderSettingsPage.previewFont 曾经把 this.headerStyle 误写成 this.style,
// 该页面状态变量其实叫 headerStyle, 线上编译报出 "Property 'style' does not exist" 才发现)。
// 本检查只覆盖 @Component struct 自身(不含继承 — 本仓库的 @Component struct 一律不 extends
// 其他组件), 按花括号深度把声明收窄到"直接挂在组件身上的成员"(@State/@Prop/@Link 等装饰器
// 字段、get/set、箭头函数字段、async 方法、可选回调 `onFoo?: ...`), 已排除 getUIContext 等
// ArkUI 基类自带的 API。

const THIS_MEMBER_BUILTINS = new Set(['getUIContext', 'context', 'queryNavDestinationInfo', 'getUniqueId']);
const COMPONENT_MEMBER_DECL_RE = /^(?:@\w+(?:\([^)]*\))?\s*)*(?:private\s+|public\s+|protected\s+|readonly\s+|static\s+|get\s+|set\s+|async\s+)*(\w+)\s*\??\s*[:(<=]/;

/** 找出文件里每个 "@Component\nstruct Xxx {" 的组件名与函数体(花括号配平, 不是行首裸 "}"
 *  这种容易被嵌套花括号骗过的简化写法)。本仓库 @Component struct 一律不带装饰器参数、
 *  紧跟 struct 关键字, 不处理其余写法(没有这样的写法)。 */
function findComponentScopes(text) {
  const scopes = [];
  const headRe = /@Component\s*\n\s*(?:export\s+)?struct\s+(\w+)\s*\{/g;
  let m;
  while ((m = headRe.exec(text))) {
    const name = m[1];
    const braceAt = m.index + m[0].length - 1;
    let depth = 0;
    let k = braceAt;
    for (; k < text.length; k++) {
      if (text[k] === '{') depth++;
      else if (text[k] === '}') { depth--; if (depth === 0) break; }
    }
    scopes.push({ name, bodyStart: braceAt + 1, body: text.slice(braceAt + 1, k) });
  }
  return scopes;
}

/** 组件函数体里花括号深度为 0 的那一层才是"直接挂在组件身上的成员声明"; 深度 >0 的
 *  const/let、方法内部的字段赋值不计入声明(也不应该, 那些是局部变量或普通赋值)。 */
function declaredComponentMembers(body) {
  const declared = new Set();
  let depth = 0;
  for (const line of body.split('\n')) {
    if (depth === 0) {
      const dm = COMPONENT_MEMBER_DECL_RE.exec(line.trim());
      if (dm) declared.add(dm[1]);
    }
    depth += (line.match(/\{/g) ?? []).length - (line.match(/\}/g) ?? []).length;
  }
  return declared;
}

function findUndeclaredThisMembers(text) {
  const bad = [];
  for (const { name, body, bodyStart } of findComponentScopes(text)) {
    const declared = declaredComponentMembers(body);
    for (const m of body.matchAll(/this\.(\w+)/g)) {
      const member = m[1];
      if (declared.has(member) || THIS_MEMBER_BUILTINS.has(member)) continue;
      bad.push({ component: name, member, index: bodyStart + m.index });
    }
  }
  return bad;
}

test('组件里 this.成员 必须在该组件身上有声明(八种常见字段写法都认, 排除 getUIContext 等基类 API)', () => {
  const bad = files.flatMap(({ name, text }) => findUndeclaredThisMembers(text)
    .map((b) => `${name}:${lineOf(text, b.index)} ${b.component} 没有声明 ${b.member}, 却被 this.${b.member} 访问`));
  assert.deepEqual(bad, []);
});

test('扫描函数自检: 能抓到改名漏改的 this.成员, 对八种常见字段写法(可选回调/get/箭头函数字段/async 方法等)不误报', () => {
  const renamedStateMissed = `
@Component
struct PeriodHeaderSettingsPage {
  @State headerStyle: string = 'arabic';
  private styleCode(key: string): number {
    return key.length;
  }
  private previewFont(): number {
    return this.styleCode(this.style);
  }
}
`;
  assert.equal(findUndeclaredThisMembers(renamedStateMissed).length, 1,
    '状态变量叫 headerStyle, 误写成 this.style 要抓到(对齐 365e8e7 线上编译报出的真实事故)');

  const eightFieldStylesNoFalsePositive = `
@Component
struct Widget {
  @State count: number = 0;
  @Prop label: string = '';
  @Link isDark: boolean;
  @BuilderParam content: () => void;
  readonly fixedWidth: number = 100;
  onPushFailed?: (error: Error) => void;
  private onTap = (e: ClickEvent): void => {
    this.count += 1;
  };
  private async load(): Promise<void> {
    await this.refresh();
  }
  private async refresh(): Promise<void> {}
  get doubled(): number { return this.count * 2; }
  build() {
    Column() {
      Text(this.label)
        .onClick(() => {
          this.getUIContext().getRouter().pushUrl({ url: 'pages/X' }).catch(this.onPushFailed);
          this.onTap({} as ClickEvent);
        });
      Text(String(this.doubled));
      Text(String(this.isDark));
      this.content();
    }
    .width(this.fixedWidth);
  }
}
`;
  assert.equal(findUndeclaredThisMembers(eightFieldStylesNoFalsePositive).length, 0,
    '@State/@Prop/@Link/@BuilderParam/readonly 字段, 可选回调字段, 箭头函数字段, async 方法, get 访问器, getUIContext 基类 API 都不应误报');

  const commentOnlyMentionNotCounted = `
@Component
struct Widget {
  @State value: string = '';
  private openPicker(): void {
    // 写成 this.NotAField() 只是注释里提到的反面写法, 不是真实调用
    this.value = 'x';
  }
}
`;
  assert.equal(findUndeclaredThisMembers(strip(commentOnlyMentionNotCounted)).length, 0,
    '注释里提到的 this.xxx 不应计入: 真实扫描前都先经过本文件顶部的 strip() 把注释变成等长空白, 这里用同一个 strip() 处理 fixture 再喂给自检函数');
});
