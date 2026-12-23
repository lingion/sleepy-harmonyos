/**
 * BackupCredentialStore — WebDAV 凭据存储
 *
 * 真源: Android app/src/main/java/com/lingion/sleepy/data/backup/WebDavCredentialStore.kt
 *
 * Android 的做法: SharedPreferences(sleepy_webdav) 存 server_url / directory / username,
 * 密码用 AndroidKeyStore 里一把 AES/GCM/NoPadding 密钥加密后存 password_cipher_text + password_iv,
 * 密钥别名 sleepy.webdav.password.v1, 密钥本身永不出 TEE。
 *
 * 鸿蒙端的对应实现:
 *   - preferences(name='sleepy_webdav') 存同样的五个键(键名完全一致)
 *   - 密码用 @ohos.security.huks 的 AES-256-GCM 会话加密, 密钥别名同样叫
 *     sleepy.webdav.password.v1, 密钥由 HUKS 生成在 TEE/安全侧, 应用拿不到明文密钥。
 *     这就是鸿蒙端与 AndroidKeyStore 的等价物。
 *   - preferences 本身没有加密等级(Options 里没有 encryptionLevel), 所以密码绝不能明文落盘,
 *     必须走 HUKS。
 *
 * 核对过的 SDK 文件:
 *   .../sdk/default/openharmony/ets/api/@ohos.security.huks.d.ts
 *     hasKeyItem:1100 / generateKeyItem:229 / initSession:1230 / finishSession:1718 / abortSession:1822
 */
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Context } from '@kit.AbilityKit';
import { WebDavConfig } from './BackupWebDavClient';
import { PrefsMirror } from '../utils/PrefsMirror';
import { utf8Decode, utf8Encode } from '../utils/MigrationZip';

const PREFERENCES: string = 'sleepy_webdav';
const KEY_ALIAS: string = 'sleepy.webdav.password.v1';
const SERVER_URL: string = 'server_url';
const DIRECTORY: string = 'directory';
const USERNAME: string = 'username';
const PASSWORD_CIPHER_TEXT: string = 'password_cipher_text';
const PASSWORD_IV: string = 'password_iv';
const NONCE_BYTES: number = 12;
const TAG_BYTES: number = 16;

/** 已保存的 WebDAV 设置 */
export class SavedWebDavSettings {
  config: WebDavConfig = new WebDavConfig();
  password: string = '';
  /** 是否存有可解密的口令 */
  hasStoredPassword: boolean = false;
  /** 口令密文存在但解不开(密钥被清/损坏), 需要用户重新输入 */
  passwordNeedsReentry: boolean = false;

  constructor(config: WebDavConfig = new WebDavConfig(), password: string = '',
    hasStoredPassword: boolean = false, passwordNeedsReentry: boolean = false) {
    this.config = config;
    this.password = password;
    this.hasStoredPassword = hasStoredPassword;
    this.passwordNeedsReentry = passwordNeedsReentry;
  }
}

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: PREFERENCES });
  } catch (e) {
    console.error('BackupCredentialStore: getPreferencesSync failed', e);
    return undefined;
  }
}

function base64Encode(bytes: Uint8Array): string {
  const helper: util.Base64Helper = new util.Base64Helper();
  return helper.encodeToStringSync(bytes);
}

function base64Decode(text: string): Uint8Array {
  const helper: util.Base64Helper = new util.Base64Helper();
  return helper.decodeSync(text);
}

