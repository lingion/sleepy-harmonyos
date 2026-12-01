/**
 * JwCfNewFetchJs - Android ui/screen/imports/JwCfNewFetchJs.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const CF_NEW_FETCH_JS: string =
  "(function(){\n" +
  "  var finished = false;\n" +
  "  var controller = typeof AbortController !== 'undefined' ? new AbortController() : null;\n" +
  "  var deadline = setTimeout(function(){ fail('TIMEOUT', '课表读取超时，请重试'); }, 20000);\n" +
  "  function finish(payload){\n" +
  "    if (finished) return;\n" +
  "    finished = true;\n" +
  "    clearTimeout(deadline);\n" +
  "    if (controller) controller.abort();\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(payload));\n" +
  "  }\n" +
  "  function fail(kind, err){\n" +
  "    finish({\n" +
  "      ok:false, kind:kind, err:err||'', format:'cf_new'\n" +
  "    });\n" +
  "  }\n" +
  "  function ok(data, startDate, periods){\n" +
  "    finish({\n" +
  "      ok:true, data:data, startDate:startDate||'', periods:periods||[], format:'cf_new'\n" +
  "    });\n" +
  "  }\n" +
  "  function fetchText(url, options){\n" +
  "    if (finished) return Promise.reject(new Error('采集已结束'));\n" +
  "    if (controller) options.signal = controller.signal;\n" +
  "    return W.fetch(url, options).then(function(r){\n" +
  "      if (!r.ok) throw new Error('课表请求失败 HTTP ' + r.status);\n" +
  "      return r.text();\n" +
  "    });\n" +
  "  }\n" +
  "  function courseRows(text){\n" +
  "    var res = JSON.parse(text);\n" +
  "    if (!res || typeof res.code !== 'number' || res.code < 0 || !Array.isArray(res.data)) {\n" +
  "      throw new Error('课表接口未返回有效课程数组');\n" +
  "    }\n" +
  "    return res.data;\n" +
  "  }\n" +
  "  function postForm(url, params){\n" +
  "    var body = Object.keys(params).map(function(k){\n" +
  "      return encodeURIComponent(k) + '=' + encodeURIComponent(params[k]);\n" +
  "    }).join('&');\n" +
  "    return fetchText(url, {\n" +
  "      method:'POST',\n" +
  "      credentials:'include',\n" +
  "      headers:{\n" +
  "        'X-Requested-With':'XMLHttpRequest',\n" +
  "        'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8'\n" +
  "      },\n" +
  "      body: body\n" +
  "    });\n" +
  "  }\n" +
  "  function addDays(iso, n){\n" +
  "    var p = iso.split('-');\n" +
  "    var d = new Date(parseInt(p[0],10), parseInt(p[1],10)-1, parseInt(p[2],10));\n" +
  "    d.setDate(d.getDate() + n);\n" +
  "    var mm = ('0' + (d.getMonth()+1)).slice(-2);\n" +
  "    var dd = ('0' + d.getDate()).slice(-2);\n" +
  "    return d.getFullYear() + '-' + mm + '-' + dd;\n" +
  "  }\n" +
  "  function findTargetWin(win, depth){\n" +
  "    if (!win || depth > 8) return null;\n" +
  "    var p = '';\n" +
  "    try { p = win.location.pathname || ''; } catch(e) { return null; }\n" +
  "    if (p.indexOf('/new/student/xsgrkb') >= 0) return win;\n" +
  "    for (var i = 0; i < win.frames.length; i++) {\n" +
  "      var found = findTargetWin(win.frames[i], depth + 1);\n" +
  "      if (found) return found;\n" +
  "    }\n" +
  "    return null;\n" +
  "  }\n" +
  "  function findHtmlTable(win, depth){\n" +
  "    if (!win || depth > 8) return null;\n" +
  "    try {\n" +
  "      var tips = win.document.querySelectorAll('[lay-tips]');\n" +
  "      for (var ti = 0; ti < tips.length; ti++) {\n" +
  "        if ((tips[ti].getAttribute('lay-tips') || '').indexOf('上课任务[') >= 0) {\n" +
  "          return win.document.documentElement.outerHTML;\n" +
  "        }\n" +
  "      }\n" +
  "      for (var fi = 0; fi < win.frames.length; fi++) {\n" +
  "        var html = findHtmlTable(win.frames[fi], depth + 1);\n" +
  "        if (html) return html;\n" +
  "      }\n" +
  "    } catch(e) {}\n" +
  "    return null;\n" +
  "  }\n" +
  "  try {\n" +
  "    var html = findHtmlTable(window, 0);\n" +
  "    if (html) { ok(html, '', []); return; }\n" +
  "    // 课表页嵌在 main.page 的同源 iframe 里 — 下钻找课表 window, 顶层不在课表页属正常\n" +
  "    var W = findTargetWin(window, 0);\n" +
  "    if (!W) {\n" +
  "      fail('NOT_ON_TIMETABLE', '请先进入个人课表页(未找到 /new/student/xsgrkb 页面框架)');\n" +
  "      return;\n" +
  "    }\n" +
  "\n" +
  "    // 0. 节次时间: 页面 businessHours = $.parseJSON('[…]') — 传输层透传\n" +
  "    var periods = [];\n" +
  "    try {\n" +
  "      var bh = W.document.documentElement.innerHTML.match(/businessHours\\s*=\\s*\\$\\.parseJSON\\('([\\s\\S]*?)'\\)/);\n" +
  "      if (!bh) bh = W.document.documentElement.innerHTML.match(/businessHours\\s*=\\s*(\\[\\{[\\s\\S]*?\\}\\])\\s*[;,]/);\n" +
  "      if (bh) {\n" +
  "        var bhArr = JSON.parse(bh[1]);\n" +
  "        for (var bi = 0; bi < bhArr.length; bi++) {\n" +
  "          periods.push({\n" +
  "            node: parseInt(bhArr[bi].jcdm, 10),\n" +
  "            start: String(bhArr[bi].qssj || '').substring(0, 5),\n" +
  "            end: String(bhArr[bi].jssj || '').substring(0, 5)\n" +
  "          });\n" +
  "        }\n" +
  "        periods.sort(function(a,b){ return a.node - b.node; });\n" +
  "      }\n" +
  "    } catch(e) { periods = []; }\n" +
  "\n" +
  "    // 1. 学期: frame URL ?xnxqdm= → frame DOM #xnxqdm → GET week.page 抠 select (selected 优先)\n" +
  "    new Promise(function(resolve, reject){\n" +
  "      // 课表 frame URL 自带 xnxqdm (week.page?xnxqdm=202601) — 最直接\n" +
  "      var qm = W.location.search.match(/[?&]xnxqdm=([^&]+)/);\n" +
  "      if (qm) { resolve(decodeURIComponent(qm[1])); return; }\n" +
  "      var sel = W.document.querySelector('#xnxqdm');\n" +
  "      if (sel && sel.value) { resolve(String(sel.value).trim()); return; }\n" +
  "      fetchText('/new/student/xsgrkb/week.page', {credentials:'include'})\n" +
  "        .then(function(html){\n" +
  "          var block = (html.match(/<select[^>]*id=[\"']xnxqdm[\"'][^>]*>([\\s\\S]*?)<\\/select>/i) || [])[1] || '';\n" +
  "          var optRe = /<option[^>]*value=[\"']([^\"']*)[\"'][^>]*>/gi;\n" +
  "          var m, selected = '', first = '';\n" +
  "          while ((m = optRe.exec(block)) !== null) {\n" +
  "            if (!first) first = m[1];\n" +
  "            if (/\\bselected\\b/i.test(m[0])) { selected = m[1]; break; }\n" +
  "          }\n" +
  "          var term = selected || first;\n" +
  "          if (!term) reject(new Error('未取到学期列表(xnxqdm), 请在个人课表页停留后再点导入'));\n" +
  "          else resolve(term);\n" +
  "        })\n" +
  "        .catch(function(e){ reject(e); });\n" +
  "    }).then(function(xnxqdm){\n" +
  "      // 2. 第一周周一 (开学日): getDatesOfWeek zc=1 里 xqmc=='1' 的 rq\n" +
  "      return postForm('/new/xlxx/getDatesOfWeek', {xnxqdm: xnxqdm, zc: '1'})\n" +
  "        .then(function(text){\n" +
  "          var base = '';\n" +
  "          try {\n" +
  "            var arr = JSON.parse(text);\n" +
  "            for (var di = 0; di < arr.length; di++) {\n" +
  "              if (String(arr[di].xqmc) === '1') { base = String(arr[di].rq || ''); break; }\n" +
  "            }\n" +
  "          } catch(e) {}\n" +
  "          return base;\n" +
  "        })\n" +
  "        .catch(function(){ return ''; })\n" +
  "        .then(function(base){\n" +
  "          // 3. Use the timetable's explicit week options; absence is not a 22-week semester.\n" +
  "          var weekSelect = W.document.querySelector('#zc');\n" +
  "          if (!weekSelect || !weekSelect.options) {\n" +
  "            fail('WEEK_RANGE_UNAVAILABLE', '未取得本学期周次列表，请等待个人课表页加载完成后重试');\n" +
  "            return;\n" +
  "          }\n" +
  "          var weekNums = [];\n" +
  "          for (var wi = 0; wi < weekSelect.options.length; wi++) {\n" +
  "            var rawWeek = String(weekSelect.options[wi].value).trim();\n" +
  "            if (rawWeek === '' || rawWeek === '0') continue;\n" +
  "            if (!/^[0-9]+$/.test(rawWeek) || Number(rawWeek) < 1 || Number(rawWeek) > 366) {\n" +
  "              fail('WEEK_RANGE_UNAVAILABLE', '课表周次列表包含无法识别的值，请重新打开个人课表页');\n" +
  "              return;\n" +
  "            }\n" +
  "            var week = Number(rawWeek);\n" +
  "            if (weekNums.indexOf(week) < 0) weekNums.push(week);\n" +
  "          }\n" +
  "          if (weekNums.length === 0) {\n" +
  "            fail('WEEK_RANGE_UNAVAILABLE', '个人课表页尚未提供本学期周次列表');\n" +
  "            return;\n" +
  "          }\n" +
  "          weekNums.sort(function(a,b){ return a-b; });\n" +
  "          var jobs = weekNums.map(function(w){\n" +
  "            var p = {xnxqdm: xnxqdm, zc: String(w)};\n" +
  "            if (base) {\n" +
  "              p.d1 = addDays(base, 7 * (w - 1)) + ' 00:00:00';\n" +
  "              p.d2 = addDays(base, 7 * w) + ' 00:00:00';\n" +
  "            }\n" +
  "            return postForm('/new/student/xsgrkb/getCalendarWeekDatas', p)\n" +
  "              .then(function(text){ return {week: w, rows: courseRows(text)}; });\n" +
  "          });\n" +
  "          return Promise.all(jobs)\n" +
  "            .then(function(good){\n" +
  "              if (good.length === 0) {\n" +
  "                fail('SESSION_EXPIRED', '课表接口无有效响应, 请确认已登录教务并进入个人课表页后再点导入');\n" +
  "                return;\n" +
  "              }\n" +
  "              ok(JSON.stringify({\n" +
  "                sleepyCfNtss: true,\n" +
  "                xnxqdm: xnxqdm,\n" +
  "                requestedWeeks: weekNums,\n" +
  "                weeks: good,\n" +
  "                periods: periods\n" +
  "              }), base, periods);\n" +
  "            });\n" +
  "        });\n" +
  "    }).catch(function(e){\n" +
  "      fail('FORMAT_ERROR', String(e));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    fail('FORMAT_ERROR', String(err));\n" +
  "  }\n" +
  "})();\n" +
  "";
