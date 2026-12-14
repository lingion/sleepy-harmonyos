// 门禁: struct 内禁止 get 访问器。
// 根因(2026-12-14 实测): SDK ets-loader process_component_class.processMembers 只保留
// PropertyDeclaration 与 MethodDeclaration, GetAccessor/SetAccessor 成员被静默丢弃。
// 结果: SchedulePage.hasTable 等 10 个 getter、WidgetEditPage 8 个 getter 在 HAP 与
// Previewer 的 ABC 里全部缺失, 运行时读 this.hasTable 得 undefined → 空态永不退出。
// 规则: struct 内计算属性一律写成普通方法(如 hasTable()), 调用点带括号。
// class(非 struct) 的 getter 不受影响, 不在本门禁范围。
import fs from 'node:fs';
import path from 'node:path';

const root = process.cwd();
const targets = process.argv.slice(2);
const files = targets.length ? targets : (() => {
  const out = [];
  const walk = (dir) => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, e.name);
      if (e.isDirectory()) walk(p);
      else if (e.name.endsWith('.ets')) out.push(p);
    }
  };
  walk(path.join(root, 'entry/src/main/ets'));
  walk(path.join(root, 'entry/src/mock'));
  return out;
})();

// 纯 TS parser 无法解析 ArkTS struct, 用块扫描: struct 起点到配对大括号闭合,
// 期间跳过嵌套 class(其 getter 合法), 命中行首 get/set 访问器即报错。
const bad = [];
for (const p of files) {
  const src = fs.readFileSync(p, 'utf8');
  const lines = src.split('\n');
  // 逐字符追踪 struct 块与嵌套 class 块的大括号深度
  let structDepth = -1; // -1 = 不在 struct 内
  let classDepth = -1;  // struct 内嵌套 class 的起始深度
  let depth = 0;
  let inString = '';
  let inLineComment = false;
  let inBlockComment = false;
  let inTemplate = false;
  const structRe = /\bstruct\s+\w+/;
  const classRe = /\bclass\s+\w+/;
  for (let li = 0; li < lines.length; li++) {
    const line = lines[li];
    if (structDepth === -1 && structRe.test(line) && !line.trim().startsWith('//') && !line.trim().startsWith('*')) {
      // struct 声明行: 从该行行尾起开始计深度
      structDepth = depth;
    } else if (structDepth !== -1 && classDepth === -1 && classRe.test(line) && !line.trim().startsWith('//') && !line.trim().startsWith('*')) {
      classDepth = depth;
    }
    if (structDepth !== -1 && classDepth === -1) {
      const m = line.match(/^\s*(?:private\s+|public\s+|protected\s+)?(get|set)\s+(\w+)\s*\(/);
      if (m) {
        bad.push(`${path.relative(root, p)}:${li + 1}: struct 内 ${m[1]} ${m[2]} 会被 ets-loader 静默丢弃, 改为普通方法`);
      }
    }
    for (let ci = 0; ci < line.length; ci++) {
      const c = line[ci];
      const next = line[ci + 1] ?? '';
      if (inLineComment) break;
      if (inBlockComment) { if (c === '*' && next === '/') { inBlockComment = false; ci++; } continue; }
      if (inString) {
        if (c === '\\') { ci++; continue; }
        if (c === inString) inString = '';
        continue;
      }
      if (inTemplate) {
        if (c === '\\') { ci++; continue; }
        if (c === '`') inTemplate = false;
        continue;
      }
      if (c === '/' && next === '/') { inLineComment = true; break; }
      if (c === '/' && next === '*') { inBlockComment = true; ci++; continue; }
      if (c === '"' || c === '\'') { inString = c; continue; }
      if (c === '`') { inTemplate = true; continue; }
      if (c === '{') depth++;
      if (c === '}') {
        depth--;
        if (classDepth !== -1 && depth === classDepth) classDepth = -1;
        if (structDepth !== -1 && depth === structDepth) structDepth = -1;
      }
    }
    inLineComment = false;
  }
}
if (bad.length) {
  console.error(bad.join('\n'));
  console.error(`FAIL: ${bad.length} struct accessor(s) would be dropped by ets-loader`);
  process.exit(1);
}
console.log(`PASS: no struct get/set accessors in ${files.length} ets files`);
