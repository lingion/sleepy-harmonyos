/**
 * JwDiagnosticJs - Android ui/screen/imports/JwWebViewLoginScreen.kt 排查全量包 JS 真源逐字节同源移植。
 * 不变量: 各常量与 Android 仓真源逐字节相等 (跨语言 invariant, tools/harmony/audit-fetchjs-diff.mjs 对账)。
 */

/** DOM 可点元素清单 (a/button/input/select/textarea/label), 排查包 dom-inventory.txt 真源。 */
export const DOM_INVENTORY_JS: string =
  "\n" +
  "(function(){\n" +
  "  function safe(t){return t==null?'':String(t);}\n" +
  "  function cls(el){return el && el.className ? String(el.className) : '';}\n" +
  "  function attrs(el){\n" +
  "    var o = {};\n" +
  "    try {\n" +
  "      var attrs = el.attributes || [];\n" +
  "      for (var i=0;i<attrs.length;i++){\n" +
  "        var a = attrs[i];\n" +
  "        if (a && a.specified !== false) o[a.name] = safe(a.value).slice(0,200);\n" +
  "      }\n" +
  "    } catch(e){}\n" +
  "    return o;\n" +
  "  }\n" +
  "  var CLICKABLE = ['a','button','input','select','textarea','label'];\n" +
  "  var items = [];\n" +
  "  var byTag = {};\n" +
  "  for (var i=0;i<CLICKABLE.length;i++){\n" +
  "    var tag = CLICKABLE[i];\n" +
  "    var nodes;\n" +
  "    try { nodes = document.getElementsByTagName(tag); } catch(e){ nodes = []; }\n" +
  "    for (var j=0;j<nodes.length;j++){\n" +
  "      var el = nodes[j];\n" +
  "      var rect = null;\n" +
  "      try { rect = el.getBoundingClientRect(); } catch(e){}\n" +
  "      if (rect && (rect.width===0 && rect.height===0)) continue;  // 跳过零尺寸隐藏控件\n" +
  "      var text = '';\n" +
  "      try { text = (el.innerText || el.textContent || el.value || '').replace(/\\\\s+/g,' ').trim().slice(0,120); } catch(e){}\n" +
  "      items.push({\n" +
  "        tag: tag,\n" +
  "        id: safe(el.id),\n" +
  "        name: safe(el.name),\n" +
  "        type: safe(el.type),\n" +
  "        text: text,\n" +
  "        cls: cls(el),\n" +
  "        href: el.getAttribute ? safe(el.getAttribute('href')) : '',\n" +
  "        onclick: el.getAttribute ? safe(el.getAttribute('onclick')) : '',\n" +
  "        disabled: !!el.disabled,\n" +
  "        hidden: !!el.hidden || safe(el.style && el.style.display)==='none',\n" +
  "        rect: rect ? {x:Math.round(rect.x),y:Math.round(rect.y),w:Math.round(rect.width),h:Math.round(rect.height)} : null,\n" +
  "        attrs: attrs(el)\n" +
  "      });\n" +
  "    }\n" +
  "    byTag[tag] = nodes.length;\n" +
  "  }\n" +
  "  return JSON.stringify({url:location.href, total:items.length, byTag:byTag, items:items});\n" +
  "})";

/** Web Storage 全键值 (sessionStorage + localStorage), 1B 不脱敏, 导出边界统一脱敏。 */
export const STORAGE_JS: string =
  "\n" +
  "(function(){\n" +
  "  var out = {sessionStorage:{}, localStorage:{}, url:location.href};\n" +
  "  ['sessionStorage','localStorage'].forEach(function(sn){\n" +
  "    try {\n" +
  "      var st = window[sn]; var m = {};\n" +
  "      if (st) { for (var i=0;i<st.length;i++){ var k=st.key(i); try{ m[k]=String(st.getItem(k)); }catch(e){} } }\n" +
  "      out[sn] = m;\n" +
  "    } catch(e) {}\n" +
  "  });\n" +
  "  return JSON.stringify(out);\n" +
  "})";

