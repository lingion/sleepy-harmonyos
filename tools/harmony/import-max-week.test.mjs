// 导入建表的总周数: 来源没声明时保底 20 周。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = 'entry/src/main/ets/';

function loadApplier(saved) {
  const filename = path.join(ROOT, ETS, 'utils/ImportApplier.ets');
  const module = { exports: {} };
  const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  class Entity { constructor(o) { Object.assign(this, o); } }
  const stubs = {
    '../model/ScheduleData': { TimeTableEntity: Entity },
    '../model/PeriodTableData': { PeriodTableEntity: Entity },
    '../database/SleepyDatabase': { SleepyDatabase: { init: async () => ({}) } },
    '../model/ScheduleRepository': { ScheduleRepository: class {
      async importNewTable(table) { saved.push(table); return 1; }
    } },
    './DateUtils': { DateUtils: { normalizeStartDate: (value) => value } },
    './TimeTableUtils': { parseTimeSlotRows: () => [] },
    '../model/EffectivePeriodResolver': { validateSchedule: () => {} }
  };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
    (specifier) => stubs[specifier] ?? {}, module, module.exports);
  return module.exports;
}

test('未声明总周数时保底 20 周, 声明了或课程更长时照实', async () => {
  const saved = [];
  const { applyNewTableImport } = loadApplier(saved);
  const run = (maxWeek, endWeek) => applyNewTableImport({ resourceManager: {} }, {
    maxWeek, nodesPerDay: 2, courses: [{ endWeek }], periodTable: null, comboScheduleJson: '',
    importSourceJson: '', jwSchoolSourceJson: '', groupIdsAuthoritative: false
  }, '2026-09-07', '秋季', '[]', '', null);
  await run(0, 8);
  await run(0, 24);
  await run(16, 8);
  await run(16, 18);
  assert.deepEqual(saved.map((table) => table.maxWeek), [20, 24, 16, 18]);
});
