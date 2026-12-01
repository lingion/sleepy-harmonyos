/**
 * JwBuaaCapture - Android ui/screen/imports/JwBuaaCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
import { JwProtocol } from './JwProtocol';

export const FETCH_JS: string =
  "(function(){\n" +
  "  var finished = false;\n" +
  "  var controller = typeof AbortController !== 'undefined' ? new AbortController() : null;\n" +
  "  var deadline = setTimeout(function(){ fail('课表读取超时，请重试'); }, 20000);\n" +
  "  function finish(payload) {\n" +
  "    if (finished) return;\n" +
  "    finished = true;\n" +
  "    clearTimeout(deadline);\n" +
  "    if (controller) controller.abort();\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(payload));\n" +
  "  }\n" +
  "  function fail(message) { finish({ok:false, err:message, format:'buaa'}); }\n" +
  "  function scalar(value) { return typeof value === 'string' || typeof value === 'number' ? String(value).trim() : ''; }\n" +
  "  function object(value) { return value !== null && typeof value === 'object' && !Array.isArray(value); }\n" +
  "  function term(value) {\n" +
  "    var text = scalar(value), code = /^(20[0-9]{2})-(20[0-9]{2})-([1-9])$/.exec(text);\n" +
  "    if (!code) {\n" +
  "      var named = /^(20[0-9]{2})-(20[0-9]{2})学年\\s*第\\s*([一二三四五六七八九1-9])\\s*学期$/.exec(text);\n" +
  "      if (named) code = [text, named[1], named[2], String('一二三四五六七八九'.indexOf(named[3])+1 || Number(named[3]))];\n" +
  "    }\n" +
  "    if (!code || Number(code[2]) !== Number(code[1])+1) throw new Error('已选择的学期格式无法识别');\n" +
  "    return code[1]+'-'+code[2]+'-'+code[3];\n" +
  "  }\n" +
  "  function selectedTerms(W) {\n" +
  "    var values = [], nodes = W.document.querySelectorAll('#kbappTimeXQText,[name=\"termCode\"],#termCode');\n" +
  "    for (var i=0; i<nodes.length; i++) {\n" +
  "      var node = nodes[i], value = scalar(node.value) || scalar(node.getAttribute('value')) || scalar(node.textContent);\n" +
  "      if (value) values.push(term(value));\n" +
  "    }\n" +
  "    var query = new URL(W.location.href).searchParams.getAll('termCode');\n" +
  "    for (var j=0; j<query.length; j++) if (scalar(query[j])) values.push(term(query[j]));\n" +
  "    return values.filter(function(value,index){ return values.indexOf(value) === index; });\n" +
  "  }\n" +
  "  var candidates = [], seen = [];\n" +
  "  function visit(W, depth) {\n" +
  "    if (!W || depth > 8 || seen.indexOf(W) >= 0) return;\n" +
  "    seen.push(W);\n" +
  "    try {\n" +
  "      var location = W.location, host = location.hostname.toLowerCase();\n" +
  "      if ((host === 'buaa.edu.cn' || host.endsWith('.buaa.edu.cn')) && /^https?:$/.test(location.protocol) &&\n" +
  "          location.origin === window.location.origin && /\\/sys\\/homeapp\\//.test(location.pathname)) {\n" +
  "        var terms = selectedTerms(W);\n" +
  "        if (terms.length > 1) throw new Error('页面存在冲突学期，请只保留需要导入的课表');\n" +
  "        if (terms.length === 1) candidates.push({W:W, term:terms[0]});\n" +
  "      }\n" +
  "    } catch(error) {\n" +
  "      // Cross-origin frames are inaccessible. Selected-term validation errors must remain visible.\n" +
  "      if (error && error.message && /学期/.test(error.message)) throw error;\n" +
  "    }\n" +
  "    var frames;\n" +
  "    try { frames = W.frames; } catch(error) { return; }\n" +
  "    for (var i=0; i<frames.length; i++) visit(frames[i], depth+1);\n" +
  "  }\n" +
  "  try {\n" +
  "    visit(window,0);\n" +
  "    if (candidates.length !== 1) throw new Error(candidates.length ? '发现多个课表页面，请只保留需要导入的课表' : '请登录北航教务并打开课表，选择需要导入的学期');\n" +
  "    var selected = candidates[0], W = selected.W;\n" +
  "    var selectedHref = W.location.href;\n" +
  "    function verifySelection() {\n" +
  "      if (finished) throw new Error('采集已结束');\n" +
  "      candidates = []; seen = [];\n" +
  "      visit(window,0);\n" +
  "      if (candidates.length !== 1 || candidates[0].W !== W || candidates[0].term !== selected.term || W.location.href !== selectedHref)\n" +
  "        throw new Error('课表页面或学期已变化，请重新点击导入');\n" +
  "    }\n" +
  "    var prefix = W.location.pathname.indexOf('/jwapp/');\n" +
  "    var path = prefix >= 0 ? W.location.pathname.slice(0,prefix)+'/jwapp/sys/homeapp/api/home/student/getMyScheduleDetail.do' : '../../../sys/homeapp/api/home/student/getMyScheduleDetail.do';\n" +
  "    var url = new URL(path, W.location.href);\n" +
  "    if (url.origin !== W.location.origin) throw new Error('课表地址与当前页面不一致');\n" +
  "    var options = {method:'POST', credentials:'include', mode:'same-origin', redirect:'error',\n" +
  "      headers:{'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8','Accept':'application/json','X-Requested-With':'XMLHttpRequest'},\n" +
  "      body:'termCode='+encodeURIComponent(selected.term)+'&campusCode=&type=term'};\n" +
  "    if (controller) options.signal = controller.signal;\n" +
  "    W.fetch(url.href,options).then(async function(response){\n" +
  "      verifySelection();\n" +
  "      if (!response.ok) throw new Error('课表请求失败 HTTP '+response.status);\n" +
  "      if (response.url && new URL(response.url,url.href).origin !== url.origin) throw new Error('登录状态已变化，请重新登录');\n" +
  "      var text = await response.text();\n" +
  "      verifySelection();\n" +
  "      var result;\n" +
  "      try { result = JSON.parse(text); } catch(error) { throw new Error('课表接口返回不是 JSON，请重新登录'); }\n" +
  "      if (!object(result) || result.success === false || result.success === 'false' || !object(result.datas) || !Array.isArray(result.datas.arrangedList))\n" +
  "        throw new Error('课表响应中没有 arrangedList，请确认学期和登录状态');\n" +
  "      finish({ok:true, data:JSON.stringify(result), xnxq:selected.term, format:'buaa'});\n" +
  "    }).catch(function(error){ fail(String(error && error.message ? error.message : error)); });\n" +
  "  } catch(error) { fail(String(error && error.message ? error.message : error)); }\n" +
  "})();";

/** Android JwBuaaCapture.kt scriptFor 同构: buaa 命中即取 FETCH_JS。 */

export function scriptForBuaa(type: string): string | null {
  if (type === JwProtocol.TYPE_BUAA) {
    return FETCH_JS;
  }
  return null;
}
