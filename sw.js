// RAR SmartDocs service worker.
// 1. Share target: files shared to the installed app (Android share sheet,
//    for example from WhatsApp) are kept in a cache, and the app picks them
//    up on the next page (smartdocs_bridge.js, takeShared).
// 2. Offline start: every same-site file is fetched from the network first,
//    so a release always shows up; the last copy is used only when offline.
'use strict';

const SHARE_CACHE = 'smartdocs-share';
const APP_CACHE = 'smartdocs-app-v1';

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key !== SHARE_CACHE && key !== APP_CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (req.method === 'POST' && url.pathname.endsWith('/share')) {
    event.respondWith(receiveShare(req));
    return;
  }
  if (req.method !== 'GET' || req.headers.has('range')) return;
  if (url.pathname.endsWith('/version.json')) {
    event.respondWith(fetch(req, { cache: 'no-store' }));
    return;
  }
  event.respondWith(networkFirst(req));
});

async function receiveShare(req) {
  const cache = await caches.open(SHARE_CACHE);
  for (const old of await cache.keys()) await cache.delete(old);
  try {
    const form = await req.formData();
    let i = 0;
    for (const file of form.getAll('files')) {
      if (!(file instanceof File) || !file.size || file.size > 50 * 1024 * 1024) continue;
      i++;
      await cache.put(new Request('shared/' + i), new Response(file, {
        headers: {
          'content-type': file.type || 'application/octet-stream',
          'x-name': encodeURIComponent(file.name || 'shared-' + i),
        },
      }));
    }
  } catch (_) {
    // Nothing usable was shared; the app opens as usual.
  }
  return Response.redirect(new URL('./?share=' + Date.now(), self.registration.scope).href, 303);
}

async function networkFirst(req) {
  const cache = await caches.open(APP_CACHE);
  try {
    const res = await fetch(req);
    if (res.ok && res.type === 'basic') {
      const url = new URL(req.url);
      // Keep one copy per file: a new ?v= release replaces the old one.
      for (const key of await cache.keys()) {
        const old = new URL(key.url);
        if (old.pathname === url.pathname && old.search !== url.search) await cache.delete(key);
      }
      await cache.put(req, res.clone());
    }
    return res;
  } catch (err) {
    const hit = await cache.match(req, { ignoreSearch: req.mode === 'navigate' });
    if (hit) return hit;
    throw err;
  }
}
