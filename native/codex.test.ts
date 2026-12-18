import assert from 'node:assert/strict';
import {
  existsSync,
  linkSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { after, test } from 'node:test';
import { applyChanges, checkedPath } from './codex.ts';
import { readWorkflow } from './workflows.ts';
import { paths } from './lib.ts';

const dir = mkdtempSync(path.join(tmpdir(), 'rescribe-file-edits-'));
after(() => rmSync(dir, { recursive: true, force: true }));
const folder = path.join(dir, 'notes');
const inbox = path.join(dir, 'recording');
const box = path.join(folder, '.rescribe');
mkdirSync(box, { recursive: true });
mkdirSync(inbox);

test('a saved claude workflow opens with Codex without rewriting its files or id', () => {
  const workflow = path.join(dir, 'workflows', 'my-notes');
  mkdirSync(workflow, { recursive: true });
  const data = JSON.stringify({ label: 'My notes', runner: 'claude', folder });
  writeFileSync(path.join(workflow, 'workflow.json'), data);
  writeFileSync(path.join(workflow, 'prompt.md'), 'Keep my prompt.');
  const saved = readWorkflow(paths({ RESCRIBE_HOME: dir }), 'my-notes')!;
  assert.equal(saved.id, 'my-notes');
  assert.equal(saved.prompt, 'Keep my prompt.');
  assert.equal(saved.runner, 'codex');
  assert.equal(readFileSync(path.join(workflow, 'workflow.json'), 'utf8'), data);
});

test('read and write requests stay in the folder, even through links and missing parents', () => {
  const outside = path.join(dir, 'outside');
  writeFileSync(outside, 'private');
  symlinkSync(dir, path.join(folder, 'link'));
  symlinkSync(path.join(dir, 'missing'), path.join(folder, 'dangling'));
  linkSync(outside, path.join(folder, 'hard'));
  for (const name of [
    '../outside',
    outside,
    '',
    './note',
    'foo/../outside',
    'foo//file',
    '.git/config',
    'nested/.env',
    'node_modules/a',
    'link/outside',
    'dangling',
    'hard',
    '.rescribe/../outside',
    '.rescribe/cards/1/.git/config',
  ]) {
    for (const writing of [true, false])
      assert.throws(() => checkedPath(folder, inbox, name, writing), /Refused/, name);
  }
  for (const name of [
    'sub/AGENTS.md',
    'Agents.override.md',
    'CLAUDE.local.md',
    'Gemini.md',
    '.rescribe/transcript.md',
    '.rescribe/board.md',
    '.rescribe/cards/2/title',
  ]) {
    assert.throws(() => checkedPath(folder, inbox, name, true), /Refused/, name);
  }
  assert.equal(checkedPath(folder, inbox, '.rescribe/summary', true), path.join(inbox, 'summary'));
  assert.equal(
    checkedPath(folder, box, '.rescribe/cards/2/title', true),
    path.join(box, 'cards/2/title'),
  );
});

test('Codex can supply notes, exact edits and the hand-over together, never overwrite unread or changed notes', () => {
  const note = path.join(folder, 'old.md');
  const original = '- One\n- Two\n';
  writeFileSync(note, original);
  const files = new Map([['old.md', original]]);
  const create = { path: 'new/note.md', before: '', after: 'Done.\n' };
  const edit = { path: 'old.md', before: '- Two', after: '- Three ($&)' };
  assert.throws(
    () => applyChanges(folder, box, files, [create, { ...edit, before: '- ' }]),
    /unique/,
  );
  assert.throws(
    () => applyChanges(folder, box, files, [create, { ...edit, path: '.git/config' }]),
    /Refused/,
  );
  assert.throws(() => applyChanges(folder, box, new Map(), [create, edit]), /Unread/);
  assert.ok(!existsSync(path.join(folder, create.path)));
  applyChanges(folder, box, files, [
    create,
    edit,
    { path: '.rescribe/cards/1/title', before: '', after: 'Do it' },
  ]);
  assert.equal(readFileSync(note, 'utf8'), '- One\n- Three ($&)\n');
  assert.equal(readFileSync(path.join(box, 'cards/1/title'), 'utf8'), 'Do it');
  assert.throws(() => applyChanges(folder, box, files, [edit]), /changed/);
});
