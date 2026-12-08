#!/usr/bin/env python3
"""
从 Android 真源 JwParserRegistry.kt 生成 HarmonyOS 版 JwParserRegistry.ets。

用法: python3 entry/src/main/ets/jw/generateRegistry.py <android_jw_dir> <out_path>

只做机械翻译, 不做人工判断:
  TYPE_PRIORITY  -> Map<string, number>
  FACTORIES      -> Map<string, (html: string) => JwParser>
  QZ_HTML_TYPES  -> Set<string>
  DECLARED_ONLY_TYPES -> Set<string>
"""
import re
import sys
import os

ANDROID_DIR = sys.argv[1] if len(sys.argv) > 1 else (
    '/Users/lingion_k/.codex/worktrees/sleepy-parity-source-20261129/'
    'app/src/main/java/com/lingion/sleepy/data/jw')
OUT = sys.argv[2] if len(sys.argv) > 2 else (
    '/Users/lingion_k/Desktop/harmonyos/Sleepy/entry/src/main/ets/jw/JwParserRegistry.ets')

src = open(os.path.join(ANDROID_DIR, 'JwParserRegistry.kt'), encoding='utf-8').read()


def block(marker):
    """取 `marker` 之后到第一个 '\n    )' 之间的内容。"""
    body = src.split(marker)[1]
    return body.split('\n    )')[0]


# ── TYPE_PRIORITY ──
priority = [(m.group(1), int(m.group(2))) for m in re.finditer(
    r'JwProtocol\.(TYPE_[A-Z0-9_]+)\s+to\s+(\d+)', block('linkedMapOf('))]

# FACTORIES
fac_block = src.split('private val FACTORIES: Map<String, (String) -> JwParser> = linkedMapOf(')[1]
fac_block = fac_block.split('\n    )')[0]
entries = []
# 逐条切分：一条 entry 可能跨多行（CQU 的条件工厂），先按 "TYPE_X to " 切
parts = re.split(r'\n\s*JwProtocol\.(TYPE_[A-Z0-9_]+)\s+to\s+', fac_block)
# parts[0] 是首个 key 之前的头部；之后 (key, body) 成对
for i in range(1, len(parts) - 1, 2):
    key = parts[i]
    body = parts[i + 1]
    # 去掉行尾注释（// 之后到行尾），保留字符串字面量内的 //
    body = re.sub(r'//[^\n]*', '', body)
    body = re.sub(r',\s*$', '', body.rstrip())
    body = re.sub(r'\s+', ' ', body).strip()
    if body:
        entries.append((key, body))

# QZ_HTML_TYPES / DECLARED_ONLY_TYPES
qz_block = src.split('private val QZ_HTML_TYPES = setOf(')[1].split(')')[0]
qz_types = re.findall(r'JwProtocol\.(TYPE_[A-Z0-9_]+)', qz_block)

dec_block = src.split('private val DECLARED_ONLY_TYPES = setOf(')[1].split('\n    )')[0]
dec_types = re.findall(r'JwProtocol\.(TYPE_[A-Z0-9_]+)', dec_block)


def translate_factory(expr):
    """把 Kotlin 的工厂表达式翻译成 ArkTS 箭头函数。

    支持三种形态:
      ::JwFooParser            -> (html: string): JwParser => new JwFooParser(html)
      { html -> JwFooParser(html) } -> (html: string): JwParser => new JwFooParser(html)
      { html -> JwFooParser(html, TYPE_X) } -> (html: string): JwParser => new JwFooParser(html, JwProtocol.TYPE_X)
      { html: String -> JwFooParser(html) } -> 同上
    """
    e = expr.strip()
    # ::Class
    m = re.match(r'^::(\w+)$', e)
    if m:
        return '(html: string): JwParser => new %s(html)' % m.group(1)
    # { <var> -> ... }
    m = re.match(r'^\{\s*(\w+)(?:\s*:\s*String)?\s*->\s*(.+)\}$', e)
    if m:
        body = m.group(2).strip()
        # new Class(args)
        mm = re.match(r'^(\w+)\((.*)\)$', body)
        if mm:
            cls, args = mm.group(1), mm.group(2)
            args = re.sub(r'JwProtocol\.(TYPE_[A-Z0-9_]+)', r'JwProtocol.\1', args)
            return '(html: string): JwParser => new %s(%s)' % (cls, args)
        # 条件表达式 (CQU 那种)
        return 'CONDITIONAL: %s' % body
    return 'UNKNOWN: %s' % e