/** 页面链接/表单动作全集 + select 下拉枚举 (学期码)。 */
export const LINKS_JS: string =
  "\n" +
  "(function(){\n" +
  "  function abs(h){ try { return new URL(h, location.href).href; } catch(e){ return h; } }\n" +
  "  var seen={}, links=[];\n" +
  "  var els=document.querySelectorAll('a[href],iframe[src],form[action]');\n" +
  "  for (var i=0;i<els.length;i++){\n" +
  "    var h=els[i].getAttribute('href')||els[i].getAttribute('src')||els[i].getAttribute('action')||'';\n" +
  "    if ((h.indexOf('http')===0||h.charAt(0)==='/') && !seen[h]) { seen[h]=1; links.push(abs(h)); }\n" +
  "  }\n" +
  "  var selects=[];\n" +
  "  var ss=document.querySelectorAll('select');\n" +
  "  for (var s=0;s<ss.length;s++){\n" +
  "    var opts=[];\n" +
  "    var os=ss[s].querySelectorAll('option');\n" +
  "    for (var o=0;o<os.length;o++){\n" +
  "      opts.push({v: os[o].getAttribute('value')||'', t: (os[o].textContent||'').trim().slice(0,60)});\n" +
  "    }\n" +
  "    if (opts.length) selects.push({sel:s, name:ss[s].getAttribute('name')||'', id:ss[s].id||'', opts:opts});\n" +
  "  }\n" +
  "  return JSON.stringify({url:location.href, links:links, selects:selects});\n" +
  "})";

/** 被动运行时网络记录器。生产契约: window.__sleepyDiagNetworkRecords 同时被 ZF_NEW_FETCH_JS 被动课表捕获消费, 不得按 DEBUG 门控安装或改记录字段名。 */
export const DIAGNOSTIC_NETWORK_INSTALL_JS: string =
  "\n" +
  "(function(){\n" +
  "  if (window.__sleepyDiagNetworkInstalled) return;\n" +
  "  window.__sleepyDiagNetworkInstalled = true;\n" +
  "  var rows = window.__sleepyDiagNetworkRecords = [];\n" +
  "  var MAX_ROWS = 500, MAX_BODY = 512 * 1024;\n" +
  "  function trim(v){ v = v == null ? '' : String(v); return v.length > MAX_BODY ? v.slice(0, MAX_BODY) + '\\\\n[truncated]' : v; }\n" +
  "  function headers(h){ var o={}; try { h && h.forEach(function(v,k){o[k]=v;}); } catch(e) {} return o; }\n" +
  "  function push(x){ x.ts = Date.now(); rows.push(x); if(rows.length > MAX_ROWS) rows.shift(); }\n" +
  "  function instrument(win){\n" +
  "    try {\n" +
  "      if (!win || win.__sleepyDiagNetworkFramed) return;\n" +
  "      win.__sleepyDiagNetworkFramed = true;\n" +
  "      var nf = win.fetch;\n" +
  "      if (nf) win.fetch = function(input, init){\n" +
  "        var reqUrl = typeof input === 'string' ? input : (input && input.url) || '';\n" +
  "        var method = (init && init.method) || (input && input.method) || 'GET';\n" +
  "        var reqBody = init && init.body != null ? String(init.body) : '';\n" +
  "        var reqHeaders = {};\n" +
  "        try { if (input && input.headers) reqHeaders = headers(input.headers); } catch(e) {}\n" +
  "        try { if (init && init.headers) { var ih = headers(init.headers); for (var hk in ih) reqHeaders[hk]=ih[hk]; } } catch(e) {}\n" +
  "        return nf.apply(this, arguments).then(function(r){\n" +
  "          var x={source:'fetch',url:r.url || reqUrl,finalUrl:r.url || reqUrl,method:String(method).toUpperCase(),requestBody:trim(reqBody),requestHeaders:reqHeaders,status:r.status,ok:r.ok,responseHeaders:headers(r.headers),frame:win===window?'top':'frame'};\n" +
  "          try { x.redirected=!!r.redirected; } catch(e) {}\n" +
  "          return r.clone().text().then(function(b){ x.responseBody=trim(b); push(x); return r; },function(e){x.error=String(e);push(x);return r;});\n" +
  "        }, function(e){ push({source:'fetch',url:reqUrl,method:String(method).toUpperCase(),requestBody:trim(reqBody),status:0,error:String(e),frame:win===window?'top':'frame'}); throw e; });\n" +
  "      };\n" +
  "      var NX = win.XMLHttpRequest;\n" +
  "      if (NX) {\n" +
  "        var open = NX.prototype.open, send = NX.prototype.send, setHeader = NX.prototype.setRequestHeader;\n" +
  "        NX.prototype.open = function(method,url){ this.__sleepyDiag={method:String(method||'GET').toUpperCase(),url:String(url||''),headers:{}}; return open.apply(this,arguments); };\n" +
  "        NX.prototype.setRequestHeader = function(k,v){ if(this.__sleepyDiag) this.__sleepyDiag.headers[k]=String(v); return setHeader.apply(this,arguments); };\n" +
  "        NX.prototype.send = function(body){ var xhr=this, meta=this.__sleepyDiag || {method:'GET',url:''}; meta.requestBody=trim(body == null ? '' : body); function done(){ var x={source:'xhr',url:meta.url,finalUrl:meta.url,method:meta.method,requestBody:meta.requestBody,status:0,requestHeaders:meta.headers,frame:win===window?'top':'frame'}; try{x.status=xhr.status;x.responseHeaders=xhr.getAllResponseHeaders();x.responseBody=trim(typeof xhr.responseText==='string'?xhr.responseText:'');}catch(e){x.error=String(e);} push(x); } this.addEventListener('loadend',done,{once:true}); return send.apply(this,arguments); };\n" +
  "      }\n" +
  "    } catch(e) {}\n" +
  "  }\n" +
  "  instrument(window);\n" +
  "  // 同源 iframe 立即 instrument (XJU PageFrame / HEBZYHJ qz 等 frameset 教务)\n" +
  "  try { for (var i=0;i<window.frames.length;i++) instrument(window.frames[i]); } catch(e) {}\n" +
  "  // 迟加载的子帧 — setInterval 兜底, 适配 history API 重置的 frame\n" +
  "  setInterval(function(){\n" +
  "    try { for (var j=0;j<window.frames.length;j++) instrument(window.frames[j]); } catch(e) {}\n" +
  "  }, 1500);\n" +
  "})();";

