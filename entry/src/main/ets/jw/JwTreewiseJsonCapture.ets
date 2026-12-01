/**
 * JwTreewiseJsonCapture - Android ui/screen/imports/JwTreewiseJsonCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const FETCH_JS: string =
  "(async function(){\n" +
  "  var type = '__TREEWISE_TYPE__', finished = false;\n" +
  "  var controller = typeof AbortController !== 'undefined' ? new AbortController() : null;\n" +
  "  var deadline = setTimeout(function(){fail('课表读取超时，请重试');},20000);\n" +
  "  function finish(result) {\n" +
  "    if (finished) return;\n" +
  "    finished = true; clearTimeout(deadline); if (controller) controller.abort();\n" +
  "    window.__sleepyBridge.onWiseduResult(JSON.stringify(result));\n" +
  "  }\n" +
  "  function fail(message) {finish({ok:false,err:message,format:'treewise-'+type});}\n" +
  "  function object(v) {return v !== null && typeof v === 'object' && !Array.isArray(v);}\n" +
  "  function scalar(v) {return typeof v === 'string' || typeof v === 'number' ? String(v).trim() : '';}\n" +
  "  function id(v) {if(typeof v==='number'&&!Number.isSafeInteger(v))throw new Error('页面标识不是精确整数');var s=scalar(v); if (!/^[1-9][0-9]*$/.test(s)) throw new Error('页面标识格式无法识别'); return s;}\n" +
  "  function unique(values,label,required) {\n" +
  "    values=values.filter(function(v,i){return values.indexOf(v)===i;});\n" +
  "    if (values.length>1) throw new Error('页面存在冲突的'+label);\n" +
  "    if (!values.length && required) throw new Error('页面没有当前'+label+'，请打开课表并完成选择');\n" +
  "    return values.length ? values[0] : '';\n" +
  "  }\n" +
  "  function semester(W) {\n" +
  "    var values=[], nodes=W.document.querySelectorAll('#allSemesters,[name=\"semesterId\"],#semesterId,option[name=\"semesterAssoc\"]');\n" +
  "    for(var i=0;i<nodes.length;i++) {\n" +
  "      var n=nodes[i]; if(String(n.tagName).toLowerCase()==='option' && !n.selected) continue;\n" +
  "      var v=scalar(n.value); if(v) values.push(id(v));\n" +
  "    }\n" +
  "    var query=new URL(W.location.href).searchParams.getAll('semesterId');\n" +
  "    for(var j=0;j<query.length;j++) if(scalar(query[j])) values.push(id(query[j]));\n" +
  "    var path=/\\/semester\\/([1-9][0-9]*)\\//.exec(W.location.pathname);\n" +
  "    if(path) values.push(path[1]);\n" +
  "    return unique(values,'学期',true);\n" +
  "  }\n" +
  "  function pageId(W,name,array) {\n" +
  "    var values=[];\n" +
  "    function add(v) {\n" +
  "      if(array) {if(!Array.isArray(v)||v.length!==1) throw new Error('页面学生标识不是唯一值');v=v[0];}\n" +
  "      if(v!==undefined && v!==null && v!=='') values.push(id(v));\n" +
  "    }\n" +
  "    if(W[name]!==undefined) add(W[name]);\n" +
  "    var scripts=W.document.querySelectorAll('script'), pattern=new RegExp('(?:var|let|const)\\\\s+'+name+'\\\\s*=\\\\s*([^;]+);','g');\n" +
  "    for(var i=0;i<scripts.length;i++) {\n" +
  "      var text=scripts[i].textContent || '',m;\n" +
  "      while((m=pattern.exec(text))) {\n" +
  "        var raw=m[1].trim();if(!array && /^(?:null|undefined|''|\"\"|['\"].*\\$.*['\"])$/.test(raw))continue;var number=array ? /^\\[\\s*['\"]?([1-9][0-9]*)['\"]?\\s*\\]$/.exec(raw) : /^['\"]?([1-9][0-9]*)['\"]?$/.exec(raw);\n" +
  "        if(!number) throw new Error('页面'+name+'标识格式无法识别');\n" +
  "        values.push(number[1]);\n" +
  "      }\n" +
  "    }\n" +
  "    return unique(values,name,false);\n" +
  "  }\n" +
  "  function pageBiz(W) {\n" +
  "    var values=[], v=pageId(W,'bizTypeId',false);if(v)values.push(v);\n" +
  "    var scripts=W.document.querySelectorAll('script'),pattern=/bizTypeId\\s*:\\s*['\"]?([1-9][0-9]*)['\"]?\\s*[,}]/g;\n" +
  "    for(var i=0;i<scripts.length;i++){var m;while((m=pattern.exec(scripts[i].textContent || '')))values.push(m[1]);}\n" +
  "    return unique(values,'业务类型',false) || '2';\n" +
  "  }\n" +
  "  function printUrl(W,base,term) {\n" +
  "    if(!W.performance || !W.performance.getEntriesByType) throw new Error('请先在教务页面打开打印课表后重试');\n" +
  "    var routes=[], entries=W.performance.getEntriesByType('resource');\n" +
  "    for(var i=0;i<entries.length;i++) {\n" +
  "      var u; try {u=new URL(entries[i].name,W.location.href);} catch(error){continue;}\n" +
  "      if(u.origin!==W.location.origin || u.username || u.password || u.hash) continue;\n" +
  "      var prefix=base+'/for-std/course-table/semester/'+term+'/print-data';\n" +
  "      if(u.pathname!==prefix && u.pathname.indexOf(prefix+'/')!==0) continue;\n" +
  "      var terms=u.searchParams.getAll('semesterId');\n" +
  "      if(terms.some(function(v){return v!==term;})) continue;\n" +
  "      routes.push(u.href);\n" +
  "    }\n" +
  "    return unique(routes,'当前学期打印接口',true);\n" +
  "  }\n" +
  "  function snapshot(W) {\n" +
  "    var href=W.location.href, marker='/for-std/course-table', index=W.location.pathname.indexOf(marker);\n" +
  "    if(index<0 || (W.location.pathname[index+marker.length] && W.location.pathname[index+marker.length]!=='/')) return null;\n" +
  "    var base=W.location.pathname.slice(0,index), term=semester(W), dataId='', studentId='', route='',bizId=(type==='jmu'||type==='cumtb')?pageBiz(W):'2';\n" +
  "    if(type==='hfu') {\n" +
  "      var info=/\\/for-std\\/course-table\\/info\\/([1-9][0-9]*)\\/?$/.exec(W.location.pathname), ids=[];\n" +
  "      if(info) ids.push(info[1]);\n" +
  "      var buttons=W.document.querySelectorAll('body > div > div > div:nth-child(3) > div > div.student-panel-body.info-page > button');\n" +
  "      for(var b=0;b<buttons.length;b++) if(scalar(buttons[b].value)) ids.push(id(buttons[b].value));\n" +
  "      dataId=unique(ids,'学生标识',true);\n" +
  "    } else if(type==='cumtb' || type==='jmu' || type==='nwpu') dataId=pageId(W,'dataId',false);\n" +
  "    if(type==='nwpu' && !dataId) throw new Error('页面没有 dataId，请打开个人课表后重试');\n" +
  "    if(type==='jmu') studentId=pageId(W,'studentId',true);\n" +
  "    if(type==='shuwei_new') route=printUrl(W,base,term);\n" +
  "    return {href:href,base:base,term:term,dataId:dataId,studentId:studentId,route:route,bizId:bizId};\n" +
  "  }\n" +
  "  var candidates=[],seen=[];\n" +
  "  function visit(W,depth) {\n" +
  "    if(depth>8) throw new Error('课表页面嵌套过深，请直接打开需要导入的课表');\n" +
  "    if(!W || seen.indexOf(W)>=0) return; seen.push(W);\n" +
  "    var location,frames;\n" +
  "    try {location=W.location;if(location.origin!==window.location.origin || !/^https?:$/.test(location.protocol)) return;frames=W.frames;} catch(error){return;}\n" +
  "    var selection=snapshot(W);if(selection)candidates.push({W:W,selection:selection});\n" +
  "    for(var i=0;i<frames.length;i++) visit(frames[i],depth+1);\n" +
  "  }\n" +
  "  try {\n" +
  "    visit(window,0);\n" +
  "    if(candidates.length!==1) throw new Error(candidates.length?'发现多个课表页面，请只保留需要导入的课表':'请登录教务并打开个人课表，选择需要导入的学期');\n" +
  "    var chosen=candidates[0],W=chosen.W,selected=chosen.selection,initialDocument=W.document,fingerprint=JSON.stringify(selected);\n" +
  "    function verify() {\n" +
  "      if(finished) throw new Error('采集已结束');\n" +
  "      candidates=[];seen=[];visit(window,0);\n" +
  "      if(candidates.length!==1 || candidates[0].W!==W || W.document!==initialDocument || JSON.stringify(candidates[0].selection)!==fingerprint)\n" +
  "        throw new Error('课表页面或学期已变化，请重新点击导入');\n" +
  "    }\n" +
  "    async function request(path,body) {\n" +
  "      verify();var u=new URL(path,W.location.href);\n" +
  "      if(u.origin!==W.location.origin || u.username || u.password) throw new Error('课表接口与当前页面不同源');\n" +
  "      var options={method:body===undefined?'GET':'POST',credentials:'include',mode:'same-origin',redirect:'error',headers:{'Accept':'application/json','X-Requested-With':'XMLHttpRequest'}};\n" +
  "      if(controller)options.signal=controller.signal;\n" +
  "      if(body!==undefined){options.headers['Content-Type']='application/json';options.body=JSON.stringify(body);}\n" +
  "      var response=await W.fetch(u.href,options);verify();\n" +
  "      if(!response.ok)throw new Error('课表请求失败 HTTP '+response.status);\n" +
  "      var finalUrl=new URL(response.url || u.href,u.href);\n" +
  "      if(finalUrl.origin!==u.origin || finalUrl.pathname!==u.pathname || finalUrl.search!==u.search) throw new Error('登录状态已变化，请重新登录');\n" +
  "      var text=await response.text();verify();var result;\n" +
  "      try {result=JSON.parse(text);}catch(error){throw new Error('课表接口返回不是 JSON，请重新登录');}\n" +
  "      if(!object(result) || result.success===false || result.success==='false')throw new Error('课表接口返回错误');\n" +
  "      return result;\n" +
  "    }\n" +
  "    function studentShape(result) {\n" +
  "      var tables=[];\n" +
  "      if(result.studentTableVm!==undefined)tables.push(result.studentTableVm);\n" +
  "      if(result.studentTableVms!==undefined){if(!Array.isArray(result.studentTableVms))return false;tables=tables.concat(result.studentTableVms);}\n" +
  "      return tables.length>0 && tables.every(function(t){return object(t)&&Array.isArray(t.activities);});\n" +
  "    }\n" +
  "    var result,kind='student';\n" +
  "    if(type==='shuwei_new') result=await request(selected.route);\n" +
  "    else if(type==='nwpu') result=await request(selected.base+'/for-std/course-table/semester/'+selected.term+'/print-data/'+selected.dataId+'?hasExperiment=true');\n" +
  "    else {\n" +
  "      var endpoint=selected.base+'/for-std/course-table/get-data?bizTypeId=', query='&semesterId='+selected.term+'&dataId='+selected.dataId;\n" +
  "      var data=await request(endpoint+selected.bizId+query);\n" +
  "      if(type==='jmu') {\n" +
  "        if(Object.prototype.hasOwnProperty.call(data,'lessonIds'))throw new Error('当前接口不是 studentTable 课表，请重新打开打印课表');\n" +
  "        if(!selected.studentId)throw new Error('页面没有唯一 studentId，请打开个人课表后重试');\n" +
  "        result=await request(selected.base+'/for-std/course-table/semester/'+selected.term+'/print-data/0/'+selected.studentId);\n" +
  "      } else {\n" +
  "        kind='hfu';\n" +
  "        if(!Array.isArray(data.lessonIds))throw new Error('课表响应中没有 lessonIds');\n" +
  "        if(!data.lessonIds.length)data=await request(endpoint+'23'+query);\n" +
  "        if(!Array.isArray(data.lessonIds) || !data.lessonIds.length)throw new Error('当前学期没有课程，请确认学期后重试');\n" +
  "        if(!data.lessonIds.every(function(v){return (typeof v!=='number'||Number.isSafeInteger(v)) && /^[1-9][0-9]*$/.test(scalar(v));}))throw new Error('课表课程标识格式无法识别');\n" +
  "        result=await request(selected.base+'/ws/schedule-table/datum',{lessonIds:data.lessonIds,studentId:type==='hfu'?selected.dataId:'',weekIndex:''});\n" +
  "      }\n" +
  "    }\n" +
  "    if(kind==='student' ? !studentShape(result) : !(object(result.result)&&Array.isArray(result.result.lessonList)&&Array.isArray(result.result.scheduleList)))\n" +
  "      throw new Error('课表响应结构无法识别，请确认学期和登录状态');\n" +
  "    verify();finish({ok:true,data:JSON.stringify(result),xnxq:selected.term,format:'treewise-'+type});\n" +
  "  } catch(error) {fail(String(error && error.message || error));}\n" +
  "})();";

/**
 * Android JwTreewiseJsonCapture.kt scriptFor 同构: 六校命中即取 FETCH_JS
 * 并替换 __TREEWISE_TYPE__ 占位符, 未命中返回 null。
 */
export function scriptForTreewise(type: string): string | null {
  const types: string[] = ['shuwei_new', 'jmu', 'nwpu', 'cumtb', 'ahnu', 'hfu'];
  if (types.indexOf(type) >= 0) {
    return FETCH_JS.split('__TREEWISE_TYPE__').join(type);
  }
  return null;
}
