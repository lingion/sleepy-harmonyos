// 把线上构建的未签名正式包变成可送审的签名包。只在保存签名材料的本机运行。
// 步骤: 解开 .app, 给内层 HAP 补入不入库的 agconnect-services.json, 用官方工具重新封包并签名, 最后验签。
//
// node tools/release/sign-package.mjs --app <未签名.app> --out <输出目录> \
//   --material <含 sleepy-release.p12 .cer .p7b .p12pw 的目录> --agconnect <agconnect-services.json>
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';

const { values: args } = parseArgs({
  options: {
    app: { type: 'string' },
    out: { type: 'string' },
    material: { type: 'string' },
    agconnect: { type: 'string' },
    deveco: { type: 'string', default: '/Applications/DevEco-Studio.app/Contents' },
  },
});
for (const key of ['app', 'out', 'material', 'agconnect']) {
  if (!args[key]) throw new Error(`缺少参数 --${key}`);
}

// 线上构建工具不再把第三方库写进隐私清单 pac.json, 这里按锁文件补齐。新增依赖时在此登记
const SDK_INFO = {
  '@hw-agconnect/hmcore': { author: { name: 'huawei' }, description: 'AppGalleryConnectSDK hmcore for OpenHarmony.' },
};
const lockFile = new URL('../../entry/oh-package-lock.json5', import.meta.url);

const toolchains = path.join(args.deveco, 'sdk/default/openharmony/toolchains/lib');
const java = path.join(args.deveco, 'jbr/Contents/Home/bin/java');
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'sleepy-sign-'));
const at = (...parts) => path.join(work, ...parts);
const tool = (jar, argv) => execFileSync(java, ['-jar', path.join(toolchains, jar), ...argv], { stdio: 'pipe' });
const unzip = (file, dir) => execFileSync('unzip', ['-q', file, '-d', dir]);

try {
  unzip(args.app, at('app'));
  const haps = fs.readdirSync(at('app')).filter((name) => name.endsWith('.hap'));
  if (haps.length !== 1) throw new Error(`应当只有一个 HAP, 实际为 ${haps.length} 个`);
  unzip(at('app', haps[0]), at('hap'));

  const moduleJson = JSON.parse(fs.readFileSync(at('hap/module.json'), 'utf8'));
  const { bundleName, versionName, versionCode, buildMode, debug } = moduleJson.app;
  if (buildMode !== 'release' || debug !== false) throw new Error('输入不是正式构建');
  const agconnect = JSON.parse(fs.readFileSync(args.agconnect, 'utf8'));
  if (agconnect.client?.package_name !== bundleName) throw new Error('agconnect-services.json 与包名不一致');
  fs.copyFileSync(args.agconnect, at('hap/resources/rawfile/agconnect-services.json'));

  const hap = at(haps[0]);
  const optional = [['--lib-path', 'libs'], ['--ets-path', 'ets'], ['--resources-path', 'resources']]
    .filter(([, dir]) => fs.existsSync(at('hap', dir)))
    .flatMap(([flag, dir]) => [flag, at('hap', dir)]);
  tool('app_packing_tool.jar', ['--mode', 'hap', '--json-path', at('hap/module.json'),
    '--index-path', at('hap/resources.index'), '--pack-info-path', at('hap/pack.info'),
    ...optional, '--out-path', hap, '--force', 'true']);

  const app = at('unsigned.app');
  const pac = JSON.parse(fs.readFileSync(at('app/pac.json'), 'utf8'));
  const { packages } = JSON.parse(fs.readFileSync(lockFile, 'utf8'));
  pac.dependencies = Object.values(packages).map(({ name, version }) => {
    if (!SDK_INFO[name]) throw new Error(`第三方库 ${name} 未在 SDK_INFO 登记`);
    return { author: SDK_INFO[name].author, name, description: SDK_INFO[name].description, version };
  });
  fs.writeFileSync(at('app/pac.json'), JSON.stringify(pac));
  tool('app_packing_tool.jar', ['--mode', 'app', '--hap-path', hap,
    '--pack-info-path', at('app/pack.info'), '--pac-json-path', at('app/pac.json'), '--out-path', app, '--force', 'true']);

  const material = (name) => path.join(args.material, name);
  const password = fs.readFileSync(material('.p12pw'), 'utf8').trim();
  fs.mkdirSync(args.out, { recursive: true });
  for (const [input, ext] of [[app, 'app'], [hap, 'hap']]) {
    const output = path.resolve(args.out, `Sleepy-${versionName}-${versionCode}-signed.${ext}`);
    try {
      tool('hap-sign-tool.jar', ['sign-app', '-mode', 'localSign', '-keyAlias', 'sleepy-release',
        '-keyPwd', password, '-keystorePwd', password, '-keystoreFile', material('sleepy-release.p12'),
        '-appCertFile', material('sleepy-release.cer'), '-profileFile', material('sleepy-release.p7b'),
        '-signAlg', 'SHA256withECDSA', '-inFile', input, '-outFile', output]);
    } catch (error) {
      // 异常信息会带上完整命令行, 其中有密码
      throw new Error(`签名 ${ext} 失败:\n${error.stdout}`.replaceAll(password, '***'));
    }
    tool('hap-sign-tool.jar', ['verify-app', '-inFile', output,
      '-outCertChain', at('chain.cer'), '-outProfile', at('profile.p7b')]);
    console.log(output);
  }
} finally {
  fs.rmSync(work, { recursive: true, force: true });
}
