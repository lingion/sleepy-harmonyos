// 课前实况卡: 残留撤销, 到点过期, 数据变更后对账。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const ts = require('typescript');
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const read = (rel) => fs.readFileSync(path.join(ROOT, 'entry/src/main/ets', rel), 'utf8');

function makeLiveCard() {
  const calls = { published: [], cancelled: [], stopped: [], gateReads: 0 };
  const stubs = {
    '@ohos.notificationManager': { default: {
      ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 0 }, SlotType: { CONTENT_INFORMATION: 3 },
      publish: async (r) => { calls.published.push(r); },
      cancel: async (id) => { calls.cancelled.push(id); }
    } },
    '@kit.LiveViewKit': { liveViewManager: {
      isLiveViewEnabled: async () => false,
      stopLiveView: async (v) => { calls.stopped.push(v.id); }
    } },
    '@kit.BasicServicesKit': {},
    '@kit.AbilityKit': { wantAgent: {
      OperationType: { START_ABILITY: 1 }, WantAgentFlags: { UPDATE_PRESENT_FLAG: 1 },
      getWantAgent: async () => ({})
    } },
    '../model/ScheduleData': {},
    '../database/SleepyDatabase': {},
    '../widgets/WidgetTableResolver': {},
    '../widgets/ReminderTableScope': {},
    '../widgets/ReminderPreview': {},
    '../widgets/CourseReminderWindow': { CourseReminderWindow: { formatDate: () => '2026-01-01' } },
    '../widgets/HolidayReminderPolicy': {},
    '../utils/AppPrefs': {
      isReminderEnabled: () => { calls.gateReads++; return false; },
      isBeforeClassEnabled: () => false, isBeforeClassFluidEnabled: () => false,
      getBeforeClassMinutes: () => 10, getBeforeClassFluidPrimary: () => 'room'
    },
    './HolidayManager': {}
  };
  const compiled = ts.transpileModule(read('utils/LiveCard.ets'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`)((specifier) => {
    assert.ok(specifier in stubs, `Native dependency without stub: ${specifier}`);
    return stubs[specifier];
  }, module, module.exports);
  const context = { resourceManager: { getStringByNameSync: (name) => name } };
  return { api: module.exports, calls, context };
}

test('新进程对账无需投放时, 按固定 id 撤掉上一个进程留下的通知和实况窗', async () => {
  const h = makeLiveCard();
  await h.api.reconcileLiveCard(h.context);
  assert.deepEqual([h.calls.cancelled, h.calls.stopped], [[2000], [2000]]);
  await h.api.reconcileLiveCard(h.context);
  assert.equal(h.calls.cancelled.length, 1);
});

test('降级通知到上课时刻由系统删除, 不带会停在旧值的倒计时', async () => {
  const h = makeLiveCard();
  const before = Date.now();
  assert.equal(await h.api.startTestCast(h.context), true);
  h.api.stopLiveCard();
  const [request] = h.calls.published;
  assert.ok(request.autoDeletedTime >= before + 120000 && request.autoDeletedTime <= Date.now() + 120000);
  assert.equal(request.content.normal.additionalText, undefined);
});

test('课表数据写入后重新对账实况卡', async () => {
  const h = makeLiveCard();
  await h.api.reconcileLiveCardAfterDataChange();
  assert.equal(h.calls.gateReads, 0);
  await h.api.reconcileLiveCard(h.context);
  await h.api.reconcileLiveCardAfterDataChange();
  assert.equal(h.calls.gateReads, 2);
  assert.match(read('model/ScheduleRepository.ets'),
    /private notifyWidget\(\): void \{[^}]*ScheduleRepository\.dataChangedHook\(\)/);
  assert.match(read('entryability/EntryAbility.ets'),
    /ScheduleRepository\.setDataChangedHook\([\s\S]{0,120}reconcileLiveCardAfterDataChange/);
});
