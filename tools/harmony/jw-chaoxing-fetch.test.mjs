// 超星综合教务 (Powered by ChaoXing) 课表抓取脚本：在沙箱里真正执行 CHAOXING_FETCH_JS,
// 不访问任何学校网站。对齐安卓 tools/test-chaoxing-fetch.js，逐条 port 全部离线场景
// （含 43e56822c / PR #590 新增的教师端 400 "Student Access Denied" 回退学生端场景）。
// 运行：node --test tools/harmony/jw-chaoxing-fetch.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const root = new URL('../../', import.meta.url).pathname;
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');

const cache = new Map();
function load(relative) {
  const filename = path.resolve(root, 'entry/src/main/ets', relative);
  const file = filename.endsWith('.ets') ? filename : `${filename}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${code}\n})`, { filename: file })(
    (name) => load(path.resolve(path.dirname(file), name)), module, module.exports);
  return module.exports;
}

const { CHAOXING_FETCH_JS } = load('jw/JwLoginFetchJs');
const script = CHAOXING_FETCH_JS;

const row = {kcmc:'数据结构',djc:3,xingqi:2,zc:'1,3,7-9周',tmc:'教师甲',croommc:'教学楼301',xqmc:'南校区'};
const term = '2026-2027-1';
function doc({context=true,selected=true,multi=true,student='abc_student-id_123',campus='campus-a',semester=term}={}) {
  const fields = context ? {xhid:student,xqdm:campus} : {};
  const options = [{value:semester,hasAttribute:key=>key==='selected'&&selected}];
  if (multi) options.push({value:'2027-2028-1',hasAttribute:()=>false});
  const select = {value:selected?semester:'',options};
  const document = {body:{innerHTML:''},fields,select,frames:[],querySelector:key=>key==='#xnxq1'?(context?select:null):
    fields[key.slice(1)]?{value:fields[key.slice(1)]}:null,querySelectorAll:key=>key==='iframe'?document.frames:[]};
  return document;
}
async function execute(o={}) {
  const calls=[],results=[],timers=new Map(); let timerId=0,late;
  const current=doc({context:!!o.legacyContext,selected:o.selected!==false});
  const loaded=doc({selected:o.selected!==false,multi:o.multi!==false});
  const location=new URL('https://example.edu'+(o.path||'/admin'));
  const frame={contentDocument:doc(o.frameContext),contentWindow:{location:new URL(o.frameUrl||'https://example.edu/admin/pkgl/xskb/queryKbForXsd')}};
  // An unpublished or single-semester timetable page can omit the semester control and keep #xhid.
  if(o.noSemesterControl)for(const page of [loaded,frame.contentDocument]){
    const read=page.querySelector;page.querySelector=key=>key==='#xnxq1'?null:read(key);
  }
  if(o.unreadableFrame)Object.defineProperty(frame,'contentDocument',{get(){throw Error('cross-origin frame');}});
  if(o.iframe)current.frames.push(frame);
  // The portal home exposes the account id as #xhid but has no semester control.
  if(o.portalHome)current.querySelector=key=>key==='#xhid'?{value:'portal-account-id'}:null;
  const fetch=async (raw,init)=>{
    const url=new URL(raw,location);calls.push({url,init});
    let text, status=200;
    if(url.pathname.endsWith('getMenuList')) {
      if(o.menuFailure) throw Error('menu unavailable');
      text=JSON.stringify(o.noMenuTerm?{menuList:[]}:{jsxq:{dataXnxq:term,xqid:'campus-a'}});
    } else if(url.pathname.endsWith('queryKbForGrdb')) {
      if(o.rowFailure)throw Error('course unavailable');
      if(o.badRequest)status=400;
      if(o.login)text='<html><form><input type="password"></form></html>';
      else if(o.badRequest)text='Missing parameter';
      else if(o.staffDenied){text='Student Access Denied';status=o.staffDenied;}
      else if(o.legacy){text='<html>not found</html>';status=404;}
      else if(o.malformed)text='broken json';
      else text=JSON.stringify(o.array?[row]:{data:o.empty?[]:[row]});
    } else if(url.pathname.endsWith('queryKbForXsd')) {
      if(o.staffDenied&&!url.pathname.includes('/xsd/')){text='Student Access Denied';status=o.staffDenied;}
      else if(o.studentPageLogin)text='<html><form><input type="password"></form></html>';
      else text='<html><input id="xhid"></html>';
    } else if(url.pathname.endsWith('sdpkkbList')) {
      if(o.staffDenied&&!url.pathname.includes('/xsd/')){text='Student Access Denied';status=o.staffDenied;}
      else if(o.xsd&&!url.pathname.includes('/xsd/')){status=404;text='<html>not found</html>';}
      else {assert.equal(url.searchParams.get('xhid'),'abc_student-id_123');
        assert.equal(url.searchParams.get('xnxq'),term);assert.equal(url.searchParams.get('xqdm'),'campus-a');
        text=JSON.stringify([row]);}
    } else if(url.pathname.endsWith('getZclistByXnxq')) {
      if(o.clockFailure)throw Error('clock unavailable');
      if(o.clockMalformed)text='<html>unavailable</html>';
      else text=JSON.stringify({data:{dqzc:9,jcsjszList:[{jc:'3',kssj:'10:00',jssj:'10:45'}]}});
    } else throw Error('unexpected '+url.pathname);
    const response={ok:status===200,status,url:url.href,headers:{get:()=>''},
      text:async()=>{if(o.mutate&&url.pathname.endsWith('getZclistByXnxq'))await o.mutate({current,frame,location});return text;},
      json:async()=>JSON.parse(text)};
    if(o.clockTimeout&&url.pathname.endsWith('getZclistByXnxq'))return new Promise(resolve=>late=()=>resolve(response));
    return response;
  };
  const window={location,document:current,__sleepyBridge:{onWiseduResult:text=>results.push(JSON.parse(text))}};
  class DOMParser{parseFromString(){return loaded;}}
  vm.runInNewContext(script,{window,location,document:current,fetch,URL,URLSearchParams,DOMParser,AbortController,
    setTimeout:fn=>{timers.set(++timerId,fn);return timerId;},clearTimeout:id=>timers.delete(id)},{timeout:1000});
  for(let i=0;i<35&&!results.length;i++)await new Promise(resolve=>setImmediate(resolve));
  if(o.clockTimeout){for(const fn of [...timers.values()])fn();if(late)late();
    for(let i=0;i<10;i++)await new Promise(resolve=>setImmediate(resolve));}
  assert.equal(results.length,1,'one terminal response');assert.equal(timers.size,0,'release optional request deadline');
  return {result:results[0],calls};
}

