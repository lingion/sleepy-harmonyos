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
 *     generateKeyItem:229 / initSession:1230 / updateSession:1430 / finishSession:1718
 *     HuksKeyAlg.HUKS_ALG_AES=20 / HuksCipherMode.HUKS_MODE_GCM=32 / HuksKeySize.HUKS_AES_KEY_SIZE_256=256
 *     HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT=1 / HUKS_KEY_PURPOSE_DECRYPT=2
 *     HuksKeyPadding.HUKS_PADDING_NONE=0
 *     HuksKeyStorageType.HUKS_STORAGE_ONLY_USED_IN_HUKS=2
 *     HuksTag.HUKS_TAG_NONCE / HUKS_TAG_IV / HUKS_TAG_AE_TAG
 */
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { huks } from '@kit.UniversalKeystoreKit';
import { Context } from '@kit.AbilityKit';
import { WebDavConfig } from './BackupWebDavClient';
import { PrefsMirror } from '../utils/PrefsMirror';

const PREFERENCES: string = 'sleepy_webdav';
const KEY_ALIAS: string = 'sleepy.webdav.password.v1';
const SERVER_URL: string = 'server_url';
const DIRECTORY: string = 'directory';
const USERNAME: string = 'username';
const PASSWORD_CIPHER_TEXT: string = 'password_cipher_text';
const PASSWORD_IV: string = 'password_iv';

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

function utf8Encode(s: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < s.length; i++) {
    let code: number = s.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < s.length) {
      const next: number = s.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (next - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xC0 | (code >> 6));
      out.push(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      out.push(0xE0 | (code >> 12));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18));
      out.push(0x80 | ((code >> 12) & 0x3F));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    }
  }
  return new Uint8Array(out);
}

function utf8Decode(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const b0: number = bytes[i];
    let codePoint: number = 0;
    let size: number = 1;
    if (b0 < 0x80) {
      codePoint = b0;
    } else if ((b0 & 0xE0) === 0xC0) {
      codePoint = b0 & 0x1F;
      size = 2;
    } else if ((b0 & 0xF0) === 0xE0) {
      codePoint = b0 & 0x0F;
      size = 3;
    } else if ((b0 & 0xF8) === 0xF0) {
      codePoint = b0 & 0x07;
      size = 4;
    }
    for (let k = 1; k < size; k++) {
      if (i + k >= bytes.length) break;
      codePoint = (codePoint << 6) | (bytes[i + k] & 0x3F);
    }
    i += size;
    if (codePoint > 0xFFFF) {
      const v: number = codePoint - 0x10000;
      out += String.fromCharCode(0xD800 + (v >> 10), 0xDC00 + (v & 0x3FF));
    } else {
      out += String.fromCharCode(codePoint);
    }
  }
  return out;
}

/** 生成 HUKS 会话用的参数 */
function buildSessionOptions(iv: Uint8Array): huks.HuksOptions {
  const ivParam: huks.HuksParam = {
    tag: huks.HuksTag.HUKS_TAG_IV,
    value: iv
  };
  const options: huks.HuksOptions = { properties: [ivParam] };
  return options;
}

