import { geoLocationManager } from '@kit.LocationKit';
import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { OfflineSchoolCityIndex } from './OfflineSchoolCityIndex';
import { SchoolLocationFix, SchoolLocationPolicy,
  SchoolLocationMode } from './SchoolLocationPolicy';
import { SchoolLocationLookup, SchoolLocationState, LOC_STATE_PERMISSION_DENIED,
  LOC_STATE_LOCATION_DISABLED, LOC_STATE_POSITION_UNAVAILABLE,
  LOC_STATE_UNAVAILABLE } from './SchoolLocationLookup';

/**
 * 对应 Android data/jw/SchoolCityLocator.kt。
 * One user-initiated foreground lookup. Coordinates are never stored or logged.
 *
 * 平台映射: Android LocationManager(provider 模型) → HarmonyOS geoLocationManager
 * (统一定位, 不区分 provider)。Android 的 per-provider 并发请求结构保留:
 * 过滤后的每个 provider 各发起一次 getCurrentLocation(同一系统 API)。
 * 位置龄期(elapsedRealtimeNanos)平台不暴露, 统一按新鲜样本处理(ageNanos=0)。
 */
export class SchoolCityLocator {
  /** Android companion: offlineIndexLock/cachedOfflineIndex — 复用同一 in-flight Promise。 */
  private static cachedOfflineIndex: OfflineSchoolCityIndex | null = null;
  private static offlineIndexPromise: Promise<OfflineSchoolCityIndex | null> | null = null;

  private readonly context: common.Context | undefined;

  constructor(context?: common.Context) {
    this.context = context;
  }

  async locate(): Promise<SchoolLocationState> {
    const coarse: boolean =
      SchoolCityLocator.hasPermission('ohos.permission.APPROXIMATELY_LOCATION');
    const fine: boolean = SchoolCityLocator.hasPermission('ohos.permission.LOCATION');
    const mode: string | null = SchoolLocationPolicy.modeForPermissions(coarse, fine);
    if (mode === null) {
      const denied: SchoolLocationState = { state: LOC_STATE_PERMISSION_DENIED, city: '' };
      return denied;
    }
    try {
      // Android: getSystemService(LocationManager) 为空 → PositionUnavailable。
      if (!geoLocationManager.isLocationEnabled()) {
        const disabled: SchoolLocationState = { state: LOC_STATE_LOCATION_DISABLED, city: '' };
        return disabled;
      }
      // Android: withTimeoutOrNull(12_000) — 超时返回 PositionUnavailable。
      return await SchoolCityLocator.withTimeout(
        this.findCity(mode), 12000);
    } catch (e) {
      const err = e as BusinessError;
      // Android: SecurityException → PermissionDenied; 其余异常 → Unavailable。
      if (err.code === 201) {
        const denied: SchoolLocationState = { state: LOC_STATE_PERMISSION_DENIED, city: '' };
        return denied;
      }
      const unavailable: SchoolLocationState = { state: LOC_STATE_UNAVAILABLE, city: '' };
      return unavailable;
    }
  }