for(const path of ['/admin','/admin/','/'])test('prefix and exact clock fields '+path,async()=>{
  const r=await execute({path});assert.equal(r.result.ok,true,r.result.err);
  assert.deepEqual(JSON.parse(r.result.data).rows,[row]);
  assert.deepEqual(r.result.periods,[{node:3,start:'10:00',end:'10:45'}]);
  assert.equal(r.calls[0].url.pathname,(path==='/'?'':'/admin')+'/api/getMenuList');
});
test('top level array remains opaque course rows',async()=>{
  const r=await execute({array:true});assert.equal(r.result.ok,true,r.result.err);assert.deepEqual(JSON.parse(r.result.data).rows,[row]);
});
for(const failure of ['clockFailure','clockMalformed','clockTimeout'])test(failure+' keeps fetched courses',async()=>{
  const r=await execute({[failure]:true});assert.equal(r.result.ok,true,r.result.err);
  assert.deepEqual(JSON.parse(r.result.data).rows,[row]);assert.deepEqual(r.result.periods,[]);
});
for(const options of [{legacy:true,legacyContext:true},{legacy:true,menuFailure:true},
    {legacy:true,legacyContext:true,xsd:true}])test('legacy route '+JSON.stringify(options),async()=>{
  const r=await execute(options);assert.equal(r.result.ok,true,r.result.err);
  assert.deepEqual(JSON.parse(r.result.data).rows,[row]);
  assert(r.calls.some(call=>call.url.pathname==='/admin/pkgl/xskb/sdpkkbList'));
  if(options.xsd)assert(r.calls.some(call=>call.url.pathname==='/admin/xsd/pkgl/xskb/sdpkkbList'));
});
// 吉林工商学院 2026-12-28: the staff timetable answers students with HTTP 400 "Student Access Denied",
// getMenuList carries no current term, and the import starts from the portal home.
const studentPage='/admin/xsd/pkgl/xskb/queryKbForXsd',studentRows='/admin/xsd/pkgl/xskb/sdpkkbList';
for(const options of [{staffDenied:400},{staffDenied:403},{staffDenied:400,portalHome:true},
    {staffDenied:400,path:'/admin/'}])test('denied staff timetable uses the student one '+JSON.stringify(options),async()=>{
  const r=await execute({noMenuTerm:true,...options});assert.equal(r.result.ok,true,r.result.err);
  const data=JSON.parse(r.result.data);assert.deepEqual(data.rows,[row]);assert.equal(data.xnxq,term);
  const paths=r.calls.map(call=>call.url.pathname);
  assert(paths.includes(studentPage)&&paths.includes(studentRows),paths.join());
  const clock=r.calls.find(call=>call.url.pathname.endsWith('getZclistByXnxq')).url.searchParams;
  assert.equal(clock.get('xnxq'),term);assert.equal(clock.get('xqid'),'campus-a');
});
test('denied staff timetable keeps the semester chosen in the open timetable frame',async()=>{
  const r=await execute({staffDenied:400,noMenuTerm:true,portalHome:true,iframe:true});
  assert.equal(r.result.ok,true,r.result.err);
  assert(!r.calls.some(call=>call.url.pathname.endsWith('queryKbForXsd')),'live timetable frame already has the parameters');
  assert(r.calls.some(call=>call.url.pathname===studentRows));
});
for(const options of [{legacy:true},{staffDenied:400},{staffDenied:400,portalHome:true,iframe:true}])
  test('timetable page without a semester control still supplies the student id '+JSON.stringify(options),async()=>{
    const r=await execute({noSemesterControl:true,...options});assert.equal(r.result.ok,true,r.result.err);
    assert.deepEqual(JSON.parse(r.result.data).rows,[row]);
    assert.equal(r.calls.some(call=>call.url.pathname.endsWith('queryKbForXsd')),!options.iframe);
  });
