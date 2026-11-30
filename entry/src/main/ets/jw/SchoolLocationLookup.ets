import { OfflineSchoolCityIndex } from './OfflineSchoolCityIndex';
import { SchoolLocationFix, SchoolLocationPolicy, SchoolLocationMode,
  SCHOOL_LOCATION_MODE_PRECISE } from './SchoolLocationPolicy';

/** Android sealed interface SchoolLocationState → 常量 + 单一载体(city 仅 Ready 时有效)。 */
export const LOC_STATE_IDLE: string = 'Idle';
export const LOC_STATE_LOCATING: string = 'Locating';
export const LOC_STATE_READY: string = 'Ready';
export const LOC_STATE_PERMISSION_DENIED: string = 'PermissionDenied';
export const LOC_STATE_ACCURACY_INSUFFICIENT: string = 'AccuracyInsufficient';
export const LOC_STATE_LOCATION_DISABLED: string = 'LocationDisabled';
export const LOC_STATE_POSITION_UNAVAILABLE: string = 'PositionUnavailable';
export const LOC_STATE_UNAVAILABLE: string = 'Unavailable';

export interface SchoolLocationState {
  state: string;
  city: string;
}

/** 30s in nanoseconds — resolveOnce 的年龄门槛(Android 内联同值)。 */
const FRESH_AGE_NANOS: number = 30000000000;

/** resolveOnce 需要跨调用回写 rejected 状态, 以容器对象传递引用。 */
interface RejectedRef {
  value: string;
}

/**
 * 对应 Android data/jw/SchoolLocationLookup.kt。
 * Provider race independent of Android APIs, including cancellation and city quality checks.
 *
 * ArkTS 无协程: index 加载与各 provider 请求仍并发启动(Promise), 但消费顺序为
 * cached → 按 provider 列表序等待各请求(Android 为完成序 consume Channel)。
 * 最终判定集合一致; 多个 Ready 时可能选中不同 provider 的等价城市结果。
 */
export class SchoolLocationLookup {
  private constructor() {
  }

  static async findCity(
    mode: SchoolLocationMode,
    availableProviders: string[],
    cached: SchoolLocationFix[],
    loadIndex: () => Promise<OfflineSchoolCityIndex | null>,
    requestFix: (provider: string) => Promise<SchoolLocationFix | null>,
  ): Promise<SchoolLocationState> {
    const providers: string[] = SchoolLocationPolicy.providers(mode, availableProviders);
    if (providers.length === 0) {
      const unavailable: SchoolLocationState = { state: LOC_STATE_POSITION_UNAVAILABLE, city: '' };
      return unavailable;
    }
    // Android: async(Dispatchers.IO) { loadIndex() } — 与 provider 请求并发启动。
    const indexPromise: Promise<OfflineSchoolCityIndex | null> = loadIndex();
    const fixPromises: Promise<SchoolLocationFix | null>[] = [];
    for (const provider of providers) {
      // Android: catch (CancellationException) rethrow; catch (Exception) → null。
      fixPromises.push(requestFix(provider).catch((): SchoolLocationFix | null => null));
    }
    const index: OfflineSchoolCityIndex | null = await indexPromise;
    if (index === null) {
      const state: SchoolLocationState = { state: LOC_STATE_UNAVAILABLE, city: '' };
      return state;
    }
    const rejected: RejectedRef = { value: LOC_STATE_POSITION_UNAVAILABLE };
    // Android: cached.filter { usable }.sortedBy ageNanos then accuracyMeters。
    const recent: SchoolLocationFix[] = [];
    for (const fix of cached) {
      if (SchoolLocationPolicy.usable(mode, fix)) {
        recent.push(fix);
      }
    }
    recent.sort((a: SchoolLocationFix, b: SchoolLocationFix): number => {
      if (a.ageNanos !== b.ageNanos) {
        return a.ageNanos - b.ageNanos;
      }
      return a.accuracyMeters - b.accuracyMeters;
    });
    for (const fix of recent) {
      const ready: SchoolLocationState | null =
        SchoolLocationLookup.resolveOnce(mode, index, fix, rejected);
      if (ready !== null) {
        return ready;
      }
    }
    for (const promise of fixPromises) {
      const fix: SchoolLocationFix | null = await promise;
      const ready: SchoolLocationState | null =
        SchoolLocationLookup.resolveOnce(mode, index, fix, rejected);
      if (ready !== null) {
        return ready;
      }
    }
    const final: SchoolLocationState = { state: rejected.value, city: '' };
    return final;
  }

  private static resolveOnce(mode: SchoolLocationMode, index: OfflineSchoolCityIndex,
    fix: SchoolLocationFix | null, rejected: RejectedRef): SchoolLocationState | null {
    if (fix === null) {
      return null;
    }
    if (!SchoolLocationPolicy.usable(mode, fix)) {
      if (fix.ageNanos >= 0 && fix.ageNanos <= FRESH_AGE_NANOS) {
        rejected.value = LOC_STATE_ACCURACY_INSUFFICIENT;
      }
      return null;
    }
    const cityFix: SchoolLocationFix = SchoolLocationPolicy.forCityLookup(mode, fix);
    const city: string | null = SchoolLocationPolicy.city(index, cityFix);
    if (city !== null) {
      const ready: SchoolLocationState = { state: LOC_STATE_READY, city: city };
      return ready;
    }
    if (index.cityAt(cityFix.latitude, cityFix.longitude) !== null) {
      rejected.value = LOC_STATE_ACCURACY_INSUFFICIENT;
    } else if (rejected.value !== LOC_STATE_ACCURACY_INSUFFICIENT) {
      rejected.value = LOC_STATE_UNAVAILABLE;
    }
    return null;
  }
}
