export enum DebugUnlockResult {
  ALREADY_ACTIVE,
  OK,
  WRONG_PASSPHRASE,
  BACKOFF,
  NOT_ARMED,
  SERVICE_FAILED
}

class UnlockTapCounterState {
  static readonly REQUIRED_TAPS: number = 7;
  static readonly TAP_WINDOW_MS: number = 60000;
  private taps: number = 0;
  private firstTapAt: number = 0;

  registerTap(nowMs: number): boolean {
    if (this.taps === 0 || nowMs - this.firstTapAt > UnlockTapCounterState.TAP_WINDOW_MS) {
      this.taps = 1;
      this.firstTapAt = nowMs;
    } else {
      this.taps++;
    }
    if (this.taps >= UnlockTapCounterState.REQUIRED_TAPS) {
      this.taps = 0;
      this.firstTapAt = 0;
      DebugGateState.shared.armUnlock(nowMs);
      return true;
    }
    return false;
  }

  reset(): void {
    this.taps = 0;
    this.firstTapAt = 0;
  }
}

class DebugGateState {
  static readonly shared: DebugGateState = new DebugGateState();
  private static readonly UNLOCK_ARM_WINDOW_MS: number = 60000;
  private static readonly BACKOFF_AFTER_FAILS: number = 3;
  private static readonly BACKOFF_BASE_MS: number = 8000;
  private static readonly BACKOFF_MAX_MS: number = 60000;
  private passphrase: string = 'sleepy.is-my.app';
  private unlockArmedAt: number = 0;
  private failCount: number = 0;
  private lastFailAt: number = 0;
  isReleaseUnlocked: boolean = false;

  armUnlock(nowMs: number): void {
    this.unlockArmedAt = nowMs;
  }

  clearArm(): void {
    this.unlockArmedAt = 0;
  }

  stop(): void {
    this.isReleaseUnlocked = false;
    this.unlockArmedAt = 0;
  }

  unlock(passphrase: string): DebugUnlockResult {
    const nowMs: number = Date.now();
    if (this.isReleaseUnlocked) {
      return DebugUnlockResult.ALREADY_ACTIVE;
    }
    if (this.unlockArmedAt === 0 || nowMs - this.unlockArmedAt > DebugGateState.UNLOCK_ARM_WINDOW_MS) {
      return DebugUnlockResult.NOT_ARMED;
    }
    if (this.failCount >= DebugGateState.BACKOFF_AFTER_FAILS) {
      let window: number = DebugGateState.BACKOFF_BASE_MS;
      for (let index: number = DebugGateState.BACKOFF_AFTER_FAILS; index < this.failCount; index++) {
        window = Math.min(window * 2, DebugGateState.BACKOFF_MAX_MS);
      }
      if (nowMs - this.lastFailAt < window) {
        return DebugUnlockResult.BACKOFF;
      }
    }
    if (this.passphrase === '' || passphrase !== this.passphrase) {
      this.failCount++;
      this.lastFailAt = nowMs;
      return DebugUnlockResult.WRONG_PASSPHRASE;
    }
    this.isReleaseUnlocked = true;
    this.failCount = 0;
    this.lastFailAt = 0;
    return DebugUnlockResult.OK;
  }
}

export class DebugGate {
  static get isReleaseUnlocked(): boolean {
    return DebugGateState.shared.isReleaseUnlocked;
  }

  static clearArm(): void {
    DebugGateState.shared.clearArm();
  }

  static stop(): void {
    DebugGateState.shared.stop();
  }

  static unlock(passphrase: string): DebugUnlockResult {
    return DebugGateState.shared.unlock(passphrase);
  }
}

export class UnlockTapCounter {
  private static readonly shared: UnlockTapCounterState = new UnlockTapCounterState();

  static registerTap(nowMs: number): boolean {
    return UnlockTapCounter.shared.registerTap(nowMs);
  }

  static reset(): void {
    UnlockTapCounter.shared.reset();
  }
}
