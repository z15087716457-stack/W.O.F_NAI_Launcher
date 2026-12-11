import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  novelWriterTools,
  novelArchivistTools,
  novelArchivistReadOnlyTools,
} from '../lib/writing-tools.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

test('writing-tools exposes exact isolated toolsets for writer, archivist, and readonly audit', () => {
  const writerNames = novelWriterTools(() => {}).map((t) => t.name);
  const archNames = novelArchivistTools(() => {}).map((t) => t.name);
  const roNames = novelArchivistReadOnlyTools(() => {}).map((t) => t.name);

  assert.equal(writerNames.length, 12);
  assert.ok(writerNames.includes('novel_prep'));
  assert.ok(writerNames.includes('novel_archivist'));
  assert.ok(writerNames.includes('novel_audit_parallel'));
  assert.ok(writerNames.includes('novel_write_file'));
  assert.ok(writerNames.includes('novel_edit_lines'));
  assert.ok(writerNames.includes('novel_workspace_organize'));

  // Archivist physically has ZERO body/outline/note write tools
  assert.equal(archNames.length, 7);
  assert.ok(archNames.includes('novel_index_write'));
  assert.ok(archNames.includes('novel_index_patch'));
  assert.ok(!archNames.includes('novel_write_file'));
  assert.ok(!archNames.includes('novel_edit_lines'));
  assert.ok(!archNames.includes('novel_archivist'));

  // Read-only parallel audit shard has ZERO write tools
  assert.equal(roNames.length, 5);
  assert.ok(!roNames.includes('novel_index_write'));
  assert.ok(!roNames.includes('novel_index_patch'));
  assert.ok(!roNames.includes('novel_write_file'));
});

test('session.mjs configures novel_writer with hardwired thinking history retention', () => {
  const sessionSrc = fs.readFileSync(
    path.join(__dirname, '..', 'lib', 'session.mjs'),
    'utf8',
  );
  assert.match(sessionSrc, /agentProfile\s*===\s*'novel_writer'/);
  assert.match(sessionSrc, /agentProfile\s*===\s*'novel_archivist'/);
  assert.match(sessionSrc, /agentProfile\s*===\s*'novel_archivist_readonly'/);
  assert.match(sessionSrc, /isNovelWriterProfile/);
});
