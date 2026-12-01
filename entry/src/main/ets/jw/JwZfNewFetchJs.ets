/**
 * JwZfNewFetchJs - Android ui/screen/imports/JwZfNewFetchJs.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const ZF_NEW_FETCH_JS: string =
  "(function(){\n" +
  "  // Hosts whose timetable query enforces per-request validation (e.g. slider/token)\n" +
  "  // and rejects replayed fetch() calls. Always reuse the page's own verified XHR.\n" +
  "  var PASSIVE_CAPTURE_HOSTS = ['jwgl.qdc.edu.cn'];\n" +
  "  var OPTIONAL_FILTER_FIELDS = ['xsdm', 'kclbdm', 'kclxdm'];\n" +
  "  var KB_ENDPOINT_SUFFIX = '/kbcx/xskbcx_cxXsgrkb.html';\n" +
  "\n" +
  "  function fail(kind, err){\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({\n" +
  "      ok:false, kind:kind, err:err||'', format:'zf_new'\n" +
  "    }));\n" +
  "  }\n" +
  "  function ok(data, xnm, xqm, empty){\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({\n" +
  "      ok:true, data:data, xnm:xnm, xqm:xqm, emptySemester:!!empty, format:'zf_new'\n" +
  "    }));\n" +
  "  }\n" +
  "  function isPassiveCaptureHost(hostname){\n" +
  "    var h = String(hostname || '').toLowerCase();\n" +
  "    for (var i = 0; i < PASSIVE_CAPTURE_HOSTS.length; i++) {\n" +
  "      if (h === PASSIVE_CAPTURE_HOSTS[i]) return true;\n" +
  "    }\n" +
  "    return false;\n" +
  "  }\n" +
  "  function findKbList(obj, depth){\n" +
  "    if (depth > 5 || !obj || typeof obj !== 'object') return null;\n" +
  "    if (Array.isArray(obj)) {\n" +
  "      for (var i = 0; i < obj.length; i++) {\n" +
  "        var r = findKbList(obj[i], depth + 1);\n" +
  "        if (r) return r;\n" +
  "      }\n" +
  "      return null;\n" +
  "    }\n" +
  "    if (obj.kbList && Array.isArray(obj.kbList)) return obj.kbList;\n" +
  "    for (var k in obj) {\n" +
  "      var r = findKbList(obj[k], depth + 1);\n" +
  "      if (r) return r;\n" +
  "    }\n" +
  "    return null;\n" +
  "  }\n" +
  "  function readDomField(id){\n" +
  "    var el = document.querySelector('#' + id);\n" +
  "    if (!el || el.value == null) return null;\n" +
  "    return String(el.value).trim();\n" +
  "  }\n" +
  "  function captureRecordedTimetable(targetTerm){\n" +
  "    // Reuse the latest verified XHR response recorded by DIAGNOSTIC_NETWORK_INSTALL_JS.\n" +
  "    var xnm = targetTerm && targetTerm.xnm ? String(targetTerm.xnm).trim() : (readDomField('xnm') || '');\n" +
  "    var xqm = targetTerm && targetTerm.xqm ? String(targetTerm.xqm).trim() : (readDomField('xqm') || '');\n" +
  "    if (!xnm || !xqm) return null;\n" +
  "\n" +
  "    var filters = [];\n" +
  "    for (var f = 0; f < OPTIONAL_FILTER_FIELDS.length; f++) {\n" +
  "      var name = OPTIONAL_FILTER_FIELDS[f];\n" +
  "      var val = readDomField(name);\n" +
  "      if (val !== null) filters.push({name: name, value: val});\n" +
  "    }\n" +
  "\n" +
  "    var records = window.__sleepyDiagNetworkRecords || [];\n" +
  "    var frameTiers = ['top', 'frame'];\n" +
  "    for (var tier = 0; tier < frameTiers.length; tier++) {\n" +
  "      var wantedFrame = frameTiers[tier];\n" +
  "      for (var i = records.length - 1; i >= 0; i--) {\n" +
  "        var record = records[i];\n" +
  "        if (!record || record.source !== 'xhr' || record.frame !== wantedFrame || record.method !== 'POST') continue;\n" +
  "        var url;\n" +
  "        try { url = new URL(record.url, location.href); } catch(e) { continue; }\n" +
  "        if (url.origin !== location.origin || url.pathname.indexOf(KB_ENDPOINT_SUFFIX) < 0) continue;\n" +
  "        var reqParams = new URLSearchParams(record.requestBody || '');\n" +
  "        if (reqParams.has('kzlx') && reqParams.get('kzlx') !== 'ck') continue;\n" +
  "        if ((reqParams.get('xnm') || '').trim() !== xnm || (reqParams.get('xqm') || '').trim() !== xqm) continue;\n" +
  "        var filtersMatch = true;\n" +
  "        for (var j = 0; j < filters.length; j++) {\n" +
  "          if ((reqParams.get(filters[j].name) || '').trim() !== filters[j].value) {\n" +
  "            filtersMatch = false;\n" +
  "            break;\n" +
  "          }\n" +
  "        }\n" +
  "        if (!filtersMatch) continue;\n" +
  "        if (record.status !== 200) return null;\n" +
  "        try {\n" +
  "          var data = JSON.parse(record.responseBody);\n" +
  "          var kbList = findKbList(data, 0);\n" +
  "          if (kbList) {\n" +
  "            return {kbList: kbList, xnm: xnm, xqm: xqm, empty: kbList.length === 0};\n" +
  "          }\n" +
  "        } catch(e) {}\n" +
  "        return null;\n" +
  "      }\n" +
  "    }\n" +
  "    return null;\n" +
  "  }\n" +
  "\n" +
  "  try {\n" +
  "    if (isPassiveCaptureHost(location.hostname)) {\n" +
  "      var captured = captureRecordedTimetable(null);\n" +
  "      if (captured) {\n" +
  "        ok(JSON.stringify({kbList:captured.kbList}), captured.xnm, captured.xqm, captured.empty);\n" +
  "      } else {\n" +
  "        fail('NOT_ON_TIMETABLE', '请在学生课表页点击查询，按页面提示完成验证，等课表显示后再导入');\n" +
  "      }\n" +
  "      return;\n" +
  "    }\n" +
  "    var path = location.pathname;\n" +
  "    // T5+/2026-09 新版正方: 旧版路径前缀 /jwglxt/, 新版 (广东医科等) 直接 /kbcx/, WebVPN 改写为 /http/<hex>/\n" +
  "    var onJwglxt = path.indexOf('/jwglxt/') >= 0;\n" +
  "    var onKbcx = path.indexOf('/kbcx/') >= 0;\n" +
  "    var onHttpHex = /\\/http\\/[0-9a-f]{4,8}\\//.test(path);\n" +
  "    if (!onJwglxt && !onKbcx && !onHttpHex) {\n" +
  "      fail('NOT_ON_TIMETABLE', '请先导航到个人课表页(地址应含 /jwglxt/ 或 /kbcx/)');\n" +
  "      return;\n" +
  "    }\n" +
  "    // 推导接口前缀: WebVPN/老 jwglxt = '/jwglxt'; 新版裸 /kbcx/ = '' (path 自带 /kbcx/)\n" +
  "    var pathPrefix = onJwglxt || onHttpHex ? '/jwglxt' : '';\n" +
  "\n" +
  "    var search = location.search.substring(1);\n" +
  "    var params = {};\n" +
  "    search.split('&').forEach(function(p){\n" +
  "      if (!p) return;\n" +
  "      var kv = p.split('=');\n" +
  "      params[kv[0]] = decodeURIComponent(kv[1] || '');\n" +
  "    });\n" +
  "    var gnmkdm = params['gnmkdm'] || 'N2151';\n" +
  "\n" +
  "    function pickTerm(){\n" +
  "      return new Promise(function(resolve, reject){\n" +
  "        if (params['xnm'] && params['xqm']) { resolve({xnm:params['xnm'], xqm:params['xqm']}); return; }\n" +
  "        var sel = document.querySelector('#xnm');\n" +
  "        var sel2 = document.querySelector('#xqm');\n" +
  "        if (sel && sel.value && sel2 && sel2.value) {\n" +
  "          resolve({xnm:String(sel.value).trim(), xqm:String(sel2.value).trim()});\n" +
  "          return;\n" +
  "        }\n" +
  "        var idxPath = pathPrefix + '/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=' + encodeURIComponent(gnmkdm) + '&layout=default';\n" +
  "        fetch(idxPath, {credentials:'include', headers:{'X-Requested-With':'XMLHttpRequest'}})\n" +
  "          .then(function(r){ return r.text(); })\n" +
  "          .then(function(html){\n" +
  "            var optRe = /<option\\b([^>]*)>([^<]*)<\\/option>/gi;\n" +
  "            function parse(block){\n" +
  "              var arr=[], defIdx=-1, m;\n" +
  "              while ((m = optRe.exec(block)) !== null) {\n" +
  "                var attrs = m[1] || '';\n" +
  "                var valueMatch = attrs.match(/\\bvalue=[\"']([^\"']*)[\"']/i);\n" +
  "                if (!valueMatch) continue;\n" +
  "                arr.push({value:valueMatch[1], text:m[2]||valueMatch[1]});\n" +
  "                if (/\\bselected(?:\\s*=\\s*[\"'][^\"']*[\"'])?/i.test(attrs)) defIdx = arr.length - 1;\n" +
  "              }\n" +
  "              if (defIdx < 0) {\n" +
  "                for (var i=0;i<arr.length;i++) {\n" +
  "                  if (arr[i].value) { defIdx = i; break; }\n" +
  "                }\n" +
  "              }\n" +
  "              return {options:arr, defaultIndex:defIdx};\n" +
  "            }\n" +
  "            var xBlock = (html.match(/<select[^>]*id=[\"']xnm[\"'][^>]*>([\\s\\S]*?)<\\/select>/i)||[])[1]||'';\n" +
  "            var qBlock = (html.match(/<select[^>]*id=[\"']xqm[\"'][^>]*>([\\s\\S]*?)<\\/select>/i)||[])[1]||'';\n" +
  "            var xData = parse(xBlock);\n" +
  "            var qData = parse(qBlock);\n" +
  "            if (xData.defaultIndex < 0 || qData.defaultIndex < 0) {\n" +
  "              throw new Error('页面未提供可用学期');\n" +
  "            }\n" +
  "            resolve({\n" +
  "              xnm:xData.options[xData.defaultIndex].value,\n" +
  "              xqm:qData.options[qData.defaultIndex].value\n" +
  "            });\n" +
  "          })\n" +
  "          .catch(function(e){ reject(e); });\n" +
  "      });\n" +
  "    }\n" +
  "\n" +
  "    function req(url, method, body){\n" +
  "      var opts = {\n" +
  "        method: method,\n" +
  "        credentials: 'include',\n" +
  "        headers: {\n" +
  "          'X-Requested-With': 'XMLHttpRequest',\n" +
  "          'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8'\n" +
  "        }\n" +
  "      };\n" +
  "      if (body) opts.body = body;\n" +
  "      return fetch(url, opts).then(function(r){ return r.text(); });\n" +
  "    }\n" +
  "\n" +
  "    pickTerm().then(function(t){\n" +
  "      var apiPath = pathPrefix + '/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=' + encodeURIComponent(gnmkdm);\n" +
  "      var body = 'xnm=' + encodeURIComponent(t.xnm) +\n" +
  "                 '&xqm=' + encodeURIComponent(t.xqm) +\n" +
  "                 '&kzlx=ck&xsdm=&kclbdm=&kclxdm=';\n" +
  "      return req(apiPath, 'POST', body).then(function(text){ return {t:t, text:text}; });\n" +
  "    }).then(function(o){\n" +
  "      var text = o.text, t = o.t;\n" +
  "      var looksLikeLogin = text.indexOf('login_slogin') >= 0\n" +
  "        && text.indexOf('csrftoken') >= 0\n" +
  "        && (text.indexOf('请输入密码') >= 0 || text.indexOf('name=\"mm\"') >= 0 || text.indexOf('name=\"password\"') >= 0);\n" +
  "      if (looksLikeLogin) { fail('SESSION_EXPIRED', '会话已过期,请重新登录'); return; }\n" +
  "      var data;\n" +
  "      try {\n" +
  "        data = JSON.parse(text);\n" +
  "      } catch(e) {\n" +
  "        var fallbackOnParse = captureRecordedTimetable(t);\n" +
  "        if (fallbackOnParse) {\n" +
  "          ok(JSON.stringify({kbList:fallbackOnParse.kbList}), fallbackOnParse.xnm, fallbackOnParse.xqm, fallbackOnParse.empty);\n" +
  "          return;\n" +
  "        }\n" +
  "        fail('SESSION_EXPIRED', '接口返回非 JSON(可能已过期): '+String(e));\n" +
  "        return;\n" +
  "      }\n" +
  "      var kbList = findKbList(data, 0);\n" +
  "      if (!kbList) {\n" +
  "        var fallbackOnMissing = captureRecordedTimetable(t);\n" +
  "        if (fallbackOnMissing) {\n" +
  "          ok(JSON.stringify({kbList:fallbackOnMissing.kbList}), fallbackOnMissing.xnm, fallbackOnMissing.xqm, fallbackOnMissing.empty);\n" +
  "          return;\n" +
  "        }\n" +
  "        ok(JSON.stringify({kbList:[]}), t.xnm, t.xqm, true);\n" +
  "        return;\n" +
  "      }\n" +
  "      if (kbList.length === 0) {\n" +
  "        ok(JSON.stringify({kbList:[]}), t.xnm, t.xqm, true);\n" +
  "        return;\n" +
  "      }\n" +
  "      ok(JSON.stringify({kbList:kbList}), t.xnm, t.xqm, false);\n" +
  "    }).catch(function(e){\n" +
  "      fail('FORMAT_ERROR', String(e));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    fail('FORMAT_ERROR', String(err));\n" +
  "  }\n" +
  "})();\n" +
  "";
