import { util } from '@kit.ArkTS';

/** Android private data class Ring 等价: 缩放整型坐标平铺 (x0,y0,x1,y1,...)。 */
class Ring {
  readonly coordinates: number[];
  readonly minX: number;
  readonly maxX: number;
  readonly minY: number;
  readonly maxY: number;

  constructor(coordinates: number[]) {
    this.coordinates = coordinates;
    let left: number = Number.MAX_VALUE;
    let right: number = -Number.MAX_VALUE;
    let bottom: number = Number.MAX_VALUE;
    let top: number = -Number.MAX_VALUE;
    for (let point: number = 0; point < coordinates.length; point += 2) {
      const x: number = coordinates[point];
      const y: number = coordinates[point + 1];
      if (x < left) {
        left = x;
      }
      if (x > right) {
        right = x;
      }
      if (y < bottom) {
        bottom = y;
      }
      if (y > top) {
        top = y;
      }
    }
    this.minX = left;
    this.maxX = right;
    this.minY = bottom;
    this.maxY = top;
  }

  contains(x: number, y: number): boolean {
    if (x < this.minX || x > this.maxX || y < this.minY || y > this.maxY) {
      return false;
    }
    let inside: boolean = false;
    let previous: number = this.coordinates.length - 2;
    for (let current: number = 0; current < this.coordinates.length; current += 2) {
      const ax: number = this.coordinates[previous];
      const ay: number = this.coordinates[previous + 1];
      const bx: number = this.coordinates[current];
      const by: number = this.coordinates[current + 1];
      const cross: number = (x - ax) * (by - ay) - (y - ay) * (bx - ax);
      if (Math.abs(cross) < 1e-6 && x >= Math.min(ax, bx) && x <= Math.max(ax, bx)
        && y >= Math.min(ay, by) && y <= Math.max(ay, by)) {
        return true;
      }
      if ((ay > y) !== (by > y) && x < (bx - ax) * (y - ay) / (by - ay) + ax) {
        inside = !inside;
      }
      previous = current;
    }
    return inside;
  }
}

/** Android private data class Polygon 等价: 首环为外环, 其余为洞。 */
class Polygon {
  readonly rings: Ring[];

  constructor(rings: Ring[]) {
    this.rings = rings;
  }

  contains(x: number, y: number): boolean {
    if (!this.rings[0].contains(x, y)) {
      return false;
    }
    for (let hole: number = 1; hole < this.rings.length; hole++) {
      if (this.rings[hole].contains(x, y)) {
        return false;
      }
    }
    return true;
  }
}

/** Android private data class Area 等价。 */
interface CityArea {
  name: string;
  polygons: Polygon[];
}

/** DataInputStream.readInt (big-endian int32) 的 ArrayBuffer 等价读取器。 */
class BeReader {
  private readonly view: DataView;
  private offset: number = 0;

  constructor(data: ArrayBuffer) {
    this.view = new DataView(data);
  }

  readInt(): number {
    const value: number = this.view.getInt32(this.offset, false);
    this.offset += 4;
    return value;
  }

  readUnsignedByte(): number {
    const value: number = this.view.getUint8(this.offset);
    this.offset += 1;
    return value;
  }

  count(minimum: number, maximum: number): number {
    const value: number = this.readInt();
    if (value < minimum || value > maximum) {
      throw new Error('Invalid city boundary count');
    }
    return value;
  }

  remaining(): number {
    return this.view.byteLength - this.offset;
  }
}

/**
 * 对应 Android data/jw/OfflineSchoolCityIndex.kt。
 * Local point-in-polygon lookup. Never guesses a city from its nearest centre.
 *
 * Android 输入为 DataInputStream 流; ArkTS 等价为已读入的 ArrayBuffer + 游标。
 * SCB1 is streamed straight into scaled integer rings, with no JSON tree or point objects.
 */
export class OfflineSchoolCityIndex {
  private readonly areas: CityArea[];

  private constructor(areas: CityArea[]) {
    this.areas = areas;
  }

