/**
 * JwLoginFetchJs - Android ui/screen/imports/JwWebViewLoginScreen.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const WISEDU_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  var startedAt = Date.now();\n" +
  "  try {\n" +
  "    var pathOk = location.pathname.indexOf('/jwapp/') >= 0;\n" +
  "    if (!pathOk) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录并进入教务系统后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    // 0. 先 GET 我的课表(wdkb)微应用入口，初始化 app 会话；否则 module API 返回 403\n" +
  "    // 会话已死时入口/module API 返回 403 HTML 页（如 AHYZ openresty 金智壳），\n" +
  "    // 必须先看状态码再解析，否则 r.json() 抛 SyntaxError 文案不可读。\n" +
  "    fetch('/jwapp/sys/wdkb/*default/index.do', {credentials:'include'})\n" +
  "    .then(function(response){\n" +
  "      if (!response.ok) {\n" +
  "        throw new Error('WISEDU_HTTP_403: 会话已过期或无权访问，请返回上一步退出登录后重新进入教务登录');\n" +
  "      }\n" +
  "      return fetch('/jwapp/sys/wdkb/modules/jshkcb/dqxnxq.do', {\n" +
  "        method:'POST',\n" +
  "        headers:{'X-Requested-With':'XMLHttpRequest'},\n" +
  "        credentials:'include'\n" +
  "      });\n" +
  "    })\n" +
  "    .then(function(response){\n" +
  "      if (!response.ok) {\n" +
  "        throw new Error('WISEDU_HTTP_403: 会话已过期或无权访问，请返回上一步退出登录后重新进入教务登录');\n" +
  "      }\n" +
  "      return response.json();\n" +
  "    })\n" +
  "    .then(function(d){\n" +
  "      var rows = [];\n" +
  "      try { rows = d.datas.dqxnxq.rows || []; } catch(e) {}\n" +
  "\n" +
  "      // 教务页面允许用户切换学期，但 dqxnxq 的 rows[0] 不一定是页面当前选项。\n" +
  "      // 先从当前页面的 select/option 读取用户实际选中的 XNXQDM，避免静默回退到旧学期。\n" +
  "      var xnxq = '';\n" +
  "      var selects = document.querySelectorAll('select');\n" +
  "      for (var i = 0; i < selects.length && !xnxq; i++) {\n" +
  "        var selected = selects[i].options && selects[i].options[selects[i].selectedIndex];\n" +
  "        var candidates = selected ? [selected.value, selected.textContent || ''] : [];\n" +
  "        for (var j = 0; j < candidates.length; j++) {\n" +
  "          var match = candidates[j].match(/20[0-9]{2}-20[0-9]{2}-[12]/);\n" +
  "          if (match && rows.some(function(row) { return String(row.DM || '') === match[0]; })) {\n" +
  "            xnxq = match[0];\n" +
  "            break;\n" +
  "          }\n" +
  "        }\n" +
  "      }\n" +
  "      // 某些 Wisedu 页面不是原生 select，而是自定义控件；这时匹配已选/激活节点文本。\n" +
  "      if (!xnxq) {\n" +
  "        var active = document.querySelectorAll('.selected,.active,[aria-selected=\"true\"]');\n" +
  "        for (var k = 0; k < active.length && !xnxq; k++) {\n" +
  "          var activeText = active[k].value || active[k].textContent || '';\n" +
  "          var activeMatch = activeText.match(/20[0-9]{2}-20[0-9]{2}-[12]/);\n" +
  "          if (activeMatch && rows.some(function(row) { return String(row.DM || '') === activeMatch[0]; })) {\n" +
  "            xnxq = activeMatch[0];\n" +
  "          }\n" +
  "        }\n" +
  "      }\n" +
  "      // HEU 当前课表页使用 data-elem=\"XNXQMC\" 展示当前学期，不是 select 或 active 节点。\n" +
  "      // 例如：\"2026-2027学年1学期\"；将展示文本映射到接口中的 DM：\"2026-2027-1\"。\n" +
  "      if (!xnxq) {\n" +
  "        var termNode = document.querySelector('[data-elem=\"XNXQMC\"]');\n" +
  "        var termText = termNode ? (termNode.textContent || '') : '';\n" +
  "        var termMatch = termText.match(/(20[0-9]{2})-(20[0-9]{2})\\s*学年\\s*([12])\\s*学期/);\n" +
  "        if (termMatch) {\n" +
  "          var termDm = termMatch[1] + '-' + termMatch[2] + '-' + termMatch[3];\n" +
  "          // HEU 的 dqxnxq 接口可能只返回旧的当前学期，而页面已切到下一学期。\n" +
  "          // 页面显示的学期才是用户选择，不能再要求它必须出现在这份旧列表中。\n" +
  "          xnxq = termDm;\n" +
  "        }\n" +
  "      }\n" +
  "      // 若页面没有学期控件，才使用接口标记的当前学期；禁止无条件取 rows[0]。\n" +
  "      // 兼容标记字段: SFDQ / CURRENT / SFSY (在服/有效标志, 2026-10-01 ahyz 采集包实锤 SFSY=1)。\n" +
  "      // 多学期部署仍必须靠上述 DOM 先识别, 只有列表唯一才允许直接取, 防止误选旧学期。\n" +
  "      if (!xnxq) {\n" +
  "        var current = rows.find(function(row) {\n" +
  "          var dm = row.DM;\n" +
  "          if (!dm) return false;\n" +
  "          return row.SFDQ === '1' || row.SFDQ === 1\n" +
  "            || row.CURRENT === '1' || row.current === true\n" +
  "            || row.SFSY === '1' || row.SFSY === 1;\n" +
  "        });\n" +
  "        if (current) {\n" +
  "          xnxq = String(current.DM);\n" +
  "        } else if (rows.length === 1 && rows[0].DM) {\n" +
  "          // 唯一学期: 无显式 current 标记时安全取 rows[0]。\n" +
  "          xnxq = String(rows[0].DM);\n" +
  "        }\n" +
  "      }\n" +
  "      if (!xnxq) throw new Error('无法识别当前选中的学期，请先在教务页面选择学期后再点导入');\n" +
  "      return fetch('/jwapp/sys/wdkb/modules/xskcb/xskcb.do', {\n" +
  "        method:'POST',\n" +
  "        headers:{'Content-Type':'application/x-www-form-urlencoded','X-Requested-With':'XMLHttpRequest'},\n" +
  "        body:'XNXQDM='+encodeURIComponent(xnxq),\n" +
  "        credentials:'include'\n" +
  "      }).then(function(r){\n" +
  "        if (!r.ok) throw new Error('WISEDU_HTTP_' + r.status + '：课表接口拒绝访问，请重新登录后重试');\n" +
  "        return r.text().then(function(txt){\n" +
  "          var payload;\n" +
  "          try { payload = JSON.parse(txt); }\n" +
  "          catch(e) { throw new Error('课表接口返回非 JSON，登录态可能失效'); }\n" +
  "          if (!payload || !payload.datas || !payload.datas.xskcb ||\n" +
  "              !Array.isArray(payload.datas.xskcb.rows)) {\n" +
  "            throw new Error('课表接口响应缺少 xskcb.rows 数组，请重新登录后重试');\n" +
  "          }\n" +
  "          return {xnxq:xnxq, txt:txt};\n" +
  "        });\n" +
  "      });\n" +
  "    })\n" +
  "    .then(function(o){\n" +
  "      // 节次时间和逐周教师另有接口。它们只是补充信息：拒绝、格式不对或迟迟不回时按没有处理，不能拖垮课表导入。\n" +
  "      // 整次抓取限时 20 秒；前面的请求已经很慢时缩短等待，先把拿到的课表交回去。\n" +
  "      function optionalRows(url, body, limit, pick) {\n" +
  "        var request = fetch(url, {\n" +
  "          method:'POST',\n" +
  "          headers:{'Content-Type':'application/x-www-form-urlencoded','X-Requested-With':'XMLHttpRequest'},\n" +
  "          body:body,\n" +
  "          credentials:'include'\n" +
  "        }).then(function(r){ return r.ok ? r.json() : null; })\n" +
  "          .then(function(d){ var rows = pick(d.datas); return Array.isArray(rows) ? rows : []; })\n" +
  "          .catch(function(){ return []; });\n" +
  "        var wait = Math.max(0, Math.min(limit, 17000 - (Date.now() - startedAt)));\n" +
  "        var timeout = new Promise(function(resolve){ setTimeout(function(){ resolve([]); }, wait); });\n" +
  "        return Promise.race([request, timeout]);\n" +
  "      }\n" +
  "      return Promise.all([\n" +
  "        optionalRows('/jwapp/sys/wdkb/modules/jshkcb/jc.do', '', 4000, function(datas){ return datas.jc.rows; }),\n" +
  "        // 网页课表就用这个接口显示。某一周临时换教师时，xskcb.do 仍写原教师，只有这里按周按节给出实际教师。\n" +
  "        optionalRows('/jwapp/sys/kcbcx/api/query/getMyTimetables.do', 'XNXQDM='+encodeURIComponent(o.xnxq), 8000,\n" +
  "          function(datas){ return datas.timetables; })\n" +
  "      ]).then(function(extra){\n" +
  "        var rows = extra[0], cells = extra[1];\n" +
  "        if (cells.length) {\n" +
  "          var payload = JSON.parse(o.txt);\n" +
  "          payload.datas.timetables = cells.map(function(cell){\n" +
  "            cell = cell || {};\n" +
  "            return {JXBID:cell.JXBID, ZC:cell.ZC, XQ:cell.XQ, JC:cell.JC, JSM:cell.JSM};\n" +
  "          });\n" +
  "          o.txt = JSON.stringify(payload);\n" +
  "        }\n" +
  "        o.periods = [];\n" +
  "        function clock(v){\n" +
  "          var m = String(v == null ? '' : v).trim().match(/^([01]?[0-9]|2[0-3]):([0-5][0-9])(:[0-5][0-9])?$/);\n" +
  "          return m ? (m[1].length === 1 ? '0' : '') + m[1] + ':' + m[2] : '';\n" +
  "        }\n" +
  "        var byNode = {};\n" +
  "        for (var i = 0; i < rows.length; i++) {\n" +
  "          var row = rows[i] || {};\n" +
  "          var node = /^[0-9]{1,2}$/.test(String(row.DM)) ? parseInt(row.DM, 10) : 0;\n" +
  "          var start = clock(row.KSSJ), end = clock(row.JSSJ);\n" +
  "          if (node < 1 || !start || !end || start >= end) continue;\n" +
  "          var known = byNode[node];\n" +
  "          // 同一节给出两种时间，说明混有多套作息，无从判断哪套适用，宁可留给用户填写。\n" +
  "          if (known && (known.start !== start || known.end !== end)) return o;\n" +
  "          byNode[node] = {node:node, start:start, end:end};\n" +
  "        }\n" +
  "        o.periods = Object.keys(byNode).map(function(k){ return byNode[k]; })\n" +
  "          .sort(function(a,b){ return a.node - b.node; });\n" +
  "        return o;\n" +
  "      });\n" +
  "    })\n" +
  "    .then(function(o){\n" +
  "      // 抓节次时间：从页面 DOM 找\"是否显示节次时间\"开启后的节次文本\n" +
  "      // 格式：节次列每个 cell 含 \"1:08:00~08:45\" 或 \"1\\\\n08:00~08:45\"\n" +
  "      var periods = [];\n" +
  "      try {\n" +
  "        var nodes = document.querySelectorAll('[class*=\"jc\"],[class*=\"jcdm\"],[class*=\"jcbz\"],[id*=\"node\"],[id*=\"jc\"]');\n" +
  "        var seen = {};\n" +
  "        for (var i = 0; i < nodes.length; i++) {\n" +
  "          var txt = (nodes[i].innerText || nodes[i].textContent || '').trim();\n" +
  "          // 匹配 \"1:08:00~08:45\" 或 \"1 08:00~08:45\"\n" +
  "          var m = txt.match(/^([0-9]{1,2})[:\\s]+([0-2]?[0-9]:[0-5][0-9])[~～-]([0-2]?[0-9]:[0-5][0-9])$/);\n" +
  "          if (m && !seen[m[1]]) {\n" +
  "            seen[m[1]] = true;\n" +
  "            periods.push({node:parseInt(m[1],10), start:m[2], end:m[3]});\n" +
  "          }\n" +
  "        }\n" +
  "        // 如果没抓到（DOM 选择器不对），从整个 body innerText 用 regex 全局抓\n" +
  "        if (periods.length === 0) {\n" +
  "          var allText = document.body.innerText || '';\n" +
  "          // 跨多行匹配节次文本 \"1\\n08:00~08:45\"\n" +
  "          var re = /([0-9]{1,2})[:\\s]\\s*([0-2]?[0-9]:[0-5][0-9])[~～-]([0-2]?[0-9]:[0-5][0-9])/g;\n" +
  "          var mm;\n" +
  "          while ((mm = re.exec(allText)) !== null) {\n" +
  "            var n = parseInt(mm[1], 10);\n" +
  "            if (n >= 1 && n <= 20 && !seen[n]) {\n" +
  "              seen[n] = true;\n" +
  "              periods.push({node:n, start:mm[2], end:mm[3]});\n" +
  "            }\n" +
  "          }\n" +
  "        }\n" +
  "        // 按 node 排序\n" +
  "        periods.sort(function(a,b){ return a.node - b.node; });\n" +
  "      } catch(e) { periods = []; }\n" +
  "      // 页面上看得见的时间优先；页面没显示或只显示了一部分时，改用节次接口的完整结果。\n" +
  "      if (o.periods.length > periods.length) periods = o.periods;\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({\n" +
  "        ok:true,\n" +
  "        data:o.txt,\n" +
  "        xnxq:o.xnxq,\n" +
  "        periods:periods\n" +
  "      }));\n" +
  "    })\n" +
  "    .catch(function(e){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const NUIT_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  fetch('/jwapp/sys/homeapp/api/home/currentUser.do',{credentials:'include'})\n" +
  "    .then(function(r){return r.json();})\n" +
  "    .then(function(u){\n" +
  "      var term=u&&u.datas&&u.datas.welcomeInfo&&u.datas.welcomeInfo.xnxqdm;\n" +
  "      if(!term) throw new Error('无法识别当前学期');\n" +
  "      return fetch('/jwapp/sys/homeapp/api/home/student/courses.do?termCode='+encodeURIComponent(term),{credentials:'include'});\n" +
  "    })\n" +
  "    .then(function(r){return r.text();})\n" +
  "    .then(function(data){window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true,data:data}));})\n" +
  "    .catch(function(e){window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false,err:String(e)}));});\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const KUST_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  fetch('/api/uppcard/kbsz/queryAllTerm',{credentials:'include'})\n" +
  "    .then(function(r){return r.json();})\n" +
  "    .then(function(terms){\n" +
  "      var list=terms&&terms.data||[]; var term=list[0]&&list[0].XNXQ;\n" +
  "      if(!term) throw new Error('无法识别昆明理工学期');\n" +
  "      return fetch('/api/uppcard/kbsz/queryAWeekSchedule?XNXQ='+encodeURIComponent(term),{credentials:'include'});\n" +
  "    })\n" +
  "    .then(function(r){return r.text();})\n" +
  "    .then(function(data){window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true,data:data}));})\n" +
  "    .catch(function(e){window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false,err:String(e)}));});\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const NEU_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  function finish(payload) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(payload));\n" +
  "  }\n" +
  "\n" +
  "  function fetchJson(url, options) {\n" +
  "    var request = Object.assign({credentials:'include'}, options || {});\n" +
  "    return fetch(url, request).then(function(response) {\n" +
  "      return response.text().then(function(body) {\n" +
  "        if (!response.ok) throw new Error('请求失败 HTTP ' + response.status + ': ' + url);\n" +
  "        try {\n" +
  "          return JSON.parse(body);\n" +
  "        } catch (e) {\n" +
  "          throw new Error('接口返回不是 JSON: ' + url);\n" +
  "        }\n" +
  "      });\n" +
  "    });\n" +
  "  }\n" +
  "\n" +
  "  // 兼容 NEU + byxt.buaa.edu.cn 同协议族 (金智 jwapp homeapp)\n" +
  "  var NEU_HOSTS = ['jwxt.neu.edu.cn', 'byxt.buaa.edu.cn'];\n" +
  "\n" +
  "  try {\n" +
  "    var hostname = (location.hostname || '').toLowerCase();\n" +
  "    var isSupportedHost = NEU_HOSTS.indexOf(hostname) >= 0;\n" +
  "    if (!isSupportedHost) {\n" +
  "      finish({ok:false, err:'请先完成登录并进入教务系统 (东北大学 / 北京航空航天大学新本研) 后再点导入'});\n" +
  "      return;\n" +
  "    }\n" +
  "\n" +
  "    // BUAA byxt.buaa.edu.cn: campusCode='' 直接 POST, 不取 getMyScheduledCampus\n" +
  "    //   9 仓实锤 (fontlos/buaa-api + BUAASubnet/UBAA + CoolwindHF/buaa2wakeup +\n" +
  "    //   cantBeFoundGroup/OpenBUAA + el-ev/BUAA-ics-gen + Krignd/KAgenda +\n" +
  "    //   Yiki21/iclass_buaa_tui + Lidozs55/BUAAer + Alyssumira/BUAA-Schedule),\n" +
  "    //   该端点在 byxt 未公开/不返回有效 campus 列表。\n" +
  "    var isBuaaByxt = hostname === 'byxt.buaa.edu.cn';\n" +
  "\n" +
  "    fetchJson('/jwapp/sys/homeapp/api/home/currentUser.do')\n" +
  "    .then(function(userData) {\n" +
  "      var termCode = userData && userData.datas && userData.datas.welcomeInfo &&\n" +
  "        userData.datas.welcomeInfo.xnxqdm;\n" +
  "      if (!termCode) throw new Error('当前用户信息中没有学期代码，请重新登录后重试');\n" +
  "\n" +
  "      if (isBuaaByxt) {\n" +
  "        var bodyBuaa = 'termCode=' + encodeURIComponent(String(termCode)) +\n" +
  "          '&campusCode=&type=term';\n" +
  "        return fetchJson('/jwapp/sys/homeapp/api/home/student/getMyScheduleDetail.do', {\n" +
  "          method:'POST',\n" +
  "          headers:{\n" +
  "            'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8',\n" +
  "            'X-Requested-With':'XMLHttpRequest'\n" +
  "          },\n" +
  "          body:bodyBuaa\n" +
  "        });\n" +
  "      }\n" +
  "\n" +
  "      return fetchJson(\n" +
  "        '/jwapp/sys/homeapp/api/home/student/getMyScheduledCampus.do?termCode=' +\n" +
  "        encodeURIComponent(String(termCode))\n" +
  "      ).then(function(campusData) {\n" +
  "        var campuses = campusData && campusData.datas;\n" +
  "        var campusCode = Array.isArray(campuses) && campuses[0] && campuses[0].id;\n" +
  "        if (campusCode === undefined || campusCode === null || campusCode === '') {\n" +
  "          throw new Error('当前学期没有可用校区信息');\n" +
  "        }\n" +
  "\n" +
  "        var body = 'termCode=' + encodeURIComponent(String(termCode)) +\n" +
  "          '&campusCode=' + encodeURIComponent(String(campusCode)) + '&type=term';\n" +
  "        return fetchJson('/jwapp/sys/homeapp/api/home/student/getMyScheduleDetail.do', {\n" +
  "          method:'POST',\n" +
  "          headers:{\n" +
  "            'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8',\n" +
  "            'X-Requested-With':'XMLHttpRequest'\n" +
  "          },\n" +
  "          body:body\n" +
  "        });\n" +
  "      });\n" +
  "    })\n" +
  "    .then(function(scheduleData) {\n" +
  "      var arranged = scheduleData && scheduleData.datas && scheduleData.datas.arrangedList;\n" +
  "      if (!Array.isArray(arranged)) throw new Error('课表响应中没有 arrangedList');\n" +
  "      finish({ok:true, data:JSON.stringify(scheduleData)});\n" +
  "    })\n" +
  "    .catch(function(error) {\n" +
  "      finish({ok:false, err:String(error && error.message ? error.message : error)});\n" +
  "    });\n" +
  "  } catch (error) {\n" +
  "    finish({ok:false, err:String(error && error.message ? error.message : error)});\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const YETHAN_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  try {\n" +
  "    if (location.hostname !== 'yhxt.swjtu.edu.cn') {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录西南交通大学逐专平台后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    // ytoken 取法（2026-10-08 诊断包实锤）：逐专平台的 JWT 只存在 **Cookie**，\n" +
  "    // localStorage 里根本没有（storage.json 全空；同刻平台自身请求带有效 JWT\n" +
  "    // 但无任何 JS 干预 → 只能是 Cookie 自动携带）。旧实现只读 localStorage，\n" +
  "    // 取到空串后误判\"未登录\"提前 return，课表请求从未发出。\n" +
  "    // 顺序：cookie → localStorage 兜底（兼容未来平台改存储方式）。\n" +
  "    // 若 ytoken 为 HttpOnly，两者都读不到 → 不发 ytoken 头，靠 credentials:'include'\n" +
  "    // 自动携带 Cookie（该路径已被平台自身请求证明可行）。因此**不因取不到 token 就\n" +
  "    // 提前 return**，而是照常发请求，用接口返回码判定登录态（比猜存储位置可靠）。\n" +
  "    var token = '';\n" +
  "    try {\n" +
  "      var cm = document.cookie.match(/(?:^|;\\s*)ytoken=([^;]+)/);\n" +
  "      if (cm) token = decodeURIComponent(cm[1]);\n" +
  "    } catch(e) {}\n" +
  "    if (!token) {\n" +
  "      try { token = localStorage.getItem('ytoken') || ''; } catch(e) {}\n" +
  "    }\n" +
  "    // token 有值才发 ytoken 头；无值仅靠 Cookie，同样能通过鉴权\n" +
  "    var headers = {Accept:'application/json'};\n" +
  "    if (token) headers['ytoken'] = token;\n" +
  "\n" +
  "    /** 登录页文案提示（仅在确认未登录时使用） */\n" +
  "    var loginHint = function() {\n" +
  "      var pageHint = '';\n" +
  "      try {\n" +
  "        var lower = (document.body ? document.body.innerText : '') || '';\n" +
  "        if (lower.indexOf('使用微信扫一扫登录') >= 0 || lower.indexOf('微信登录') >= 0) {\n" +
  "          pageHint = '当前停在微信扫码登录页：请用微信扫码并确认，或点「微信登录」旁的切换按钮改用账号密码登录，登录完成后再点导入';\n" +
  "        } else if (document.querySelector('input[type=\"password\"]')) {\n" +
  "          pageHint = '当前停在账号密码登录页：请输入学号密码和验证码完成登录，登录完成后再点导入';\n" +
  "        }\n" +
  "      } catch(e2) {}\n" +
  "      return pageHint || '未取到登录凭据，请先登录逐专平台后再点导入';\n" +
  "    };\n" +
  "\n" +
  "    var get = function(path) {\n" +
  "      return fetch(path, {method:'GET', credentials:'include', headers:headers}).then(function(r) {\n" +
  "        return r.text().then(function(txt) {\n" +
  "          if (!r.ok) throw new Error('HTTP ' + r.status);\n" +
  "          return txt;\n" +
  "        });\n" +
  "      });\n" +
  "    };\n" +
  "    Promise.all([\n" +
  "      get('/yethan/common/course-schedule/student-course-schedule'),\n" +
  "      get('/yethan/common-config')\n" +
  "    ]).then(function(values){\n" +
  "      var schedule = JSON.parse(values[0]);\n" +
  "      var config = JSON.parse(values[1]);\n" +
  "      if (!schedule || (schedule.code !== '00000' && schedule.code !== 0)) {\n" +
  "        var code = schedule && schedule.code ? String(schedule.code) : 'unknown';\n" +
  "        // 失效码 401/A0230/A0422 → 登录态过期；无 code → 多半是未登录（接口返回登录页）\n" +
  "        if (code === '401' || code === 'A0230' || code === 'A0422') {\n" +
  "          throw new Error('登录态已过期（' + code + '），请刷新重登后再点导入');\n" +
  "        }\n" +
  "        if (code === 'unknown') {\n" +
  "          throw new Error(loginHint());\n" +
  "        }\n" +
  "        throw new Error('课表接口返回 ' + code + '（登录态可能已过期，请刷新重登）');\n" +
  "      }\n" +
  "      // config 业务码回传（2026-10-08 实测：该平台失败用 HTTP 200 + 业务 401 包裹，\n" +
  "      // 只查 schedule.code 会静默放行 config 失败 → 节次时间静默缺失）。\n" +
  "      // config 失败不阻断导入（课表已到手），回传码供 Kotlin 端提示\"手填节次\"。\n" +
  "      var configCode = '';\n" +
  "      try { configCode = config && config.code != null ? String(config.code) : ''; } catch(e3) {}\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({\n" +
  "        ok:true,\n" +
  "        data:values[0],\n" +
  "        yethanConfig:config,\n" +
  "        yethanConfigCode:configCode\n" +
  "      }));\n" +
  "    }).catch(function(e){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const CQU_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  try {\n" +
  "    if (location.hostname.indexOf('cqu.edu.cn') < 0) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录并进入重庆大学门户后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    var token = '';\n" +
  "    try { token = (localStorage.getItem('cqu_edu_ACCESS_TOKEN') || '').replaceAll('\\\"', ''); } catch(e) {}\n" +
  "    if (!token) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'未取到登录凭据，请先登录 my.cqu.edu.cn 再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    var studentId = '';\n" +
  "    try {\n" +
  "      var el = document.querySelector('.trigger-user-name');\n" +
  "      var m = el ? (el.innerText || '').match(/\\\\[(.*?)\\\\]/) : null;\n" +
  "      studentId = m ? m[1] : '';\n" +
  "    } catch(e) {}\n" +
  "    if (!studentId) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'页面上未找到学号，请确认已登录门户首页'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    var auth = {credentials:'include', headers:{'Content-Type':'application/json', 'Authorization':'Bearer ' + token}};\n" +
  "    fetch('/api/resourceapi/session/info-detail', auth)\n" +
  "    .then(function(r){\n" +
  "      if (!r.ok) throw new Error('获取学期信息失败 HTTP ' + r.status);\n" +
  "      return r.json();\n" +
  "    })\n" +
  "    .then(function(session){\n" +
  "      var termId = session.curSessionId;\n" +
  "      if (!termId) throw new Error('学期信息里没有 curSessionId');\n" +
  "      var body = Object.assign({}, auth, {method:'POST', body: JSON.stringify([studentId])});\n" +
  "      return fetch('/api/timetable/class/timetable/student/my-table-detail?sessionId=' + encodeURIComponent(termId), body);\n" +
  "    })\n" +
  "    .then(function(r){\n" +
  "      if (!r.ok) throw new Error('获取课表失败 HTTP ' + r.status + '（登录态可能过期，请刷新重登）');\n" +
  "      return r.text();\n" +
  "    })\n" +
  "    .then(function(txt){\n" +
  "      // 节次时间：time-pattern 接口拿不到就置空（解析端允许无 periods）\n" +
  "      var periods = [];\n" +
  "      return fetch('/api/workspace/time-pattern/session-time-pattern', auth)\n" +
  "      .then(function(r){ return r.ok ? r.json() : null; })\n" +
  "      .then(function(tp){\n" +
  "        try {\n" +
  "          var vos = (tp && tp.data && tp.data.classPeriodVOS) || [];\n" +
  "          for (var i = 0; i < vos.length; i++) {\n" +
  "            var v = vos[i];\n" +
  "            periods.push({\n" +
  "              node: v.periodOrder || (i + 1),\n" +
  "              start: v.startTime || '',\n" +
  "              end: v.endTime || ''\n" +
  "            });\n" +
  "          }\n" +
  "          periods.sort(function(a,b){ return a.node - b.node; });\n" +
  "        } catch(e) { periods = []; }\n" +
  "        window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:txt, periods:periods}));\n" +
  "      });\n" +
  "    })\n" +
  "    .catch(function(e){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const CHAOXING_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  var base = /^\\/admin(\\/|$)/.test(location.pathname) ? '/admin' : '';\n" +
  "  var initialUrl = location.href;\n" +
  "  function finish(payload) { window.__sleepyBridge.onWiseduResult(JSON.stringify(payload)); }\n" +
  "  function loginHtml(text) {\n" +
  "    return text.trim().startsWith('<') && (/<input\\b[^>]*type\\s*=\\s*[\"']?password/i.test(text) ||\n" +
  "      /casloginform|统一身份认证|会话已过期|session timeout/i.test(text));\n" +
  "  }\n" +
  "  function expired(error) { return !!(error && error.sessionExpired); }\n" +
  "  function sessionError() {\n" +
  "    var error = Error('登录态已失效，请重新登录后导入'); error.sessionExpired = true; return error;\n" +
  "  }\n" +
  "  async function get(path, allowMissing) {\n" +
  "    var target = new URL(path, location.href);\n" +
  "    if (target.origin !== location.origin) throw Error('教务请求必须保持同源');\n" +
  "    var response = await fetch(target.href, {method:'GET',credentials:'include',mode:'same-origin',\n" +
  "      redirect:'error',headers:{'X-Requested-With':'XMLHttpRequest'}});\n" +
  "    var text = await response.text();\n" +
  "    var finalUrl = response.url ? new URL(response.url, location.href) : target;\n" +
  "    if (finalUrl.origin !== location.origin || /\\/(?:login|cas|sso)(?:\\/|$)/i.test(finalUrl.pathname) ||\n" +
  "        loginHtml(text)) throw sessionError();\n" +
  "    // Staff-only endpoints answer a logged-in student with HTTP 400 \"Student Access Denied\".\n" +
  "    var denied = !response.ok && /student access denied/i.test(text);\n" +
  "    if (!denied && (response.status === 401 || response.status === 403)) throw sessionError();\n" +
  "    var missing = denied || response.status === 404;\n" +
  "    if (!response.ok && !(allowMissing && missing)) throw Error('教务请求失败 HTTP ' + response.status);\n" +
  "    return {text:text,missing:missing,denied:denied};\n" +
  "  }\n" +
  "  async function firstAvailable(paths, usable) {\n" +
  "    var result;\n" +
  "    for (var i = 0; i < paths.length; i++) {\n" +
  "      result = await get(base + paths[i],i < paths.length - 1);\n" +
  "      if (!result.missing && usable(result.text)) return result;\n" +
  "    }\n" +
  "    return result;\n" +
  "  }\n" +
  "  function json(result) {\n" +
  "    var value;\n" +
  "    try { value = JSON.parse(result.text); } catch(e) { throw Error('教务响应不是有效 JSON'); }\n" +
  "    if (value && (value.code === 401 || value.code === 403)) throw sessionError();\n" +
  "    if (value && value.success === false) throw Error('教务未返回课表数据');\n" +
  "    return value;\n" +
  "  }\n" +
  "  function selectedTerm(select, live) {\n" +
  "    if (!select) return '';\n" +
  "    if (live && select.value) return String(select.value);\n" +
  "    var options = Array.prototype.slice.call(select.options || []).filter(function(option){return !!option.value;});\n" +
  "    var explicit = options.filter(function(option){return option.hasAttribute('selected');});\n" +
  "    if (explicit.length === 1) return String(explicit[0].value);\n" +
  "    if (explicit.length > 1) throw Error('课表页存在多个已选学期');\n" +
  "    return options.length === 1 ? String(options[0].value) : '';\n" +
  "  }\n" +
  "  function context(doc, live, timetable) {\n" +
  "    function field(id) { var element = doc.querySelector(id); return element ? String(element.value || '') : ''; }\n" +
  "    var select = doc.querySelector('#xnxq1');\n" +
  "    // The portal home reuses #xhid for the account id, so read it only from a timetable page:\n" +
  "    // one known by its address, or one that has the semester control.\n" +
  "    return {xhid:timetable || select ? field('#xhid') : '',xqid:field('#xqdm'),xnxq:selectedTerm(select,live)};\n" +
  "  }\n" +
  "  function merge(primary, fallback) {\n" +
  "    return {xhid:primary.xhid || fallback.xhid || '',xqid:primary.xqid || fallback.xqid || '',\n" +
  "      xnxq:primary.xnxq || fallback.xnxq || ''};\n" +
  "  }\n" +
  "  function liveContext() {\n" +
  "    var sources = [{frame:null,doc:document,url:location.href}], values = {xhid:'',xqid:'',xnxq:''};\n" +
  "    var frames = document.querySelectorAll('iframe');\n" +
  "    for (var i = 0; i < frames.length; i++) {\n" +
  "      var frame, url;\n" +
  "      try {\n" +
  "        frame = frames[i].contentDocument;\n" +
  "        url = frames[i].contentWindow.location.href;\n" +
  "      } catch(e) { continue; /* Cross-origin frames cannot supply context. */ }\n" +
  "      // Both document and location must be readable, including inherited about:blank frames.\n" +
  "      if (frame) {\n" +
  "        sources.push({frame:frames[i],doc:frame,url:url});\n" +
  "      }\n" +
  "    }\n" +
  "    for (var j = 0; j < sources.length; j++) {\n" +
  "      var source = sources[j], body = source.doc.body && source.doc.body.innerHTML || '';\n" +
  "      var address = new URL(source.url,location.href);\n" +
  "      if (/\\/(?:login|cas|sso)(?:\\/|$)/i.test(address.pathname) || loginHtml(body)) throw sessionError();\n" +
  "      var current = context(source.doc,true,/\\/queryKbForXsd(?:\\/|$)/i.test(address.pathname));\n" +
  "      if (!current.xhid) current.xhid = address.searchParams.get('xhid') || '';\n" +
  "      if (!current.xhid && source.doc === document) {\n" +
  "        var found = body.match(/xhid['\":\\s=]+['\"]?([A-Za-z0-9_-]{60,})/);\n" +
  "        if (found) current.xhid = found[1];\n" +
  "      }\n" +
  "      for (var key of ['xhid','xqid','xnxq']) {\n" +
  "        if (values[key] && current[key] && values[key] !== current[key]) {\n" +
  "          throw Error('课表页面的学生、校区或学期信息不一致，请重新选择后导入');\n" +
  "        }\n" +
  "      }\n" +
  "      source.values = current;\n" +
  "      values = merge(values,current);\n" +
  "    }\n" +
  "    return {sources:sources,values:values};\n" +
  "  }\n" +
  "  function sameContext(before, after) {\n" +
  "    if (before.sources.length !== after.sources.length) return false;\n" +
  "    for (var i = 0; i < before.sources.length; i++) {\n" +
  "      var a = before.sources[i], b = after.sources[i];\n" +
  "      if (a.frame !== b.frame || a.doc !== b.doc || a.url !== b.url) return false;\n" +
  "      for (var key of ['xhid','xqid','xnxq']) if (a.values[key] !== b.values[key]) return false;\n" +
  "    }\n" +
  "    return true;\n" +
  "  }\n" +
  "  // These metadata requests are optional. A missing clock cannot discard already fetched courses.\n" +
  "  async function optional(action) {\n" +
  "    var timer;\n" +
  "    try { return await Promise.race([action(),new Promise(function(resolve){\n" +
  "      timer = setTimeout(function(){resolve(null);},4000);\n" +
  "    })]); } catch(error) { if (expired(error)) throw error; return null; }\n" +
  "    finally { if (timer !== undefined) clearTimeout(timer); }\n" +
  "  }\n" +
  "  (async function(){\n" +
  "    if (/\\/(?:login|cas|sso)(?:\\/|$)/i.test(location.pathname)) throw sessionError();\n" +
  "    var initialContext = liveContext(), live = initialContext.values;\n" +
  "    var menu = await optional(async function(){ return json(await get(base + '/api/getMenuList')); });\n" +
  "    var jsxq = menu && (menu.jsxq || menu.data && menu.data.jsxq) || {};\n" +
  "    var selected = merge(live,{xnxq:jsxq.dataXnxq,xqid:jsxq.xqid});\n" +
  "    var result = await get(base + '/pkgl/xskb/queryKbForGrdb?sf_request_type=ajax',true);\n" +
  "    var rows;\n" +
  "    if (result.missing || result.text.trim().startsWith('<')) {\n" +
  "      // Students denied by the staff endpoint go straight to the student ones.\n" +
  "      var roots = ['/pkgl/xskb','/xsd/pkgl/xskb'];\n" +
  "      if (result.denied) roots.reverse();\n" +
  "      if (!selected.xhid || !selected.xnxq) {\n" +
  "        var page = await firstAvailable(roots.map(function(root){return root + '/queryKbForXsd';}),\n" +
  "          function(text){return text.trim().startsWith('<');});\n" +
  "        if (!page.text.trim().startsWith('<')) throw Error('课表入口响应无效');\n" +
  "        var doc = new DOMParser().parseFromString(page.text,'text/html');\n" +
  "        selected = merge(live,merge(context(doc,false,true),selected));\n" +
  "      }\n" +
  "      if (!selected.xhid || !selected.xnxq) throw Error('请先打开我的课表并明确选择学期后导入');\n" +
  "      var params = '?xnxq=' + encodeURIComponent(selected.xnxq) + '&xhid=' + encodeURIComponent(selected.xhid) +\n" +
  "        '&xqdm=' + encodeURIComponent(selected.xqid) + '&zdzc=&zxzc=&xskbxslx=0';\n" +
  "      result = await firstAvailable(roots.map(function(root){return root + '/sdpkkbList' + params;}),\n" +
  "        function(text){return !text.trim().startsWith('<');});\n" +
  "    }\n" +
  "    var payload = json(result);\n" +
  "    rows = Array.isArray(payload) ? payload : payload && (payload.data || payload.rows);\n" +
  "    if (!Array.isArray(rows) || !rows.length) throw Error('课表为空或响应格式无效，请先打开我的课表后导入');\n" +
  "    var clock = await optional(async function(){\n" +
  "      return json(await get(base + '/api/getZclistByXnxq?xnxq=' + encodeURIComponent(selected.xnxq) +\n" +
  "        '&xqid=' + encodeURIComponent(selected.xqid) + '&role=&userId=&sf_request_type=ajax'));\n" +
  "    });\n" +
  "    var periods = [], clockRows = clock && clock.data && clock.data.jcsjszList;\n" +
  "    if (Array.isArray(clockRows)) {\n" +
  "      periods = clockRows.map(function(slot){\n" +
  "        return {node:Number(slot.jc),start:slot.kssj,end:slot.jssj};\n" +
  "      });\n" +
  "    }\n" +
  "    if (location.href !== initialUrl || !sameContext(initialContext,liveContext())) {\n" +
  "      throw Error('采集期间页面或学期已改变，请重新导入');\n" +
  "    }\n" +
  "    finish({ok:true,data:JSON.stringify({xnxq:selected.xnxq,dqzc:clock && clock.data && clock.data.dqzc || null,\n" +
  "      rows:rows,periods:periods}),periods:periods});\n" +
  "  })().catch(function(error){finish({ok:false,err:String(error.message || error)});});\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const QZ_APP_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  try {\n" +
  "    var post = function(obj){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify(obj));\n" +
  "    };\n" +
  "    var token = '';\n" +
  "    try { token = sessionStorage.getItem('Token') || ''; } catch(e) {}\n" +
  "    if (!token) {\n" +
  "      post({ok:false, err:'未取到登录令牌: 请先登录移动教务后再点导入'});\n" +
  "      return;\n" +
  "    }\n" +
  "    var getCfg = function(url){\n" +
  "      return fetch(url, {credentials:'include'})\n" +
  "        .then(function(r){\n" +
  "          if (!r.ok) { throw new Error('serverconfig.json HTTP ' + r.status); }\n" +
  "          return r.json();\n" +
  "        });\n" +
  "    };\n" +
  "    getCfg('serverconfig.json')\n" +
  "      .catch(function(){\n" +
  "        return getCfg('/dist/serverconfig.json');\n" +
  "      })\n" +
  "      .then(function(cfg){\n" +
  "        var apiUrl = String(cfg.ApiUrl || '').replace(/\\/+$/,'');\n" +
  "        if (!apiUrl) { throw new Error('serverconfig.json 缺 ApiUrl'); }\n" +
  "        return apiUrl;\n" +
  "      })\n" +
  "      .then(function(apiUrl){\n" +
  "        var call = function(path){\n" +
  "          return fetch(apiUrl + path, {\n" +
  "            method:'POST',\n" +
  "            credentials:'include',\n" +
  "            headers: { 'token': token }\n" +
  "          }).then(function(r){\n" +
  "            if (r.status === 401) throw new Error('登录已过期: 请重新登录后再点导入');\n" +
  "            if (!r.ok) throw new Error('课表接口 HTTP ' + r.status);\n" +
  "            return r.text();\n" +
  "          }).then(function(text){\n" +
  "            var response = JSON.parse(text);\n" +
  "            if (response && String(response.code) === '401') throw new Error('登录已过期: 请重新登录后再点导入');\n" +
  "            if (!response || (String(response.code) !== '1' && String(response.code) !== '200')) {\n" +
  "              throw new Error('课表接口返回异常');\n" +
  "            }\n" +
  "            return response;\n" +
  "          });\n" +
  "        };\n" +
  "        // 课表端点一次只回一周 (week= 空 = 当前教学周, data 单元素);\n" +
  "        // 只抓当前周会丢掉仅在后续周出现的课 — 先取 teachingWeek 周数列表,\n" +
  "        // 再并行逐周拉取合并 (与燕大 boya_pp 逐周方案同构)\n" +
  "        return call('/teachingWeek').then(function(tw){\n" +
  "          if (!Array.isArray(tw.data) || !tw.data.length) throw new Error('未取得完整教学周列表，请进入本学期课表后重试');\n" +
  "          var weekNums = [];\n" +
  "          for (var i = 0; i < tw.data.length; i++) {\n" +
  "            var raw = String(tw.data[i] && tw.data[i].week).trim();\n" +
  "            var n = Number(raw);\n" +
  "            if (!/^\\d+$/.test(String(raw)) || !(n >= 1 && n <= 30)) throw new Error('教学周列表格式异常');\n" +
  "            if (weekNums.indexOf(n) < 0) weekNums.push(n);\n" +
  "          }\n" +
  "          var reqs = weekNums.map(function(w){\n" +
  "            return call('/student/curriculum?week=' + w + '&kbjcmsid=')\n" +
  "              .then(function(response){\n" +
  "                if (!Array.isArray(response.data) || response.data.some(function(grid){\n" +
  "                  return !grid || !Array.isArray(grid.courses);\n" +
  "                })) throw new Error('第' + w + '周课表结构异常，请重试');\n" +
  "                return response;\n" +
  "              });\n" +
  "          });\n" +
  "          return Promise.all(reqs).then(function(weeks){\n" +
  "            post({ok:true, data: JSON.stringify({weeks: weeks})});\n" +
  "          });\n" +
  "        });\n" +
  "      })\n" +
  "      .catch(function(e){\n" +
  "        post({ok:false, err:String(e && e.message || e)});\n" +
  "      });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})()";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const BOYA_PP_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  try {\n" +
  "    // 入口是燕大 CAS (cer.ysu.edu.cn), 登录后回调落到 yjsxt.ysu.edu.cn —\n" +
  "    // 只在平台域放行, CAS 页上点导入给出明确提示而非 404 请求\n" +
  "    if (location.hostname.indexOf('yjsxt.ysu.edu.cn') < 0 && location.pathname.indexOf('/pp/') < 0) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先完成统一身份认证登录并进入研究生平台后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    var hdrs = {'Protocol-Type': location.protocol.replace(/:/g, '')};\n" +
  "    try {\n" +
  "      var m = document.cookie.match(/(?:^|;\\s*)token=([^;]+)/);\n" +
  "      var tk = m ? decodeURIComponent(m[1]) : '';\n" +
  "      if (!tk) {\n" +
  "        var raw = sessionStorage.getItem('ROOT:APPSTORE');\n" +
  "        if (raw) { var j = JSON.parse(raw); if (j && j.token) tk = j.token; }\n" +
  "      }\n" +
  "      if (tk) hdrs['token'] = tk;\n" +
  "    } catch(e) {}\n" +
  "    var get = function(url){\n" +
  "      return fetch(url, {credentials:'include', headers:hdrs}).then(function(r){\n" +
  "        if (r.status === 401) throw new Error('登录态已失效，请重新登录研究生平台后再点导入');\n" +
  "        if (!r.ok) throw new Error('接口请求失败 HTTP ' + r.status);\n" +
  "        return r.json();\n" +
  "      }).then(function(j){\n" +
  "        if (j && String(j.code) === '401') throw new Error('登录态已失效，请重新登录研究生平台后再点导入');\n" +
  "        if (!j || (j.code !== 200 && j.code !== '200')) {\n" +
  "          throw new Error((j && j.message) ? j.message : '接口返回异常');\n" +
  "        }\n" +
  "        return j.data;\n" +
  "      });\n" +
  "    };\n" +
  "    get('/api/login/currentUser')\n" +
  "    .then(function(u){ return (u && u.termName) ? String(u.termName) : ''; })\n" +
  "    .catch(function(e){\n" +
  "      if (String(e && e.message || '').indexOf('登录态已失效') >= 0) throw e;\n" +
  "      return '';\n" +
  "    })\n" +
  "    .then(function(termName){\n" +
  "      return get('/api/microForm/term').then(function(terms){\n" +
  "        if (!Array.isArray(terms)) throw new Error('学期列表结构异常');\n" +
  "        var selected = terms.filter(function(term){ return term && (termName ? term.termName === termName : String(term.currentTerm) === '是'); });\n" +
  "        if (selected.length > 1) throw new Error('学期选择存在冲突，请重新进入本学期课表');\n" +
  "        var cur = selected[0];\n" +
  "        if (!cur || !cur.termName) throw new Error('未找到当前学期，请确认已进入本学期课表页');\n" +
  "        return cur;\n" +
  "      });\n" +
  "    })\n" +
  "    .then(function(term){\n" +
  "      var T = term.termName;\n" +
  "      // Calendar endpoints are inclusive: an end date on Monday still uses that week.\n" +
  "      var rawWeekCount = String(term.weekEnd == null ? '' : term.weekEnd).trim();\n" +
  "      var maxWeek;\n" +
  "      if (rawWeekCount) {\n" +
  "        maxWeek = Number(rawWeekCount);\n" +
  "        if (!/^\\d+$/.test(rawWeekCount) || !(maxWeek >= 1 && maxWeek <= 30)) throw new Error('学期周数格式异常');\n" +
  "      } else {\n" +
  "        var firstDay = new Date(String(term.termBeginTime || '').slice(0, 10) + 'T00:00:00Z').getTime();\n" +
  "        var lastDay = new Date(String(term.termEndTime || '').slice(0, 10) + 'T00:00:00Z').getTime();\n" +
  "        maxWeek = Math.floor((lastDay - firstDay) / (7 * 24 * 3600 * 1000)) + 1;\n" +
  "        if (!(maxWeek >= 1 && maxWeek <= 30)) throw new Error('未取得完整学期周数，请重新进入本学期课表');\n" +
  "      }\n" +
  "      var periodsP = get('/api/schedule/class/setting/current?yearTerm=' + encodeURIComponent(T))\n" +
  "      .then(function(cfg){\n" +
  "        var periods = [];\n" +
  "        try {\n" +
  "          var lc = (cfg && cfg.lessonConfig) || [];\n" +
  "          for (var i = 0; i < lc.length; i++) {\n" +
  "            var t = lc[i].lessonTime || [];\n" +
  "            periods.push({\n" +
  "              node: lc[i].lessonNumber || (i + 1),\n" +
  "              start: String(t[0] || '').slice(11, 16),\n" +
  "              end: String(t[1] || '').slice(11, 16)\n" +
  "            });\n" +
  "          }\n" +
  "          periods.sort(function(a, b){ return a.node - b.node; });\n" +
  "        } catch(e) { periods = []; }\n" +
  "        return periods;\n" +
  "      }).catch(function(e){\n" +
  "        if (String(e && e.message || '').indexOf('登录态已失效') >= 0) throw e;\n" +
  "        return [];\n" +
  "      });\n" +
  "      var weekReqs = [];\n" +
  "      for (var w = 1; w <= maxWeek; w++) {\n" +
  "        weekReqs.push(\n" +
  "          get('/api/schedule/table/byStudent?page=0&size=500&whichWeek=' + w +\n" +
  "              '&yearTerm=' + encodeURIComponent(T))\n" +
  "          .then(function(rows){\n" +
  "            if (!Array.isArray(rows)) throw new Error('逐周课表结构异常，请重试');\n" +
  "            return rows;\n" +
  "          })\n" +
  "        );\n" +
  "      }\n" +
  "      return Promise.all([Promise.all(weekReqs), periodsP]).then(function(rs){\n" +
  "        var rows = [];\n" +
  "        for (var k = 0; k < rs[0].length; k++) rows = rows.concat(rs[0][k]);\n" +
  "        if (!rows.length) throw new Error('课表为空：请先在研究生平台\"我的课表\"页确认本学期已有课程');\n" +
  "        window.__sleepyBridge.onWiseduResult(JSON.stringify({\n" +
  "          ok: true,\n" +
  "          data: JSON.stringify({term: T, rows: rows}),\n" +
  "          periods: rs[1],\n" +
  "          startDate: String(term.termBeginTime || '').slice(0, 10)\n" +
  "        }));\n" +
  "      });\n" +
  "    })\n" +
  "    .catch(function(e){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e && e.message || e)}));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const WHUT_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  try {\n" +
  "    function legacyFrame(w, depth) {\n" +
  "      if (!w || depth > 8) return null;\n" +
  "      try {\n" +
  "        if (w.document.querySelector('#xqkb .table-class-even')) return w;\n" +
  "        for (var i=0; i<w.frames.length; i++) {\n" +
  "          var found = legacyFrame(w.frames[i], depth+1);\n" +
  "          if (found) return found;\n" +
  "        }\n" +
  "      } catch(e) {}\n" +
  "      return null;\n" +
  "    }\n" +
  "    var legacy = legacyFrame(window, 0);\n" +
  "    if (legacy) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:legacy.document.documentElement.outerHTML, periods:[]}));\n" +
  "      return;\n" +
  "    }\n" +
  "    if (location.hostname.indexOf('whut.edu.cn') < 0) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录并进入武汉理工教务后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    var post = function(url, body){\n" +
  "      return fetch(url, {\n" +
  "        method:'POST',\n" +
  "        headers:{'Content-Type':'application/x-www-form-urlencoded; charset=UTF-8','X-Requested-With':'XMLHttpRequest'},\n" +
  "        body: body || '',\n" +
  "        credentials:'include'\n" +
  "      }).then(function(r){ return r.json(); });\n" +
  "    };\n" +
  "    // 0) 切到本科生角色 (EMAP homeapp 角色机制; 值为 WHUT 全站固定的本科生 appRole GUID,\n" +
  "    //    与 iwut 掌上吾理 bachelor-import 一致)。失败不阻断 — 有些账号可能只有单角色。\n" +
  "    fetch('/jwapp/sys/homeapp/api/home/changeAppRole.do?appRole=ef212c48c8f84be79acbd9d81b090f51',\n" +
  "      {method:'POST', credentials:'include', headers:{'Content-Type':'application/x-www-form-urlencoded; charset=UTF-8','X-Requested-With':'XMLHttpRequest'}})\n" +
  "    .catch(function(){})\n" +
  "    .then(function(){\n" +
  "    // 1) 当前学期 (学号在 wdkbby 通道不需要 — 服务端按会话返回本人数据)\n" +
  "    return fetch('/jwapp/sys/homeapp/api/home/currentUser.do', {credentials:'include'})\n" +
  "    .then(function(r){ return r.json(); })\n" +
  "    .then(function(u){\n" +
  "      var d = u.datas || {};\n" +
  "      var xh = d.userId || '';\n" +
  "      var xnxq = (d.welcomeInfo && d.welcomeInfo.xnxqdm) || '';\n" +
  "      if (!xnxq) throw new Error('未取到当前学期, 请确认已登录本科教务');\n" +
  "      // 2) 节次 DM→物理节映射: jcjcx.do 按名称含\"节\"计数 (中课1/晚课等不带\"节\"的跳过)。\n" +
  "      //    2026-09 采集包实锤: DM 表 = 1..5,8..12,14..16, 与 fallback 一致。\n" +
  "      var fallbackMap = {\"1\":1,\"2\":2,\"3\":3,\"4\":4,\"5\":5,\"8\":6,\"9\":7,\"10\":8,\"11\":9,\"12\":10,\"14\":11,\"15\":12,\"16\":13};\n" +
  "      var sectionMap = {};\n" +
  "      var mapReady = post('/jwapp/sys/wdkbby/modules/dzkz/jcjcx.do', '').then(function(j){\n" +
  "        try {\n" +
  "          var rows = (j.datas && j.datas.jcjcx && j.datas.jcjcx.rows) || [];\n" +
  "          var n = 0;\n" +
  "          for (var i = 0; i < rows.length; i++) {\n" +
  "            var mc = String(rows[i].MC || '');\n" +
  "            if (mc.indexOf('节') >= 0) { n += 1; sectionMap[String(rows[i].DM)] = n; }\n" +
  "          }\n" +
  "          if (n < 10) sectionMap = fallbackMap;\n" +
  "        } catch(e) { sectionMap = fallbackMap; }\n" +
  "      }).catch(function(){ sectionMap = fallbackMap; });\n" +
  "      return mapReady.then(function(){\n" +
  "        // 3) 主通道: wdkbby/学生课程表 cxxszhxqkb.do (2026-09 用户采集包实锤 —\n" +
  "        //    学生\"我的课表\"页面走这条: POST XNXQDM → datas.cxxszhxqkb.rows[],\n" +
  "        //    字段 KCM/SKXQ/KSJC/JSJC/SKZC 与解析内核同构, KSJC 为 DM 值)。\n" +
  "        //    旧 kcbcxby/cxxskcb.do 是\"教室课表\"(教师端)微应用, 学生账号常 403/空。\n" +
  "        return post('/jwapp/sys/wdkbby/modules/xskcb/cxxszhxqkb.do', 'XNXQDM=' + encodeURIComponent(xnxq))\n" +
  "        .then(function(k){\n" +
  "          var rows = (k.datas && k.datas.cxxszhxqkb && k.datas.cxxszhxqkb.rows) || [];\n" +
  "          if (rows.length > 0) {\n" +
  "            // Preserve raw DM values. Kotlin owns the only DM-to-period conversion.\n" +
  "            k.sleepyWhutSectionMap = sectionMap;\n" +
  "            window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:JSON.stringify(k), periods:[]}));\n" +
  "            return null;\n" +
  "          }\n" +
  "          // 4) 兜底: 老 kcbcxby/cxxskcb.do 通道 (部分老版本部署仍用它)\n" +
  "          return post('/jwapp/sys/kcbcxby/modules/xskcb/cxxskcb.do', 'XH=' + encodeURIComponent(xh) + '&XNXQDM=' + encodeURIComponent(xnxq))\n" +
  "          .then(function(k2){\n" +
  "            var rows2 = (k2.datas && k2.datas.cxxskcb && k2.datas.cxxskcb.rows) || [];\n" +
  "            if (rows2.length === 0) throw new Error('课表为空: 请确认已在教务\"我的课表\"页可见本学期课程');\n" +
  "            k2.sleepyWhutSectionMap = sectionMap;\n" +
  "            window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:JSON.stringify(k2), periods:[]}));\n" +
  "          });\n" +
  "        });\n" +
  "      });\n" +
  "    });\n" +
  "    })\n" +
  "    .catch(function(e){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const EAMS5_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  try {\n" +
  "    if (location.hostname === 'one.hfut.edu.cn') {\n" +
  "      // issue #25: 门户 (统一信息门户) 不是教务 — 且 'one.hfut.edu.cn'.indexOf('hfut.edu.cn')\n" +
  "      // >= 0 会误过下方弱包含守卫。显式拦截并引导用户去 jxglstu 教务入口。\n" +
  "      // issue #46 (2026-09): 门户上线了课表预览卡 (/api/operation/course-timetable/search/<n>/<date>,\n" +
  "      // Bearer token, 只有本周+下周), 全学期课表仍只有 jxglstu 的 datum 有 — 拦截策略不变, 文案改准确。\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false,\n" +
  "        err:'检测到您在合工大统一信息门户 (one.hfut.edu.cn)。门户里只有本周/下周的课表预览, 完整学期课表请到\"我的学校\"选择合肥工业大学, 进入 jxglstu 教务系统后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    if (location.hostname.indexOf('hfut.edu.cn') < 0 && location.hostname.indexOf('jxglstu') < 0\n" +
  "        && location.hostname.indexOf('ahu.edu.cn') < 0 && location.hostname.indexOf('cumtb.edu.cn') < 0) {\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录并进入合工大教务后再点导入'}));\n" +
  "      return;\n" +
  "    }\n" +
  "    var PREFIX = '__EAMS5_PREFIX__';\n" +
  "    // 合工大当前课表页把当前学期放在 #allSemesters 的 selected option 中，\n" +
  "    // 而不是写成 semesterId=...；没有它时 get-data 会返回 500 (issue #46).\n" +
  "    var extractSemesterId = function(source) {\n" +
  "      var options = source.match(/<option\\b[^>]*>/gi) || [];\n" +
  "      for (var oi = 0; oi < options.length; oi++) {\n" +
  "        if (!/\\bselected(?:\\s*=\\s*[\"']?selected[\"']?)?\\b/i.test(options[oi])) continue;\n" +
  "        var selectedValue = options[oi].match(/\\bvalue\\s*=\\s*[\"']?(\\d+)/i);\n" +
  "        if (selectedValue) return selectedValue[1];\n" +
  "      }\n" +
  "      var explicit = source.match(/semesterId\\s*[=:]\\s*[\"']?(\\d+)/i);\n" +
  "      if (explicit) return explicit[1];\n" +
  "      return null;\n" +
  "    };\n" +
  "    // 1) GET course-table 拿 studentId (Cookie 已带)。\n" +
  "    //    fetch 默认跟随重定向: 已登录 → /for-std/course-table 重定向到\n" +
  "    //    /for-std/course-table/info/<studentId>, 页面 HTML <script> 段里有\n" +
  "    //    `var studentId = '2024210001';` 或对象字面量 `studentId:'2024210001',`。\n" +
  "    //    未登录 → 重定向到 /eams5-student/login, 页面无 studentId。\n" +
  "    fetch(PREFIX + '/for-std/course-table', {credentials:'include'})\n" +
  "    .then(function(r){\n" +
  "      if (!r.ok) throw new Error('course-table 取 studentId 失败 HTTP ' + r.status + '（请确认已在教务主页登录）');\n" +
  "      return r.text().then(function(html){ return {html: html, finalUrl: r.url || ''}; });\n" +
  "    })\n" +
  "    .then(function(ctx){\n" +
  "      var html = ctx.html || '';\n" +
  "      var extractedSemester = extractSemesterId(html);\n" +
  "      // 检测会话失效: 最终 URL 含 /login (302 落到登录页)\n" +
  "      if (ctx.finalUrl.indexOf('/login') >= 0 || ctx.finalUrl.indexOf('login?') >= 0) {\n" +
  "        window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'登录态已失效,请在教务主页重新登录后再试'}));\n" +
  "        return null;\n" +
  "      }\n" +
  "      // 多形态匹配 — 2026-09 用户反馈 + 跨仓验证 (Chiu-xaH/HFUT-Schedule,\n" +
  "      // BoynChan/HfutOpenApi) 综合, 上游 script 段 studentId 写法不统一:\n" +
  "      //   A. var studentId = '2024210001';\n" +
  "      //   B. var studentId=\"2024210001\";\n" +
  "      //   C. studentId:'2024210001',        ← supwisdom 对象字面量\n" +
  "      //   D. studentId: \"2024210001\",        ← supwisdom 对象字面量双引号\n" +
  "      //   E. studentId=2024210001;           ← 极少数裸数字\n" +
  "      //   F. studentId=2024210001&...        ← 在查询串里\n" +
  "      // 用一条宽松正则覆盖 A–F: 键名后 [=:] 可有引号, 值允许 \\w (数字/字母/下划线)。\n" +
  "      // 命中后取第一个纯数字/字母数字串; 不依赖引号, 不依赖分号终止。\n" +
  "      var m = html.match(/studentId\\s*[=:]\\s*['\"]?([A-Za-z0-9]+)['\"]?/);\n" +
  "      var sid = m ? m[1] : null;\n" +
  "      if (!sid) {\n" +
  "        // 参考仓 dev 分支实测口径: course-table 302 Location =\n" +
  "        // /eams5-student/for-std/course-table/info/<studentId>, 其直接截断该路径取学号。\n" +
  "        // fetch 已自动跟随重定向, r.url (ctx.finalUrl) 即 Location 的等价物。\n" +
  "        m = /for-std\\/course-table\\/info\\/(\\d+)/.exec(ctx.finalUrl);\n" +
  "        if (m) sid = m[1];\n" +
  "      }\n" +
  "      if (!sid) {\n" +
  "        window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'未取到 studentId,请在 course-table 页面停留后再试'}));\n" +
  "        return null;\n" +
  "      }\n" +
  "      var sem = extractedSemester;\n" +
  "      return {studentId: sid, semesterId: sem || ''};\n" +
  "    })\n" +
  "    .then(function(ctx){\n" +
  "      if (!ctx) return null;\n" +
  "      var sid = ctx.studentId;\n" +
  "      var sem = ctx.semesterId;\n" +
  "      // 2) info 页拿 bizTypeId (参考仓 parseBizTypeId: /bizTypeId\\s*:\\s*(\\d+)/ 同形)\n" +
  "      return fetch(PREFIX + '/for-std/course-table/info/' + sid, {credentials:'include'})\n" +
  "      .then(function(r){ return r.ok ? r.text() : ''; })\n" +
  "      .catch(function(){ return ''; })\n" +
  "      .then(function(infoHtml){\n" +
  "        var biz = '';\n" +
  "        if (infoHtml) {\n" +
  "          var bm = infoHtml.match(/bizTypeId\\s*[=:]\\s*['\"]?(\\d+)/);\n" +
  "          if (bm) biz = bm[1];\n" +
  "          if (!sem) sem = extractSemesterId(infoHtml);\n" +
  "        }\n" +
  "        // 3) get-data 拿 lessonIds[]; 任一环失败 → ids 留空数组 = v1 旧行为兜底\n" +
  "        var q = '/for-std/course-table/get-data?bizTypeId=' + biz + '&dataId=' + sid;\n" +
  "        if (sem) q += '&semesterId=' + sem;\n" +
  "        var chain = biz\n" +
  "          ? fetch(PREFIX + q, {credentials:'include'})\n" +
  "              .then(function(r){ return r.ok ? r.text() : ''; })\n" +
  "              .catch(function(){ return ''; })\n" +
  "          : Promise.resolve('');\n" +
  "        return chain.then(function(txt){\n" +
  "          var ids = [];\n" +
  "          var layoutId = null;\n" +
  "          try {\n" +
  "            var j = JSON.parse(txt);\n" +
  "            var got = j && (j.lessonIds || (j.result && j.result.lessonIds));\n" +
  "            if (got && got.length) ids = got;\n" +
  "            // issue #46: get-data 顶层带 timeTableLayoutId (采集包实锤 122),\n" +
  "            // 供第 3.5 段拉服务端权威节次表\n" +
  "            if (j && typeof j.timeTableLayoutId === 'number') layoutId = j.timeTableLayoutId;\n" +
  "          } catch (e) { /* get-data 异常 → 空数组兜底 */ }\n" +
  "          // 3.5) POST timetable-layout 拿 courseUnitList (各校区节次表, 宣城 12 节 ≠ 合肥 10 节)。\n" +
  "          //      参照 HFUTer/HFNewParserViewModel + 小爱系 provider + kirsh1/ustc-timetable 共识:\n" +
  "          //      节次不能客户端硬编码, 以 {timeTableLayoutId} 换取 courseUnitList。\n" +
  "          //      失败可降级: layoutId 空/接口 500 → units 留空, parser 走旧 heuristic 兜底。\n" +
  "          var layoutChain = layoutId\n" +
  "            ? fetch(PREFIX + '/ws/schedule-table/timetable-layout', {\n" +
  "                method:'POST',\n" +
  "                credentials:'include',\n" +
  "                headers:{'Content-Type':'application/json'},\n" +
  "                body: JSON.stringify({timeTableLayoutId: layoutId})\n" +
  "              }).then(function(r){ return r.ok ? r.json() : null; })\n" +
  "                .catch(function(){ return null; })\n" +
  "            : Promise.resolve(null);\n" +
  "          return layoutChain.then(function(layout){\n" +
  "            var units = (layout && layout.result && layout.result.courseUnitList) || [];\n" +
  "            // 4) POST schedule-table/datum — lessonIds 为真课时数组; 纯数字学号按 int 提交\n" +
  "            return fetch(PREFIX + '/ws/schedule-table/datum', {\n" +
  "              method:'POST',\n" +
  "              credentials:'include',\n" +
  "              headers:{'Content-Type':'application/json'},\n" +
  "              body: JSON.stringify({\n" +
  "                lessonIds: ids,\n" +
  "                studentId: /^\\d+$/.test(sid) ? Number(sid) : sid,\n" +
  "                weekIndex: ''\n" +
  "              })\n" +
  "            }).then(function(r){\n" +
  "              if (!r.ok) throw new Error('POST schedule-table/datum 失败 HTTP ' + r.status + ' (lessonIds:' + ids.length + ')');\n" +
  "              return r.text().then(function(datumTxt){\n" +
  "                if (!units.length) return datumTxt;                 // 无布局 → 原样 (parser heuristic)\n" +
  "                var periodUnits = units.map(function(u){            // 布局节次升序, 与 datum 原文合并\n" +
  "                  return {indexNo:u.indexNo, startTime:u.startTime, endTime:u.endTime};\n" +
  "                }).sort(function(a,b){ return a.indexNo - b.indexNo; });\n" +
  "                var merged;\n" +
  "                try {\n" +
  "                  var dj = JSON.parse(datumTxt);\n" +
  "                  dj.courseUnitList = periodUnits;                  // parser 精确查表锚点\n" +
  "                  merged = JSON.stringify(dj);\n" +
  "                } catch (e2) { merged = datumTxt; }\n" +
  "                return JSON.stringify({__layout: periodUnits, __datum: merged});\n" +
  "              });\n" +
  "            });\n" +
  "          });\n" +
  "        });\n" +
  "      });\n" +
  "    })\n" +
  "    .then(function(txt){\n" +
  "      if (!txt) return;\n" +
  "      // issue #46: 有布局时把 courseUnitList 转成 periods[] 供确认页作息表预填\n" +
  "      // (HHmm → 'HH:MM', 与 session-time-pattern 形态一致); 无布局 = 原行为 periods:[]\n" +
  "      var periods = [];\n" +
  "      var dataTxt = txt;\n" +
  "      try {\n" +
  "        var o = JSON.parse(txt);\n" +
  "        if (o && o.__layout && o.__datum) {\n" +
  "          dataTxt = o.__datum;\n" +
  "          for (var i = 0; i < o.__layout.length; i++) {\n" +
  "            var u = o.__layout[i];\n" +
  "            periods.push({\n" +
  "              node: u.indexNo,\n" +
  "              start: Math.floor(u.startTime/100) + ':' + (u.startTime%100 < 10 ? '0' : '') + (u.startTime%100),\n" +
  "              end: Math.floor(u.endTime/100) + ':' + (u.endTime%100 < 10 ? '0' : '') + (u.endTime%100)\n" +
  "            });\n" +
  "          }\n" +
  "        }\n" +
  "      } catch (e) { /* 非 merged 形态 (CUMTB/AHU/无布局) → 原样 */ }\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:dataTxt, periods:periods}));\n" +
  "    })\n" +
  "    .catch(function(e){\n" +
  "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const CLASSIC_EAMS_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  function fail(msg){ window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:msg})); }\n" +
  "  try {\n" +
  "    // ① 定位课表表单上下文: 顶层 document 未命中则遍历同源 iframe (§3.1-①)\n" +
  "    var pageUrl = location.href;\n" +
  "    function findScope(doc, docUrl){\n" +
  "      var texts = [[doc.documentElement.outerHTML, docUrl || location.href]];\n" +
  "      var frames = doc.querySelectorAll('iframe,frame');\n" +
  "      for (var i=0;i<frames.length;i++){\n" +
  "        try {\n" +
  "          var d = frames[i].contentDocument;\n" +
  "          if (d && d.documentElement && d.defaultView) texts.push([d.documentElement.outerHTML, d.defaultView.location.href]);\n" +
  "        } catch(e) {}\n" +
  "      }\n" +
  "      for (var j=0;j<texts.length;j++){\n" +
  "        var t = texts[j][0];\n" +
  "        var lower = t.toLowerCase();\n" +
  "        if (lower.indexOf('coursetableforstd') < 0 && lower.indexOf('coursetableform') < 0) continue;\n" +
  "        // 反串锚点 — 从 courseTableForStd 首次出现 (课表表单 action) 起切作用域:\n" +
  "        // 真实页干扰成绩表单的 addInput 排在其前, 而 semesterCalendar 排在\n" +
  "        // document.courseTableForm 绑定段之前 — action 锚点唯一两全 (§3.1-②)。\n" +
  "        var bind = lower.indexOf('coursetableforstd');\n" +
  "        if (bind < 0) bind = lower.indexOf('coursetableform');\n" +
  "        if (bind < 0) continue;\n" +
  "        var scope = t.substring(bind);\n" +
  "        if (/addInput\\(\\s*form\\s*,\\s*[\"']ids[\"']\\s*,\\s*[\"'](\\d+)[\"']/.test(scope) ||\n" +
  "            /semesterCalendar\\(\\{[^}]*[\"']?\\bvalue[\"']?\\s*:\\s*[\"'](\\d+)[\"']/.test(scope) ||\n" +
  "            /<input\\b(?=[^>]*\\sname\\s*=\\s*[\"']ids[\"'])(?=[^>]*\\svalue\\s*=\\s*[\"'](\\d+)[\"'])[^>]*>/.test(scope) || /<input\\b(?=[^>]*\\sname\\s*=\\s*[\"']semester\\.id[\"'])(?=[^>]*\\svalue\\s*=\\s*[\"'](\\d+)[\"'])[^>]*>/.test(scope)) {\n" +
  "          pageUrl = texts[j][1];\n" +
  "          return scope;\n" +
  "        }\n" +
  "      }\n" +
  "      return null;\n" +
  "    }\n" +
  "    var scope = findScope(document);\n" +
  "    var entryTried = false;\n" +
  "    var loginRe = /\\/login(\\?|$)|\\/users\\/sign_in/;\n" +
  "    // ①b 南开自动动线 (issue #236): 未登录 eamis 根返 148 字节桩页 (wusir96 2025-05 实测),\n" +
  "    //   登录成功也不自动落到课表页 → 停门户无 scope。仅 host 命中 eamis.nankai.edu.cn (含 webvpn\n" +
  "    //   hex 前缀形态) 时 GET 课表入口页取 scope 重试; 未登录被 302 踢回 /login → loginRe 报\n" +
  "    //   SESSION_EXPIRED。动线 = jxy18100 scrape_now.py (直接 navigate courseTableForStd.action)\n" +
  "    //   + zawnpn Dart 链 + liyue983 用户脚本直 GET 三源共识。NBCC 等其余校 host 不命中 → 行为不变。\n" +
  "    function tryEntryPage(done){\n" +
  "      if (scope || entryTried || !location.hostname.match(/eamis\\.nankai\\.edu\\.cn/)) { done(); return; }\n" +
  "      entryTried = true;\n" +
  "      var entryUrl = new URL('courseTableForStd.action', pageUrl).href;\n" +
  "      fetch(entryUrl, {credentials:\"same-origin\", headers:{\"X-Requested-With\":\"XMLHttpRequest\"}}).then(function(r){\n" +
  "        if (loginRe.test(r.url)) { fail('登录态已失效,请在 WebView 内重新登录后再试'); return; }\n" +
  "        return r.text().then(function(t){\n" +
  "          var d = document.implementation.createHTMLDocument('');\n" +
  "          d.documentElement.innerHTML = t;\n" +
  "          scope = findScope(d, entryUrl);\n" +
  "          done();\n" +
  "        });\n" +
  "      }).catch(function(e){ done(); });\n" +
  "    }\n" +
  "    function run(){\n" +
  "    // ② 参数提取 (宽松 regex, §4; ids 取不到 → 不猜, 直接 err)\n" +
  "    function pick(re){ var m = scope.match(re); return m ? m[1] : null; }\n" +
  "    var ids = pick(/addInput\\(\\s*form\\s*,\\s*[\"']ids[\"']\\s*,\\s*[\"'](\\d+)[\"']/)\n" +
  "           || pick(/<input\\b(?=[^>]*\\sname\\s*=\\s*[\"']ids[\"'])(?=[^>]*\\svalue\\s*=\\s*[\"'](\\d+)[\"'])[^>]*>/);\n" +
  "    if (!ids) { fail('未能从课表页提取学号参数, 请在课表页停留后重试'); return; }\n" +
  "    var semCal = pick(/semesterCalendar\\(\\{[^}]*[\"']?\\bvalue[\"']?\\s*:\\s*[\"'](\\d+)[\"']/)\n" +
  "              || pick(/<input\\b(?=[^>]*\\sname\\s*=\\s*[\"']semester\\.id[\"'])(?=[^>]*\\svalue\\s*=\\s*[\"'](\\d+)[\"'])[^>]*>/);\n" +
  "    var semHidden = pick(/<input\\b(?=[^>]*\\sname\\s*=\\s*[\"']semester\\.id[\"'])(?=[^>]*\\svalue\\s*=\\s*[\"'](\\d+)[\"'])[^>]*>/);\n" +
  "    var projectId = pick(/<input\\b(?=[^>]*\\sname\\s*=\\s*[\"']project\\.id[\"'])(?=[^>]*\\svalue\\s*=\\s*[\"'](\\d+)[\"'])[^>]*>/) || '1';\n" +
  "    // ③ 候选 ≤3 组, Dart buildCourseTableParamsCandidates 同序 (§3.1-③), 去重\n" +
  "    var semesters = [];\n" +
  "    if (semCal) semesters.push(semCal);\n" +
  "    if (semHidden && semHidden !== semCal) semesters.push(semHidden);\n" +
  "    if (semesters.length === 0) { fail('未能从课表页提取学期参数, 请在课表页停留后重试'); return; }\n" +
  "    var seen = {}; var cands = [];\n" +
  "    for (var s=0;s<semesters.length;s++){\n" +
  "      var a = 'ignoreHead=1&setting.kind=std&startWeek=&project.id=' + projectId + '&semester.id=' + semesters[s] + '&ids=' + ids;\n" +
  "      var b = 'ignoreHead=1&setting.kind=std&startWeek=&semester.id=' + semesters[s] + '&ids=' + ids;\n" +
  "      if (!seen[a]) { seen[a]=1; cands.push(a); }\n" +
  "      if (!seen[b]) { seen[b]=1; cands.push(b); }\n" +
  "    }\n" +
  "    cands = cands.slice(0,3);\n" +
  "    // ④ 依序 POST 相对 endpoint (表单所在文档目录解析, 门户 hex 前缀自动保留) + ⑤ 判据链\n" +
  "    var endpoint = new URL('courseTableForStd!courseTable.action', pageUrl).href;\n" +
  "    function next(i){\n" +
  "      if (i >= cands.length) { fail('教务页未返回课表数据,请在课表页停留后重试'); return; }\n" +
  "      fetch(endpoint, {\n" +
  "        method:\"POST\",\n" +
  "        credentials:\"same-origin\",\n" +
  "        headers:{\"Content-Type\":\"application/x-www-form-urlencoded; charset=UTF-8\",\"X-Requested-With\":\"XMLHttpRequest\"},\n" +
  "        body:cands[i]\n" +
  "      }).then(function(r){\n" +
  "        return r.text().then(function(t){ return {url:r.url, text:t}; });\n" +
  "      }).then(function(res){\n" +
  "        if (loginRe.test(res.url)) { fail('登录态已失效,请在 WebView 内重新登录后再试'); return; }\n" +
  "        if (res.text.indexOf(\"new TaskActivity(\") >= 0) {\n" +
  "          window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:res.text, periods:[]}));\n" +
  "          return;\n" +
  "        }\n" +
  "        next(i+1);\n" +
  "      }).catch(function(e){ fail(String(e)); });\n" +
  "    }\n" +
  "    next(0);\n" +
  "    }\n" +
  "    if (scope) run();\n" +
  "    else tryEntryPage(function(){\n" +
  "      if (!scope) { fail('请先在门户进入 教务管理→我的课表 页面后再点导入'); return; }\n" +
  "      run();\n" +
  "    });\n" +
  "  } catch(err) {\n" +
  "    fail(String(err));\n" +
  "  }\n" +
  "})();";
/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const BJTU_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  function finish(payload) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(payload));\n" +
  "  }\n" +
  "  function err(msg) {\n" +
  "    finish({ok:false, err:msg});\n" +
  "  }\n" +
  "  try {\n" +
  "    if (location.hostname.indexOf('bjtu.edu.cn') < 0) {\n" +
  "      err('请先在北京交通大学教务页面 (aa.bjtu.edu.cn) 登录后再点导入');\n" +
  "      return;\n" +
  "    }\n" +
  "    var LABEL_RE = new RegExp('第\\\\s*(\\\\d+)\\\\s*节');\n" +
  "    var TIME_RE = new RegExp('(\\\\d{1,2}:\\\\d{2})\\\\s*[-–—~至]\\\\s*(\\\\d{1,2}:\\\\d{2})');\n" +
  "    function get(path) {\n" +
  "      return fetch(path, {credentials:'include'}).then(function(r){\n" +
  "        return r.text().then(function(body){ return {status: r.status, body: body}; });\n" +
  "      });\n" +
  "    }\n" +
  "    function isLoginExpired(ctx) {\n" +
  "      return (ctx.body || '').indexOf('/client/login/') >= 0 &&\n" +
  "             (ctx.body || '').indexOf('星期一') < 0;\n" +
  "    }\n" +
  "    function periodsFrom(html) {\n" +
  "      var periods = [];\n" +
  "      try {\n" +
  "        var doc = new DOMParser().parseFromString(html, 'text/html');\n" +
  "        var rows = doc.querySelectorAll('tr');\n" +
  "        var seen = {};\n" +
  "        for (var i = 0; i < rows.length; i++) {\n" +
  "          var cell = rows[i].querySelector('th,td');\n" +
  "          if (!cell) continue;\n" +
  "          var text = cell.textContent || '';\n" +
  "          var lm = text.match(LABEL_RE);\n" +
  "          if (!lm) continue;\n" +
  "          var node = parseInt(lm[1], 10);\n" +
  "          if (seen[node]) continue;\n" +
  "          seen[node] = true;\n" +
  "          var tm = text.match(TIME_RE);\n" +
  "          periods.push({node: node, start: tm ? tm[1] : '', end: tm ? tm[2] : ''});\n" +
  "        }\n" +
  "        periods.sort(function(a,b){ return a.node - b.node; });\n" +
  "      } catch(e) { periods = []; }\n" +
  "      return periods;\n" +
  "    }\n" +
  "    Promise.all([\n" +
  "      get('/course_selection/courseselect/stuschedule/'),\n" +
  "      get('/course_selection/courseselecttask/schedule/')\n" +
  "    ])\n" +
  "    .then(function(rs){\n" +
  "      var a = rs[0], b = rs[1];\n" +
  "      if (isLoginExpired(a) && isLoginExpired(b)) {\n" +
  "        err('登录已失效，请重新登录后再点导入');\n" +
  "        return;\n" +
  "      }\n" +
  "      if ((a.body || '').length < 200 && (b.body || '').length < 200) {\n" +
  "        err('课表页返回内容为空，请先在教务里打开课表页后再点导入');\n" +
  "        return;\n" +
  "      }\n" +
  "      var combined = '<!--sleepy-bjtu-doc:stuschedule-->' + (a.body || '') +\n" +
  "                     '<!--sleepy-bjtu-doc:schedule-->' + (b.body || '');\n" +
  "      var periods = periodsFrom(a.body || '');\n" +
  "      if (periods.length === 0) periods = periodsFrom(b.body || '');\n" +
  "      finish({ok:true, data:combined, periods:periods});\n" +
  "    })\n" +
  "    .catch(function(e){\n" +
  "      err('抓取失败: ' + String(e && e.message ? e.message : e) + '（登录会话可能已失效，请重新登录）');\n" +
  "    });\n" +
  "  } catch(e) {\n" +
  "    err(String(e && e.message ? e.message : e));\n" +
  "  }\n" +
  "})();";