/** 运行时网络记录快照 (pull)。 */
export const DIAGNOSTIC_NETWORK_SNAPSHOT_JS: string =
  "\n" +
  "(function(){ try { return JSON.stringify({live:window.__sleepyDiagNetworkRecords || []}); } catch(e) { return '{\\\"live\\\":[]}'; } })()";

/** 网络请求重放 + 1..25 周串行重放, 结果经 __sleepyDiagBridge.onReplayResult 回传。 */
export const DIAGNOSTIC_NETWORK_EXPORT_JS: string =
  "\n" +
  "(function(){\n" +
  "  var live = window.__sleepyDiagNetworkRecords || [];\n" +
  "  var same = function(u){ try{return new URL(u,location.href).origin===location.origin;}catch(e){return false;} };\n" +
  "  var replaceParam = function(text,name,value){\n" +
  "    var re = new RegExp('([?&]' + name + '=|(^|&)'+name+'=)([^&]*)','i');\n" +
  "    return re.test(text) ? text.replace(re,function(_,p){return p+encodeURIComponent(value);}) : text;\n" +
  "  };\n" +
  "  var weekOf = function(r){\n" +
  "    var s=(r.url||'')+'\\n'+(r.requestBody||'');\n" +
  "    var m=s.match(/(?:^|[?&\\s])((?:week|zc|weekIndex|zhouci|xq))=([^&\\s]*)/i);\n" +
  "    return m ? {name:m[1],value:m[2]} : null;\n" +
  "  };\n" +
  "  var call = function(url, method, body, headers){\n" +
  "    var opts={method:method,credentials:'include',cache:'no-store'};\n" +
  "    if(method==='POST'){opts.body=body||''; opts.headers=headers||{'Content-Type':'application/x-www-form-urlencoded;charset=UTF-8'};}\n" +
  "    return fetch(url,opts).then(function(r){return r.text().then(function(b){return {url:r.url||url,method:method,status:r.status,body:b,headers:(function(){var o={};try{r.headers.forEach(function(v,k){o[k]=v;});}catch(e){}return o;})()};});}).catch(function(e){return {url:url,method:method,status:0,error:String(e)};});\n" +
  "  };\n" +
  "  var replay = [];\n" +
  "  var jobs=[];\n" +
  "  for(var i=0;i<live.length && jobs.length<40;i++){\n" +
  "    var r=live[i]; if(!r||!same(r.url)||!r.url||r.source==='resource') continue;\n" +
  "    if(String(r.method).toUpperCase()==='POST') jobs.push(call(r.url,'POST',r.requestBody||'',r.requestHeaders||{}));\n" +
  "  }\n" +
  "  Promise.all(jobs).then(function(rs){ replay=rs; flushWeeks(replay); },function(){ flushWeeks(replay); });\n" +
  "\n" +
  "  var weekState = [];\n" +
  "  function flushWeeks(replay){\n" +
  "    var seen={};\n" +
  "    for(var i=0;i<live.length && Object.keys(seen).length<10;i++){\n" +
  "      var r=live[i], w=weekOf(r); if(!r||!w||!same(r.url)) continue;\n" +
  "      var key=r.method+' '+r.url+' '+w.name; if(seen[key]) continue; seen[key]=1;\n" +
  "      weekState.push({key:key,r:r,name:w.name});\n" +
  "    }\n" +
  "    // 周重放必须串行(对齐桌面 collector): 校务服务器对 10 API × 25 周并发 = 风控/封禁风险。\n" +
  "    // 链式 reduce 逐个请求, 单项失败不影响后续。\n" +
  "    var tasks=[];\n" +
  "    weekState.forEach(function(ws){\n" +
  "      for(var n=1;n<=25;n++){\n" +
  "        var r=ws.r, method=String(r.method).toUpperCase();\n" +
  "        var u=r.url, b=r.requestBody||'';\n" +
  "        if(method==='POST') b=replaceParam(b,ws.name,String(n)); else u=replaceParam(u,ws.name,String(n));\n" +
  "        (function(week, weekName, weekMethod, weekUrl, weekBody){\n" +
  "          tasks.push(function(){\n" +
  "            return call(weekUrl,weekMethod,weekBody,ws.r.requestHeaders||{}).then(function(res){\n" +
  "              res.week=week; res.name=weekName; res.url=res.url || weekUrl; return res;\n" +
  "            }).catch(function(e){return {week:week,name:weekName,method:weekMethod,url:weekUrl,status:0,error:String(e)};});\n" +
  "          });\n" +
  "        })(n, ws.name, method, u, b);\n" +
  "      }\n" +
  "    });\n" +
  "    tasks.reduce(function(p,fn){\n" +
  "      return p.then(function(rs){ return fn().then(function(r){ rs.push(r); return rs; }); });\n" +
  "    }, Promise.resolve([])).then(function(rs){\n" +
  "      try { __sleepyDiagBridge.onReplayResult(JSON.stringify({live:live,replay:replay,weeks:rs})); } catch(e) {}\n" +
  "    }, function(){\n" +
  "      try { __sleepyDiagBridge.onReplayResult(JSON.stringify({live:live,replay:replay,weeks:[]})); } catch(e) {}\n" +
  "    });\n" +
  "  }\n" +
  "})()";

