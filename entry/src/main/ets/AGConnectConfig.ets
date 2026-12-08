import { util } from '@kit.ArkTS';

export interface AGConnectJson {
  agcgw_all: object;
  agcgw: object | null;
  service: object;
  websocketgw_all: object;
  client: object;
  oauth_client?: object;
  app_info?: object;
  appInfos?: object[];
  region: string;
  configuration_version: string;
}

interface AGConnectClient {
  app_id?: string;
  api_key?: string;
  package_name?: string;
}

interface AGConnectOauthClient {
  client_id?: string;
  client_type?: number;
}

export interface AGConnectService {
}

export class AGConnectConfig {
  static load(context: Context): AGConnectJson {
    const raw: Uint8Array = context.resourceManager.getRawFileContentSync('agconnect-services.json');
    const text: string = new util.TextDecoder('utf-8').decode(raw);
    if (text.trim().length === 0) {
      throw new Error('agconnect-services.json is empty');
    }
    const parsed: object = JSON.parse(text) as object;
    const config = parsed as AGConnectJson;
    config.service = config.service !== undefined ? config.service : ({} as AGConnectService);
    config.agcgw = config.agcgw_all;
    const agcgwAll = config.agcgw_all as Record<string, string>;
    const defaultRegion = agcgwAll && agcgwAll.region ? agcgwAll.region : 'CN';
    config.region = defaultRegion === '' ? 'CN' : defaultRegion;
    const client = config.client as AGConnectClient;
    const oauthClient = config.oauth_client as AGConnectOauthClient;
    if (!client || !oauthClient ||
      client.api_key === undefined || client.app_id === undefined ||
      client.package_name === undefined || oauthClient.client_id === undefined ||
      config.configuration_version === undefined || config.configuration_version === '') {
      throw new Error('invalid agconnect-services.json');
    }
    if (client.package_name !== 'com.lingion.sleepy') {
      throw new Error('agconnect package mismatch');
    }
    return config;
  }
}
