import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const root = new URL('../../', import.meta.url);
const read = (path) => readFileSync(new URL(path, root), 'utf8');
const floatLayer = read('entry/src/main/ets/components/FloatDragLayer.ets');
const schedule = read('entry/src/main/ets/pages/SchedulePage.ets');
const editor = read('entry/src/main/ets/components/OccurrenceEditorSheet.ets');

test('lifted course exposes edit and delete actions while idle', () => {
  assert.match(floatLayer, /if \(!this\.dragging && !this\.pendingCommit\)\s*\{\s*Row\(\)\s*\{/);
  assert.match(floatLayer, /app\.string\.occurrence_adjust/);
  assert.match(floatLayer, /app\.string\.occurrence_delete/);
  assert.match(floatLayer, /this\.onOccurrenceEdit\(course, this\.originWeek\)/);
  assert.match(floatLayer, /this\.onOccurrenceDelete\(course, this\.originWeek\)/);
  assert.match(floatLayer, /private actionPopupX\(\): number[\s\S]*?Math\.max\(0, this\.gridW - popupWidth\)/);
});

test('float actions resolve the selected occurrence and enter edit or delete confirmation', () => {
  assert.match(schedule, /onOccurrenceEdit:[\s\S]*?openFloatOccurrence\(course, week, true, false\)/);
  assert.match(schedule, /onOccurrenceDelete:[\s\S]*?openFloatOccurrence\(course, week, false, true\)/);
  assert.match(schedule, /startInEdit: this\.occurrenceEditorStartInEdit/);
  assert.match(schedule, /startDeleteConfirm: this\.occurrenceEditorStartDeleteConfirm/);
  assert.match(editor, /@Prop startDeleteConfirm: boolean = false/);
  assert.match(editor, /this\.showDeleteConfirm = this\.startDeleteConfirm/);
});
