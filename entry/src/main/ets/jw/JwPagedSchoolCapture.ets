/**
 * JwPagedSchoolCapture - Android ui/screen/imports/JwPagedSchoolCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
import { JwProtocol } from './JwProtocol';

export const PAGED_SCHOOL_FETCH_JS: string =
  "(function(){\n" +
  "  var type='__SCHOOL_TYPE__', finished=false;\n" +
  "  var controller=typeof AbortController !== 'undefined' ? new AbortController() : null;\n" +
  "  var deadline=setTimeout(function(){ fail('课表读取超时，请重试'); },60000);\n" +
  "  function finish(result){\n" +
  "    if(finished)return;\n" +
  "    if(result.ok){try{samePage();}catch(e){result={ok:false,format:type,err:e.message};}}\n" +
  "    finished=true;clearTimeout(deadline);\n" +
  "    if(controller)controller.abort();\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function fail(message){ finish({ok:false,format:type,err:message}); }\n" +
  "  function object(value){ return value!==null && typeof value==='object' && !Array.isArray(value); }\n" +
  "  function scalar(value){ return typeof value==='string' || typeof value==='number' ? String(value).trim() : ''; }\n" +
  "  function candidateFrames(w,depth,candidates){\n" +
  "    if(depth>8)throw new Error('课表页面嵌套过深，请直接打开需要导入的课表');\n" +
  "    var children=[];\n" +
  "    try {\n" +
  "      var path=w.location.pathname;\n" +
  "      if(/^https?:$/.test(w.location.protocol) && (type==='fstvc' ? /\\/studentportal\\.php(?:\\/|$)/.test(path) :\n" +
  "          /\\/(?:Login\\/MainDesktop|student(?:\\/|$))/.test(path)))candidates.push(w);\n" +
  "      for(var i=0;i<w.frames.length;i++)children.push(w.frames[i]);\n" +
  "    }catch(e){}\n" +
  "    for(var j=0;j<children.length;j++)candidateFrames(children[j],depth+1,candidates);\n" +
  "  }\n" +
  "  function controlState(doc){\n" +
  "    var nodes=doc.querySelectorAll('input,select,textarea');\n" +
  "    if(nodes.length>10000)throw new Error('页面控件过多，请直接打开课表');\n" +
  "    return JSON.stringify(Array.prototype.map.call(nodes,function(n){\n" +
  "      return [n.tagName,n.name || '',n.id || '',n.type || '',scalar(n.value),!!n.checked,\n" +
  "        n.options ? Array.prototype.map.call(n.options,function(o){return [scalar(o.value),!!o.selected];}) : null];\n" +
  "    }));\n" +
  "  }\n" +
  "  var W,initialDocument,initialHref,initialControls;\n" +
  "  try{\n" +
  "    var candidates=[];candidateFrames(window,0,candidates);\n" +
  "    if(candidates.length!==1)throw new Error('请仅打开一个学生课表页面');\n" +
  "    W=candidates[0];initialDocument=W.document;initialHref=W.location.href;initialControls=controlState(initialDocument);\n" +
  "  }catch(e){fail(e.message);return;}\n" +
  "  function samePage(){\n" +
  "    if(finished)throw new Error('采集已结束');\n" +
  "    var candidates=[];candidateFrames(window,0,candidates);\n" +
  "    if(candidates.length!==1 || candidates[0]!==W || W.document!==initialDocument || W.location.href!==initialHref)\n" +
  "      throw new Error('采集期间课表页面发生变化，请重试');\n" +
  "    if(controlState(initialDocument)!==initialControls)throw new Error('采集期间所选学期或页面控件发生变化，请重试');\n" +
  "  }\n" +
  "  async function request(path,fields,html){\n" +
  "    samePage();\n" +
  "    var url=new URL(path,initialHref);\n" +
  "    if(url.origin!==W.location.origin || url.username || url.password)throw new Error('课表接口与当前页面不一致');\n" +
  "    var options={method:fields?'POST':'GET',credentials:'include',mode:'same-origin',redirect:'error'};\n" +
  "    if(controller)options.signal=controller.signal;\n" +
  "    if(fields)options.body=new URLSearchParams(fields);\n" +
  "    var response=await W.fetch(url.href,options);\n" +
  "    samePage();\n" +
  "    if(!response.ok)throw new Error('课表请求失败 HTTP '+response.status);\n" +
  "    var finalUrl=new URL(response.url || url.href,url.href);\n" +
  "    if(finalUrl.origin!==url.origin || finalUrl.pathname!==url.pathname || finalUrl.search!==url.search)\n" +
  "      throw new Error('登录状态已变化，请重新登录');\n" +
  "    var text=await response.text();\n" +
  "    samePage();\n" +
  "    if(html)return text;\n" +
  "    var data=JSON.parse(text);\n" +
  "    if(!object(data) || data.success===false || data.success==='false')throw new Error('课表接口未返回成功结果');\n" +
  "    return data;\n" +
  "  }\n" +
  "  function total(value){\n" +
  "    var text=scalar(value);\n" +
  "    if(!/^[0-9]+$/.test(text) || Number(text)>100000)throw new Error('课程总数无效');\n" +
  "    return Number(text);\n" +
  "  }\n" +
  "  async function fetchPages(fetchPage,key,size,requireTotal){\n" +
  "    var rows=[],knownTotal=null,seen=new Set(),first;\n" +
  "    for(var page=1;page<=4000;page++){\n" +
  "      var result=await fetchPage(page);\n" +
  "      if(!first)first=result;\n" +
  "      if(!Array.isArray(result[key]))throw new Error('课表接口未返回课程数组');\n" +
  "      var items=result[key];\n" +
  "      if(items.length>size)throw new Error('课表分页格式不正确');\n" +
  "      var count=result.total===undefined || result.total===null ? null : total(result.total);\n" +
  "      if(requireTotal && count===null)throw new Error('课表缺少课程总数');\n" +
  "      if(count!==null){\n" +
  "        if(knownTotal!==null && knownTotal!==count)throw new Error('采集期间课程总数发生变化，请重试');\n" +
  "        knownTotal=count;\n" +
  "      }\n" +
  "      if(knownTotal!==null && items.length!==Math.min(size,Math.max(0,knownTotal-rows.length)))throw new Error('课表分页不完整，请重试');\n" +
  "      if(items.length){\n" +
  "        var fingerprint=JSON.stringify(items);\n" +
  "        if(seen.has(fingerprint))throw new Error('课表接口返回重复页面，请重试');\n" +
  "        seen.add(fingerprint);\n" +
  "      }\n" +
  "      rows=rows.concat(items);\n" +
  "      if(rows.length>100000)throw new Error('课表数据过多');\n" +
  "      if(knownTotal!==null ? rows.length===knownTotal : items.length<size){first[key]=rows;return first;}\n" +
  "    }\n" +
  "    throw new Error('课表分页未结束');\n" +
  "  }\n" +
  "  function fstvcEndpoint(html,prefix){\n" +
  "    var table=new DOMParser().parseFromString(html,'text/html').querySelector('table#mainlist');\n" +
  "    var match=table && /\\burl\\s*:\\s*(['\"])(.*?)\\1/.exec(table.getAttribute('data-options') || '');\n" +
  "    if(!match || !match[2].trim())throw new Error('未找到课表接口，请重新打开学习进度页面');\n" +
  "    var path=match[2].trim();\n" +
  "    if(/^(?:[a-z][a-z0-9+.-]*:|\\/\\/)/i.test(path)){\n" +
  "      var absolute=new URL(path,W.location.href);\n" +
  "      if(absolute.origin!==W.location.origin || absolute.username || absolute.password)throw new Error('课表接口与当前页面不一致');\n" +
  "      path=absolute.href;\n" +
  "    }else{path=prefix+'/'+path.replace(/^\\/+/, '');}\n" +
  "    var resolved=new URL(path,initialHref);\n" +
  "    if(resolved.origin!==W.location.origin || resolved.username || resolved.password)throw new Error('课表接口与当前页面不一致');\n" +
  "    return resolved.href;\n" +
  "  }\n" +
  "  async function fstvc(){\n" +
  "    var prefix=W.location.pathname.slice(0,W.location.pathname.indexOf('/studentportal.php'));\n" +
  "    var sourcePath=prefix+'/studentportal.php/Jxxx/xxjdxx';\n" +
  "    var path=fstvcEndpoint(await request(sourcePath,null,true),prefix);\n" +
  "    var result=await fetchPages(function(page){return request(path,{page:String(page),rows:'30',zc:'0',sort:'skrq',order:'asc'});},'rows',30,true);\n" +
  "    if(fstvcEndpoint(await request(sourcePath,null,true),prefix)!==path)throw new Error('采集期间所选课表接口发生变化，请重试');\n" +
  "    finish({ok:true,format:type,data:JSON.stringify(result.rows)});\n" +
  "  }\n" +
  "  async function gdbh(){\n" +
  "    var marker=/\\/(?:Login\\/MainDesktop|student(?:\\/|$))/.exec(W.location.pathname);\n" +
  "    var prefix=W.location.pathname.slice(0,marker.index);\n" +
  "    var info=await request(prefix+'/student/StuInfo');\n" +
  "    var term=scalar(info.term);\n" +
  "    if(!term)throw new Error('未取得当前学期，请重新登录教务系统');\n" +
  "    var result=await fetchPages(function(page){\n" +
  "      return request(prefix+'/student/getstutable?_dc='+Date.now()+'&term='+encodeURIComponent(term)+'&page='+page+'&start='+((page-1)*50)+'&limit=50');\n" +
  "    },'data',50,false);\n" +
  "    var check=await request(prefix+'/student/StuInfo');\n" +
  "    if(scalar(check.term)!==term)throw new Error('采集期间所选学期发生变化，请重试');\n" +
  "    finish({ok:true,format:type,data:JSON.stringify(result)});\n" +
  "  }\n" +
  "  (type==='fstvc'?fstvc():gdbh()).catch(function(e){fail(e && e.message ? e.message : '课表读取失败');});\n" +
  "})();";

/**
 * Android JwPagedSchoolCapture.kt scriptFor 同构: fstvc/gdbh 命中即取
 * PAGED_SCHOOL_FETCH_JS 并替换 __SCHOOL_TYPE__ 占位符。
 */

export function scriptForPaged(type: string): string | null {
  if (type === JwProtocol.TYPE_FSTVC || type === JwProtocol.TYPE_GDBH) {
    return PAGED_SCHOOL_FETCH_JS.split('__SCHOOL_TYPE__').join(type);
  }
  return null;
}