test('denied staff timetable without a selected semester cannot guess',async()=>{
  const r=await execute({staffDenied:400,noMenuTerm:true,selected:false});assert.equal(r.result.ok,false);
  assert(r.calls.some(call=>call.url.pathname===studentPage));
  assert(!r.calls.some(call=>call.url.pathname.endsWith('sdpkkbList')));
});
test('student page login is reported as an expired session',async()=>{
  const r=await execute({staffDenied:400,noMenuTerm:true,studentPageLogin:true});assert.equal(r.result.ok,false);
  assert.match(r.result.err,/登录态已失效/);assert(!r.calls.some(call=>call.url.pathname.endsWith('sdpkkbList')));
});
test('an ordinary HTTP 400 is still an error, not a reason to switch endpoints',async()=>{
  const r=await execute({badRequest:true});assert.equal(r.result.ok,false);assert.match(r.result.err,/HTTP 400/);
  assert.equal(r.calls.length,2);
});
test('multiple server semesters without selection cannot guess',async()=>{
  const r=await execute({legacy:true,menuFailure:true,selected:false});assert.equal(r.result.ok,false);
  assert(!r.calls.some(call=>call.url.pathname.endsWith('sdpkkbList')));
});
for(const failure of ['rowFailure','malformed','login','empty'])test(failure+' never imports a fabricated timetable',async()=>{
  const r=await execute({[failure]:true});assert.equal(r.result.ok,false);assert.equal(r.result.data,undefined);
  if(failure==='login')assert.equal(r.calls.length,2,'login HTML must not enter legacy fallback');
});
for(const legacyContext of [false,true])test('stable iframe context succeeds with top controls '+legacyContext,async()=>{
  const r=await execute({iframe:true,legacyContext});assert.equal(r.result.ok,true,r.result.err);
  assert.equal(JSON.parse(r.result.data).xnxq,term);assert.deepEqual(JSON.parse(r.result.data).rows,[row]);
});
test('stable iframe supplies the legacy timetable parameters',async()=>{
  const r=await execute({iframe:true,legacy:true});assert.equal(r.result.ok,true,r.result.err);
  assert(r.calls.some(call=>call.url.pathname.endsWith('sdpkkbList')));
});
test('accessible about:blank iframe supplies the legacy context',async()=>{
  const r=await execute({iframe:true,frameUrl:'about:blank',legacy:true});assert.equal(r.result.ok,true,r.result.err);
  assert(!r.calls.some(call=>call.url.pathname.endsWith('queryKbForXsd')),'use the accessible live iframe context');
});
test('unreadable foreign frame does not discard stable top context',async()=>{
  const r=await execute({iframe:true,unreadableFrame:true,legacyContext:true});assert.equal(r.result.ok,true,r.result.err);
});
for(const [name,mutate] of [
  ['semester',({frame})=>{frame.contentDocument.select.value='2027-2028-1';}],
  ['student',({frame})=>{frame.contentDocument.fields.xhid='different-student';}],
  ['campus',({frame})=>{frame.contentDocument.fields.xqdm='campus-b';}],
  ['frame navigation',({frame})=>{frame.contentWindow.location.pathname='/admin/other-table';}],
  ['frame document replacement',({frame})=>{frame.contentDocument=doc();}],
  ['frame removal',({current})=>{current.frames=[];}],
  ['top navigation',({location})=>{location.pathname='/admin/other-table';}],
  ['frame login',({frame})=>{frame.contentDocument.body.innerHTML='<form><input type="password"></form>';}],
])test('iframe '+name+' change rejects the old result',async()=>{
  const r=await execute({iframe:true,mutate});assert.equal(r.result.ok,false,'changed iframe must not import old courses');
  assert.equal(r.result.data,undefined);
});
for(const key of ['xhid','xqdm'])test('top '+key+' change rejects the old result',async()=>{
  const r=await execute({legacyContext:true,mutate:({current})=>{current.fields[key]='changed';}});
  assert.equal(r.result.ok,false,'changed student or campus must not import old courses');assert.equal(r.result.data,undefined);
});
for(const [name,frameContext] of [['semester',{semester:'2027-2028-1'}],['student',{student:'other'}],['campus',{campus:'other'}]])
  test('conflicting top and iframe '+name+' cannot guess',async()=>{
    const r=await execute({iframe:true,legacyContext:true,frameContext});assert.equal(r.result.ok,false,'conflicting documents must fail');
    assert.equal(r.calls.length,0,'conflicting live context fails before requests');assert.equal(r.result.data,undefined);
  });
test('new same-origin frame invalidates the captured context',async()=>{
  const r=await execute({legacyContext:true,mutate:({current,frame})=>{current.frames.push(frame);}});
  assert.equal(r.result.ok,false,'new frame must be sampled on a fresh import');assert.equal(r.result.data,undefined);
});