def translate_conditional(expr):
    """翻译 CQU 那种 if/else 条件工厂。

    Android:
        { source ->
            if (source.trimStart().startsWith("<") && source.contains("print-schedule-table"))
                JwUndergradCParser(source, JwProtocol.TYPE_CQU) else JwCquParser(source)
        }
    """
    e = expr.strip()
    # 形如: if (cond) A(x, Y) else B(x)
    m = re.match(r'^if\s*\(', e)
    if not m:
        return None
    # 变量名从分支调用里推断（取第一个类名构造调用的实参变量）
    vm = re.search(r'\b(\w+)\s*\(\s*(\w+)\s*[,)]', e)
    var = vm.group(2) if vm else 'html'
    # 用括号配对切出 cond，再切 then / else
    inner = e[e.index('if (') + 4:]
    depth = 1
    cut = -1
    for idx, ch in enumerate(inner):
        if ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
            if depth == 0:
                cut = idx
                break
    if cut < 0:
        return None
    cond = inner[:cut]
    rest = inner[cut + 1:].strip()
    # rest = "<then 分支> else <else 分支>"
    else_idx = rest.find(' else ')
    if else_idx < 0:
        return None
    then_branch = rest[:else_idx].strip()
    else_branch = rest[else_idx + len(' else '):].strip()
    then_branch = then_branch.strip('{}').strip()
    else_branch = else_branch.strip('{}').strip()

    def one_branch(b):
        b = b.strip()
        b = re.sub(r'^new\s+', '', b)
        mm = re.match(r'^(\w+)\((.*)\)$', b)
        if not mm:
            return None
        cls, args = mm.group(1), mm.group(2)
        args = re.sub(r'JwProtocol\.(TYPE_[A-Z0-9_]+)', r'JwProtocol.\1', args)
        # Kotlin 的源变量名统一换成 ArkTS 的 html
        args = re.sub(r'\b%s\b' % var, 'html', args)
        return 'new %s(%s)' % (cls, args)

    t = one_branch(then_branch)
    f = one_branch(else_branch)
    if t is None or f is None:
        return None
    # cond: source.trimStart().startsWith("<") && source.contains("print-schedule-table")
    c = cond.strip()
    c = re.sub(r'\b%s\b' % var, 'html', c)
    # ArkTS 的 string 没有 contains 方法, 用 includes(与生成产物里其它位置一致)。
    c = re.sub(r'\.contains\(', '.includes(', c)
    return ('(html: string): JwParser => (%s) ? %s : %s' % (c, t, f))


cond_entries = []
normal_entries = []
for t, e in entries:
    tr = translate_factory(e)
    if tr.startswith('CONDITIONAL'):
        body = tr[len('CONDITIONAL: '):]
        fixed = translate_conditional(body)
        if fixed is not None:
            normal_entries.append((t, fixed))
        else:
            cond_entries.append((t, body))
    elif tr.startswith('UNKNOWN'):
        cond_entries.append((t, 'UNKNOWN_FACTORY: ' + tr[len('UNKNOWN: '):]))
    else:
        normal_entries.append((t, tr))

lines = []
lines.append('/**')
lines.append(' * JwParserRegistry — 统一解析分发与兜底裁决。')
lines.append(' *')
lines.append(' * 单一来源：协议 type → parser 工厂；type 为空时跑全部候选按 confidence/课程数裁决。')
lines.append(' * ParserAttempt 快照供诊断消费。')
lines.append(' *')
lines.append(' * 由 generateRegistry.py 从 Android JwParserRegistry.kt 机械翻译生成，勿手改。')
lines.append(' */')
lines.append("import { JwParser } from './JwParser';")
lines.append("import { JwCourse } from './JwCourse';")
lines.append("import { JwProtocol } from './JwProtocol';")

# 收集需要 import 的 parser 类
need = set()
for t, tr in normal_entries:
    for m in re.finditer(r'new (\w+)\(', tr):
        need.add(m.group(1))
for t, e in cond_entries:
    for m in re.finditer(r'\b(Jw\w+Parser)\b', e):
        need.add(m.group(1))
for cls in sorted(need):
    import_name = 'JwHniuParser' if cls == 'JwHniuparser' else cls
    lines.append("import { %s } from './%s';" % (cls, import_name))