/** 生成密钥用的参数 */
function buildKeyOptions(): huks.HuksOptions {
  const alg: huks.HuksParam = { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES };
  const purpose: huks.HuksParam = {
    tag: huks.HuksTag.HUKS_TAG_PURPOSE,
    value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
  };
  const size: huks.HuksParam = { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 };
  const mode: huks.HuksParam = { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM };
  const padding: huks.HuksParam = { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE };
  const storage: huks.HuksParam = {
    tag: huks.HuksTag.HUKS_TAG_KEY_STORAGE_FLAG,
    value: huks.HuksKeyStorageType.HUKS_STORAGE_ONLY_USED_IN_HUKS
  };
  const options: huks.HuksOptions = { properties: [alg, purpose, size, mode, padding, storage] };
  return options;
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
          prefs.flush();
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
        const encrypted: string[] = await BackupCredentialStore.encrypt(password);
        PrefsMirror.set(PREFERENCES, PASSWORD_CIPHER_TEXT, encrypted[0]);
        PrefsMirror.set(PREFERENCES, PASSWORD_IV, encrypted[1]);
        prefs.putSync(PASSWORD_CIPHER_TEXT, encrypted[0]);
        prefs.putSync(PASSWORD_IV, encrypted[1]);
      }
    }
    prefs.flush();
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
      prefs.flush();
    }
    try {
      await huks.deleteKeyItem(KEY_ALIAS, { properties: [] });
    } catch (e) {
      // 密钥本来就不存在时也会报错, 这里只记日志
      console.info('BackupCredentialStore: deleteKeyItem skipped', e);
    }
  }

  // ── 加密实现 ────────────────────────────────────────────────────────

  /** 返回 [cipherTextBase64, ivBase64] */
  private static async encrypt(value: string): Promise<string[]> {
    const iv: Uint8Array = BackupCredentialStore.randomBytes(12);
    const handle: number = await BackupCredentialStore.getOrCreateKey();
    const plain: Uint8Array = utf8Encode(value);
    const result: huks.HuksReturnResult = await huks.updateSession(handle, buildSessionOptions(iv), plain);
    const outData: Uint8Array | undefined = result.outData;
    if (outData === undefined || outData.length === 0) {
      throw new Error('加密失败');
    }
    // GCM 密文尾部带 16 字节 AE_TAG, 一起存进 password_cipher_text
    if (outData.length <= 16) {
      throw new Error('加密结果异常');
    }
    const finishOptions: huks.HuksOptions = { properties: [] };
    await huks.finishSession(handle, finishOptions);
    return [base64Encode(outData), base64Encode(iv)];
  }

  private static async decrypt(cipherText: string, ivBase64: string): Promise<string> {
    const iv: Uint8Array = base64Decode(ivBase64);
    const full: Uint8Array = base64Decode(cipherText);
    if (full.length <= 16) {
      throw new Error('密文长度异常');
    }
    const cipher: Uint8Array = full.slice(0, full.length - 16);
    const tag: Uint8Array = full.slice(full.length - 16);
    const handle: number = await BackupCredentialStore.getExistingKey();
    const options: huks.HuksOptions = buildSessionOptions(iv);
    const result: huks.HuksReturnResult = await huks.updateSession(handle, options, cipher);
    const outData: Uint8Array | undefined = result.outData;
    if (outData === undefined || outData.length === 0) {
      throw new Error('解密失败');
    }
    const finishOptions: huks.HuksOptions = { properties: [] };
    const tagParam: huks.HuksParam = { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: tag };
    finishOptions.properties!.push(tagParam);
    await huks.finishSession(handle, finishOptions);
    return utf8Decode(outData);
  }

  /** 取已有密钥的句柄; 不存在则抛错 */
  private static async getExistingKey(): Promise<number> {
    const options: huks.HuksOptions = { properties: [] };
    const session: huks.HuksSessionHandle = await huks.initSession(KEY_ALIAS, options);
    return session.handle;
  }

  /** 取密钥句柄, 没有就生成一把 */
  private static async getOrCreateKey(): Promise<number> {
    try {
      return await BackupCredentialStore.getExistingKey();
    } catch (e) {
      console.info('BackupCredentialStore: generating new HUKS key');
    }
    await huks.generateKeyItem(KEY_ALIAS, buildKeyOptions());
    return BackupCredentialStore.getExistingKey();
  }

  /** 随机 IV (GCM 推荐 12 字节) */
  private static randomBytes(len: number): Uint8Array {
    const out: Uint8Array = new Uint8Array(len);
    for (let i = 0; i < len; i++) {
      out[i] = Math.floor(Math.random() * 256);
    }
    return out;
  }
}
