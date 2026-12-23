import { common, Want } from '@kit.AbilityKit';

/** 打开系统设置里本应用的详情页 (权限、通知都从这里改)。失败时由调用方提示。 */
export function openAppDetails(context: common.UIAbilityContext): Promise<void> {
  const parameters: Record<string, Object> = {};
  parameters['pushParams'] = context.abilityInfo.bundleName;
  const want: Want = {
    bundleName: 'com.huawei.hmos.settings',
    abilityName: 'com.huawei.hmos.settings.MainAbility',
    uri: 'application_info_entry',
    parameters: parameters
  };
  return context.startAbility(want);
}
