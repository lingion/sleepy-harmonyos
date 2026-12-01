/**
 * JwAhuCapture - Android ui/screen/imports/JwAhuCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  function finish(payload) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(payload));\n" +
  "  }\n" +
  "  function fail(message) { throw new Error(message); }\n" +
  "  function id(value) {\n" +
  "    if (typeof value !== 'string' && typeof value !== 'number') return null;\n" +
  "    if (typeof value === 'number' && !Number.isSafeInteger(value)) return null;\n" +
  "    var text = String(value).trim();\n" +
  "    return /^[1-9]\\d*$/.test(text) ? text : null;\n" +
  "  }\n" +
  "  function requiredId(value) {\n" +
  "    var result = id(value);\n" +
  "    if (!result) fail('学期编号无效，请在课表页面重新选择学期后再导入');\n" +
  "    return result;\n" +
  "  }\n" +
  "  function objectId(value) {\n" +
  "    if (!value || typeof value !== 'object' || Array.isArray(value)) return null;\n" +
  "    var keys = ['id', 'semesterId', 'value', 'code'];\n" +
  "    for (var i = 0; i < keys.length; i++) {\n" +
  "      if (Object.prototype.hasOwnProperty.call(value, keys[i])) return requiredId(value[keys[i]]);\n" +
  "    }\n" +
  "    return null;\n" +
  "  }\n" +
  "  function attr(attributes, name) {\n" +
  "    var found = attributes.match(new RegExp('(?:^|\\\\s)' + name + '\\\\s*=\\\\s*(?:\"([^\"]*)\"|\\'([^\\']*)\\'|([^\\\\s>]+))', 'i'));\n" +
  "    return found ? (found[1] !== undefined ? found[1] : found[2] !== undefined ? found[2] : found[3]) : null;\n" +
  "  }\n" +
  "  // Read string literals without evaluating any page script.\n" +
  "  function stringLiteral(text, start) {\n" +
  "    var quote = text[start], result = '';\n" +
  "    if (quote !== '\"' && quote !== \"'\") fail('当前学期数据格式异常');\n" +
  "    for (var i = start + 1; i < text.length; i++) {\n" +
  "      var c = text[i];\n" +
  "      if (c === quote) return {value: result, end: i + 1};\n" +
  "      if (c !== '\\\\') { result += c; continue; }\n" +
  "      c = text[++i];\n" +
  "      var escapes = {n:'\\n', r:'\\r', t:'\\t', b:'\\b', f:'\\f', v:'\\v', '0':'\\0'};\n" +
  "      if (c === 'u' || c === 'x') {\n" +
  "        var size = c === 'u' ? 4 : 2, hex = text.slice(i + 1, i + 1 + size);\n" +
  "        if (!new RegExp('^[0-9a-fA-F]{' + size + '}$').test(hex)) fail('当前学期数据格式异常');\n" +
  "        result += String.fromCharCode(parseInt(hex, 16)); i += size;\n" +
  "      } else if (c === '\\n') {\n" +
  "        continue;\n" +
  "      } else if (c === '\\r') {\n" +
  "        if (text[i + 1] === '\\n') i++;\n" +
  "      } else if (c === undefined) {\n" +
  "        fail('当前学期数据格式异常');\n" +
  "      } else {\n" +
  "        result += Object.prototype.hasOwnProperty.call(escapes, c) ? escapes[c] : c;\n" +
  "      }\n" +
  "    }\n" +
  "    fail('当前学期数据格式异常');\n" +
  "  }\n" +
  "  function balanced(text, start) {\n" +
  "    var depth = 0;\n" +
  "    for (var i = start; i < text.length; i++) {\n" +
  "      var c = text[i];\n" +
  "      if (c === '\"' || c === \"'\") { i = stringLiteral(text, i).end - 1; continue; }\n" +
  "      if (c === '{' || c === '[') depth++;\n" +
  "      if (c === '}' || c === ']') {\n" +
  "        depth--;\n" +
  "        if (depth === 0) return text.slice(start, i + 1);\n" +
  "      }\n" +
  "    }\n" +
  "    fail('学期数据未完整返回，请刷新课表页面后重试');\n" +
  "  }\n" +
  "  function currentObjectId(text) {\n" +
  "    try { return objectId(JSON.parse(text)); } catch (error) {\n" +
  "      // A JS object literal may have unquoted keys or single quoted values.\n" +
  "      // Split only top-level members so a nested object's id cannot win.\n" +
  "      var members = [], start = 1, depth = 0;\n" +
  "      for (var i = 1; i < text.length - 1; i++) {\n" +
  "        var c = text[i];\n" +
  "        if (c === '\"' || c === \"'\") { i = stringLiteral(text, i).end - 1; continue; }\n" +
  "        if (c === '{' || c === '[') depth++;\n" +
  "        if (c === '}' || c === ']') depth--;\n" +
  "        if (c === ',' && depth === 0) { members.push(text.slice(start, i)); start = i + 1; }\n" +
  "      }\n" +
  "      members.push(text.slice(start, -1));\n" +
  "      for (var j = 0; j < members.length; j++) {\n" +
  "        var field = members[j].match(/^\\s*[\"']?(?:id|semesterId|value|code)[\"']?\\s*:\\s*([\\s\\S]*?)\\s*$/);\n" +
  "        if (!field) continue;\n" +
  "        var raw = field[1];\n" +
  "        return requiredId(raw[0] === '\"' || raw[0] === \"'\" ? stringLiteral(raw, 0).value : raw);\n" +
  "      }\n" +
  "      return null;\n" +
  "    }\n" +
  "  }\n" +
  "  function liveSnapshot() {\n" +
  "    if (document.querySelectorAll('#allSemesters').length > 1) fail('课表页面存在多个学期控件，请重新选择学期后再导入');\n" +
  "    var select = document.querySelector('#allSemesters');\n" +
  "    if (!select) return null;\n" +
  "    var selected = [], options = select.selectedOptions || select.options || [];\n" +
  "    for (var i = 0; i < options.length; i++) {\n" +
  "      if (select.selectedOptions || options[i].selected) selected.push(options[i].value);\n" +
  "    }\n" +
  "    return {selected: selected, value: select.value};\n" +
  "  }\n" +
  "  function chooseSemester(html, live) {\n" +
  "    if (live) {\n" +
  "      if (live.selected.length > 1) fail('当前选择了多个学期，请只选择一个学期后再导入');\n" +
  "      var liveValue = live.selected.length === 1 ? live.selected[0] : live.value;\n" +
  "      if (liveValue !== undefined && liveValue !== null && String(liveValue).trim() !== '') return requiredId(liveValue);\n" +
  "    }\n" +
  "    var available = [], selected = [], selectRe = /<select\\b([^>]*)>([\\s\\S]*?)<\\/select>/gi, selectMatch;\n" +
  "    while ((selectMatch = selectRe.exec(html)) !== null) {\n" +
  "      if (attr(selectMatch[1], 'id') !== 'allSemesters') continue;\n" +
  "      var optionRe = /<option\\b([^>]*)>/gi, optionMatch;\n" +
  "      while ((optionMatch = optionRe.exec(selectMatch[2])) !== null) {\n" +
  "        var value = attr(optionMatch[1], 'value');\n" +
  "        if (/(?:^|\\s)selected(?:\\s|=|$)/i.test(optionMatch[1])) selected.push(requiredId(value));\n" +
  "        if (id(value)) available.push(id(value));\n" +
  "      }\n" +
  "    }\n" +
  "    if (selected.length > 1) fail('课表页面返回多个已选学期，请重新选择学期后再导入');\n" +
  "    if (selected.length === 1) return selected[0];\n" +
  "\n" +
  "    var current = [], currentRe = /\\bcurrentSemester[\"']?\\s*[:=]\\s*/g, match;\n" +
  "    while ((match = currentRe.exec(html)) !== null) {\n" +
  "      var tail = html.slice(currentRe.lastIndex), value = null;\n" +
  "      if (/^JSON\\.parse\\s*\\(/.test(tail)) {\n" +
  "        var opening = tail.match(/^JSON\\.parse\\s*\\(\\s*/)[0].length;\n" +
  "        var literal = stringLiteral(tail, opening);\n" +
  "        if (!/^\\s*\\)/.test(tail.slice(literal.end))) fail('当前学期数据格式异常');\n" +
  "        value = objectId(JSON.parse(literal.value));\n" +
  "      } else if (tail[0] === '{') {\n" +
  "        value = currentObjectId(balanced(tail, 0));\n" +
  "      }\n" +
  "      if (!value) fail('当前学期数据缺少有效编号');\n" +
  "      current.push(value);\n" +
  "    }\n" +
  "    var currentIdRe = /\\bcurrentSemesterId[\"']?\\s*[:=]\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s;,}\\])<]+))/g;\n" +
  "    while ((match = currentIdRe.exec(html)) !== null) {\n" +
  "      current.push(requiredId(match[1] !== undefined ? match[1] : match[2] !== undefined ? match[2] : match[3]));\n" +
  "    }\n" +
  "    if (current.length) {\n" +
  "      for (var ci = 1; ci < current.length; ci++) {\n" +
  "        if (current[ci] !== current[0]) fail('当前学期信息不一致，请在课表页面明确选择学期后再导入');\n" +
  "      }\n" +
  "      return current[0];\n" +
  "    }\n" +
  "\n" +
  "    var marked = [], listRe = /\\b(?:allSemesters|semesters)[\"']?\\s*[:=]\\s*/g;\n" +
  "    while ((match = listRe.exec(html)) !== null) {\n" +
  "      if (html[listRe.lastIndex] !== '[') continue;\n" +
  "      var rows = JSON.parse(balanced(html, listRe.lastIndex));\n" +
  "      if (!Array.isArray(rows)) fail('学期列表格式异常');\n" +
  "      for (var ri = 0; ri < rows.length; ri++) {\n" +
  "        var row = rows[ri], rowId = objectId(row);\n" +
  "        if (!rowId) fail('学期列表包含无效编号');\n" +
  "        available.push(rowId);\n" +
  "        if (row.isCurrentSemester === true || row.isCurrent === true || row.current === true || row.status === 'CURRENT') marked.push(rowId);\n" +
  "      }\n" +
  "    }\n" +
  "    if (marked.length > 1) fail('学期列表标记了多个当前学期，请明确选择学期后再导入');\n" +
  "    if (marked.length === 1) return marked[0];\n" +
  "    var unique = available.filter(function(value, index) { return available.indexOf(value) === index; });\n" +
  "    if (unique.length === 1) return unique[0];\n" +
  "    fail('无法唯一确定学期，请在课表页面选择学期后再导入');\n" +
  "  }\n" +
  "  function loginUrl(text) {\n" +
  "    if (!text) return false;\n" +
  "    var url = new URL(text, location.href);\n" +
  "    return /\\/(?:cas(?:\\/login)?|login|sign-?in)(?:\\/|$)/i.test(url.pathname);\n" +
  "  }\n" +
  "  function loginHtml(body) {\n" +
  "    if (!/^\\s*</.test(body) || !/<(?:!doctype|html|form|input)\\b/i.test(body)) return false;\n" +
  "    return (/\\bname\\s*=\\s*[\"']lt[\"']/i.test(body) && /\\bname\\s*=\\s*[\"']execution[\"']/i.test(body))\n" +
  "      || /casloginform|统一身份认证|请重新登录|session timeout|会话已过期/i.test(body)\n" +
  "      || (/<form\\b/i.test(body) && /<input\\b[^>]*\\btype\\s*=\\s*[\"']password[\"']/i.test(body));\n" +
  "  }\n" +
  "  function request(url) {\n" +
  "    return fetch(url, {method:'GET', credentials:'include', redirect:'follow'}).then(function(response) {\n" +
  "      return response.text().then(function(body) {\n" +
  "        var destination = response.headers.get('location') || '';\n" +
  "        if (loginUrl(response.url) || loginUrl(destination) || loginHtml(body)) fail('登录态已失效，请在教务主页重新登录后再试');\n" +
  "        if (!response.ok || response.status < 200 || response.status >= 300) fail('教务请求失败，HTTP ' + response.status);\n" +
  "        if (response.url && new URL(response.url, location.href).origin !== location.origin) fail('教务请求离开当前站点，请返回教务主页后重试');\n" +
  "        return body;\n" +
  "      });\n" +
  "    });\n" +
  "  }\n" +
  "  function validatePrintData(text) {\n" +
  "    var root = JSON.parse(text);\n" +
  "    if (!root || typeof root !== 'object' || Array.isArray(root)) fail('课表接口返回格式异常');\n" +
  "    var tables = [], hasTables = false;\n" +
  "    if (Object.prototype.hasOwnProperty.call(root, 'studentTableVms')) {\n" +
  "      if (!Array.isArray(root.studentTableVms)) fail('课表列表格式异常');\n" +
  "      tables = tables.concat(root.studentTableVms); hasTables = true;\n" +
  "    }\n" +
  "    if (Object.prototype.hasOwnProperty.call(root, 'studentTableVm')) {\n" +
  "      tables.push(root.studentTableVm); hasTables = true;\n" +
  "    }\n" +
  "    if (!hasTables) fail('课表接口未返回课表列表');\n" +
  "    for (var i = 0; i < tables.length; i++) {\n" +
  "      var table = tables[i];\n" +
  "      if (!table || typeof table !== 'object' || Array.isArray(table) || !Array.isArray(table.activities)) fail('课表活动列表格式异常');\n" +
  "    }\n" +
  "  }\n" +
  "  try {\n" +
  "    if (!/(^|\\.)ahu\\.edu\\.cn$/i.test(location.hostname)) fail('请先登录并进入安徽大学教务后再点导入');\n" +
  "    var PREFIX = '__EAMS5_PREFIX__';\n" +
  "    var initialUrl = location.href, initialSelect = document.querySelector('#allSemesters');\n" +
  "    var live = liveSnapshot();\n" +
  "    request(PREFIX + '/for-std/course-table').then(function(html) {\n" +
  "      var semesterId = chooseSemester(html, live);\n" +
  "      return request(PREFIX + '/for-std/course-table/semester/' + semesterId + '/print-data?semesterId=' + semesterId + '&hasExperiment=false');\n" +
  "    }).then(function(text) {\n" +
  "      validatePrintData(text);\n" +
  "      if (location.href !== initialUrl || loginUrl(location.href) || loginHtml(document.body && document.body.innerHTML || '') ||\n" +
  "          document.querySelector('#allSemesters') !== initialSelect || JSON.stringify(liveSnapshot()) !== JSON.stringify(live)) {\n" +
  "        fail('采集期间页面或学期已改变，请重新导入');\n" +
  "      }\n" +
  "      finish({ok:true, data:text, periods:[]});\n" +
  "    }).catch(function(error) { finish({ok:false, err:String(error)}); });\n" +
  "  } catch (error) { finish({ok:false, err:String(error)}); }\n" +
  "})();\n" +
  "";
