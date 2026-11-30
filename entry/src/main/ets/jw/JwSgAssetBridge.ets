import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';

/**
 * 对应 Android ui/screen/imports/JwSgAssetBridge.kt (object → export class)。
 * sg_asset 通路的运行时装配 — 上游协议形态: shiguang_warehouse (MIT, 星河欲转)。
 *
 * 职责:
 *  1. 按校查 vendor manifest (rawfile/third_party/shiguang/manifest.json,
 *     由 Android 仓 scripts/vendor_shiguang_assets.py 从拾光仓生成, 不手改);
 *  2. 产出「桥接 shim + 拾光适配 JS 原文」的一次性 evaluate JS。
 *
 * shim 合同 = vendor 仓 scripts/types/shiguang-bridge.d.ts 全部 9 个方法;
 * 课程解码唯一落点在 JwSgAssetParser(仓内已有); shim 只传输。
 * 公告、输入和单选通过原生弹窗等待用户, 输入校验仍在来源页面执行。
 *  - 课程、作息和配置先暂存, notifyTaskCompletion 到达时统一回传,
 *    保留先保存课程再保存元数据的上游顺序。
 *  - notifyTaskCompletion 在提交课程前到达 → 报「脚本未产出课表」而非静默超时。
 *
 * 平台差异: Android 从 assets/ 读, ArkTS 从 rawfile/ 读
 * (context.resourceManager.getRawFileContentSync, jsPath 与 rawfile 相对路径一致)。
 */
export class JwSgAssetBridge {
  /** Android MANIFEST_ASSET 常量逐字对齐 — rawfile 相对路径与 Android assets 相对路径相同。 */
  static readonly MANIFEST_ASSET: string = 'third_party/shiguang/manifest.json';

  private static manifestLoaded: boolean = false;
  private static manifestCache: Map<string, SchoolEntry[]> = new Map<string, SchoolEntry[]>();

  private constructor() {
  }

  /** Android SchoolEntry data class 等价(全部字段平铺)。 */
  static parseManifest(text: string): Map<string, SchoolEntry[]> {
    const schools: Object = (JSON.parse(text) as Record<string, Object>)['schools'];
    const arr: Object[] = schools as Object[];
    const result: Map<string, SchoolEntry[]> = new Map<string, SchoolEntry[]>();
    for (let i: number = 0; i < arr.length; i++) {
      const school: Record<string, Object> = arr[i] as Record<string, Object>;
      const name: string = school['sgName'] as string;
      const adaptersValue: Object | undefined = school['adapters'];
      if (adaptersValue === undefined || adaptersValue === null || !Array.isArray(adaptersValue)) {
        continue;
      }
      const adapters: Object[] = adaptersValue as Object[];
      const key: string = JwSgAssetBridge.nfk(name);
      let bucket: SchoolEntry[] | undefined = result.get(key);
      if (bucket === undefined) {
        bucket = [];
        result.set(key, bucket);
      }
      for (let j: number = 0; j < adapters.length; j++) {
        const adapter: Record<string, Object> = adapters[j] as Record<string, Object>;
        const jsPath: string = JwSgAssetBridge.optString(adapter, 'jsPath', '');
        if (jsPath.trim().length === 0) {
          continue;
        }
        const entry: SchoolEntry = new SchoolEntry(
          name, jsPath, JwSgAssetBridge.optString(adapter, 'importUrl', ''),
          adapter['adapterId'] as string, JwSgAssetBridge.optString(adapter, 'adapterName', ''),
          JwSgAssetBridge.optString(adapter, 'category', ''),
          JwSgAssetBridge.optString(school, 'sgId', ''));
        bucket.push(entry);
      }
    }
    return result;
  }

