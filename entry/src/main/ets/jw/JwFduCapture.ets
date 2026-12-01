/**
 * JwFduCapture - Android ui/screen/imports/JwFduCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const FETCH_JS: string =
  "(function(){\n" +
  "  var finished = false, deadline = null, controller = null;\n" +
  "  function finish(result) {\n" +
  "    if (finished) return;\n" +
  "    finished = true;\n" +
  "    if (deadline !== null) clearTimeout(deadline);\n" +
  "    if (controller) controller.abort();\n" +
  "    result.format = 'fdu';\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function fail(message) { throw Error(message); }\n" +
  "  function own(object, key) { return Object.prototype.hasOwnProperty.call(object, key); }\n" +
  "  function record(value) { return !!value && typeof value === 'object' && !Array.isArray(value); }\n" +
  "  function id(value) {\n" +
  "    if (typeof value !== 'string' && typeof value !== 'number') return '';\n" +
  "    if (typeof value === 'number' && !Number.isSafeInteger(value)) return '';\n" +
  "    var text = String(value).trim();\n" +
  "    return /^[1-9]\\d*$/.test(text) ? text : '';\n" +
  "  }\n" +
  "  function requiredId(value) {\n" +
  "    var result = id(value);\n" +
  "    if (!result) fail('学期编号无效，请在课表页重新选择学期');\n" +
  "    return result;\n" +
  "  }\n" +
  "  function loginUrl(url) {\n" +
  "    return /\\/(?:login|cas|sso|sign-?in|auth)(?:\\/|$)/i.test(url.pathname);\n" +
  "  }\n" +
  "  function loginDocument(doc) { return !!doc.querySelector('input[type=\"password\"]'); }\n" +
  "  function selectionState(doc) {\n" +
  "    return JSON.stringify(Array.prototype.map.call(doc.querySelectorAll('select'), function(control) {\n" +
  "      return {id:control.id || '', name:control.name || '', value:String(control.value || ''),\n" +
  "        selected:Array.prototype.filter.call(control.options || [], function(option) {\n" +
  "          return option.selected;\n" +
  "        }).map(function(option) { return String(option.value); })};\n" +
  "    }));\n" +
  "  }\n" +
  "  function semesterControl(doc, live) {\n" +
  "    var choices = [], available = [];\n" +
  "    Array.prototype.forEach.call(doc.querySelectorAll('#allSemesters'), function(control) {\n" +
  "      var options = Array.prototype.slice.call(control.options || []);\n" +
  "      var selected = options.filter(function(option) { return option.hasAttribute('selected'); });\n" +
  "      if (selected.length > 1 || (control.selectedOptions && control.selectedOptions.length > 1)) {\n" +
  "        fail('课表页选择了多个学期，请只选择一个学期');\n" +
  "      }\n" +
  "      var valid = options.filter(function(option) { return !!id(option.value); });\n" +
  "      valid.forEach(function(option) { available.push(id(option.value)); });\n" +
  "      var value = String(control.value || ''), index = options.findIndex(function(option) {\n" +
  "        return String(option.value) === value;\n" +
  "      });\n" +
  "      if (live && value) {\n" +
  "        requiredId(value);\n" +
  "        if (index < 0) fail('所选学期不在课表页候选中，请重新选择');\n" +
  "        // An implicit first option among several is not evidence of a user choice.\n" +
  "        if (index > 0 || selected.length === 1 || valid.length === 1) choices.push(value);\n" +
  "      } else if (selected.length === 1) {\n" +
  "        choices.push(requiredId(selected[0].value));\n" +
  "      } else if (valid.length === 1) {\n" +
  "        choices.push(id(valid[0].value));\n" +
  "      }\n" +
  "    });\n" +
  "    choices = choices.filter(function(value, index) { return choices.indexOf(value) === index; });\n" +
  "    if (choices.length > 1) fail('课表页存在不同的学期选择，请重新选择学期');\n" +
  "    return {id:choices[0] || '', ids:available};\n" +
  "  }\n" +
  "  // Decode only a quoted literal; never execute a script from the school page.\n" +
  "  function quoted(text, start) {\n" +
  "    var quote = text[start], result = '';\n" +
  "    if (quote !== '\"' && quote !== \"'\") fail('学期列表格式异常');\n" +
  "    for (var i = start + 1; i < text.length; i++) {\n" +
  "      var c = text[i];\n" +
  "      if (c === quote) return {value:result, end:i + 1};\n" +
  "      if (c === '\\n' || c === '\\r') fail('学期列表格式异常');\n" +
  "      if (c !== '\\\\') { result += c; continue; }\n" +
  "      c = text[++i];\n" +
  "      var escapes = {n:'\\n', r:'\\r', t:'\\t', b:'\\b', f:'\\f', v:'\\v', '0':'\\0'};\n" +
  "      if (c === 'u' || c === 'x') {\n" +
  "        var size = c === 'u' ? 4 : 2, hex = text.slice(i + 1, i + 1 + size);\n" +
  "        if (!new RegExp('^[0-9a-fA-F]{' + size + '}$').test(hex)) fail('学期列表格式异常');\n" +
  "        result += String.fromCharCode(parseInt(hex, 16)); i += size;\n" +
  "      } else if (c === '\\n') {\n" +
  "        continue;\n" +
  "      } else if (c === '\\r') {\n" +
  "        if (text[i + 1] === '\\n') i++;\n" +
  "      } else if (c === undefined) {\n" +
  "        fail('学期列表格式异常');\n" +
  "      } else {\n" +
  "        result += own(escapes, c) ? escapes[c] : c;\n" +
  "      }\n" +
  "    }\n" +
  "    fail('学期列表未完整返回');\n" +
  "  }\n" +
  "  function semesterRows(doc) {\n" +
  "    var rows = {}, ids = [];\n" +
  "    Array.prototype.forEach.call(doc.querySelectorAll('script'), function(script) {\n" +
  "      var text = script.textContent || '', pattern = /\\bvar\\s+semesters\\s*=\\s*JSON\\.parse\\s*\\(\\s*/g, match;\n" +
  "      while ((match = pattern.exec(text)) !== null) {\n" +
  "        var literal = quoted(text, pattern.lastIndex);\n" +
  "        if (!/^\\s*\\)\\s*;/.test(text.slice(literal.end))) fail('学期列表格式异常');\n" +
  "        var list;\n" +
  "        try { list = JSON.parse(literal.value); } catch (error) { fail('学期列表 JSON 格式异常'); }\n" +
  "        if (!Array.isArray(list)) fail('学期列表格式异常');\n" +
  "        list.forEach(function(row) {\n" +
  "          if (!record(row)) fail('学期列表格式异常');\n" +
  "          var key = requiredId(row.id);\n" +
  "          if (own(rows, key) && rows[key].startDate !== row.startDate) fail('同一学期的开学日期不一致');\n" +
  "          rows[key] = row; ids.push(key);\n" +
  "        });\n" +
  "        pattern.lastIndex = literal.end;\n" +
  "      }\n" +
  "    });\n" +
  "    return {rows:rows, ids:ids};\n" +
  "  }\n" +
  "  function openingDate(value) {\n" +
  "    if (typeof value !== 'string' || !/^\\d{4}-\\d{2}-\\d{2}$/.test(value)) return '';\n" +
  "    var parts = value.split('-').map(Number), date = new Date(Date.UTC(parts[0], parts[1] - 1, parts[2]));\n" +
  "    if (date.getUTCFullYear() !== parts[0] || date.getUTCMonth() !== parts[1] - 1 ||\n" +
  "        date.getUTCDate() !== parts[2] || date.getUTCDay() !== 0) return '';\n" +
  "    // JWGL's Sunday starts its week. Sleepy's week one begins the following Monday.\n" +
  "    date.setUTCDate(date.getUTCDate() + 1);\n" +
  "    var result = date.toISOString().slice(0, 10);\n" +
  "    return /^\\d{4}-\\d{2}-\\d{2}$/.test(result) ? result : '';\n" +
  "  }\n" +
  "  function validate(text, undergraduate) {\n" +
  "    if (/^\\s*</.test(text)) fail('登录态已失效或教务返回了非课表页面，请重新登录');\n" +
  "    var root;\n" +
  "    try { root = JSON.parse(text); } catch (error) { fail('教务课表 JSON 格式无效'); }\n" +
  "    if (!record(root) || root.success === false || root.code === 401 || root.code === '401' ||\n" +
  "        root.code === 403 || root.code === '403') fail('教务没有返回完整课表');\n" +
  "    if (undergraduate) {\n" +
  "      if (own(root, 'results') || !Array.isArray(root.studentTableVms) ||\n" +
  "          !record(root.studentTableVms[0]) || !Array.isArray(root.studentTableVms[0].activities)) {\n" +
  "        fail('本科课表信封无效，请确认已打开本科课表页');\n" +
  "      }\n" +
  "    } else {\n" +
  "      if (own(root, 'studentTableVms') || own(root, 'studentTableVm') || !Array.isArray(root.results) ||\n" +
  "          (root.results.length && !root.results.some(function(row) {\n" +
  "            return record(row) && ['KCMC','ZCBH','XQ','KSJCDM'].every(function(key) { return own(row, key); });\n" +
  "          }))) fail('研究生课表信封无效，请确认已打开研究生课表页');\n" +
  "    }\n" +
  "  }\n" +
  "  (async function(){\n" +
  "    var initial = new URL(window.location.href);\n" +
  "    var undergraduate = initial.origin === 'https://fdjwgl.fudan.edu.cn';\n" +
  "    var postgraduate = initial.origin === 'http://yjsxk.fudan.edu.cn' ||\n" +
  "      initial.origin === 'http://yjsxktest.fudan.sh.cn';\n" +
  "    if ((!undergraduate && !postgraduate) || initial.username || initial.password ||\n" +
  "        loginUrl(initial) || loginDocument(window.document)) {\n" +
  "      fail('请先在复旦本科或研究生教务完成登录，再打开课表页导入');\n" +
  "    }\n" +
  "    var initialSelection = selectionState(window.document);\n" +
  "    var live = undergraduate ? semesterControl(window.document, true) : null;\n" +
  "    controller = new AbortController();\n" +
  "    deadline = setTimeout(function(){ finish({ok:false,err:'教务请求超时，请重新导入'}); }, 18000);\n" +
  "    async function request(path) {\n" +
  "      var url = new URL(path, initial.origin);\n" +
  "      var response = await window.fetch(url.href, {method:'GET', credentials:'include', mode:'same-origin',\n" +
  "        redirect:'error', signal:controller.signal});\n" +
  "      if (finished) fail('采集已结束');\n" +
  "      if (!response.ok || response.status < 200 || response.status >= 300) fail('教务请求失败 HTTP ' + response.status);\n" +
  "      if (!response.url) fail('教务响应缺少最终地址');\n" +
  "      var finalUrl = new URL(response.url);\n" +
  "      if (finalUrl.origin !== initial.origin || loginUrl(finalUrl) || response.redirected ||\n" +
  "          response.headers.get('location') || finalUrl.href !== url.href) {\n" +
  "        fail('教务响应离开课表接口或登录态已失效，请重新登录');\n" +
  "      }\n" +
  "      var text = await response.text();\n" +
  "      if (finished) fail('采集已结束');\n" +
  "      return {text:text, contentType:response.headers.get('content-type') || ''};\n" +
  "    }\n" +
  "    var semesterId = '', sourceStartDate = '', startDate = '', data;\n" +
  "    if (undergraduate) {\n" +
  "      var index = await request('/student/for-std/course-table');\n" +
  "      if (!/^\\s*</.test(index.text) || !/text\\/html/i.test(index.contentType)) fail('本科课表入口响应格式无效');\n" +
  "      var doc = new DOMParser().parseFromString(index.text, 'text/html');\n" +
  "      if (loginDocument(doc)) fail('登录态已失效，请重新登录');\n" +
  "      var server = semesterControl(doc, false), metadata = semesterRows(doc);\n" +
  "      var available = server.ids.concat(metadata.ids).filter(function(value, index, all) { return all.indexOf(value) === index; });\n" +
  "      semesterId = live.id || server.id || (available.length === 1 ? available[0] : '');\n" +
  "      if (!semesterId || available.indexOf(semesterId) < 0 ||\n" +
  "          (metadata.ids.length && metadata.ids.indexOf(semesterId) < 0)) {\n" +
  "        fail('无法唯一确定学期，请在本科课表页明确选择学期后导入');\n" +
  "      }\n" +
  "      var row = metadata.rows[semesterId];\n" +
  "      sourceStartDate = row && typeof row.startDate === 'string' ? row.startDate : '';\n" +
  "      startDate = openingDate(sourceStartDate);\n" +
  "      data = await request('/student/for-std/course-table/semester/' + semesterId + '/print-data');\n" +
  "    } else {\n" +
  "      // The source establishes no semester query or opening date for this PG interface.\n" +
  "      data = await request('/yjsxkapp/sys/xsxkappfudan/xsxkCourse/loadKbxx.do?_=' + Date.now());\n" +
  "    }\n" +
  "    validate(data.text, undergraduate);\n" +
  "    if (window.location.href !== initial.href || selectionState(window.document) !== initialSelection ||\n" +
  "        loginDocument(window.document)) fail('采集期间页面或学期已改变，请重新导入');\n" +
  "    finish({ok:true, data:data.text, variant:undergraduate ? 'undergraduate' : 'postgraduate',\n" +
  "      semesterId:semesterId, sourceStartDate:sourceStartDate, startDate:startDate, periods:[]});\n" +
  "  })().catch(function(error){ finish({ok:false,err:String(error.message || error)}); });\n" +
  "})();";