  private static hasPermission(permission: Permissions): boolean {
    try {
      const bundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId: number = bundleInfo.appInfo.accessTokenId;
      const atManager = abilityAccessCtrl.createAtManager();
      return atManager.verifyAccessTokenSync(tokenId, permission)
        === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (e) {
      return false;
    }
  }

  /** Android findCity: getLastKnownLocation 缓存样本 + SchoolLocationLookup 竞速。 */
  private async findCity(mode: SchoolLocationMode): Promise<SchoolLocationState> {
    // Android: manager.getProviders(true) — HarmonyOS 无 provider 列表, 固定等价集合
    // (passive 由 SchoolLocationPolicy.providers 过滤, 这里不再提供)。
    const available: string[] = ['gps', 'network'];
    const providers: string[] = SchoolLocationPolicy.providers(mode, available);
    const cached: SchoolLocationFix[] = [];
    for (const provider of providers) {
      try {
        const last: geoLocationManager.Location = geoLocationManager.getLastLocation();
        cached.push(SchoolCityLocator.toFix(last));
      } catch (e) {
        // Android: catch (Exception) → null。
      }
    }
    return SchoolLocationLookup.findCity(mode, providers, cached,
      (): Promise<OfflineSchoolCityIndex | null> => this.offlineIndex(),
      (provider: string): Promise<SchoolLocationFix | null> =>
        SchoolCityLocator.requestFix(provider));
  }

  private static toFix(location: geoLocationManager.Location): SchoolLocationFix {
    const accuracyValue: Object = location.accuracy as Object;
    let accuracy: number = NaN;
    if (typeof accuracyValue === 'number' && Number.isFinite(accuracyValue as number)) {
      accuracy = accuracyValue as number;
    }
    // 系统缓存的位置可能是几天前在另一个城市留下的, 必须按时间戳算出龄期交给质量检查
    const ageMillis: number = Math.max(0, Date.now() - location.timeStamp);
    const fix: SchoolLocationFix = {
      latitude: location.latitude,
      longitude: location.longitude,
      accuracyMeters: accuracy,
      ageNanos: ageMillis * 1000000,
    };
    return fix;
  }

  private static async requestFix(provider: string): Promise<SchoolLocationFix | null> {
    try {
      // Android: LocationManagerCompat.getCurrentLocation(provider, signal)。
      // HarmonyOS 定位 API 不带 provider 维度; 形参保留以维持调用形状。
      const location: geoLocationManager.Location =
        await geoLocationManager.getCurrentLocation();
      return SchoolCityLocator.toFix(location);
    } catch (e) {
      return null;
    }
  }

  private async offlineIndex(): Promise<OfflineSchoolCityIndex | null> {
    if (SchoolCityLocator.cachedOfflineIndex !== null) {
      return SchoolCityLocator.cachedOfflineIndex;
    }
    if (SchoolCityLocator.offlineIndexPromise !== null) {
      return SchoolCityLocator.offlineIndexPromise;
    }
    const promise: Promise<OfflineSchoolCityIndex | null> = this.loadOfflineIndex();
    SchoolCityLocator.offlineIndexPromise = promise;
    return promise;
  }

  /** AAPT unpacks .gz source assets and strips that suffix in the APK — ArkTS 侧
   * rawfile 存放解压后的 school_city_boundaries.bin。加载失败(缺资源/格式坏) → null,
   * 与 Android catch (Exception) { null } 同语义。 */
  private async loadOfflineIndex(): Promise<OfflineSchoolCityIndex | null> {
    const context: common.Context | undefined = this.context;
    if (context === undefined) {
      return null;
    }
    try {
      const resourceManager = context.resourceManager;
      const data: Uint8Array =
        await resourceManager.getRawFileContent('school_city_boundaries.bin');
      const buffer: ArrayBuffer =
        data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength) as ArrayBuffer;
      const parsed: OfflineSchoolCityIndex = OfflineSchoolCityIndex.parse(buffer);
      SchoolCityLocator.cachedOfflineIndex = parsed;
      return parsed;
    } catch (e) {
      return null;
    }
  }

  /** Android withTimeoutOrNull 等价: 超时裁决为 PositionUnavailable 而非异常。 */
  private static withTimeout(promise: Promise<SchoolLocationState>,
    timeoutMs: number): Promise<SchoolLocationState> {
    return new Promise<SchoolLocationState>((
      resolve: (value: SchoolLocationState) => void,
      reject: (reason: Error) => void) => {
      let settled: boolean = false;
      const timer = setTimeout((): void => {
        if (!settled) {
          settled = true;
          const timeoutState: SchoolLocationState =
            { state: LOC_STATE_POSITION_UNAVAILABLE, city: '' };
          resolve(timeoutState);
        }
      }, timeoutMs);
      promise.then((value: SchoolLocationState): void => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          resolve(value);
        }
      }).catch((e: Error): void => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          reject(e);
        }
      });
    });
  }
}