lines.append('')
lines.append('/** 一次 parser 尝试的快照（供诊断分类消费） */')
lines.append('export class ParserAttempt {')
lines.append('  parserName: string = \'\';')
lines.append('  type: string = \'\';')
lines.append('  courseCount: number = 0;')
lines.append('  confidence: number = 0;')
lines.append('  matchedFeatures: string[] = [];')
lines.append('  exception: string = \'\';')
lines.append('')
lines.append('  constructor(parserName: string, type: string, courseCount: number,')
lines.append('             confidence: number, matchedFeatures: string[], exception: string) {')
lines.append('    this.parserName = parserName;')
lines.append('    this.type = type;')
lines.append('    this.courseCount = courseCount;')
lines.append('    this.confidence = confidence;')
lines.append('    this.matchedFeatures = matchedFeatures;')
lines.append('    this.exception = exception;')
lines.append('  }')
lines.append('}')
lines.append('')
lines.append('export class JwParseException extends Error {')
lines.append('  attempts: ParserAttempt[] = [];')
lines.append('')
lines.append('  constructor(message: string, attempts: ParserAttempt[] = []) {')
lines.append('    super(message);')
lines.append('    this.attempts = attempts;')
lines.append('  }')
lines.append('}')
lines.append('')
lines.append('export class JwParserRegistry {')
lines.append('  // ── 协议优先级（数值越小越优先，对齐 Android TYPE_PRIORITY）──')
lines.append('  static readonly TYPE_PRIORITY: Map<string, number> = new Map<string, number>();')
lines.append('')
lines.append('  // ── 协议 → parser 工厂 ──')
lines.append('  static readonly FACTORIES: Map<string, (html: string) => JwParser> = '
             'new Map<string, (html: string) => JwParser>();')
lines.append('')
lines.append('  // ── 强智 HTML 家族（modern QZ 判定后只保留这些候选）──')
lines.append('  static readonly QZ_HTML_TYPES: Set<string> = new Set<string>();')
lines.append('')
lines.append('  // ── 声明即唯一（这些协议不做兜底裁决）──')
lines.append('  static readonly DECLARED_ONLY_TYPES: Set<string> = new Set<string>();')
lines.append('')

# 静态初始化块
lines.append('  static init(): void {')
lines.append('    if (JwParserRegistry.FACTORIES.size > 0) {')
lines.append('      return;')
lines.append('    }')
lines.append('    const p: Map<string, number> = JwParserRegistry.TYPE_PRIORITY;')
for t, v in priority:
    lines.append('    p.set(JwProtocol.%s, %d);' % (t, v))
lines.append('    const f: Map<string, (html: string) => JwParser> = JwParserRegistry.FACTORIES;')
for t, tr in normal_entries:
    lines.append('    f.set(JwProtocol.%s, %s);' % (t, tr))
for t, e in cond_entries:
    lines.append('    // CONDITIONAL %s -> %s' % (t, e))
lines.append('    const q: Set<string> = JwParserRegistry.QZ_HTML_TYPES;')
for t in qz_types:
    lines.append('    q.add(JwProtocol.%s);' % t)
lines.append('    const d: Set<string> = JwParserRegistry.DECLARED_ONLY_TYPES;')
for t in dec_types:
    lines.append('    d.add(JwProtocol.%s);' % t)
lines.append('  }')
lines.append('')

