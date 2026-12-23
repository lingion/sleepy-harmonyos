/**
 * BackLayers — 首页各浮层的返回键登记处
 *
 * 系统返回键只送到页面的 onBackPress, 子组件收不到。浮层打开时在这里登记关闭函数,
 * 主页面收到返回键先关最后打开的那一个; 没有浮层时才切页签或提示退出。
 * 语义对照 Android BackHandler (后启用者优先, 未启用者不参与)。
 */

class BackLayer {
  owner: Object;
  name: string;
  close: () => void;

  constructor(owner: Object, name: string, close: () => void) {
    this.owner = owner;
    this.name = name;
    this.close = close;
  }
}

let layers: BackLayer[] = [];

/** 浮层开合变化时调用: 打开则排到最后, 已登记的保持原次序; 关闭则注销 */
export function syncBackLayer(owner: Object, name: string, open: boolean, close: () => void): void {
  const at: number = layers.findIndex((l: BackLayer): boolean => l.owner === owner && l.name === name);
  if (open && at < 0) {
    layers.push(new BackLayer(owner, name, close));
  } else if (!open && at >= 0) {
    layers.splice(at, 1);
  }
}

/** 组件离场时注销它的全部浮层 */
export function releaseBackLayers(owner: Object): void {
  layers = layers.filter((l: BackLayer): boolean => l.owner !== owner);
}

/** 关掉最后打开的浮层; 没有浮层返回 false */
export function closeTopBackLayer(): boolean {
  if (layers.length === 0) {
    return false;
  }
  layers[layers.length - 1].close();
  return true;
}