/** 同源文本资源重取 (仅 GET), 失败项保留 error 元数据, 结果经 __sleepyDiagBridge.onReplayResult 回传。 */
export const RESOURCE_REPLAY_JS: string =
  "\n" +
  "(function(){\n" +
  "  var entries=[];\n" +
  "  var seen={};\n" +
  "  var resources=[];\n" +
  "  try { resources=performance.getEntriesByType('resource') || []; } catch(e) {}\n" +
  "  resources.push({name:location.href, initiatorType:'document'});\n" +
  "  function sameOrigin(u){ try { return new URL(u,location.href).origin===location.origin; } catch(e){ return false; } }\n" +
  "  function abs(u){ try { return new URL(u,location.href).href; } catch(e){ return String(u||''); } }\n" +
  "  function one(u){\n" +
  "    u=abs(u);\n" +
  "    if (!u || seen[u] || !sameOrigin(u)) return Promise.resolve();\n" +
  "    seen[u]=1;\n" +
  "    var controller = window.AbortController ? new AbortController() : null;\n" +
  "    var timer = controller ? setTimeout(function(){controller.abort();},5000) : null;\n" +
  "    var opts={method:'GET',credentials:'include',cache:'force-cache'};\n" +
  "    if (controller) opts.signal=controller.signal;\n" +
  "    return fetch(u,opts)\n" +
  "      .then(function(r){\n" +
  "        return r.text().then(function(body){\n" +
  "          entries.push({url:u,status:r.status,mime:r.headers.get('content-type')||'',body:body});\n" +
  "        });\n" +
  "      })\n" +
  "      .catch(function(e){ entries.push({url:u,status:0,mime:'',error:String(e)}); })\n" +
  "      .then(function(){ if (timer) clearTimeout(timer); });\n" +
  "  }\n" +
  "  var jobs=[];\n" +
  "  for (var i=0;i<resources.length;i++) {\n" +
  "    var u=resources[i] && resources[i].name;\n" +
  "    if (u) jobs.push(one(u));\n" +
  "  }\n" +
  "  function done(){\n" +
  "    try { __sleepyDiagBridge.onReplayResult(JSON.stringify(entries)); } catch(e) {}\n" +
  "  }\n" +
  "  var all = Promise.all(jobs);\n" +
  "  var totalTimer = setTimeout(function(){ done(); },15000);\n" +
  "  all.then(function(){ clearTimeout(totalTimer); done(); },function(){ clearTimeout(totalTimer); done(); });\n" +
  "})()";