# ── 行为方法（对应 Android JwParserRegistry 的同名函数）──
lines.append('  /** 候选：(协议 type, parser 实例) */')
lines.append('  static allCandidates(html: string): Array<[string, JwParser]> {')
lines.append('    JwParserRegistry.init();')
lines.append('    const out: Array<[string, JwParser]> = [];')
lines.append('    JwParserRegistry.TYPE_PRIORITY.forEach((_v: number, type: string) => {')
lines.append('      const factory = JwParserRegistry.FACTORIES.get(type);')
lines.append('      if (factory !== undefined) {')
lines.append('        out.push([type, factory(html)]);')
lines.append('      }')
lines.append('    });')
lines.append('    return out;')
lines.append('  }')
lines.append('')
lines.append('  /** 协议 → parser 实例；未注册则抛错 */')
lines.append('  static parserFor(type: string, html: string): JwParser {')
lines.append('    JwParserRegistry.init();')
lines.append('    const factory = JwParserRegistry.FACTORIES.get(type);')
lines.append('    if (factory === undefined) {')
lines.append('      throw new Error(`协议 ${type} 暂不支持`);')
lines.append('    }')
lines.append('    return factory(html);')
lines.append('  }')
lines.append('')
lines.append('  /** 只查注册表，不构造 parser、不解析页面 */')
lines.append('  static supports(type: string | null): boolean {')
lines.append('    if (type === null || type.trim().length === 0) {')
lines.append('      return false;')
lines.append('    }')
lines.append('    JwParserRegistry.init();')
lines.append('    return JwParserRegistry.FACTORIES.has(type.trim());')
lines.append('  }')
lines.append('')
lines.append('  /**')
lines.append('   * 统一入口：声明 type 时优先用它，否则跑全部候选按 confidence/课程数裁决。')
lines.append('   * 返回 [最佳课程列表, 尝试快照]。')
lines.append('   */')
lines.append('  static selectBest(html: string, declaredType: string | null = null): [JwCourse[], ParserAttempt[]] {')
lines.append('    JwParserRegistry.init();')
lines.append('    const candidates: Array<[string, JwParser]> = JwParserRegistry.allCandidates(html);')
lines.append('    if (declaredType !== null && declaredType.trim().length > 0) {')
lines.append('      const d: string = declaredType.trim();')
lines.append('      if (!candidates.some((c: [string, JwParser]): boolean => c[0] === d)) {')
lines.append('        const factory = JwParserRegistry.FACTORIES.get(d);')
lines.append('        if (factory !== undefined) {')
lines.append('          candidates.push([d, factory(html)]);')
lines.append('        }')
lines.append('      }')
lines.append('    }')
lines.append('')
lines.append('    const rows: RegistryRow[] = [];')
lines.append('    for (const c of candidates) {')
lines.append('      const type: string = c[0];')
lines.append('      const parser: JwParser = c[1];')
lines.append('      let confidence: number = 0;')
lines.append('      try {')
lines.append('        confidence = parser.confidence();')
lines.append('      } catch (e) {')
lines.append('        confidence = 0;')
lines.append('      }')
lines.append('      let result: JwCourse[] = [];')
lines.append('      let exception: string = \'\';')
lines.append('      try {')
lines.append('        result = parser.generateCourseList();')
lines.append('      } catch (e) {')
lines.append('        // ArkTS 的 Object 上没有 .message, 先收窄成 Error 再取;')
lines.append('        // 非 Error 的抛出物退回 String(err)。')
lines.append('        const err: Error = e as Error;')
lines.append('        if (err instanceof JwParseException) {')
lines.append('          const first: ParserAttempt | undefined = err.attempts.length > 0 ? err.attempts[0] : undefined;')
lines.append('          exception = first !== undefined ? first.exception : (err.message ?? \'\');')
lines.append('        } else {')
lines.append('          exception = err.message ?? String(err);')
lines.append('        }')
lines.append('      }')
lines.append('      let features: string[] = [];')
lines.append('      try {')
lines.append('        features = parser.matchedFeatures();')
lines.append('      } catch (e) {')
lines.append('        features = [];')
lines.append('      }')
lines.append('      rows.push({')
lines.append('        type: type,')
lines.append('        result: result,')
lines.append('        attempt: new ParserAttempt(parser.nameForDiag(), type, result.length,')
lines.append('          confidence, features, exception)')
lines.append('      });')
lines.append('    }')
lines.append('')
lines.append('    const attempts: ParserAttempt[] = rows.map((r: RegistryRow): ParserAttempt => r.attempt);')
lines.append('')
lines.append('    // 声明即唯一：这些协议语义与通用页面不同，空结果不能回退到通用行/周约定')
lines.append('    const d: string = declaredType !== null ? declaredType.trim() : \'\';')
lines.append('    if (JwParserRegistry.DECLARED_ONLY_TYPES.has(d) || d === JwProtocol.TYPE_UMOOC ||')
lines.append('      (d === JwProtocol.TYPE_CF_NEW && html.includes(\'"requestedWeeks"\'))) {')
lines.append('      const hit: RegistryRow | undefined = rows.find((r: RegistryRow): boolean => r.type === d);')
lines.append('      return [hit !== undefined ? hit.result : [], attempts];')
lines.append('    }')
lines.append('')
lines.append('    // 现代强智表格自带标题字段；字段不全时别的族的位置化兜底不得凭空造课表')
lines.append('    const modernQz: boolean = JwParserRegistry.isModernQzHtml(html);')
lines.append('    const eligible: RegistryRow[] = modernQz')
lines.append('      ? rows.filter((r: RegistryRow): boolean => JwParserRegistry.QZ_HTML_TYPES.has(r.type))')
lines.append('      : rows;')
lines.append('    const declaredHit: RegistryRow | undefined = eligible.find((r: RegistryRow): boolean => r.type === d);')
lines.append('    const declaredResult: JwCourse[] = declaredHit !== undefined ? declaredHit.result : [];')
lines.append('    const best: JwCourse[] = declaredResult.length > 0 ? declaredResult : JwParserRegistry.adjudicate(eligible);')
lines.append('    return [best, attempts];')
lines.append('  }')
lines.append('')
lines.append('  /**')
lines.append('   * 兜底裁决：')
lines.append('   *   1. 先取 confidence >= 80 的候选，按 confidence 再按协议优先级取最优；')
lines.append('   *   2. 否则按课程数最多 → confidence 最高 → 协议优先级取最优；')
lines.append('   *   3. 全空则返回空列表。')
lines.append('   */')
lines.append('  static adjudicate(rows: RegistryRow[]): JwCourse[] {')
lines.append('    let best: RegistryRow | null = null;')
lines.append('    for (const r of rows) {')
lines.append('      if (r.result.length === 0 || r.attempt.confidence < 80) {')
lines.append('        continue;')
lines.append('      }')
lines.append('      if (best === null || JwParserRegistry.betterThan(r, best, true)) {')
lines.append('        best = r;')
lines.append('      }')
lines.append('    }')
lines.append('    if (best !== null) {')
lines.append('      return best.result;')
lines.append('    }')
lines.append('    let fallback: RegistryRow | null = null;')
lines.append('    for (const r of rows) {')
lines.append('      if (r.result.length === 0) {')
lines.append('        continue;')
lines.append('      }')
lines.append('      if (fallback === null || JwParserRegistry.betterThan(r, fallback, false)) {')
lines.append('        fallback = r;')
lines.append('      }')
lines.append('    }')
lines.append('    return fallback !== null ? fallback.result : [];')
lines.append('  }')
lines.append('')
lines.append('  /** 比较两个候选行；byConfidence=true 时按 confidence 优先，否则按课程数优先 */')
lines.append('  private static betterThan(a: RegistryRow, b: RegistryRow, byConfidence: boolean): boolean {')
lines.append('    const pa: number = JwParserRegistry.TYPE_PRIORITY.get(a.type) ?? 999;')
lines.append('    const pb: number = JwParserRegistry.TYPE_PRIORITY.get(b.type) ?? 999;')
lines.append('    if (byConfidence) {')
lines.append('      if (a.attempt.confidence !== b.attempt.confidence) {')
lines.append('        return a.attempt.confidence > b.attempt.confidence;')
lines.append('      }')
lines.append('      return pa < pb;')
lines.append('    }')
lines.append('    if (a.result.length !== b.result.length) {')
lines.append('      return a.result.length > b.result.length;')
lines.append('    }')
lines.append('    if (a.attempt.confidence !== b.attempt.confidence) {')
lines.append('      return a.attempt.confidence > b.attempt.confidence;')
lines.append('    }')
lines.append('    return pa < pb;')
lines.append('  }')
lines.append('')
lines.append('  /**')
lines.append('   * 现代强智 HTML 判定：')
lines.append('   *   - qz-2024-tooltip: td[name=kbDataTd] 下的 qz 提示条；')
lines.append('   *   - qz-2017-element-table: .el-table__header 里有七个星期且 .cell[style] 居中。')
lines.append('   */')
lines.append('  static isModernQzHtml(html: string): boolean {')
lines.append('    if (html.includes(\'qz-tooltipContent-title\') || html.includes(\'qz-toolitiplists\')) {')
lines.append('      return true;')
lines.append('    }')
lines.append('    if (!html.includes(\'el-table__header\')) {')
lines.append('      return false;')
lines.append('    }')
lines.append('    const weekChars: string[] = [\'一\', \'二\', \'三\', \'四\', \'五\', \'六\', \'日\'];')
lines.append('    let found: number = 0;')
lines.append('    for (const ch of weekChars) {')
lines.append('      if (html.includes(\'星期\' + ch)) {')
lines.append('        found++;')
lines.append('      }')
lines.append('    }')
lines.append('    return found === 7 && html.includes(\'el-table__body\');')
lines.append('  }')
lines.append('')
lines.append('  /**')
lines.append('   * 诊断用 parser 名。ArkTS 无反射，由 parser 自己给出。')
lines.append('   */')
lines.append('  static nameForDiag(parser: JwParser): string {')
lines.append('    const n: string = parser.nameForDiag();')
lines.append('    return n.length > 0 ? n : \'JwParser\';')
lines.append('  }')
lines.append('}')
lines.append('')
lines.append('/** 内部行结构 */')
lines.append('class RegistryRow {')
lines.append('  type: string = \'\';')
lines.append('  result: JwCourse[] = [];')
lines.append('  attempt: ParserAttempt = new ParserAttempt(\'\', \'\', 0, 0, [], \'\');')
lines.append('}')

os.makedirs(os.path.dirname(OUT), exist_ok=True)
open(OUT, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('wrote', OUT)
print('priority', len(priority), 'factories', len(normal_entries), 'conditional', len(cond_entries))
print('qz_types', len(qz_types), 'declared_only', len(dec_types))
if cond_entries:
    print('CONDITIONAL entries needing manual work:')
    for t, e in cond_entries:
        print('  ', t, '->', e)