  /** Android manifest(context) 等价: 读 rawfile manifest + 缓存; 失败回空表。 */
  static manifest(context: common.Context): Map<string, SchoolEntry[]> {
    if (JwSgAssetBridge.manifestLoaded) {
      return JwSgAssetBridge.manifestCache;
    }
    let parsed: Map<string, SchoolEntry[]> = new Map<string, SchoolEntry[]>();
    try {
      const data: Uint8Array = context.resourceManager.getRawFileContentSync(
        JwSgAssetBridge.MANIFEST_ASSET);
      const text: string = new util.TextDecoder('utf-8').decode(data);
      parsed = JwSgAssetBridge.parseManifest(text);
    } catch (e) {
      // Android runCatching { ... }.getOrDefault(emptyMap())
      parsed = new Map<string, SchoolEntry[]>();
    }
    JwSgAssetBridge.manifestCache = parsed;
    JwSgAssetBridge.manifestLoaded = true;
    return parsed;
    }

  /** Android entries(context, schoolName) 等价。 */
  static entries(context: common.Context, schoolName: string): SchoolEntry[] {
    const table: Map<string, SchoolEntry[]> = JwSgAssetBridge.manifest(context);
    const hit: SchoolEntry[] | undefined = table.get(JwSgAssetBridge.nfk(schoolName));
    return hit === undefined ? [] : hit;
  }

  /**
   * Android bridgeJs(context, schoolName, sessionId, selected) 等价。
   * 前置 shim + install(sessionId) + vendor 原文 + finish(); 无条目/无脚本 → null。
   */
  static bridgeJs(context: common.Context, schoolName: string, sessionId: string,
    selected: SchoolEntry | null = null): string | null {
    const candidates: SchoolEntry[] = JwSgAssetBridge.entries(context, schoolName);
    let entry: SchoolEntry | null = null;
    if (selected !== null) {
      for (const candidate of candidates) {
        if (candidate.sameAs(selected)) {
          entry = candidate;
          break;
        }
      }
    } else {
      entry = singleOrNull(candidates);
    }
    if (entry === null) {
      return null;
    }
    let vendorJs: string | null = null;
    try {
      const data: Uint8Array = context.resourceManager.getRawFileContentSync(entry.jsAssetPath);
      vendorJs = new util.TextDecoder('utf-8').decode(data);
    } catch (e) {
      return null;
    }
    return JwSgAssetBridge.SG_ASSET_SHIM_JS
      + '\n;SleepySgShim.install(' + quoteJsString(sessionId) + ');\n'
      + vendorJs
      + '\n;SleepySgShim.finish();\n';
  }

  /** true = 该校有 vendor 适配脚本可用 (dispatch 前置判定)。 */
  static hasAsset(context: common.Context, schoolName: string): boolean {
    return JwSgAssetBridge.entries(context, schoolName).length > 0;
  }

  /** Android restoreChoice: 过期 savedId 不得静默选中替换者, 即使只剩一个。 */
  static restoreChoice(entries: SchoolEntry[], savedId: string): SchoolEntry | null {
    if (savedId.length === 0) {
      return singleOrNull(entries);
      }
    const matches: SchoolEntry[] = entries.filter((e: SchoolEntry): boolean => e.adapterId === savedId);
    return singleOrNull(matches);
  }

  /** Android nfk: NFKC 归一; 运行时缺失时回退 trim(等价于未归一, 命中面收窄但不漂移)。 */
  private static nfk(name: string): string {
    const trimmed: string = name.trim();
    try {
      return trimmed.normalize('NFKC');
    } catch (e) {
      return trimmed;
    }
  }

  /** org.json JSONObject.optString 等价。 */
  private static optString(obj: Record<string, Object>, key: string, fallback: string): string {
    const value: Object | undefined = obj[key];
    if (typeof value === 'string') {
      return value as string;
    }
    if (typeof value === 'number' || typeof value === 'boolean') {
      return String(value);
    }
    return fallback;
  }

