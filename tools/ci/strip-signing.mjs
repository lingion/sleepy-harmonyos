// 线上构建没有签名材料: 就地去掉 build-profile.json5 的签名配置, 产出未签名 HAP。
// 只在 CI 的临时检出里运行, 不要在本机工作区运行。
import fs from 'node:fs';
import vm from 'node:vm';

const file = 'build-profile.json5';
// JSON5 是 JavaScript 对象字面量的子集, 注释和尾逗号都能直接求值
const profile = vm.runInNewContext(`(${fs.readFileSync(file, 'utf8')})`);
profile.app.signingConfigs = [];
for (const product of profile.app.products) delete product.signingConfig;
fs.writeFileSync(file, `${JSON.stringify(profile, null, 2)}\n`);
console.log('已移除签名配置');
