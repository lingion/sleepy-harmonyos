/**
 * hvigor-mock-preview — CLI PreviewBuild 的 mock 注入插件。
 *
 * DevEco IDE 的预览会自己往编译配置里塞 mockParams; 纯命令行 PreviewBuild
 * 复用 entry/.preview/config/buildConfig.json 时不会带这个字段。
 * 本插件在 GenerateLoaderJson 之后、PreviewArkTS 之前:
 *   1. 把 mockParams + singleFileEmit 补进 .preview/config/buildConfig.json;
 *   2. 把 mock 源文件补进 loader.json 的 otherCompileFiles
 *      (mock 文件没有被业务代码 import, 必须作为独立编译入口才会进 ABC)。
 * 让 entry/src/mock/mock-config.json5 的重定向在 CLI 预览下同样生效。
 *
 * 只影响 Preview 构建; assembleHap / release 不读这些文件。
 */
import fs from 'fs';
import path from 'path';

export function mockPreviewPlugin() {
  return {
    pluginId: 'mockPreviewPlugin',
    apply(node: any) {
      const modulePath: string = String(node.getNodePath ? node.getNodePath() : __dirname);
      const cfgPath = path.resolve(modulePath, '.preview', 'config', 'buildConfig.json');
      const mockCfgPath = path.resolve(modulePath, 'src', 'mock', 'mock-config.json5');
      node.registerTask({
        name: 'injectMockParams',
        run: () => {
          if (!fs.existsSync(cfgPath) || !fs.existsSync(mockCfgPath)) {
            return;
          }
          const cfg = JSON.parse(fs.readFileSync(cfgPath, 'utf-8'));
          if (cfg.isPreview !== true && cfg.isPreview !== 'true') {
            return;
          }
          cfg.mockParams = {
            decorator: '@MockSetup',
            packageName: '@ohos/hamock',
            etsSourceRootPath: 'src/main/ets',
            mockConfigPath: mockCfgPath,
            mockConfigKey2ModuleInfo: {},
            source2ModuleIdMap: {}
          };
          // mock 重定向只在 singleFileEmit 路径生效(processSingleModuleSourceFile)
          cfg.singleFileEmit = true;
          fs.writeFileSync(cfgPath, JSON.stringify(cfg));
          // mock 源文件作为独立编译入口写进 loader.json
          const loaderPath = path.resolve(modulePath, '.preview', 'default',
            'intermediates', 'loader', 'default', 'loader.json');
          if (fs.existsSync(loaderPath)) {
            const raw = fs.readFileSync(mockCfgPath, 'utf-8');
            const sources: string[] = [];
            const re = /"source"\s*:\s*"([^"]+)"/g;
            let m: RegExpExecArray | null = re.exec(raw);
            while (m !== null) {
              sources.push(path.resolve(modulePath, m[1]));
              m = re.exec(raw);
            }
            // MockSchema 是 mock 的静态依赖, 一并入编译入口
            const schema = path.resolve(modulePath, 'src', 'mock', 'MockSchema.ets');
            if (fs.existsSync(schema) && !sources.includes(schema)) {
              sources.push(schema);
            }
            const loader = JSON.parse(fs.readFileSync(loaderPath, 'utf-8'));
            const existing: string[] = loader.otherCompileFiles ?? [];
            for (const s of sources) {
              if (!existing.includes(s)) {
                existing.push(s);
              }
            }
            loader.otherCompileFiles = existing;
            fs.writeFileSync(loaderPath, JSON.stringify(loader, null, 2));
          }
          console.info('[mockPreviewPlugin] mock config + compile entries injected');
        },
        dependencies: ['default@GenerateLoaderJson'],
        postDependencies: ['default@PreviewArkTS']
      });
    }
  };
}
