import { JwSchoolInfo } from './JwSchoolInfo';
import { namePinyinShort } from '../utils/PinyinMatcher';

/** Android private data class Entry 等价。 */
interface SearchEntry {
  school: JwSchoolInfo;
  terms: string[];
  aliases: string[];
}

/**
 * 对应 Android data/jw/SchoolSearchIndex.kt。
 * Build searchable terms once per catalogue, rather than rebuilding pinyin on every keystroke.
 */
export class SchoolSearchIndex {
  private readonly schools: JwSchoolInfo[];
  private readonly entries: SearchEntry[];

  constructor(schools: JwSchoolInfo[]) {
    this.schools = schools;
    const entries: SearchEntry[] = [];
    for (const school of schools) {
      // Android: school.aliases.map { lowercase(Locale.ROOT) }.toSet()
      const seen: Set<string> = new Set<string>();
      const aliases: string[] = [];
      for (const alias of school.aliases) {
        const lowered: string = alias.toLowerCase();
        if (!seen.has(lowered)) {
          seen.add(lowered);
          aliases.push(lowered);
        }
      }
      // Android: listOf(name, sortKeyFull, namePinyinShort(...)).map { lowercase } + aliases
      const terms: string[] = [];
      terms.push(school.name.toLowerCase());
      terms.push(school.sortKeyFull.toLowerCase());
      terms.push(namePinyinShort(school.name, school.sortKey).toLowerCase());
      for (const alias of aliases) {
        terms.push(alias);
      }
      const entry: SearchEntry = { school: school, terms: terms, aliases: aliases };
      entries.push(entry);
    }
    this.entries = entries;
  }

  search(query: string): JwSchoolInfo[] {
    const q: string = query.trim().toLowerCase();
    if (q.length === 0) {
      return this.schools;
    }
    const hits: SearchEntry[] = [];
    for (const entry of this.entries) {
      let matched: boolean = false;
      for (const term of entry.terms) {
        if (term.includes(q)) {
          matched = true;
          break;
        }
      }
      if (matched) {
        hits.push(entry);
      }
    }
    // Android: sortedByDescending { q in it.aliases } — 稳定排序, 别名命中排前。
    hits.sort((a: SearchEntry, b: SearchEntry): number => {
      const av: number = a.aliases.includes(q) ? 1 : 0;
      const bv: number = b.aliases.includes(q) ? 1 : 0;
      return bv - av;
    });
    const out: JwSchoolInfo[] = [];
    for (const entry of hits) {
      out.push(entry.school);
    }
    return out;
  }
}
