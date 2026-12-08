import fs from 'node:fs';
import ts from 'typescript';
const root = process.cwd();
const paths = process.argv.slice(2);
let out = [];
function walk(node, sf, structRanges) {
  const pos = node.getStart(sf);
  const inStruct = structRanges.some(([a,b]) => pos >= a && pos < b);
  if ((ts.isArrowFunction(node) || ts.isFunctionExpression(node)) && inStruct) {
    const {line} = sf.getLineAndCharacterOfPosition(pos);
    out.push(`${sf.fileName.replace(root + '/', '')}:${line + 1}: function expression inside struct`);
  }
  if (ts.isFunctionDeclaration(node) && node.body && node.parent && (ts.isBlock(node.parent) || ts.isSourceFile(node.parent)) === false) {
    const {line} = sf.getLineAndCharacterOfPosition(node.getStart(sf));
    out.push(`${sf.fileName.replace(root + '/', '')}:${line + 1}: nested function declaration`);
  }
  if ((ts.isObjectBindingPattern(node) || ts.isArrayBindingPattern(node)) && node.parent && ts.isParameter(node.parent)) {
    const {line} = sf.getLineAndCharacterOfPosition(node.getStart(sf));
    out.push(`${sf.fileName.replace(root + '/', '')}:${line + 1}: destructured parameter`);
  }
  ts.forEachChild(node, n => walk(n, sf, structRanges));
}
for (const p of paths) {
  const sf = ts.createSourceFile(p, fs.readFileSync(p, 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
  const ranges = [];
  const visit = n => {
    if ((n.modifiers || []).some(m => m.kind === ts.SyntaxKind.Decorator) && ts.isClassDeclaration(n) && n.getText(sf).includes('@Component')) {
      ranges.push([n.getStart(sf), n.getEnd(sf)]);
    }
    if (n.kind === ts.SyntaxKind.StructDeclaration) ranges.push([n.getStart(sf), n.getEnd(sf)]);
    ts.forEachChild(n, visit);
  };
  visit(sf);
  walk(sf, sf, ranges);
}
if (out.length) { console.log(out.join('\n')); process.exitCode = 1; }
