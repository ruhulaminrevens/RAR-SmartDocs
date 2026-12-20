// Shared, dependency-free helpers over workspace-policy.json and templates.
// The database (supabase/migrations) is the enforcement point; these helpers
// let clients show the same rules without guessing.
import { readFileSync } from 'node:fs';

const read = (rel) => JSON.parse(readFileSync(new URL(rel, import.meta.url), 'utf8'));

export const policy = read('../workspace-policy.json');

export function seatLimit(kind) {
  const k = policy.workspaceKinds[kind];
  if (!k) throw new RangeError(`unknown workspace kind: ${kind}`);
  return k.seatLimit;
}

export function can(role, permission) {
  const allowed = policy.permissions[permission];
  if (!allowed) throw new RangeError(`unknown permission: ${permission}`);
  return allowed.includes(role);
}

export function canInvite(inviterRole, invitedRole) {
  return (policy.invitableRoles[inviterRole] ?? []).includes(invitedRole);
}

export function loadTemplate(id) {
  if (!/^[a-z0-9-]+$/.test(id)) throw new RangeError(`invalid template id: ${id}`);
  return read(`../templates/${id}.json`);
}

const WINDOWS_RESERVED = /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$/i;

// Make one folder or file-name segment safe on Windows, macOS, Android, iOS,
// Google Drive and OneDrive. Keeps Bengali and other Unicode letters.
// Returns null when nothing usable is left, so callers must choose a fallback
// instead of writing to an unexpected place.
export function safePathSegment(input, { maxLength = 120 } = {}) {
  if (typeof input !== 'string') return null;
  let s = input.normalize('NFC')
    .replace(/[\u0000-\u001f\u007f]/g, '')
    .replace(/[<>:"/\\|?*]/g, '-')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/^[.\s]+|[.\s]+$/g, '');
  if (/^[-._\s]*$/.test(s)) return null; // nothing but separators left
  if (WINDOWS_RESERVED.test(s)) s = `_${s}`;
  if (s.length > maxLength) s = s.slice(0, maxLength).replace(/[.\s]+$/g, '');
  return s || null;
}
