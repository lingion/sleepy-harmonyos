/**
 * 扫描 ArkUI 源码里默认居中的 Column: 没有设置 alignItems, 且直接子项 Text / Row / Column
 * 也没有给出宽度或自身对齐时, 子项会被放到正中。返回 [行号, 组件名, 源码, 父 Column 行号]。
 */
const mask=s=>s.replace(/\/\*[\s\S]*?\*\/|\/\/[^\n]*|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`/g,m=>m.replace(/[^\n]/g,'_'));
function close(s,i){const o=s[i],c={'(':')','{':'}','[':']'}[o];let d=0;for(;i<s.length;i++){if(s[i]===o)d++;else if(s[i]===c&&--d===0)return i;}return s.length;}
const ws=(s,i)=>{while(/[\s_]/.test(s[i]||'')&&!/[A-Za-z]/.test(s[i]))i++;return i;};
function chain(s,i){const st=i;for(;;){let j=i;while(j<s.length&&/\s/.test(s[j]))j++;while(s.startsWith('__',j)){while(/[_\s]/.test(s[j]))j++;}if(s[j]!=='.')break;const m=/^\.\w+\s*/.exec(s.slice(j,j+80));if(!m)break;j+=m[0].length;if(s[j]!=='(')break;i=close(s,j)+1;}return [i,s.slice(st,i)];}
const line=(s,i)=>s.slice(0,i).split('\n').length;
export function scan(src){const s=mask(src);const out=[];
 function kids(a,b,cb){let i=a;while(i<b){const m=/(\w+)\s*(?=[({])/y;let c=s[i];
  if(/[A-Za-z]/.test(c)&&!/[\w.]/.test(s[i-1]||'')){m.lastIndex=i;const r=m.exec(s);if(r){let j=i+r[0].length;const n=r[1];
   if(['if','else','ForEach','LazyForEach'].includes(n)){ if(s[j]==='('){const e=close(s,j); if(n==='if'){i=ws(s,e+1);if(s[i]==='{'){const f=close(s,i);kids(i+1,f,cb);i=f+1;}continue;} const br=s.indexOf('=>',j);const k=s.indexOf('{',br);const f=close(s,k);kids(k+1,f,cb);i=e+1;continue;} const f=close(s,j);kids(j+1,f,cb);i=f+1;continue;}
   let e=j-1; if(s[j]==='(')e=close(s,j); let k=e+1;while(/\s/.test(s[k]||''))k++; let body=null; if(/^[A-Z]/.test(n)&&s[k]==='{'){const f=close(s,k);body=[k+1,f];e=f;} const [ne,ch]=chain(s,e+1); cb(n,i,ch,body); i=Math.max(ne,e+1);continue;}}
  if(c==='{'||c==='('){i=close(s,i)+1;continue;} i++;}}
 const re=/(?<![\w.])Column\s*\(/g;let m;while((m=re.exec(s))){const p=s.indexOf('(',m.index);const e=close(s,p);let k=e+1;while(/\s/.test(s[k]||''))k++;if(s[k]!=='{')continue;const f=close(s,k);const [,ch]=chain(s,f+1);if(/\.alignItems\(/.test(ch))continue;
  kids(k+1,f,(n,i,c)=>{if((n==='Text'||n==='Row'||n==='Column')&&!/\.(width|size|textAlign|alignSelf)\(/.test(c))out.push([line(s,i),n,src.split('\n')[line(s,i)-1].trim().slice(0,110),'col@'+line(s,m.index)]);});}
 return out;}
