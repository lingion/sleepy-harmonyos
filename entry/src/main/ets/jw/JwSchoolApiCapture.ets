/**
 * JwSchoolApiCapture - Android ui/screen/imports/JwSchoolApiCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
import { JwProtocol } from './JwProtocol';
import { JwSuesCaptureScript } from './JwSuesCaptureScript';

export const SCHOOL_API_FETCH_JS: string =
  "(function(){\n" +
  "  var type = '__SCHOOL_TYPE__';\n" +
  "  var finished = false;\n" +
  "  var controller = typeof AbortController !== 'undefined' ? new AbortController() : null;\n" +
  "  var deadline = setTimeout(function(){ fail('课表读取超时，请重试'); }, 20000);\n" +
  "  function finish(result) {\n" +
  "    if (finished) return;\n" +
  "    if (result.ok) {\n" +
  "      try { samePage(); } catch(e) { result = {ok:false, err:e.message, format:type}; }\n" +
  "    }\n" +
  "    finished = true;\n" +
  "    clearTimeout(deadline);\n" +
  "    if (controller) controller.abort();\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function fail(message) { finish({ok:false, err:message, format:type}); }\n" +
  "  function object(value) { return value !== null && typeof value === 'object' && !Array.isArray(value); }\n" +
  "  function scalar(value) {\n" +
  "    return typeof value === 'string' || typeof value === 'number' ? String(value).trim() : '';\n" +
  "  }\n" +
  "  function positiveInt(value) {\n" +
  "    var text = scalar(value);\n" +
  "    return /^[0-9]+$/.test(text) && Number(text) >= 1 && Number(text) <= 366 ? Number(text) : 0;\n" +
  "  }\n" +
  "  var selector = type === 'ccibe' ? '#rc_select_0_list [aria-selected=\"true\"]' :\n" +
  "    type === 'jlu_post' ? '#myXnxqSelect' : '.je-grid-btnbar-queryStrategy';\n" +
  "  function candidateFrames(w, depth, candidates) {\n" +
  "    if (depth > 8) throw new Error('课表页面嵌套过深，请直接打开需要导入的课表');\n" +
  "    var children = [];\n" +
  "    try {\n" +
  "      var host = w.location.hostname.toLowerCase();\n" +
  "      var allowed = type === 'ccibe' ? host === 'my.vpn.ccibe.edu.cn' || host === 'my.ccibe.edu.cn' :\n" +
  "        type === 'jlu_post' ? (host === 'jlu.edu.cn' || host.endsWith('.jlu.edu.cn')) && w.location.pathname.indexOf('/gsapp/sys/') >= 0 :\n" +
  "        host === 'jw.cppu.edu.cn';\n" +
  "      if (allowed && /^https?:$/.test(w.location.protocol) && w.document.querySelector(selector)) candidates.push(w);\n" +
  "      for (var i=0; i<w.frames.length; i++) children.push(w.frames[i]);\n" +
  "    } catch(e) {}\n" +
  "    for (var j=0; j<children.length; j++) candidateFrames(children[j], depth+1, candidates);\n" +
  "  }\n" +
  "  function controlState(doc) {\n" +
  "    var nodes = doc.querySelectorAll('input,select,textarea');\n" +
  "    if (nodes.length > 10000) throw new Error('页面控件过多，请直接打开课表');\n" +
  "    return JSON.stringify(Array.prototype.map.call(nodes, function(n){\n" +
  "      return [n.tagName,n.name || '',n.id || '',n.type || '',scalar(n.value),!!n.checked,\n" +
  "        n.options ? Array.prototype.map.call(n.options,function(o){return [scalar(o.value),!!o.selected];}) : null];\n" +
  "    }));\n" +
  "  }\n" +
  "  function selectionState(doc) {\n" +
  "    var nodes = doc.querySelectorAll(selector);\n" +
  "    return JSON.stringify(Array.prototype.map.call(nodes, function(n){\n" +
  "      if (type === 'ccibe') return scalar(n.textContent);\n" +
  "      if (type === 'jlu_post') return scalar(n.value) || scalar(n.options && n.options[0] && n.options[0].value);\n" +
  "      return n.parentElement ? Array.prototype.filter.call(n.parentElement.childNodes,function(c){return c.nodeType === 3;})\n" +
  "        .map(function(c){return c.textContent || '';}).join(' ') : '';\n" +
  "    }));\n" +
  "  }\n" +
  "  var W, initialDocument, initialHref, initialControls, initialSelection;\n" +
  "  try {\n" +
  "    var candidates = []; candidateFrames(window,0,candidates);\n" +
  "    if (candidates.length !== 1) throw new Error('请仅打开一个已选择学期的教务课表页面');\n" +
  "    W = candidates[0]; initialDocument = W.document; initialHref = W.location.href;\n" +
  "    initialControls = controlState(initialDocument); initialSelection = selectionState(initialDocument);\n" +
  "  } catch(e) { fail(e.message); return; }\n" +
  "  function samePage() {\n" +
  "    if (finished) throw new Error('采集已结束');\n" +
  "    var candidates = []; candidateFrames(window,0,candidates);\n" +
  "    if (candidates.length !== 1 || candidates[0] !== W || W.document !== initialDocument || W.location.href !== initialHref)\n" +
  "      throw new Error('采集期间课表页面发生变化，请重试');\n" +
  "    if (controlState(initialDocument) !== initialControls || selectionState(initialDocument) !== initialSelection)\n" +
  "      throw new Error('采集期间所选学期或页面控件发生变化，请重试');\n" +
  "  }\n" +
  "  async function request(path, fields) {\n" +
  "    samePage();\n" +
  "    var url = new URL(path, initialHref);\n" +
  "    if (url.origin !== W.location.origin || url.username || url.password) throw new Error('课表地址与当前页面不一致');\n" +
  "    var options = {method:fields ? 'POST' : 'GET', credentials:'include', mode:'same-origin', redirect:'error'};\n" +
  "    if (controller) options.signal = controller.signal;\n" +
  "    if (fields) {\n" +
  "      var form = new FormData();\n" +
  "      Object.keys(fields).forEach(function(key){ form.append(key, fields[key]); });\n" +
  "      options.body = form;\n" +
  "    }\n" +
  "    var response = await W.fetch(url.href, options);\n" +
  "    samePage();\n" +
  "    if (!response.ok) throw new Error('课表请求失败 HTTP ' + response.status);\n" +
  "    var finalUrl = new URL(response.url || url.href, url.href);\n" +
  "    if (finalUrl.origin !== url.origin || finalUrl.pathname !== url.pathname || finalUrl.search !== url.search)\n" +
  "      throw new Error('登录状态已变化，请重新登录');\n" +
  "    var text = await response.text(); samePage();\n" +
  "    var result = JSON.parse(text);\n" +
  "    if (!object(result) || result.success === false || result.success === 'false') throw new Error('课表接口未返回成功结果');\n" +
  "    return result;\n" +
  "  }\n" +
  "  async function ccibe() {\n" +
  "    var selected = scalar(W.document.querySelector(selector).textContent);\n" +
  "    if (!selected) throw new Error('未找到已选择的学期');\n" +
  "    var path = '/api/manager/synchronize/synchronizestudent/curriculumNew';\n" +
  "    var first = await request(path + '?calendarId=' + encodeURIComponent(selected) + '&week=');\n" +
  "    var data = first.data;\n" +
  "    if (!object(data) || !object(data.calendar)) throw new Error('未取得学期日历');\n" +
  "    var calendar = data.calendar, id = scalar(calendar.id), count = positiveInt(calendar.allWeek);\n" +
  "    if (!id || !count || !scalar(calendar.startTime)) throw new Error('学期日历不完整');\n" +
  "    var weeks = [];\n" +
  "    for (var week=1; week<=count; week++) {\n" +
  "      var response = await request(path + '?calendarId=' + encodeURIComponent(id) + '&week=' + week);\n" +
  "      var page = response.data;\n" +
  "      if (!object(page) || !Array.isArray(page.wdkb)) throw new Error('第' + week + '周课表不完整');\n" +
  "      if (page.calendar && scalar(page.calendar.id) !== id) throw new Error('采集期间学期发生变化');\n" +
  "      weeks.push({week:week, data:page});\n" +
  "    }\n" +
  "    var check = await request(path + '?calendarId=' + encodeURIComponent(selected) + '&week=');\n" +
  "    var checked = check.data && check.data.calendar;\n" +
  "    if (!object(checked) || scalar(checked.id) !== id || positiveInt(checked.allWeek) !== count ||\n" +
  "        scalar(checked.startTime) !== scalar(calendar.startTime)) throw new Error('采集期间学期日历发生变化，请重试');\n" +
  "    finish({ok:true, format:type, data:JSON.stringify({calendar:calendar, time:data.time || [], weeks:weeks})});\n" +
  "  }\n" +
  "  async function cppu() {\n" +
  "    var control = W.document.querySelector(selector);\n" +
  "    // The upstream selector reads ownText(), excluding nested button labels.\n" +
  "    var label = control.parentElement ? Array.prototype.filter.call(control.parentElement.childNodes, function(n){\n" +
  "      return n.nodeType === 3;\n" +
  "    }).map(function(n){ return n.textContent || ''; }).join(' ') : '';\n" +
  "    var termPath = '/je/system/' + (label.indexOf('下一') >= 0 ? 'getNowNextXnxq' : 'getNowXnxq');\n" +
  "    var term = await request(termPath);\n" +
  "    var code = object(term.data) ? scalar(term.data.values && term.data.values.DM) : scalar(term.data);\n" +
  "    if (!code) throw new Error('未取得所选学期');\n" +
  "    var calendar = await request('/edumis_je/pkgl/pksz/xlsj/getClassFormDefault.action', {xnxqCode:code});\n" +
  "    var startDate = scalar(calendar.jxzqsrq);\n" +
  "    if (!startDate) throw new Error('未取得学期起始日期');\n" +
  "    var result = await request('/je/load', {\n" +
  "      funcCode:'V_JWBZK_PK_XSKBZHCX', funcId:'n3VPye8LJPUucKtVB1H', columnLazy:'true', mark:'false', postil:'',\n" +
  "      funcEdit:'false', coverJquery:'0', tableCode:'V_JWBZK_PK_XSKBZHCX', _isFunc_:'true',\n" +
  "      j_query:JSON.stringify({custom:[{type:'and',value:[{type:'=',code:'XNXQ_CODE',value:code,cn:'and'}]}],_custom_types:['strategy']}),\n" +
  "      j_order:'[]', dbQueryObj:'{}', page:'1', start:'0', limit:'100000'\n" +
  "    });\n" +
  "    if (!Array.isArray(result.rows)) throw new Error('课表接口未返回课程数组');\n" +
  "    for (var key of ['totalCount','total']) {\n" +
  "      if (result[key] !== undefined && result[key] !== null) {\n" +
  "        var total = scalar(result[key]);\n" +
  "        if (!/^[0-9]+$/.test(total) || Number(total) !== result.rows.length) throw new Error('课表响应不完整，请重试');\n" +
  "      }\n" +
  "    }\n" +
  "    var checkTerm = await request(termPath);\n" +
  "    var checkedCode = object(checkTerm.data) ? scalar(checkTerm.data.values && checkTerm.data.values.DM) : scalar(checkTerm.data);\n" +
  "    if (checkedCode !== code) throw new Error('采集期间所选学期发生变化，请重试');\n" +
  "    var checkCalendar = await request('/edumis_je/pkgl/pksz/xlsj/getClassFormDefault.action', {xnxqCode:code});\n" +
  "    if (scalar(checkCalendar.jxzqsrq) !== startDate) throw new Error('采集期间学期日历发生变化，请重试');\n" +
  "    result.startDate = startDate;\n" +
  "    finish({ok:true, format:type, data:JSON.stringify(result)});\n" +
  "  }\n" +
  "  async function jlu() {\n" +
  "    var select = W.document.querySelector(selector);\n" +
  "    var term = scalar(select.value) || scalar(select.options && select.options[0] && select.options[0].value);\n" +
  "    if (!term) throw new Error('未找到所选学期，请等待课表加载完成');\n" +
  "    var prefix = W.location.pathname.slice(0, W.location.pathname.indexOf('/gsapp/sys/'));\n" +
  "    var result = await request(prefix + '/gsapp/sys/wdkbapp/modules/xskcb/xsjxrwcx.do?XNXQDM=' + encodeURIComponent(term));\n" +
  "    var page = result.datas && result.datas.xsjxrwcx;\n" +
  "    if (!object(page) || !Array.isArray(page.rows)) throw new Error('课表接口未返回课程数组');\n" +
  "    if (page.totalSize !== undefined && page.totalSize !== null) {\n" +
  "      // WISEDU uses -1 when the query does not compute a total count.\n" +
  "      var total = scalar(page.totalSize);\n" +
  "      if (total !== '-1' && (!/^[0-9]+$/.test(total) || Number(total) !== page.rows.length)) {\n" +
  "        throw new Error('课表响应不完整，请重试');\n" +
  "      }\n" +
  "    }\n" +
  "    finish({ok:true, format:type, data:JSON.stringify(result)});\n" +
  "  }\n" +
  "  (type === 'ccibe' ? ccibe() : type === 'jlu_post' ? jlu() : cppu()).catch(function(e){\n" +
  "    fail(e && e.message ? e.message : '课表读取失败');\n" +
  "  });\n" +
  "})();";

/**
 * Android JwSchoolApiCapture.kt scriptFor 同构: sues 取专用脚本,
 * ccibe/cppu/jlu_post 取通用脚本并替换 __SCHOOL_TYPE__。
 */

export function scriptForSchoolApi(type: string): string | null {
  if (type === JwProtocol.TYPE_SUES) {
    return JwSuesCaptureScript.script;
  }
  if (type === JwProtocol.TYPE_CCIBE || type === JwProtocol.TYPE_CPPU ||
    type === JwProtocol.TYPE_JLU_POST) {
    return SCHOOL_API_FETCH_JS.split('__SCHOOL_TYPE__').join(type);
  }
  return null;
}
