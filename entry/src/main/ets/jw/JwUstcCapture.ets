/**
 * JwUstcCapture - Android ui/screen/imports/JwUstcCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
import { JwProtocol } from './JwProtocol';

export const FETCH_JS: string =
  "(function(){\n" +
  "  var finished = false, deadline = null, controller = null;\n" +
  "  function finish(result) {\n" +
  "    if (finished) return;\n" +
  "    finished = true;\n" +
  "    if (deadline !== null) clearTimeout(deadline);\n" +
  "    if (controller) controller.abort();\n" +
  "    result.format = 'ustc';\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function fail(message) { finish({ok:false,err:message}); }\n" +
  "  function loginUrl(url) { return /\\/(?:login|ucas-sso|cas|sso)(?:\\/|$)/i.test(url.pathname); }\n" +
  "  function loginDocument(doc) { return !!doc.querySelector('input[type=\"password\"]'); }\n" +
  "  function semesters(doc, live) {\n" +
  "    var choices = [], ids = [], controls = doc.querySelectorAll('select');\n" +
  "    for (var i = 0; i < controls.length; i++) {\n" +
  "      var control = controls[i], options = Array.prototype.slice.call(control.options || []);\n" +
  "      var terms = options.filter(function(option) {\n" +
  "        return /^\\d+$/.test(String(option.value)) && /学期/.test(option.textContent || '');\n" +
  "      });\n" +
  "      if (!terms.length) continue;\n" +
  "      terms.forEach(function(option) { ids.push(String(option.value)); });\n" +
  "      var selected = terms.filter(function(option) { return option.hasAttribute('selected'); });\n" +
  "      var value = String(control.value || ''), index = options.findIndex(function(option) {\n" +
  "        return String(option.value) === value;\n" +
  "      });\n" +
  "      if (live && index >= 0 && terms.indexOf(options[index]) >= 0 &&\n" +
  "          (index > 0 || selected.length === 1 || terms.length === 1)) {\n" +
  "        choices.push(value);\n" +
  "      } else if (selected.length === 1) {\n" +
  "        choices.push(String(selected[0].value));\n" +
  "      } else if (selected.length > 1) {\n" +
  "        throw Error('学期选择不明确，请在课表页重新选择学期');\n" +
  "      } else if (terms.length === 1) {\n" +
  "        choices.push(String(terms[0].value));\n" +
  "      }\n" +
  "    }\n" +
  "    choices = choices.filter(function(value, index, all) { return all.indexOf(value) === index; });\n" +
  "    if (choices.length > 1) throw Error('课表页存在不同的学期选择，请重新选择学期');\n" +
  "    return {id:choices[0] || '', ids:ids};\n" +
  "  }\n" +
  "  (async function(){\n" +
  "    var initial = new URL(window.location.href);\n" +
  "    if (initial.origin !== 'https://jw.ustc.edu.cn' || loginUrl(initial) || loginDocument(window.document)) {\n" +
  "      throw Error('请先在中科大教务完成登录，再打开课表页导入');\n" +
  "    }\n" +
  "    var live = semesters(window.document, true);\n" +
  "    controller = new AbortController();\n" +
  "    deadline = setTimeout(function(){ fail('教务请求超时，请重新导入'); }, 18000);\n" +
  "    async function request(path, redirect) {\n" +
  "      var url = new URL(path, initial.origin);\n" +
  "      var response = await window.fetch(url.href, {method:'GET',credentials:'include',mode:'same-origin',\n" +
  "        redirect:redirect,signal:controller.signal});\n" +
  "      if (finished) throw Error('采集已结束');\n" +
  "      if (!response.ok) throw Error('教务请求失败 HTTP ' + response.status);\n" +
  "      if (!response.url) throw Error('教务响应缺少最终地址');\n" +
  "      var finalUrl = new URL(response.url);\n" +
  "      if (finalUrl.origin !== initial.origin || loginUrl(finalUrl)) throw Error('登录态已失效，请重新登录');\n" +
  "      var text = await response.text();\n" +
  "      if (finished) throw Error('采集已结束');\n" +
  "      return {url:finalUrl,text:text,contentType:response.headers.get('content-type') || ''};\n" +
  "    }\n" +
  "    var index = await request('/for-std/course-table', 'follow');\n" +
  "    var match = index.url.pathname.match(/^\\/for-std\\/course-table\\/(\\d+)\\/?$/);\n" +
  "    if (!match) throw Error('教务没有返回有效学生课表地址');\n" +
  "    if (!/^\\s*</.test(index.text) || !/text\\/html/i.test(index.contentType)) {\n" +
  "      throw Error('教务课表入口响应格式无效');\n" +
  "    }\n" +
  "    var doc = new DOMParser().parseFromString(index.text, 'text/html');\n" +
  "    if (loginDocument(doc)) throw Error('登录态已失效，请重新登录');\n" +
  "    var server = semesters(doc, false), semesterId = live.id || server.id;\n" +
  "    if (!semesterId || server.ids.indexOf(semesterId) < 0) {\n" +
  "      throw Error('未确定学期，请在课表页明确选择学期后导入');\n" +
  "    }\n" +
  "    var studentId = match[1];\n" +
  "    var data = await request('/for-std/course-table/semester/' + semesterId +\n" +
  "      '/print-data/' + studentId + '?weekIndex=', 'error');\n" +
  "    if (/^\\s*</.test(data.text)) throw Error('登录态已失效或教务返回了非课表页面');\n" +
  "    var payload;\n" +
  "    try { payload = JSON.parse(data.text); } catch(e) { throw Error('教务课表 JSON 格式无效'); }\n" +
  "    if (!payload || payload.success === false || payload.code === 401 ||\n" +
  "        !payload.studentTableVm || !Array.isArray(payload.studentTableVm.activities)) {\n" +
  "      throw Error('教务没有返回完整学期课表');\n" +
  "    }\n" +
  "    if (window.location.href !== initial.href || semesters(window.document, true).id !== live.id) {\n" +
  "      throw Error('采集期间页面或学期已改变，请重新导入');\n" +
  "    }\n" +
  "    finish({ok:true,data:data.text,semesterId:semesterId,studentId:studentId});\n" +
  "  })().catch(function(error){ fail(String(error.message || error)); });\n" +
  "})();";

/** Android JwUstcCapture.kt scriptFor 同构: ustc 命中即取 FETCH_JS。 */

export function scriptForUstc(type: string): string | null {
  if (type === JwProtocol.TYPE_USTC) {
    return FETCH_JS;
  }
  return null;
}
