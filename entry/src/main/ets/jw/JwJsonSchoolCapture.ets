/**
 * JwJsonSchoolCapture - Android ui/screen/imports/JwJsonSchoolCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const SCRIPT: string =
  "\n" +
  "(async function () {\n" +
  "  'use strict';\n" +
  "  var type = '__SCHOOL_TYPE__', finished = false, W = null;\n" +
  "  var controller = typeof AbortController === 'function' ? new AbortController() : null;\n" +
  "  var timer = setTimeout(function () { fail('课表读取超时，请等待页面加载完成后重试'); }, 60000);\n" +
  "  function finish(result) {\n" +
  "    if (finished) return;\n" +
  "    finished = true; clearTimeout(timer);\n" +
  "    if (controller) controller.abort();\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function fail(message) { finish({ok:false, format:type, err:message}); }\n" +
  "  function object(value) { return value !== null && typeof value === 'object' && !Array.isArray(value); }\n" +
  "  function text(value) { return typeof value === 'string' || typeof value === 'number' ? String(value).trim() : ''; }\n" +
  "  function query(name, root) {\n" +
  "    var values = [], doc = root || W.document;\n" +
  "    Array.prototype.forEach.call(doc.querySelectorAll('[name=\"' + name + '\"],#' + name), function (node) {\n" +
  "      var value = text(node.value);\n" +
  "      if (value && values.indexOf(value) < 0) values.push(value);\n" +
  "    });\n" +
  "    if (values.length > 1) throw Error('页面有多个不同的' + name + '值，请仅打开需要导入的课表');\n" +
  "    return values[0] || '';\n" +
  "  }\n" +
  "  function eitherName(first, second) {\n" +
  "    var a = query(first), b = query(second);\n" +
  "    if (a && b && a !== b) throw Error('页面学期控件值不一致');\n" +
  "    return a || b;\n" +
  "  }\n" +
  "  function candidateFrames(w, depth, candidates) {\n" +
  "    if (depth > 8) throw Error('课表页面嵌套过深，请直接打开需要导入的课表');\n" +
  "    var children = [];\n" +
  "    try {\n" +
  "      var host = w.location.hostname.toLowerCase(), path = w.location.pathname;\n" +
  "      var allowed = type === 'sustech' ? host === 'tis.sustech.edu.cn' :\n" +
  "        type === 'shsmu' ? (host === 'jwstu.shsmu.edu.cn' || host === 'webvpn2.shsmu.edu.cn') && /\\/Home\\//i.test(path) :\n" +
  "        type === 'ygu' ? host === 'ygu.edu.cn' : !!w.document.querySelector('#kcbForm');\n" +
  "      if (allowed && /^https?:$/.test(w.location.protocol)) candidates.push(w);\n" +
  "      for (var i=0; i<w.frames.length; i++) children.push(w.frames[i]);\n" +
  "    } catch (_) {}\n" +
  "    for (var j=0; j<children.length; j++) candidateFrames(children[j], depth+1, candidates);\n" +
  "    return candidates;\n" +
  "  }\n" +
  "  try {\n" +
  "    var candidates = candidateFrames(window, 0, []);\n" +
  "    if (candidates.length !== 1) throw Error(candidates.length ? '页面有多个课表，请仅打开需要导入的课表' : '请登录教务系统并打开需要导入的课表页面');\n" +
  "    W = candidates[0];\n" +
  "  } catch (selectionError) { fail(String(selectionError)); return; }\n" +
  "  var initialHref = W.location.href, initialDocument = W.document;\n" +
  "  function samePage() {\n" +
  "    if (finished) throw Error('采集已结束');\n" +
  "    var candidates = candidateFrames(window, 0, []);\n" +
  "    if (candidates.length !== 1 || candidates[0] !== W || W.document !== initialDocument || W.location.href !== initialHref) throw Error('采集期间课表页面已切换，请重新导入');\n" +
  "  }\n" +
  "  async function request(target, body, json) {\n" +
  "    samePage();\n" +
  "    var url = new URL(target, initialHref);\n" +
  "    if (url.origin !== W.location.origin || url.username || url.password) throw Error('课表接口与当前登录页面不同源');\n" +
  "    var init = {method:body === undefined ? 'GET' : 'POST', credentials:'include', mode:'same-origin', redirect:'error'};\n" +
  "    if (controller) init.signal = controller.signal;\n" +
  "    if (body !== undefined) {\n" +
  "      init.headers = {'Content-Type':json ? 'application/json;charset=UTF-8' : 'application/x-www-form-urlencoded;charset=UTF-8'};\n" +
  "      if (json) init.body = JSON.stringify(body);\n" +
  "      else { var form = new URLSearchParams(); Object.keys(body).forEach(function (key) { form.append(key, body[key]); }); init.body = form.toString(); }\n" +
  "    }\n" +
  "    var response = await W.fetch(url.href, init);\n" +
  "    samePage();\n" +
  "    if (!response.ok) throw Error('课表请求失败 HTTP ' + response.status);\n" +
  "    var finalUrl = new URL(response.url || url.href, url.href);\n" +
  "    if (finalUrl.origin !== url.origin || finalUrl.pathname !== url.pathname || finalUrl.search !== url.search) throw Error('登录状态已变化，请重新登录');\n" +
  "    var raw = await response.text(); samePage();\n" +
  "    return raw;\n" +
  "  }\n" +
  "  function parseJson(raw) {\n" +
  "    var result = JSON.parse(raw);\n" +
  "    if (!object(result) && !Array.isArray(result)) throw Error('课表接口未返回 JSON 对象或数组');\n" +
  "    if (object(result) && (result.success === false || result.success === 'false')) throw Error('课表接口未返回成功结果');\n" +
  "    return result;\n" +
  "  }\n" +
  "  async function jsonRequest(target, body, json) { return parseJson(await request(target, body, json)); }\n" +
  "  function date(value) {\n" +
  "    value = text(value);\n" +
  "    if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value)) return '';\n" +
  "    var ms = Date.parse(value + 'T00:00:00Z');\n" +
  "    return Number.isFinite(ms) && new Date(ms).toISOString().slice(0,10) === value && value.slice(0,4) !== '0000' ? value : '';\n" +
  "  }\n" +
  "  function recentRequest(pattern) {\n" +
  "    var entries = W.performance && W.performance.getEntriesByType('resource') || [];\n" +
  "    return entries.map(function (entry) {\n" +
  "      try { var url = new URL(entry.name, initialHref); return url.origin === W.location.origin && pattern.test(url.pathname) ? {url:url, time:entry.startTime} : null; }\n" +
  "      catch (_) { return null; }\n" +
  "    }).filter(Boolean).sort(function (a,b) { return b.time-a.time; })[0];\n" +
  "  }\n" +
  "  async function sustech() {\n" +
  "    var originalXn = eitherName('xn','XN'), originalXq = eitherName('xq','XQ');\n" +
  "    var xn = originalXn, xq = originalXq;\n" +
  "    if (!xn && !xq) {\n" +
  "      // Existing vendored SUSTECH script, not the pinned WakeUp login implementation.\n" +
  "      var current = await jsonRequest('/component/querydangqianxnxq', {});\n" +
  "      xn = text(current.XN); xq = text(current.XQ);\n" +
  "    }\n" +
  "    if (/^[0-9]{4}$/.test(xn)) xn += '-' + (Number(xn)+1);\n" +
  "    var years = /^([0-9]{4})-([0-9]{4})$/.exec(xn);\n" +
  "    if (!years || Number(years[2]) !== Number(years[1])+1 || !/^[0-9]+$/.test(xq) || Number(xq) <= 0) throw Error('未取得明确的学年学期，请在课表页面选择学期');\n" +
  "    var result = await jsonRequest('/xszykb/queryxszykbzong', {xn:xn,xq:xq});\n" +
  "    var rows = Array.isArray(result) ? result : Array.isArray(result.content) ? result.content : result.data;\n" +
  "    if (!Array.isArray(rows) || !rows.every(function (row) { return object(row) && (row.KEY === 'bz' || /^xq[1-7]_jc[0-9]+$/.test(text(row.KEY)) && typeof row.SKSJ === 'string'); })) throw Error('课表响应缺少完整课程数组');\n" +
  "    if (eitherName('xn','XN') !== originalXn || eitherName('xq','XQ') !== originalXq) throw Error('采集期间所选学期发生变化');\n" +
  "    if (!originalXn && !originalXq) {\n" +
  "      var check = await jsonRequest('/component/querydangqianxnxq', {});\n" +
  "      var checkXn = text(check.XN); if (/^[0-9]{4}$/.test(checkXn)) checkXn += '-' + (Number(checkXn)+1);\n" +
  "      if (checkXn !== xn || text(check.XQ) !== xq) throw Error('采集期间当前学期发生变化');\n" +
  "    }\n" +
  "    if (eitherName('xn','XN') !== originalXn || eitherName('xq','XQ') !== originalXq) throw Error('采集期间所选学期发生变化');\n" +
  "    finish({ok:true,format:type,data:JSON.stringify(rows),semester:xn+'-'+xq});\n" +
  "  }\n" +
  "  async function shsmu() {\n" +
  "    var current = new URL(initialHref), observed = /\\/Home\\/GetCurriculumTable$/i.test(current.pathname) ? current : null;\n" +
  "    var fromPerformance = !observed;\n" +
  "    if (!observed) { var latest = recentRequest(/\\/Home\\/GetCurriculumTable$/i); observed = latest && latest.url; }\n" +
  "    var controlStart = query('Start'), controlEnd = query('End');\n" +
  "    fromPerformance = fromPerformance && (!controlStart || !controlEnd);\n" +
  "    var rangeStart = controlStart || (observed && observed.searchParams.get('Start')) || '';\n" +
  "    var rangeEnd = controlEnd || (observed && observed.searchParams.get('End')) || '';\n" +
  "    rangeStart = date(rangeStart); rangeEnd = date(rangeEnd);\n" +
  "    if (!rangeStart || !rangeEnd || rangeEnd < rangeStart) throw Error('请在课表页面选择待导入的起止日期，等待课表加载后再导入');\n" +
  "    var marker = /\\/Home\\//i.exec(current.pathname);\n" +
  "    var target = new URL(current.pathname.slice(0,marker.index) + '/Home/GetCurriculumTable', initialHref);\n" +
  "    target.searchParams.set('Start',rangeStart); target.searchParams.set('End',rangeEnd);\n" +
  "    var result = await jsonRequest(target.href);\n" +
  "    if (!object(result) || !Array.isArray(result.list) || !result.list.every(object)) throw Error('课表接口未返回课程列表');\n" +
  "    var checkStart = query('Start'), checkEnd = query('End');\n" +
  "    if (checkStart !== controlStart || checkEnd !== controlEnd) throw Error('采集期间日期范围发生变化');\n" +
  "    if (fromPerformance) {\n" +
  "      var latestAfter = recentRequest(/\\/Home\\/GetCurriculumTable$/i), observedAfter = latestAfter && latestAfter.url;\n" +
  "      if (!observedAfter || observedAfter.pathname !== target.pathname || date(observedAfter.searchParams.get('Start')) !== rangeStart || date(observedAfter.searchParams.get('End')) !== rangeEnd) throw Error('采集期间日期范围发生变化');\n" +
  "    }\n" +
  "    result.sleepyShsmuCapture = true;\n" +
  "    result.rangeStart = rangeStart; result.rangeEnd = rangeEnd;\n" +
  "    // A requested range may be a single displayed week. It does not prove week one.\n" +
  "    delete result.semesterStartDate; delete result.semesterStartBasis;\n" +
  "    finish({ok:true,format:type,data:JSON.stringify(result),requiresSemesterStart:true,calendarBasis:'unknown'});\n" +
  "  }\n" +
  "  function yguSelected() {\n" +
  "    var selected = query('xqjc');\n" +
  "    var url = new URL(initialHref), direct = text(url.searchParams.get('xqjc'));\n" +
  "    var hashQuery = url.hash.indexOf('?') >= 0 ? new URLSearchParams(url.hash.slice(url.hash.indexOf('?')+1)).get('xqjc') : '';\n" +
  "    var values = [selected,direct,text(hashQuery)].filter(Boolean);\n" +
  "    if (values.some(function (value) { return value !== values[0]; })) throw Error('页面学期值不一致，请重新选择学期');\n" +
  "    return values[0] || '';\n" +
  "  }\n" +
  "  async function ygu() {\n" +
  "    var selected = yguSelected();\n" +
  "    var terms = await jsonRequest('/api/jw/xlgl/listR', {}, true);\n" +
  "    if (!object(terms) || text(terms.code) !== '0' || !Array.isArray(terms.data)) throw Error('获取学期列表失败');\n" +
  "    var values = terms.data.map(function (item) { return object(item) ? text(item.xqjc) : ''; });\n" +
  "    if (values.some(function (value) { return !value; }) || new Set(values).size !== values.length) throw Error('学期列表不完整或重复');\n" +
  "    var term = selected || (values.length === 1 ? values[0] : '');\n" +
  "    if (!term || values.indexOf(term) < 0) throw Error('请在课表页面明确选择学期后再导入');\n" +
  "    var user = await jsonRequest('/api/system/user/getInfo');\n" +
  "    if (!object(user) || text(user.code) !== '0' || !object(user.user)) throw Error('获取用户基本信息失败');\n" +
  "    var number = text(user.user.studentsNumber), name = text(user.user.nickName);\n" +
  "    if (!number || !name) throw Error('当前登录信息缺少学生学号或姓名');\n" +
  "    var result = await jsonRequest('/api/jw/kpkglkcb/student', {xm:name,xh:number,xqjc:term}, true);\n" +
  "    if (!object(result) || text(result.code) !== '0' || !Array.isArray(result.data) || !result.data.every(function (day) {\n" +
  "      return object(day) && Array.isArray(day.weekList) && day.weekList.every(function (week) { return object(week) && Array.isArray(week.kcbVoList); });\n" +
  "    })) throw Error('课表接口未返回完整日程数组');\n" +
  "    if (result.xqjc !== undefined && text(result.xqjc) !== term) throw Error('课表响应学期与所选学期不同');\n" +
  "    if (yguSelected() !== selected) throw Error('采集期间所选学期发生变化');\n" +
  "    finish({ok:true,format:type,data:JSON.stringify(result),semester:term});\n" +
  "  }\n" +
  "  function weekValues(doc) {\n" +
  "    var select = doc.querySelector('#zc');\n" +
  "    if (!select) return null;\n" +
  "    var options = Array.prototype.slice.call(select.options || []);\n" +
  "    if (!options.length) throw Error('课表周次列表为空');\n" +
  "    var all = options.filter(function (option) { return /全/.test(text(option.textContent)); });\n" +
  "    if (all.length > 1) throw Error('课表包含多个全部周次选项');\n" +
  "    var chosen = all.length ? all : options;\n" +
  "    var values = chosen.map(function (option) { return text(option.value); });\n" +
  "    if (values.some(function (value) { return !/^-?[0-9]+$/.test(value) || !Number.isSafeInteger(Number(value)) || !all.length && Number(value) <= 0; }) || new Set(values).size !== values.length) throw Error('课表周次列表无效');\n" +
  "    return values;\n" +
  "  }\n" +
  "  async function zju() {\n" +
  "    var form = W.document.querySelector('#kcbForm');\n" +
  "    if (!form || W.document.querySelector('input[type=\"password\"]')) throw Error('请打开研究生课表页面再导入');\n" +
  "    var semester = [query('xnxq'),query('xn'),query('xq')];\n" +
  "    var values = weekValues(W.document), signature = JSON.stringify(values), pages = [];\n" +
  "    if (!values) pages.push(W.document.documentElement.outerHTML);\n" +
  "    else for (var i=0; i<values.length; i++) {\n" +
  "      var url = new URL(initialHref); url.searchParams.set('zc',values[i]);\n" +
  "      var raw = await request(url.href), page = new W.DOMParser().parseFromString(raw,'text/html');\n" +
  "      if (!page.querySelector('#kcbForm') || page.querySelector('input[type=\"password\"]')) throw Error('第'+values[i]+'周未返回课表页面，请重新登录');\n" +
  "      var responseWeeks = weekValues(page);\n" +
  "      if (JSON.stringify(responseWeeks) !== signature) throw Error('采集期间课表周次列表发生变化');\n" +
  "      pages.push(raw);\n" +
  "    }\n" +
  "    if (JSON.stringify(weekValues(W.document)) !== signature) throw Error('采集期间周次列表发生变化');\n" +
  "    if (JSON.stringify([query('xnxq'),query('xn'),query('xq')]) !== JSON.stringify(semester)) throw Error('采集期间所选学期发生变化');\n" +
  "    finish({ok:true,format:type,data:JSON.stringify(pages),requestedWeeks:values || []});\n" +
  "  }\n" +
  "  try { await (type === 'sustech' ? sustech() : type === 'shsmu' ? shsmu() : type === 'ygu' ? ygu() : zju()); }\n" +
  "  catch (error) { fail(text(error && error.message) || '课表读取失败'); }\n" +
  "})();\n" +
  "";

/**
 * Android JwJsonSchoolCapture.kt scriptFor 同构: sustech/shsmu/ygu/zju_post
 * 命中即取 SCRIPT 并替换 __SCHOOL_TYPE__ 占位符。
 */
export function scriptForJson(type: string): string | null {
  const types: string[] = ['sustech', 'shsmu', 'ygu', 'zju_post'];
  if (types.indexOf(type) >= 0) {
    return SCRIPT.split('__SCHOOL_TYPE__').join(type);
  }
  return null;
}