/** 密钥属性: 生成与每次会话都必须给全 */
function keyProperties(purpose: number): Array<huks.HuksParam> {
  return [
    { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
    { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
    { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose },
    { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
    { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM }
  ];
}

/** 一次加密或解密会话的属性; authTag 只在解密时提供 */
function sessionProperties(purpose: number, nonce: Uint8Array, authTag?: Uint8Array): Array<huks.HuksParam> {
  const properties: Array<huks.HuksParam> = keyProperties(purpose);
  properties.push({ tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce });
  properties.push({ tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: utf8Encode(KEY_ALIAS) });
  if (authTag !== undefined) {
    properties.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: authTag });
  }
  return properties;
}

/**
 * 初始化会话后一次性结束: 口令很短, 不需要分段。
 * 结束会话的 outData 才是结果, 加密时末尾 16 字节是认证标签。
 */
async function runSession(properties: Array<huks.HuksParam>, input: Uint8Array): Promise<Uint8Array> {
  const session: huks.HuksSessionHandle = await huks.initSession(KEY_ALIAS, { properties: properties });
  try {
    const result: huks.HuksReturnResult =
      await huks.finishSession(session.handle, { properties: properties, inData: input });
    if (result.outData === undefined) {
      throw new Error('密钥服务没有返回数据');
    }
    return result.outData;
  } catch (e) {
    try {
      await huks.abortSession(session.handle, { properties: properties });
    } catch (abortError) {
      console.warn('BackupCredentialStore: abortSession failed', abortError);
    }
    throw e as Error;
  }
}

export class BackupCredentialStore {
  /** 读取已保存的设置; server_url 为空返回 null */
  static async load(context: Context): Promise<SavedWebDavSettings | null> {
    const prefs: preferences.Preferences | undefined = getPrefs(context);
    if (!prefs) return null;
    try {
      const serverUrl: string = PrefsMirror.resolve<string>(PREFERENCES, SERVER_URL,
        (prefs.getSync(SERVER_URL, '') as string) || '', '');
      if (serverUrl.trim().length === 0) return null;
      const cipherText: string = PrefsMirror.resolve<string>(PREFERENCES, PASSWORD_CIPHER_TEXT,
        (prefs.getSync(PASSWORD_CIPHER_TEXT, '') as string) || '', '');
      const iv: string = PrefsMirror.resolve<string>(PREFERENCES, PASSWORD_IV,
        (prefs.getSync(PASSWORD_IV, '') as string) || '', '');
      let passwordNeedsReentry: boolean = false;
      let password: string = '';
      if (cipherText.length === 0 || iv.length === 0) {
        password = '';
      } else {
        try {
          password = await BackupCredentialStore.decrypt(cipherText, iv);
        } catch (e) {
          console.error('BackupCredentialStore: decrypt failed', e);
          PrefsMirror.delete(PREFERENCES, PASSWORD_CIPHER_TEXT);
          PrefsMirror.delete(PREFERENCES, PASSWORD_IV);
          prefs.deleteSync(PASSWORD_CIPHER_TEXT);
          prefs.deleteSync(PASSWORD_IV);
          await prefs.flush();
          passwordNeedsReentry = true;
          password = '';
        }
      }
      const config: WebDavConfig = new WebDavConfig(
        serverUrl.trim(),
        PrefsMirror.resolve<string>(PREFERENCES, DIRECTORY,
          (prefs.getSync(DIRECTORY, 'Sleepy') as string) || 'Sleepy', 'Sleepy'),
        PrefsMirror.resolve<string>(PREFERENCES, USERNAME,
          (prefs.getSync(USERNAME, '') as string) || '', '')
      );
      return new SavedWebDavSettings(config, password,
        cipherText.length > 0 && !passwordNeedsReentry, passwordNeedsReentry);
    } catch (e) {
      console.error('BackupCredentialStore: load failed', e);
      return null;
    }
  }

  /**
   * 保存设置。
   * password 为 null → 保留原口令; 空串 → 删除口令; 非空 → 重新加密写入。
   */
  static async save(context: Context, config: WebDavConfig,
    password: string | null): Promise<SavedWebDavSettings> {
    const prefs: preferences.Preferences | undefined = getPrefs(context);
    if (!prefs) {
      throw new Error('无法打开 WebDAV 配置存储');
    }
    // 先加密再写入: 加密失败时原有地址和口令都保持不变
    const encrypted: string[] = password !== null && password.length > 0
      ? await BackupCredentialStore.encrypt(password) : [];
    PrefsMirror.set(PREFERENCES, SERVER_URL, config.serverUrl.trim());
    PrefsMirror.set(PREFERENCES, DIRECTORY, config.directory.trim());
    PrefsMirror.set(PREFERENCES, USERNAME, config.username.trim());
    prefs.putSync(SERVER_URL, config.serverUrl.trim());
    prefs.putSync(DIRECTORY, config.directory.trim());
    prefs.putSync(USERNAME, config.username.trim());
    if (password !== null) {
      if (password.length === 0) {
        PrefsMirror.delete(PREFERENCES, PASSWORD_CIPHER_TEXT);
        PrefsMirror.delete(PREFERENCES, PASSWORD_IV);
        prefs.deleteSync(PASSWORD_CIPHER_TEXT);
        prefs.deleteSync(PASSWORD_IV);
      } else {
        PrefsMirror.set(PREFERENCES, PASSWORD_CIPHER_TEXT, encrypted[0]);
        PrefsMirror.set(PREFERENCES, PASSWORD_IV, encrypted[1]);
        prefs.putSync(PASSWORD_CIPHER_TEXT, encrypted[0]);
        prefs.putSync(PASSWORD_IV, encrypted[1]);
      }
    }
    await prefs.flush();
    const loaded: SavedWebDavSettings | null = await BackupCredentialStore.load(context);
    if (loaded === null) {
      throw new Error('WebDAV 配置保存失败');
    }
    return loaded;
  }

  /** 清空全部配置并删除 HUKS 密钥 */
  static async clear(context: Context): Promise<void> {
    PrefsMirror.clear(PREFERENCES);
    const prefs: preferences.Preferences | undefined = getPrefs(context);
    if (prefs) {
      prefs.clearSync();
      await prefs.flush();
    }
    try {
      await huks.deleteKeyItem(KEY_ALIAS, { properties: [] });
    } catch (e) {
      // 密钥本来就不存在时也会报错, 这里只记日志
      console.info('BackupCredentialStore: deleteKeyItem skipped', e);
    }
  }

  // ── 加密实现 ────────────────────────────────────────────────────────

  /** 返回 [cipherTextBase64, ivBase64]; 密文末尾带 16 字节认证标签 */
  private static async encrypt(value: string): Promise<string[]> {
    const purpose: number =
      huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT;
    if (!await huks.hasKeyItem(KEY_ALIAS, { properties: [] })) {
      await huks.generateKeyItem(KEY_ALIAS, { properties: keyProperties(purpose) });
    }
    const nonce: Uint8Array = new Uint8Array(
      cryptoFramework.createRandom().generateRandomSync(NONCE_BYTES).data);
    const plain: Uint8Array = utf8Encode(value);
    const sealed: Uint8Array = await runSession(
      sessionProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT, nonce), plain);
    if (sealed.length !== plain.length + TAG_BYTES) {
      throw new Error('加密结果长度异常');
    }
    return [base64Encode(sealed), base64Encode(nonce)];
  }

  private static async decrypt(cipherText: string, ivBase64: string): Promise<string> {
    const sealed: Uint8Array = base64Decode(cipherText);
    if (sealed.length <= TAG_BYTES) {
      throw new Error('密文长度异常');
    }
    const split: number = sealed.length - TAG_BYTES;
    return utf8Decode(await runSession(
      sessionProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT, base64Decode(ivBase64), sealed.slice(split)),
      sealed.slice(0, split)));
  }
}
