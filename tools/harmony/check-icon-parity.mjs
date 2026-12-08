import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const androidRes = '/Users/lingion_k/sleepy/app/src/main/res';
const harmonyMedia = 'entry/src/main/resources/base/media';
const sourceRoots = [
  'entry/src/main/ets',
  'entry/src/main/module.json5',
  'entry/src/main/resources/base/profile/form_config.json',
];

function collectFiles(root) {
  if (!fs.statSync(root).isDirectory()) return [root];
  return fs.readdirSync(root, { withFileTypes: true }).flatMap(entry => {
    const current = path.join(root, entry.name);
    return entry.isDirectory() ? collectFiles(current) : [current];
  });
}

const androidCustomIcons = new Set(
  fs.readdirSync(androidRes, { withFileTypes: true })
    .filter(entry => entry.isDirectory() && entry.name.startsWith('drawable'))
    .flatMap(entry => fs.readdirSync(path.join(androidRes, entry.name)))
    .filter(name => name.startsWith('ic_') && name.endsWith('.xml') && !name.startsWith('ic_launcher'))
    .map(name => name.replace(/\.xml$/, ''))
);

const referencedMedia = new Set(sourceRoots.flatMap(sourceRoot => collectFiles(sourceRoot))
  .flatMap(file => fs.readFileSync(file, 'utf8').match(/app\.media\.[A-Za-z0-9_]+/g) ?? [])
  .map(reference => reference.replace(/^app\.media\./, '')));

for (const name of referencedMedia) {
  const expected = name.startsWith('widget_preview_') ? `${name}.png` : `${name}.svg`;
  assert.ok(fs.existsSync(path.join(harmonyMedia, expected)), `${name} expected ${expected}`);
}

const svgFiles = fs.readdirSync(harmonyMedia).filter(name => name.endsWith('.svg'));
for (const file of svgFiles) {
  const content = fs.readFileSync(path.join(harmonyMedia, file), 'utf8');
  assert.match(content, /xmlns=/, file);
  assert.doesNotMatch(content, /<image\b/, file);
}

for (const custom of androidCustomIcons) {
  const mapped = custom === 'ic_qr_code'
    ? 'ic_qr_code_2'
    : custom === 'ic_calendar'
      ? 'ic_calendar_month'
      : custom === 'ic_dark_mode'
        ? 'ic_tune'
        : custom === 'ic_upload'
          ? 'ic_file_upload'
          : custom === 'ic_widget'
            ? 'ic_widgets'
            : custom === 'ic_notification_time'
              ? 'ic_access_time'
              : custom === 'ic_notification_location'
                ? 'ic_location_on'
              : custom;
  if (custom === 'ic_launcher_monochrome') continue;
  assert.ok(fs.existsSync(path.join(harmonyMedia, `${mapped}.svg`)), `${custom} -> ${mapped}`);
}

console.log(`PASS: ${referencedMedia.size} referenced media assets resolve; ${svgFiles.length} SVGs are vector-only; ${androidCustomIcons.size} Android custom icons covered`);