  get cityNames(): Set<string> {
    const out: Set<string> = new Set<string>();
    for (const area of this.areas) {
      if (!OfflineSchoolCityIndex.NON_CITY_AREAS.has(area.name)) {
        out.add(area.name);
      }
    }
    return out;
  }

  cityAt(latitude: number, longitude: number): string | null {
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)
      || latitude < -90.0 || latitude > 90.0
      || longitude < -180.0 || longitude > 180.0) {
      return null;
    }
    for (const area of this.areas) {
      if (OfflineSchoolCityIndex.NON_CITY_AREAS.has(area.name)) {
        continue;
      }
      let hit: boolean = false;
      for (const polygon of area.polygons) {
        if (polygon.contains(longitude * 10000, latitude * 10000)) {
          hit = true;
          break;
        }
      }
      if (hit) {
        return area.name;
      }
    }
    return null;
  }

  // Never expose a province outline if an older asset is accidentally supplied.
  private static readonly NON_CITY_AREAS: Set<string> = new Set<string>(['台湾省']);

  /**
   * Exact metadata locations without a bundled city polygon; never guess their city.
   * This explicit snapshot limitation is not generated from unrecognized names.
   * Factual cities remain available for school search and city matching.
   */
  static readonly unsupportedCityReasons: Map<string, string> =
    new Map<string, string>([['新星市', 'The bundled boundary snapshot has no Xinxing city polygon.']]);

  private static decodeUtf8(bytes: Uint8Array): string {
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }

  /**
   * Android parse(stream, checkCancelled) 等价。Caller owns the stream — ArkTS 侧
   * 由调用方读入完整 ArrayBuffer。Cancellation is checked at every ring and every 256 points.
   */
  static parse(data: ArrayBuffer, checkCancelled: () => void = (): void => {
  }): OfflineSchoolCityIndex {
    const reader: BeReader = new BeReader(data);
    checkCancelled();
    if (reader.readInt() !== 0x53434231) {
      throw new Error('Unsupported city boundary format');
    }
    let totalPoints: number = 0;
    const areas: CityArea[] = [];
    const areaCount: number = reader.count(1, 10000);
    for (let areaIndex: number = 0; areaIndex < areaCount; areaIndex++) {
      checkCancelled();
      const nameLength: number = reader.count(1, 256);
      const nameBytes: Uint8Array = new Uint8Array(nameLength);
      for (let b: number = 0; b < nameLength; b++) {
        nameBytes[b] = reader.readUnsignedByte();
      }
      const name: string = OfflineSchoolCityIndex.decodeUtf8(nameBytes);
      if (name.trim().length === 0) {
        throw new Error('Missing city name');
      }
      const polygons: Polygon[] = [];
      const polygonCount: number = reader.count(1, 10000);
      for (let polygonIndex: number = 0; polygonIndex < polygonCount; polygonIndex++) {
        const rings: Ring[] = [];
        const ringCount: number = reader.count(1, 10000);
        for (let ringIndex: number = 0; ringIndex < ringCount; ringIndex++) {
          checkCancelled();
          const points: number = reader.count(3, 1000000);
          totalPoints += points;
          if (totalPoints > 2000000) {
            throw new Error('City boundary data too large');
          }
          const coordinates: number[] = new Array<number>(points * 2);
          for (let point: number = 0; point < points; point++) {
            if (point % 256 === 0) {
              checkCancelled();
            }
            const longitude: number = reader.readInt();
            const latitude: number = reader.readInt();
            if (longitude < -1800000 || longitude > 1800000
              || latitude < -900000 || latitude > 900000) {
              throw new Error('Invalid city boundary coordinate');
            }
            coordinates[point * 2] = longitude;
            coordinates[point * 2 + 1] = latitude;
          }
          rings.push(new Ring(coordinates));
        }
        polygons.push(new Polygon(rings));
      }
      const area: CityArea = { name: name, polygons: polygons };
      areas.push(area);
    }
    if (reader.remaining() !== 0) {
      throw new Error('Trailing city boundary data');
    }
    checkCancelled();
    return new OfflineSchoolCityIndex(areas);
  }
}
