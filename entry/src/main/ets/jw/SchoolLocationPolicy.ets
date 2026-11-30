import { OfflineSchoolCityIndex } from './OfflineSchoolCityIndex';

export const SCHOOL_LOCATION_MODE_PRECISE: string = 'PRECISE';
export const SCHOOL_LOCATION_MODE_APPROXIMATE: string = 'APPROXIMATE';
export type SchoolLocationMode = string;

/** Transient sample; never persisted. Age uses the monotonic clock, not wall-clock time. */
export interface SchoolLocationFix {
  latitude: number;
  longitude: number;
  accuracyMeters: number;
  ageNanos: number;
}

/** Android TimeUnit.SECONDS.toNanos(30)。 */
const MAX_AGE_NANOS: number = 30000000000;

/**
 * 对应 Android data/jw/SchoolLocationPolicy.kt。
 * Cached and newly requested fixes share quality checks.
 */
export class SchoolLocationPolicy {
  private constructor() {
  }

  static modeForPermissions(coarse: boolean, fine: boolean): string | null {
    if (!coarse) {
      return null;
    }
    return fine ? SCHOOL_LOCATION_MODE_PRECISE : SCHOOL_LOCATION_MODE_APPROXIMATE;
  }

  static providers(mode: SchoolLocationMode, available: string[]): string[] {
    const out: string[] = [];
    for (const provider of available) {
      if (provider === 'passive') {
        continue;
      }
      if (mode !== SCHOOL_LOCATION_MODE_PRECISE && provider === 'gps') {
        continue;
      }
      if (!out.includes(provider)) {
        out.push(provider);
      }
    }
    return out;
  }

  static usable(mode: SchoolLocationMode, fix: SchoolLocationFix): boolean {
    const maxAccuracy: number =
      mode === SCHOOL_LOCATION_MODE_PRECISE ? 1000.0 : 10000.0;
    return Number.isFinite(fix.latitude) && fix.latitude >= -90.0 && fix.latitude <= 90.0
      && Number.isFinite(fix.longitude) && fix.longitude >= -180.0 && fix.longitude <= 180.0
      && fix.ageNanos >= 0 && fix.ageNanos <= MAX_AGE_NANOS
      && Number.isFinite(fix.accuracyMeters)
      && fix.accuracyMeters > 0
      && fix.accuracyMeters <= maxAccuracy;
  }

  static forCityLookup(mode: SchoolLocationMode, fix: SchoolLocationFix): SchoolLocationFix {
    if (mode === SCHOOL_LOCATION_MODE_PRECISE) {
      return fix;
    }
    // An earlier fine grant must not make the approximate choice use fine coordinates.
    const degraded: SchoolLocationFix = {
      latitude: Math.round(fix.latitude * 100) / 100,
      longitude: Math.round(fix.longitude * 100) / 100,
      accuracyMeters: fix.accuracyMeters + 800.0,
      ageNanos: fix.ageNanos,
    };
    return degraded;
  }

  static city(index: OfflineSchoolCityIndex, fix: SchoolLocationFix): string | null {
    const city: string | null = index.cityAt(fix.latitude, fix.longitude);
    if (city === null) {
      return null;
    }
    const latitudeRadius: number = fix.accuracyMeters / 111320.0;
    const longitudeRadius: number =
      latitudeRadius / Math.max(Math.cos(fix.latitude * Math.PI / 180.0), 0.01);
    // Sample the reported uncertainty in eight directions to reduce border ambiguity.
    for (let step: number = 0; step < 8; step++) {
      const angle: number = step * Math.PI / 4;
      const probe: string | null = index.cityAt(
        fix.latitude + latitudeRadius * Math.sin(angle),
        fix.longitude + longitudeRadius * Math.cos(angle));
      if (probe !== city) {
        return null;
      }
    }
    return city;
  }
}
