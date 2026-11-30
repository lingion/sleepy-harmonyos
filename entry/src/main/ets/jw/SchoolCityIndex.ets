import { JwSchoolInfo, schoolStableKey } from './JwSchoolInfo';
import { parseJsonOrNull } from './JwParserSupport';

/**
 * 对应 Android data/jw/SchoolCityIndex.kt。
 * City metadata is separate from the import directory, so it cannot alter URLs or protocols.
 */
export class SchoolCityIndex {
  private constructor() {
  }

  /** Android JSONObject(text).getJSONObject("schools") 等价; JSON 无效时异常向外传播。 */
  static parse(text: string): Map<string, string[]> {
    const parsed: Object | null = parseJsonOrNull(text);
    if (parsed === null) {
      throw new Error('Invalid city metadata JSON');
    }
    const root = parsed as Record<string, Object>;
    const schoolsValue: Object = root['schools'];
    if (schoolsValue === null || schoolsValue === undefined || typeof schoolsValue !== 'object'
      || Array.isArray(schoolsValue)) {
      throw new Error('Invalid city metadata JSON');
    }
    const schools = schoolsValue as Record<string, Object>;
    const out: Map<string, string[]> = new Map();
    for (const name of Object.keys(schools)) {
      const citiesValue: Object = schools[name];
      const cities: string[] = [];
      if (Array.isArray(citiesValue)) {
        const cityList = citiesValue as Object[];
        for (const city of cityList) {
          if (typeof city === 'string' && (city as string).trim().length > 0) {
            cities.push(city as string);
          }
        }
      }
      out.set(name, cities);
    }
    return out;
  }

  // Recommendation boundaries are prefecture-level; retain official metadata spellings.
  static normalizeCity(city: string): string {
    const trimmed: string = city.trim();
    const name: string = trimmed.endsWith('市')
      ? trimmed.substring(0, trimmed.length - 1)
      : trimmed;
    if (name === '临夏州') {
      return '临夏回族自治州';
    }
    if (name === '昆山') {
      return '苏州';
    }
    return name;
  }

  static schoolsInCity(schools: JwSchoolInfo[], city: string): JwSchoolInfo[] {
    const normalized: string = SchoolCityIndex.normalizeCity(city);
    if (normalized.length === 0) {
      return [];
    }
    const filtered: JwSchoolInfo[] = [];
    for (const school of schools) {
      let hit: boolean = false;
      for (const candidate of school.cities) {
        if (SchoolCityIndex.normalizeCity(candidate) === normalized) {
          hit = true;
          break;
        }
      }
      if (hit) {
        filtered.push(school);
      }
    }
    // Android distinctBy { it.stableKey }
    const seen: Set<string> = new Set<string>();
    const distinct: JwSchoolInfo[] = [];
    for (const school of filtered) {
      const key: string = schoolStableKey(school);
      if (!seen.has(key)) {
        seen.add(key);
        distinct.push(school);
      }
    }
    // Android sortedWith(compareBy { sortOrderKey }.thenBy { name })
    distinct.sort((a: JwSchoolInfo, b: JwSchoolInfo): number => {
      const aKey: string = SchoolCityIndex.sortOrderKeyOf(a);
      const bKey: string = SchoolCityIndex.sortOrderKeyOf(b);
      if (aKey < bKey) {
        return -1;
      }
      if (aKey > bKey) {
        return 1;
      }
      if (a.name < b.name) {
        return -1;
      }
      if (a.name > b.name) {
        return 1;
      }
      return 0;
    });
    return distinct;
  }

  /**
   * Android JwSchoolInfo.sortOrderKey 计算属性等价:
   * sortKey 首字母大写(非字母 → "★") + "|" + sortKeyFull(缺失回退 name)。
   * Kotlin Char.isLetter 为 Unicode 字母判定; 目录 sortKey 为拉丁拼音, 这里按
   * Latin + CJK 覆盖(排序语义等价, 非 Latin 字母首字符归 ★ 桶的差异仅影响
   * 理论上的非拼音条目)。
   */
  private static sortOrderKeyOf(school: JwSchoolInfo): string {
    const sortKey: string = school.sortKey;
    let firstLetter: string;
    if (sortKey.length > 0 && SchoolCityIndex.isLetterChar(sortKey.charAt(0))) {
      firstLetter = sortKey.charAt(0).toUpperCase();
    } else {
      firstLetter = '★';
    }
    const full: string = school.sortKeyFull.length > 0 ? school.sortKeyFull : school.name;
    return firstLetter + '|' + full;
  }

  private static isLetterChar(ch: string): boolean {
    const code: number = ch.charCodeAt(0);
    return (code >= 65 && code <= 90)
      || (code >= 97 && code <= 122)
      || (code >= 0x3400 && code <= 0x4DBF)
      || (code >= 0x4E00 && code <= 0x9FFF);
  }
}
