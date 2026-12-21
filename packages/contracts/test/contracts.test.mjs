import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { policy, seatLimit, can, canInvite, loadTemplate, safePathSegment } from '../src/index.mjs';

const migrationsDir = new URL('../../../supabase/migrations/', import.meta.url);
const sql = readdirSync(migrationsDir).filter((f) => f.endsWith('.sql')).sort()
  .map((f) => readFileSync(new URL(f, migrationsDir), 'utf8')).join('\n');

test('seat limits match the database migration', () => {
  assert.equal(seatLimit('personal'), 10);
  assert.equal(seatLimit('company'), 10);
  assert.match(sql, /check \(seat_limit = 10\)/);
  assert.match(sql, /seat_limit set default 10/);
});

test('roles match the database check constraint', () => {
  const m = sql.match(/role\s+text not null check \(role in \(([^)]+)\)\)/);
  assert.ok(m);
  const dbRoles = m[1].split(',').map((r) => r.trim().replace(/'/g, ''));
  assert.deepEqual(dbRoles, policy.roles);
});

test('role matrix follows blueprint §6', () => {
  assert.ok(can('viewer', 'document.view'));
  assert.ok(!can('viewer', 'document.upload'));
  assert.ok(can('uploader', 'document.upload'));
  assert.ok(!can('uploader', 'document.reclassify'));
  assert.ok(can('admin', 'members.manage'));
  assert.ok(!can('admin', 'storage.configure'));
  assert.ok(can('owner', 'storage.configure'));
  for (const roles of Object.values(policy.permissions)) {
    for (const r of roles) assert.ok(policy.roles.includes(r), `unknown role ${r}`);
  }
  assert.throws(() => can('owner', 'no.such.permission'));
});

test('invitation rules match the database functions', () => {
  assert.ok(canInvite('owner', 'admin'));
  assert.ok(!canInvite('admin', 'admin'));
  assert.ok(canInvite('admin', 'viewer'));
  assert.ok(!canInvite('uploader', 'viewer'));
  assert.ok(!canInvite('owner', 'owner'));
});

for (const id of ['bd-company-compliance', 'personal']) {
  test(`template ${id} is well formed`, () => {
    const t = loadTemplate(id);
    assert.equal(t.id, id);
    assert.ok(policy.workspaceKinds[t.kind]);
    const codes = new Set();
    const aliasOwner = new Map();
    for (const c of t.categories) {
      assert.match(c.code, /^[a-z0-9]+(-[a-z0-9]+)*$/);
      assert.ok(!codes.has(c.code), `duplicate code ${c.code}`);
      codes.add(c.code);
      assert.ok(c.label.en && c.label.bn, `${c.code} needs en and bn labels`);
      for (const a of c.aliases) {
        assert.equal(a, a.toLowerCase().trim(), `alias must be lower case: ${a}`);
        assert.ok(!aliasOwner.has(a), `alias "${a}" used by ${aliasOwner.get(a)} and ${c.code}`);
        aliasOwner.set(a, c.code);
      }
    }
    assert.ok(codes.has('other-documents'), 'needs a fallback category');
  });
}

test('templates reject path-like ids', () => {
  assert.throws(() => loadTemplate('../workspace-policy'));
});

test('company template marks identity documents restricted and review-only', () => {
  const nid = loadTemplate('bd-company-compliance').categories.find((c) => c.code === 'nid');
  assert.equal(nid.restricted, true);
  assert.equal(nid.reviewRequired, true);
});

test('safePathSegment keeps Bengali and blocks traversal and reserved names', () => {
  assert.equal(safePathSegment('ট্রেড লাইসেন্স 2026'), 'ট্রেড লাইসেন্স 2026');
  assert.equal(safePathSegment('../..'), null);
  assert.equal(safePathSegment('..'), null);
  assert.equal(safePathSegment('a/b\\c:d'), 'a-b-c-d');
  assert.equal(safePathSegment('CON'), '_CON');
  assert.equal(safePathSegment('nul.txt'), '_nul.txt');
  assert.equal(safePathSegment('  name.  '), 'name');
  assert.equal(safePathSegment('x'.repeat(300)).length, 120);
  assert.equal(safePathSegment('\u0000\u0001'), null);
  assert.equal(safePathSegment(42), null);
});

test('restricted category RLS helper matches contract templates', () => {
  const m = sql.match(/is_restricted_category[\s\S]*?in\s*\(([^)]+)\)/);
  assert.ok(m, 'missing app_private.is_restricted_category');
  const dbRestricted = new Set(m[1].split(',').map((s) => s.trim().replace(/'/g, '')));
  for (const id of ['bd-company-compliance', 'personal']) {
    const templateRestricted = new Set(
      loadTemplate(id).categories.filter((c) => c.restricted).map((c) => c.code),
    );
    assert.deepEqual(dbRestricted, templateRestricted, `restricted mismatch for ${id}`);
  }
});