  /**
   * 桥接 shim。SG_ASSET_SHIM_JS 与 d.ts 的方法名一致性由 vendor d.ts 锁定
   * (字符串逐字搬运自 Android JwSgAssetBridge.kt SG_ASSET_SHIM_JS, 未改一个字符)。
   */
  static readonly SG_ASSET_SHIM_JS: string = `(function(){
  if (window.SleepySgShim) return;
  var state;
  function out(payload){ try{ window.__sleepyBridge.onWiseduResult(JSON.stringify(payload)); }catch(e){} }
  function promiseResult(v){ return new Promise(function(res){ res(v); }); }
  function active(){ return state && !state.cancelled && !state.completed; }
  function metadataFailure(message){
    state.failure = message;
    return Promise.reject(new Error(message));
  }
  function clock(value){
    return typeof value === 'string' && /^\\d{2}:\\d{2}$/.test(value) &&
      Number(value.slice(0,2)) < 24 && Number(value.slice(3)) < 60;
  }
  function validDate(value){
    if (typeof value !== 'string' || !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value) || value.slice(0,4) === '0000') return false;
    var date = new Date(value + 'T00:00:00Z');
    return !isNaN(date.getTime()) && date.toISOString().slice(0,10) === value;
  }
  function cancelled(kind){ return kind === 'alert' ? false : null; }
  function request(kind, fields, validator){
    if (!active()) return Promise.resolve(cancelled(kind));
    return new Promise(function(resolve, reject){
      var id = ++state.nextRequest;
      var message = {sessionId:state.sessionId, requestId:id, kind:kind};
      Object.keys(fields).forEach(function(key){ message[key] = fields[key]; });
      state.pending[id] = {kind:kind, fields:fields, validator:validator, resolve:resolve, lastAttempt:0};
      try { window.__sleepyBridge.onSgInteraction(JSON.stringify(message)); }
      catch(e) { delete state.pending[id]; reject(new Error('无法打开导入交互窗口')); }
    });
  }
  function ack(id, attempt, accepted, error){
    window.__sleepyBridge.onSgInteractionAcknowledged(JSON.stringify({
      sessionId:state.sessionId, requestId:id, attemptId:attempt, accepted:accepted, error:error || ''
    }));
  }
  var promiseApi = {
    showAlert: function(title, content, confirmText){
      return request('alert', {title:String(title || ''),content:String(content || ''),confirmText:String(confirmText || '')});
    },
    showPrompt: function(title, tip, defaultText, validatorJsFunction){
      return request('prompt', {title:String(title || ''),tip:String(tip || ''),defaultText:String(defaultText || '')}, validatorJsFunction);
    },
    showSingleSelection: function(title, itemsJsonString, defaultSelectedIndex){
      try {
        var items = JSON.parse(itemsJsonString);
        if (!Array.isArray(items) || !items.length || !items.every(function(item){ return typeof item === 'string'; })) {
          throw new Error('选项列表无效');
        }
        var idx = Number.isInteger(defaultSelectedIndex) && defaultSelectedIndex >= 0 && defaultSelectedIndex < items.length
          ? defaultSelectedIndex : -1;
        return request('selection', {title:String(title || ''),items:items,defaultSelectedIndex:idx});
      } catch(e) { return Promise.reject(e); }
    },
    saveImportedCourses: function(coursesJsonString){
      if (!active()) return Promise.reject(new Error('采集 session 已结束或取消'));
      state.submitted = true;
      // SUDA/HAUE 等适配器会在课程之后提交作息和配置，完成通知前只暂存。
      state.data = String(coursesJsonString);
      return promiseResult(true);
    },
    savePresetTimeSlots: function(timeSlotsJsonString){
      if (!active()) return Promise.reject(new Error('采集 session 已结束或取消'));
      try {
        var slots = JSON.parse(timeSlotsJsonString);
        if (!Array.isArray(slots) || !slots.length || slots.length > 366) throw new Error('基础作息必须是完整节次数组');
        slots.forEach(function(slot,index){
          if (!slot || slot.number !== index + 1 || !clock(slot.startTime) || !clock(slot.endTime) ||
              slot.startTime >= slot.endTime || index > 0 && slots[index - 1].endTime > slot.startTime) {
            throw new Error('基础作息编号或钟点无效');
          }
        });
        state.periods = slots.map(function(s){ return {node:s.number, start:s.startTime, end:s.endTime}; });
      } catch(e){ return metadataFailure('来源基础作息无效，请检查后重新导入'); }
      return promiseResult(true);
    },
    saveCourseConfig: function(configJsonString){
      if (!active()) return Promise.reject(new Error('采集 session 已结束或取消'));
      try {
        var cfg = JSON.parse(configJsonString);
        if (!cfg || typeof cfg !== 'object' || Array.isArray(cfg)) throw new Error('配置必须是对象');
        Object.keys(cfg).forEach(function(key){
          var value = cfg[key];
          if (key === 'semesterStartDate' && value !== null && !validDate(value)) throw new Error('学期日期无效');
          if (key === 'semesterTotalWeeks' && (!Number.isInteger(value) || value < 1 || value > 366)) throw new Error('学期周数无效');
          if (key === 'firstDayOfWeek' && (!Number.isInteger(value) || value < 1 || value > 7)) throw new Error('每周首日无效');
          if (key === 'defaultClassDuration' || key === 'defaultBreakDuration') {
            if (!Number.isSafeInteger(value) || value < (key === 'defaultClassDuration' ? 1 : 0)) throw new Error('课程或课间时长无效');
          }
        });
        Object.keys(cfg).forEach(function(key){ state.config[key] = cfg[key]; });
        if (Object.prototype.hasOwnProperty.call(cfg, 'semesterStartDate')) {
          state.startDate = cfg.semesterStartDate === null ? '' : cfg.semesterStartDate;
        }
      } catch(e){ return metadataFailure('来源课表配置无效，请检查后重新导入'); }
      return promiseResult(true);
    },
    saveComboSchedule: function(comboScheduleJsonString){
      if (!active()) return Promise.reject(new Error('采集 session 已结束或取消'));
      try {
        var combo = JSON.parse(comboScheduleJsonString);
        if (!combo || typeof combo !== 'object' || Array.isArray(combo) ||
            !Array.isArray(combo.publicSchedules) || !combo.publicSchedules.length ||
            combo.publicSchedules.length > 366) throw new Error('组合方案结构无效');
        combo.publicSchedules.forEach(function(schedule){
          if (!schedule || typeof schedule !== 'object' || !validDate(schedule.startDate) ||
              !validDate(schedule.endDate) || schedule.startDate > schedule.endDate ||
              !Array.isArray(schedule.timeSlots)) throw new Error('组合方案日期或作息无效');
          schedule.timeSlots.forEach(function(slot,index){
            if (!slot || !Number.isInteger(slot.number) || slot.number < 1 ||
                !clock(slot.startTime) || !clock(slot.endTime) || slot.startTime >= slot.endTime ||
                index > 0 && (schedule.timeSlots[index - 1].number >= slot.number ||
                    schedule.timeSlots[index - 1].endTime > slot.startTime)) {
              throw new Error('组合方案节次无效');
            }
          });
        });
        state.comboSchedule = combo;
      } catch(e) { return metadataFailure('来源组合作息无效，请检查后重新导入'); }
      return promiseResult(true);
    }
  };
  var syncApi = {
    showToast: function(message){},
    notifyTaskCompletion: function(){
      if (!active()) return;
      state.completed = true;
      var unanswered = Object.keys(state.pending).length > 0;
      Object.keys(state.pending).forEach(function(id){
        var pending = state.pending[id]; pending.resolve(cancelled(pending.kind));
      });
      state.pending = {};
      if (state.failure || unanswered) {
        out({ok:false,captureId:state.sessionId,err:state.failure || '来源尚有未完成的导入选择，请重新导入'});
      } else if (state.submitted) {
        out({ok:true, captureId:state.sessionId, data:state.data, periods:state.periods, startDate:state.startDate, sgConfig:state.config, comboSchedule:state.comboSchedule || null, sgAsset:'saveImportedCourses'});
      } else {
        out({ok:false, captureId:state.sessionId, err:'拾光适配脚本已结束但未提交课表 (可能需要手动导航到课表页后重试)'});
      }
    }
  };
  window.SleepySgShim = {
    install: function(sessionId){
      // 来源异步代码可能在稍后读取全局 API。换 session 必须换文档，不能原页重装。
      if (state) throw new Error('再次导入前请重新加载页面');
      state = {sessionId:sessionId, submitted:false, completed:false, cancelled:false,
        nextRequest:0,pending:{},data:'', periods:[], startDate:'', config:{}, comboSchedule:null, failure:''};
      window.shiguangBridgePromise = promiseApi;
      window.shiguangBridge = syncApi;
      window.AndroidBridgePromise = promiseApi;
      window.AndroidBridge = syncApi;
      window.__sgState = state;
    },
    respond: function(sessionId, requestId, attemptId, value){
      if (!active() || state.sessionId !== sessionId) return;
      var pending = state.pending[requestId];
      if (!pending || !Number.isInteger(attemptId) || attemptId <= pending.lastAttempt) return;
      pending.lastAttempt = attemptId;
      var error = '';
      if (pending.kind === 'alert') {
        if (typeof value !== 'boolean') error = '请确认或取消';
      } else if (value !== null && pending.kind === 'prompt') {
        if (typeof value !== 'string') error = '输入内容无效';
        else if (pending.validator) {
          try {
            var validator = window[pending.validator];
            if (typeof validator !== 'function') error = '输入校验函数不存在';
            else {
              var validation = validator(value);
              if (validation !== false) error = typeof validation === 'string' && validation ? validation : '输入校验未通过';
            }
          } catch(e) { error = '输入校验失败，请重试'; }
        }
      } else if (value !== null && pending.kind === 'selection') {
        if (!Number.isInteger(value) || value < 0 || value >= pending.fields.items.length) error = '请选择有效选项';
      }
      ack(requestId, attemptId, !error, error);
      if (error) return;
      delete state.pending[requestId];
      pending.resolve(value);
    },
    cancelSession: function(sessionId){
      if (!state || state.sessionId !== sessionId) return;
      state.cancelled = true;
      Object.keys(state.pending).forEach(function(id){
        var pending = state.pending[id]; pending.resolve(cancelled(pending.kind));
      });
      state.pending = {};
    },
    finish: function(){
      // 同步段跑完仍未提交: 不立刻报错 — 脚本多为 async; 超时闸兜底。
      // 但同步即抛错的场景由外层 try/catch 处理。
    },
    _out: out
  };
})();`;
}