/** Android JwWebViewLoginScreen.kt SEU 分支内联替换块 — 逐字节同源移植。 */
export const SEU_WISEDU_PATCH: string =
  "var selected = document.querySelector('#dqxnxq2');\n" +
  "  if (!selected) {\n" +
  "    var frames = document.querySelectorAll('iframe');\n" +
  "    for (var fi = 0; fi < frames.length && !selected; fi++) {\n" +
  "      try { selected = frames[fi].contentDocument.querySelector('#dqxnxq2'); }\n" +
  "      catch(e) { /* cross-origin frame cannot expose its selected term */ }\n" +
  "    }\n" +
  "  }\n" +
  "  var selectedCode = selected && (selected.value || selected.getAttribute('value'));\n" +
  "  if (selectedCode) xnxq = String(selectedCode);\n" +
  "  var selects = document.querySelectorAll('select');";

/** Stud.IP（德语区高校）核心 REST 课表抓取脚本。Android 真源逐字节同源移植。 */
export const STUDIP_FETCH_JS: string =
  "\n" +
  "(function(){\n" +
  "  function get(path) {\n" +
  "    return fetch('/api.php/' + path, {credentials:'include'}).then(function(response){\n" +
  "      if (!response.ok) throw new Error('STUDIP_HTTP_' + response.status);\n" +
  "      return response.json();\n" +
  "    });\n" +
  "  }\n" +
  "  function post(result) {\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function selectedSemester() {\n" +
  "    var chooser = document.querySelector('select[name=\"semester_id\"]');\n" +
  "    return chooser ? chooser.value : new URLSearchParams(location.search).get('semester_id');\n" +
  "  }\n" +
  "  return Promise.resolve().then(function(){\n" +
  "    var term = selectedSemester();\n" +
  "    var validId = /^[a-f0-9]{32}$/;\n" +
  "    if (!validId.test(term)) throw new Error('请进入 Stud.IP 个人课表并选择学期');\n" +
  "    return get('user').then(function(user){\n" +
  "      var id = user && (user.user_id || user.id ||\n" +
  "        (user.attributes && (user.attributes.user_id || user.attributes.id)));\n" +
  "      if (!validId.test(id)) throw new Error('请先登录 Stud.IP');\n" +
  "      return Promise.all([get('semester/' + term), get('user/' + id + '/schedule/' + term)]);\n" +
  "    }).then(function(values){\n" +
  "      if (term !== selectedSemester()) throw new Error('所选学期已变化，请重新导入');\n" +
  "      var semester = values[0];\n" +
  "      var schedule = values[1];\n" +
  "      if (!semester || semester.id !== term || !Number.isSafeInteger(semester.seminars_begin) ||\n" +
  "          !Number.isSafeInteger(semester.seminars_end) || semester.seminars_begin <= 0 ||\n" +
  "          semester.seminars_end <= semester.seminars_begin) throw new Error('无法确认所选学期的授课日期');\n" +
  "      if (!schedule || typeof schedule !== 'object' || Object.keys(schedule).some(function(day){\n" +
  "        return !/^[0-6]$/.test(day);\n" +
  "      })) throw new Error('无法识别 Stud.IP 课表');\n" +
  "      return {sleepyStudIp:true, schedule:schedule, semesterBegin:semester.seminars_begin,\n" +
  "        semesterEnd:semester.seminars_end};\n" +
  "    });\n" +
  "  }).then(function(payload){\n" +
  "    post({ok:true, data:JSON.stringify(payload)});\n" +
  "  }, function(error){\n" +
  "    post({ok:false, err:String(error)});\n" +
  "  });\n" +
  "})();\n";