/** Android SchoolEntry data class 等价(命名对齐)。 */
export class SchoolEntry {
  readonly sgName: string;
  readonly jsAssetPath: string;
  readonly importUrl: string;
  readonly adapterId: string;
  readonly adapterName: string;
  readonly category: string;
  readonly schoolId: string;

  constructor(sgName: string, jsAssetPath: string, importUrl: string,
    adapterId: string, adapterName: string, category: string, schoolId: string = '') {
    this.sgName = sgName;
    this.jsAssetPath = jsAssetPath;
    this.importUrl = importUrl;
    this.adapterId = adapterId;
    this.adapterName = adapterName;
    this.category = category;
    this.schoolId = schoolId;
  }

  /** Android data class equals 语义(全字段)。 */
  sameAs(other: SchoolEntry): boolean {
    return this.sgName === other.sgName && this.jsAssetPath === other.jsAssetPath
      && this.importUrl === other.importUrl && this.adapterId === other.adapterId
      && this.adapterName === other.adapterName && this.category === other.category
      && this.schoolId === other.schoolId;
  }
}

/** Kotlin singleOrNull 等价。 */
function singleOrNull(list: SchoolEntry[]): SchoolEntry | null {
  return list.length === 1 ? list[0] : null;
}

/** JSON 字符串字面量安全引用(对应 org.json.JSONObject.quote)。 */
export function quoteJsString(value: string): string {
  return JSON.stringify(value);
}
