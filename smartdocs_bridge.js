// Browser side of lib/platform/bridge_web.dart. Everything here runs in the
// user's own browser: files are read locally, text is extracted locally
// (pdf.js, tesseract.js served from this site), originals are kept in
// IndexedDB, and Google Drive is called directly with a token that only
// reaches files this app creates (drive.file scope).
(function () {
  'use strict';

  // ---- Apple-style wheel glide for every Flutter scroll view --------------
  // A mouse wheel notch arrives as one ~100 px jump. Here each notch is held
  // back and replayed as small steps over a few frames with an ease-out, so
  // every list, panel and dialog in the app glides instead of jumping.
  // Trackpads already send smooth streams and are left alone, as are pinch
  // zoom (ctrl), native page parts (HTML dialogs scroll themselves) and
  // reduced motion.
  (function wheelGlide() {
    const reduce = window.matchMedia ? matchMedia('(prefers-reduced-motion: reduce)') : { matches: false };
    let pendX = 0, pendY = 0, raf = 0, last = null;
    const isNotch = (e) => e.deltaMode === 1 ||
      (e.deltaMode === 0 && typeof e.wheelDeltaY === 'number' && e.wheelDeltaY !== 0 && e.wheelDeltaY % 120 === 0 && Math.abs(e.deltaY) >= 50) ||
      (e.deltaMode === 0 && typeof e.wheelDeltaX === 'number' && e.wheelDeltaX !== 0 && e.wheelDeltaX % 120 === 0 && Math.abs(e.deltaX) >= 50);
    function step() {
      raf = 0;
      if (!last || !last.target.isConnected) { pendX = pendY = 0; return; }
      let dx = pendX * 0.2, dy = pendY * 0.2;
      if (Math.abs(pendX - dx) < 0.75) dx = pendX;
      if (Math.abs(pendY - dy) < 0.75) dy = pendY;
      pendX -= dx; pendY -= dy;
      last.target.dispatchEvent(new WheelEvent('wheel', {
        deltaX: dx, deltaY: dy, deltaMode: 0, clientX: last.clientX, clientY: last.clientY,
        screenX: last.screenX, screenY: last.screenY, shiftKey: last.shiftKey,
        bubbles: true, cancelable: true, composed: true,
      }));
      if (pendX !== 0 || pendY !== 0) raf = requestAnimationFrame(step);
    }
    window.addEventListener('wheel', (e) => {
      if (!e.isTrusted || e.ctrlKey || e.metaKey || reduce.matches) return;
      const t = e.target;
      if (!t || !t.closest || !t.closest('flutter-view') || !isNotch(e)) return;
      e.preventDefault();
      e.stopImmediatePropagation();
      const k = e.deltaMode === 1 ? 40 : 1;
      // A new direction cancels the rest of the old glide.
      if (Math.sign(e.deltaY) !== Math.sign(pendY) && pendY !== 0) pendY = 0;
      if (Math.sign(e.deltaX) !== Math.sign(pendX) && pendX !== 0) pendX = 0;
      pendX += e.deltaX * k; pendY += e.deltaY * k;
      last = { target: t, clientX: e.clientX, clientY: e.clientY, screenX: e.screenX, screenY: e.screenY, shiftKey: e.shiftKey };
      if (!raf) raf = requestAnimationFrame(step);
    }, { capture: true, passive: false });
    window.smartdocsWheelGlide = { pending: () => ({ x: pendX, y: pendY }) };
  })();

  let installEvent;
  window.addEventListener('beforeinstallprompt', (event) => {
    event.preventDefault();
    installEvent = event;
  });
  window.smartdocsInstall = async () => {
    if (matchMedia('(display-mode: standalone)').matches || navigator.standalone) return 'Running as installed app';
    if (!installEvent) return 'Chrome or Edge menu → Install app. On iPhone use Share → Add to Home Screen.';
    const prompt = installEvent;
    installEvent = null;
    await prompt.prompt();
    return (await prompt.userChoice).outcome === 'accepted' ? 'Installation requested' : 'Install cancelled';
  };

  // ---- Keep a batch going while the app is hidden -------------------------
  // Chrome slows timers in a hidden page to once a second, and after a few
  // minutes to once a minute, so a loop that rested on setTimeout between
  // files nearly stopped when the app was minimized or the screen went off.
  // Here a batch rests on a MessageChannel task instead (not slowed), keeps
  // the screen awake while the app is open (Screen Wake Lock), and holds a
  // Web Lock, which tells Chrome not to freeze the page while work runs.
  // A browser can still freeze or close a hidden page after a while; the
  // vault saves after every file then, and Drive copies resume on return.
  const yieldChannel = typeof MessageChannel === 'function' ? new MessageChannel() : null;
  const yieldWaiters = [];
  if (yieldChannel) {
    yieldChannel.port1.onmessage = () => { const r = yieldWaiters.shift(); if (r) r(); };
  }
  window.smartdocsYield = function () {
    if (!yieldChannel) return new Promise((r) => setTimeout(r, 0));
    return new Promise((resolve) => { yieldWaiters.push(resolve); yieldChannel.port2.postMessage(0); });
  };

  window.smartdocsPageHidden = () => document.visibilityState === 'hidden';

  let pageShownCallback = null;
  window.smartdocsOnPageShown = function (callback) {
    pageShownCallback = callback;
    // Once shortly after start too, so copies a closed page left unfinished
    // go on without waiting for the app to be hidden and shown again.
    setTimeout(() => { if (document.visibilityState === 'visible') pageCameBack(); }, 5000);
  };

  let keepWorking = false;
  let wakeLock = null;
  let releaseWorkLock = null;
  let workLockAsked = false;
  async function takeWakeLock() {
    if (!keepWorking || wakeLock || document.visibilityState !== 'visible') return;
    if (!(navigator.wakeLock && navigator.wakeLock.request)) return;
    try {
      const lock = await navigator.wakeLock.request('screen');
      if (!keepWorking) { lock.release().catch(() => {}); return; }
      wakeLock = lock;
      lock.addEventListener('release', () => { if (wakeLock === lock) wakeLock = null; });
    } catch (_) { /* battery saver or not allowed: the work still runs */ }
  }
  window.smartdocsKeepWorking = function (on) {
    on = !!on;
    if (on === keepWorking) return;
    keepWorking = on;
    if (on) {
      takeWakeLock();
      if (navigator.locks && navigator.locks.request && !releaseWorkLock && !workLockAsked) {
        workLockAsked = true;
        navigator.locks.request('smartdocs-work', () => new Promise((resolve) => {
          workLockAsked = false;
          releaseWorkLock = resolve;
          if (!keepWorking) { releaseWorkLock = null; resolve(); }
        })).catch(() => { workLockAsked = false; });
      }
    } else {
      const lock = wakeLock;
      wakeLock = null;
      if (lock) lock.release().catch(() => {});
      const release = releaseWorkLock;
      releaseWorkLock = null;
      if (release) release();
    }
  };
  window.smartdocsKeepWorkingState = () => ({ on: keepWorking, screen: !!wakeLock, lock: !!releaseWorkLock });

  function pageCameBack() {
    if (document.visibilityState !== 'visible') return;
    takeWakeLock(); // the browser drops a wake lock whenever the page hides
    if (pageShownCallback) { try { pageShownCallback(); } catch (_) {} }
  }
  document.addEventListener('visibilitychange', pageCameBack);
  window.addEventListener('pageshow', (e) => { if (e.persisted) pageCameBack(); });
  document.addEventListener('resume', pageCameBack);

  // canvas.toBlob waits for idle time, which a hidden page rarely gets.
  // OffscreenCanvas.convertToBlob does not, so use it while hidden.
  function canvasBlob(canvas, type, quality) {
    if (document.visibilityState === 'hidden' && typeof OffscreenCanvas === 'function') {
      try {
        const off = new OffscreenCanvas(canvas.width, canvas.height);
        off.getContext('2d').drawImage(canvas, 0, 0);
        return off.convertToBlob({ type, quality }).catch(() => null);
      } catch (_) { /* fall through */ }
    }
    return new Promise((resolve) => canvas.toBlob(resolve, type, quality));
  }

  // ---- Live release update check + safe Clear Cache & Reload --------------
  let loadedVersion = null;
  let loadedBuild = null;
  let updateCallback = null;
  let updateNotified = false;
  let lastUpdateCheckAt = 0;

  async function fetchLiveVersion() {
    try {
      const res = await fetch(base('version.json?t=' + Date.now()), { cache: 'no-store' });
      if (!res.ok) return null;
      const data = await res.json();
      if (!data || typeof data !== 'object') return null;
      return {
        version: String(data.version || '').trim(),
        build: String(data.build || '').trim(),
      };
    } catch (_) {
      return null;
    }
  }

  function emitUpdate(version) {
    if (updateNotified) return;
    updateNotified = true;
    if (typeof updateCallback === 'function') {
      try { updateCallback(version || ''); } catch (_) {}
    }
  }

  window.smartdocsCheckUpdate = async function () {
    lastUpdateCheckAt = Date.now();
    try {
      if ('serviceWorker' in navigator) {
        const reg = await navigator.serviceWorker.getRegistration();
        if (reg) await reg.update().catch(() => {});
      }
    } catch (_) {}
    const info = await fetchLiveVersion();
    if (!info) return '';
    if (loadedBuild === null) {
      loadedBuild = info.build;
      loadedVersion = info.version;
      return '';
    }
    const buildChanged = Boolean(info.build && loadedBuild && info.build !== loadedBuild);
    const versionChanged = Boolean(info.version && loadedVersion && info.version !== loadedVersion);
    if (buildChanged || versionChanged) {
      const label = info.version || info.build.slice(0, 7);
      emitUpdate(label);
      return label;
    }
    return '';
  };

  window.smartdocsOnUpdate = function (callback) {
    updateCallback = callback;
    // Capture baseline build once on startup without false-triggering.
    fetchLiveVersion().then((info) => {
      if (info && loadedBuild === null) {
        loadedBuild = info.build;
        loadedVersion = info.version;
      }
    }).catch(() => {});

    // Check gently every 3 minutes and whenever the user returns to the tab.
    setInterval(() => { window.smartdocsCheckUpdate(); }, 3 * 60 * 1000);
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'visible' && Date.now() - lastUpdateCheckAt > 60 * 1000) {
        window.smartdocsCheckUpdate();
      }
    });
    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.addEventListener('controllerchange', () => {
        window.smartdocsCheckUpdate();
      });
    }
  };

  // Clears only app/SW HTTP caches (preserving IndexedDB vault originals,
  // localStorage vault data, and pending Android share cache), marks the
  // one-time "What's new" modal to show after reload, and reloads cleanly.
  window.smartdocsClearCacheAndReload = async function (skipReloadForTest) {
    try {
      localStorage.setItem('smartdocs.whats_new.pending', '1');
    } catch (_) {}
    try {
      if ('caches' in window) {
        const keys = await caches.keys();
        for (const k of keys) {
          if (k === 'smartdocs-share') continue;
          await caches.delete(k);
        }
      }
    } catch (_) {}
    try {
      if ('serviceWorker' in navigator) {
        const regs = await navigator.serviceWorker.getRegistrations();
        for (const r of regs) await r.unregister();
      }
    } catch (_) {}
    if (!skipReloadForTest) {
      location.reload();
    }
  };
  // One picture for the profile photo or a company logo.
  window.smartdocsPickPicture = () => new Promise((resolve, reject) => {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = 'image/png,image/jpeg,image/webp';
    input.style.display = 'none';
    input.addEventListener('cancel', () => { input.remove(); resolve(null); });
    input.addEventListener('change', async () => {
      const file = input.files[0];
      input.remove();
      if (!file) return resolve(null);
      if (file.size > 15 * 1024 * 1024) return reject(new Error('Picture too large'));
      try { resolve(new Uint8Array(await file.arrayBuffer())); } catch (error) { reject(error); }
    });
    document.body.appendChild(input);
    input.click();
  });

  window.smartdocsBackup = () => new Promise((resolve, reject) => {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = '.smartdocs,.json';
    input.oncancel = () => resolve(null);
    input.onchange = async () => {
      const file = input.files[0];
      if (!file) return resolve(null);
      if (file.size > 128 * 1024 * 1024) return reject(new Error('Backup too large'));
      try { resolve(new Uint8Array(await file.arrayBuffer())); } catch (error) { reject(error); }
    };
    input.click();
  });

  const ACCEPT = /^(image\/(jpeg|png|webp|gif|bmp|tiff|heic|heif)|application\/pdf|text\/vcard|application\/vnd\.openxmlformats-officedocument\.wordprocessingml\.document)$/i;
  const EXT = /\.(jpe?g|png|webp|gif|bmp|tiff?|heic|heif|pdf|docx)$/i;
  const MAX_BYTES = 50 * 1024 * 1024;
  const base = (p) => new URL(p, document.baseURI).href;

  function mimeOf(file) {
    if (/\.vcf$/i.test(file.name)) return 'text/vcard';
    if (file.type && file.type !== 'application/octet-stream') return file.type;
    const n = file.name.toLowerCase();
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (n.endsWith('.docx')) return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    if (/\.jpe?g$/.test(n)) return 'image/jpeg';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (/\.hei[cf]$/.test(n)) return 'image/heic';
    return 'application/octet-stream';
  }

  function wanted(file) {
    return (ACCEPT.test(mimeOf(file)) || ((!file.type || file.type === 'application/octet-stream') && EXT.test(file.name))) && file.size > 0 && file.size <= MAX_BYTES;
  }

  // ---- Smart Folder Importer v2 (pre-scored, filtered, low-RAM streaming) -
  const DEFAULT_AUTO_FILES = 100;
  const DEFAULT_AUTO_BYTES = 128 * 1024 * 1024;
  const MAX_BATCH_FILES = 500;
  const MAX_BATCH_BYTES = 512 * 1024 * 1024;
  // Below this an image is probably an icon or sticker. Seal and signature
  // PNGs can be this small too, so a named one is never treated as tiny.
  const TINY_IMAGE_BYTES = 8 * 1024;
  const RECENT_WINDOW_MS = 30 * 24 * 60 * 60 * 1000;
  const relativeName = (entry) => entry.path || entry.file.webkitRelativePath || entry.file.name;

  // Known vault file hints ("lowercasedName|size") synced from Dart so already-imported
  // files are flagged and auto-unchecked before consuming batch slots.
  let knownFileHints = new Set();
  window.smartdocsSetKnownFiles = function (keys) {
    knownFileHints = new Set(Array.isArray(keys) ? keys : []);
  };

  // Instant filename/path pre-classifier for Smart Docs triage (English + Bangla).
  const SMART_RULES = [
    ['NID', /\b(nid|national[\s_-]*id|smart[\s_-]*card|voter[\s_-]*id)\b|জাতীয়\s*পরিচয়|ভোটার/i],
    ['Passport', /\b(passport|mrp|e-?passport)\b|পাসপোর্ট/i],
    ['TIN', /\b(e-?tin|tin[\s_-]*(cert|certificate|doc)?|tax[\s_-]*return|psr|income[\s_-]*tax|আয়কর|টিন)\b/i],
    ['BIN', /\b(bin|vat[\s_-]*(reg|cert|return)?|mushak|মূসক|ভ্যাট)\b/i],
    ['Trade License', /\b(trade[\s_-]*licen[cs]e|tl[\s_-]*20\d\d|ট্রেড\s*লাইসেন্স)\b/i],
    ['Letterhead / Seal', /\b(letter[\s_-]*head|letter[\s_-]*pad|company[\s_-]*pad|office[\s_-]*pad|pad|lh|seal|stamp|signature|sign|sig|signatory|specimen)\b|লেটার\s*হেড|লেটারহেড|প্যাড|সিল|সীল|মোহর|স্বাক্ষর|দস্তখত/i],
    ['License', /\b(bsti|fire[\s_-]*licen[cs]e|irc|erc|rjsc|incorporation|certificate|licen[cs]e|লাইসেন্স|সনদ)\b/i],
    ['Deed', /\b(deed|dalil|khatian|porcha|mutation|namjari|land|property|দলিল|খতিয়ান|নামজারি)\b/i],
    ['Visa / Travel', /\b(visa|ticket|boarding|flight|itinerary|ভিসা|টিকিট)\b/i],
    ['Bank', /\b(bank|statement|cheque|check|solvency|lc[\s_-]|remittance|ব্যাংক|স্টেটমেন্ট)\b/i],
    ['Invoice / Bill', /\b(invoice|bill|receipt|challan|voucher|quotation|po[\s_-]|utility|electricity|gas|wasa|বিল|রশিদ|চালান)\b/i],
    ['Medical', /\b(prescription|medical|lab[\s_-]*report|diagnostic|hospital|pathology|vaccine|প্রেসক্রিপশন|রিপোর্ট)\b/i],
    ['Certificate', /\b(birth|marriage|kabin|nikah|transcript|marksheet|degree|contract|agreement|জন্ম|বিবাহ|চুক্তি)\b/i],
  ];

  function smartTagFor(rel) {
    const norm = rel.replace(/[_\-./\\()]+/g, ' ');
    for (let i = 0; i < SMART_RULES.length; i++) {
      if (SMART_RULES[i][1].test(norm)) return SMART_RULES[i][0];
    }
    return '';
  }

  function fmtSize(bytes) {
    if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + ' MB';
    if (bytes >= 1024) return Math.round(bytes / 1024) + ' KB';
    return bytes + ' B';
  }

  function fmtDate(ms) {
    if (!ms || ms <= 0) return '';
    try {
      return new Date(ms).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
    } catch (_) { return ''; }
  }

  function folderOf(rel) {
    const idx = rel.lastIndexOf('/');
    return idx > 0 ? rel.slice(0, idx) : '';
  }

  function confirmBatch(entries, skipped) {
    return new Promise((resolve) => {
      const nowMs = Date.now();
      const largeScan = entries.length > 20;
      const folderCounts = new Map();
      const items = entries.map((entry, idx) => {
        const rel = relativeName(entry);
        const mime = mimeOf(entry.file);
        const isPdf = mime === 'application/pdf';
        const isImg = mime.startsWith('image/');
        const size = entry.file.size || 0;
        const mtime = entry.file.lastModified || 0;
        const tag = smartTagFor(rel);
        const isTinyImg = isImg && !tag && size < TINY_IMAGE_BYTES;
        const isRecent = mtime > 0 && (nowMs - mtime) <= RECENT_WINDOW_MS;
        const hintKey = (entry.file.name || '').toLowerCase() + '|' + size;
        const inVault = knownFileHints.has(hintKey);
        const folder = folderOf(rel);
        if (folder) folderCounts.set(folder, (folderCounts.get(folder) || 0) + 1);
        const score = (tag ? 100 : 0) + (isPdf ? 40 : (isImg && !isTinyImg ? 15 : 0)) + (isRecent ? 10 : 0) - (inVault ? 200 : 0);
        return { entry, idx, rel, relLower: rel.toLowerCase(), folder, isPdf, isImg, size, mtime, tag, isTinyImg, isRecent, inVault, score };
      });

      const smartCount = items.filter((x) => x.tag).length;
      const pdfCount = items.filter((x) => x.isPdf).length;
      const imgCount = items.filter((x) => x.isImg).length;
      const recentCount = items.filter((x) => x.isRecent).length;
      const tinyCount = items.filter((x) => x.isTinyImg).length;
      const dupCount = items.filter((x) => x.inVault).length;
      const topFolders = Array.from(folderCounts.entries()).sort((a, b) => b[1] - a[1]).slice(0, 60);

      let activeFilter = 'all';
      let activeSort = largeScan ? 'smart' : 'name';
      let activeFolder = '';
      let hideTiny = largeScan && tinyCount > 0;
      let hideDup = false;

      const dialog = document.createElement('dialog');
      dialog.className = 'sd-import';
      const mode = localStorage.getItem('smartdocs.theme') || 'dark';
      if (mode === 'light' || (mode === 'system' && matchMedia('(prefers-color-scheme: light)').matches)) {
        dialog.classList.add('light');
      }
      const usedMobileFallback = lastPickerUsedMobileFallback;
      lastPickerUsedMobileFallback = false;
      dialog.setAttribute('aria-labelledby', 'import-title');
      dialog.innerHTML = `
        <h2 id="import-title">Choose documents</h2>
        <p>Local copies · Connected clouds (Drive, OneDrive, WebDAV, Dropbox) sync filed items. Originals stay unchanged.</p>
        ${usedMobileFallback ? '<p data-mobile-note>Mobile browser: Gallery / File Manager থেকে একাধিক ফাইল বাছা হয়েছে (পুরো folder scan-এর জন্য Android APK অথবা Share → SmartDocs ব্যবহার করুন)।</p>' : ''}
        <div class="sd-filters">
        <div class="sd-search-row">
          <input type="search" placeholder="Search name, type or folder" aria-label="Filter files">
          <select data-sort aria-label="Sort files">
            <option value="smart">Smart match</option>
            <option value="newest">Newest first</option>
            <option value="largest">Largest first</option>
            <option value="name">Name (A–Z)</option>
          </select>
          ${topFolders.length > 1 ? '<select data-folder aria-label="Filter by subfolder"><option value="">All folders (' + topFolders.length + ')</option></select>' : ''}
        </div>
        <div class="sd-chips" role="group" aria-label="Quick filters">
          <button type="button" class="sd-chip" data-filter="all" aria-pressed="true">All (${items.length})</button>
          ${smartCount ? `<button type="button" class="sd-chip" data-filter="smart" aria-pressed="false">Smart docs (${smartCount})</button>` : ''}
          ${pdfCount ? `<button type="button" class="sd-chip" data-filter="pdf" aria-pressed="false">PDFs (${pdfCount})</button>` : ''}
          ${imgCount ? `<button type="button" class="sd-chip" data-filter="img" aria-pressed="false">Images (${imgCount})</button>` : ''}
          ${recentCount ? `<button type="button" class="sd-chip" data-filter="recent" aria-pressed="false">Recent 30d (${recentCount})</button>` : ''}
        </div>
        <div class="sd-tools">
          <div class="sd-tools-group">
            <button type="button" data-all title="Tick every file shown">Select shown</button>
            <button type="button" data-none title="Untick every file shown">Clear shown</button>
            ${items.length > 50 ? '<button type="button" data-top title="Tick the 100 best matches">Top 100</button>' : ''}
            ${items.length > 50 ? '<button type="button" data-clear-all>Clear all</button>' : ''}
          </div>
          <div class="sd-tools-group">
            ${tinyCount ? `<label class="sd-check"><input type="checkbox" data-hide-tiny ${hideTiny ? 'checked' : ''}>Skip tiny icons (${tinyCount})</label>` : ''}
            ${dupCount ? `<label class="sd-check"><input type="checkbox" data-hide-dup>Hide in-vault (${dupCount})</label>` : ''}
          </div>
        </div>
        </div>
        <div class="sd-files"></div>
        <span class="sd-summary" role="status"></span>
        <div class="sd-tools">
          <button type="button" data-back>Cancel</button>
          <button type="button" data-import>Import selected</button>
        </div>`;

      const find = (selector) => dialog.querySelector(selector);
      const sortSel = find('[data-sort]');
      sortSel.value = activeSort;
      const folderSel = find('[data-folder]');
      if (folderSel) {
        for (const [f, count] of topFolders) {
          const opt = document.createElement('option');
          opt.value = f;
          opt.textContent = (f.length > 40 ? '…' + f.slice(-39) : f) + ' (' + count + ')';
          folderSel.append(opt);
        }
      }

      const selected = new Set();
      let total = 0;
      const select = (item, value) => {
        if (selected.has(item) === value) return;
        if (value) selected.add(item); else selected.delete(item);
        total += value ? item.size : -item.size;
      };

      const query = find('input[type=search]');
      function sortedList(list) {
        const copy = list.slice();
        if (activeSort === 'smart') {
          copy.sort((a, b) => (b.score - a.score) || (b.mtime - a.mtime) || (a.idx - b.idx));
        } else if (activeSort === 'newest') {
          copy.sort((a, b) => (b.mtime - a.mtime) || (a.idx - b.idx));
        } else if (activeSort === 'largest') {
          copy.sort((a, b) => (b.size - a.size) || (a.idx - b.idx));
        } else {
          copy.sort((a, b) => a.relLower.localeCompare(b.relLower));
        }
        return copy;
      }

      function filtered() {
        const q = query.value.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < items.length; i++) {
          const it = items[i];
          if (hideTiny && it.isTinyImg) continue;
          if (hideDup && it.inVault) continue;
          if (activeFolder && it.folder !== activeFolder && !it.folder.startsWith(activeFolder + '/')) continue;
          if (activeFilter === 'smart' && !it.tag) continue;
          if (activeFilter === 'pdf' && !it.isPdf) continue;
          if (activeFilter === 'img' && !it.isImg) continue;
          if (activeFilter === 'recent' && !it.isRecent) continue;
          if (q && !it.relLower.includes(q) && (!it.tag || !it.tag.toLowerCase().includes(q))) continue;
          out.push(it);
        }
        return sortedList(out);
      }

      // Initial smart auto-select: prioritize highest-scoring non-duplicate items up to 100 / 128 MiB.
      for (const item of filtered()) {
        if (item.inVault) continue;
        if (total + item.size <= DEFAULT_AUTO_BYTES && selected.size < DEFAULT_AUTO_FILES) {
          select(item, true);
        }
        if (selected.size >= DEFAULT_AUTO_FILES) break;
      }

      function update() {
        const tooLarge = total > MAX_BATCH_BYTES || selected.size > MAX_BATCH_FILES;
        const btn = find('[data-import]');
        btn.disabled = tooLarge || !selected.size;
        btn.textContent = selected.size ? 'Import selected (' + selected.size + ')' : 'Import selected';
        find('.sd-summary').textContent = selected.size + ' / ' + items.length + ' selected · ' +
          (total / 1048576).toFixed(1) + ' MiB · Limit ' + MAX_BATCH_FILES + ' files / 512 MiB' +
          (dupCount ? ' · ' + dupCount + ' already in vault' : '') +
          (skipped ? ' · ' + skipped + ' unsupported, empty or over 50 MiB' : '') +
          (tooLarge ? ' · Reduce selection to continue' : '');
      }

      let page = 0;
      const PAGE_SIZE = 50;
      function render() {
        const list = find('.sd-files');
        list.replaceChildren();
        const all = filtered();
        const totalPages = Math.max(1, Math.ceil(all.length / PAGE_SIZE));
        if (page >= totalPages) page = totalPages - 1;
        const current = all.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE);
        if (!current.length) {
          const empty = document.createElement('p');
          empty.style.padding = '12px 6px';
          empty.textContent = 'No matching files';
          list.append(empty);
        }
        const frag = document.createDocumentFragment();
        for (const item of current) {
          const row = document.createElement('label');
          if (item.inVault) row.className = 'sd-dup';
          const check = document.createElement('input');
          check.type = 'checkbox';
          check.checked = selected.has(item);
          check.onchange = () => { select(item, check.checked); update(); };
          const body = document.createElement('div');
          body.className = 'sd-row-body';
          const nameEl = document.createElement('span');
          nameEl.className = 'sd-row-name';
          nameEl.textContent = item.rel;
          const meta = document.createElement('div');
          meta.className = 'sd-row-meta';
          const kindBadge = document.createElement('span');
          kindBadge.className = 'sd-badge';
          kindBadge.textContent = item.isPdf ? 'PDF' : (item.isImg ? 'IMG' : 'FILE');
          meta.append(kindBadge);
          if (item.tag) {
            const tagBadge = document.createElement('span');
            tagBadge.className = 'sd-badge sd-badge-smart';
            tagBadge.textContent = item.tag;
            meta.append(tagBadge);
          }
          if (item.inVault) {
            const dupBadge = document.createElement('span');
            dupBadge.className = 'sd-badge sd-badge-dup';
            dupBadge.textContent = 'In vault';
            meta.append(dupBadge);
          }
          const info = [fmtSize(item.size), fmtDate(item.mtime)].filter(Boolean).join(' · ');
          if (info) meta.append(document.createTextNode(info));
          body.append(nameEl, meta);
          row.append(check, body);
          frag.append(row);
        }
        if (totalPages > 1) {
          const pager = document.createElement('div');
          pager.className = 'sd-pager';
          const prev = document.createElement('button');
          prev.type = 'button';
          prev.textContent = 'Previous';
          prev.disabled = page <= 0;
          prev.onclick = () => { page--; render(); list.scrollTop = 0; };
          const label = document.createElement('span');
          label.textContent = 'Page ' + (page + 1) + ' of ' + totalPages + ' (' + all.length + ' shown)';
          const next = document.createElement('button');
          next.type = 'button';
          next.textContent = 'Next';
          next.disabled = (page + 1) >= totalPages;
          next.onclick = () => { page++; render(); list.scrollTop = 0; };
          pager.append(prev, label, next);
          frag.append(pager);
        }
        list.append(frag);
        update();
      }

      let searchTimer = null;
      query.oninput = () => {
        page = 0;
        if (items.length <= 500) {
          render();
        } else {
          clearTimeout(searchTimer);
          searchTimer = setTimeout(render, 90);
        }
      };
      sortSel.onchange = () => { activeSort = sortSel.value; page = 0; render(); };
      if (folderSel) {
        folderSel.onchange = () => { activeFolder = folderSel.value; page = 0; render(); };
      }
      for (const chip of dialog.querySelectorAll('[data-filter]')) {
        chip.onclick = () => {
          activeFilter = chip.getAttribute('data-filter');
          for (const c of dialog.querySelectorAll('[data-filter]')) {
            c.setAttribute('aria-pressed', c === chip ? 'true' : 'false');
          }
          page = 0;
          render();
        };
      }
      const tinyToggle = find('[data-hide-tiny]');
      if (tinyToggle) tinyToggle.onchange = () => { hideTiny = tinyToggle.checked; page = 0; render(); };
      const dupToggle = find('[data-hide-dup]');
      if (dupToggle) dupToggle.onchange = () => { hideDup = dupToggle.checked; page = 0; render(); };

      for (const on of [true, false]) {
        find(on ? '[data-all]' : '[data-none]').onclick = () => {
          for (const item of filtered().slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE)) {
            if (on && selected.size >= MAX_BATCH_FILES) break;
            select(item, on);
          }
          render();
        };
      }
      const topBtn = find('[data-top]');
      if (topBtn) {
        topBtn.onclick = () => {
          let added = 0;
          for (const item of filtered()) {
            if (selected.has(item) || item.inVault) continue;
            if (selected.size >= MAX_BATCH_FILES || total + item.size > MAX_BATCH_BYTES) break;
            select(item, true);
            if (++added >= 100) break;
          }
          render();
        };
      }
      const clearAllBtn = find('[data-clear-all]');
      if (clearAllBtn) {
        clearAllBtn.onclick = () => { selected.clear(); total = 0; render(); };
      }
      find('[data-back]').onclick = () => dialog.close();
      find('[data-import]').onclick = () => dialog.close('ok');
      dialog.onclose = () => {
        clearTimeout(searchTimer);
        dialog.remove();
        resolve(dialog.returnValue === 'ok' ? items.filter((it) => selected.has(it)).map((it) => it.entry) : []);
      };
      document.body.append(dialog);
      render();
      dialog.showModal();
    });
  }

  function filterValidEntries(files) {
    return files.filter((e) => wanted(e.file) &&
      !/(^|\/)(?:\.git|\.ssh|\.aws|AppData|Windows|System Volume Information|node_modules)(?:\/|$)/i.test(relativeName(e)));
  }

  async function selectEntries(files, review) {
    const valid = filterValidEntries(files);
    if (!valid.length) {
      if (files.length) window.alert('No supported images or PDFs up to 50 MiB.');
      return [];
    }
    return review || files.length > 1
      ? await confirmBatch(valid, files.length - valid.length) : valid;
  }

  async function toRecords(files, review) {
    const chosen = await selectEntries(files, review);
    const out = [];
    let failed = 0;
    for (const f of chosen) {
      try {
        out.push({ name: f.file.name, path: relativeName(f), type: mimeOf(f.file),
          bytes: new Uint8Array(await f.file.arrayBuffer()) });
      } catch (_) { failed++; }
    }
    if (failed) window.alert(failed + ' unreadable file(s) skipped.');
    return out;
  }

  // ---- Staged streaming batches (reads 1 file at a time into RAM) ---------
  let nextStageToken = 1;
  const stagedBatches = new Map();

  function stageEntries(chosen) {
    const token = 's' + (nextStageToken++);
    stagedBatches.set(token, chosen);
    return {
      token,
      files: chosen.map((f, index) => ({
        index,
        name: f.file.name,
        path: relativeName(f),
        type: mimeOf(f.file),
        size: f.file.size || 0,
      })),
    };
  }

  window.smartdocsReadStaged = async function (token, index) {
    const batch = stagedBatches.get(token);
    if (!batch || index < 0 || index >= batch.length) return null;
    const f = batch[index];
    if (!f) return null;
    try {
      return new Uint8Array(await f.file.arrayBuffer());
    } finally {
      // Release File reference immediately after reading to keep RAM minimal.
      batch[index] = null;
    }
  };

  window.smartdocsClearStaged = function (token) {
    stagedBatches.delete(token);
  };

  // ---- Picking (with automatic mobile browser folder fallback) -----------
  function isMobileFolderFallback() {
    if (typeof window.smartdocsForceMobilePicker === 'boolean') {
      return window.smartdocsForceMobilePicker;
    }
    const ua = (navigator.userAgent || '').toLowerCase();
    const isMobileUa = /android|iphone|ipad|ipod|mobile/i.test(ua) ||
      (navigator.platform === 'MacIntel' && (navigator.maxTouchPoints || 0) > 1);
    if (isMobileUa) return true;
    const probe = document.createElement('input');
    return !('webkitdirectory' in probe);
  }

  let lastPickerUsedMobileFallback = false;

  function openRawPicker(folder) {
    return new Promise((resolve) => {
      const input = document.createElement('input');
      input.type = 'file';
      input.multiple = true;
      const mobileFallback = Boolean(folder && isMobileFolderFallback());
      lastPickerUsedMobileFallback = mobileFallback;
      if (folder && !mobileFallback) {
        input.webkitdirectory = true;
      } else {
        input.accept = 'image/*,application/pdf,.pdf,.docx,.vcf,text/vcard';
      }
      input.style.display = 'none';
      let done = false;
      const finish = () => {
        if (done) return;
        done = true;
        const files = Array.from(input.files || []).map((file) => ({ file }));
        input.remove();
        resolve(files);
      };
      input.addEventListener('change', finish);
      input.addEventListener('cancel', () => { done = true; input.remove(); resolve([]); });
      document.body.appendChild(input);
      input.click();
    });
  }

  window.smartdocsPick = async function (folder) {
    const files = await openRawPicker(folder);
    return toRecords(files, folder);
  };

  window.smartdocsPickStream = async function (folder) {
    const files = await openRawPicker(folder);
    const chosen = await selectEntries(files, folder);
    if (!chosen.length) return JSON.stringify({ token: '', files: [] });
    return JSON.stringify(stageEntries(chosen));
  };

  // ---- Drag and drop (files and whole folders) ----------------------------
  function readEntry(entry, prefix) {
    return new Promise((resolve) => {
      if (entry.isFile) {
        entry.file((file) => resolve([{ file, path: prefix + file.name }]), () => resolve([]));
      } else if (entry.isDirectory) {
        const reader = entry.createReader();
        const all = [];
        const next = () => reader.readEntries(async (batch) => {
          if (!batch.length) {
            const nested = await Promise.all(all.map((e) => readEntry(e, prefix + entry.name + '/')));
            resolve(nested.flat());
          } else {
            all.push(...batch);
            next();
          }
        }, () => resolve([]));
        next();
      } else {
        resolve([]);
      }
    });
  }

  window.smartdocsOnDrop = function (callback) {
    window.addEventListener('dragover', (e) => { e.preventDefault(); }, false);
    window.addEventListener('drop', async (e) => {
      e.preventDefault();
      const items = Array.from((e.dataTransfer && e.dataTransfer.items) || []);
      let files = [];
      if (items.length && items[0].webkitGetAsEntry) {
        const entries = items.map((i) => i.webkitGetAsEntry()).filter(Boolean);
        files = (await Promise.all(entries.map((en) => readEntry(en, '')))).flat();
      } else {
        files = Array.from((e.dataTransfer && e.dataTransfer.files) || []).map((file) => ({ file }));
      }
      const records = await toRecords(files, true);
      if (records.length) callback(records);
    }, false);
    // Files shared to the installed app (Android share sheet, e.g. from
    // WhatsApp) wait in a cache that sw.js filled; hand them over once.
    if (/[?&]share=/.test(window.smartdocsLandingUrl || '')) {
      takeShared().then((files) => toRecords(files, files.length > 1))
        .then((records) => { if (records.length) callback(records); })
        .catch(() => {});
    }
  };

  async function takeShared() {
    if (!('caches' in window)) return [];
    const cache = await caches.open('smartdocs-share');
    const out = [];
    for (const key of await cache.keys()) {
      const res = await cache.match(key);
      await cache.delete(key);
      if (!res) continue;
      const blob = await res.blob();
      const name = decodeURIComponent(res.headers.get('x-name') || 'shared-file');
      out.push({ file: new File([blob], name, { type: blob.type || res.headers.get('content-type') || '' }) });
    }
    return out;
  }

  // ---- Camera scan: photos -> cleaned, turned JPEG pages ------------------
  const SCAN_MAX = 2200;
  function themeClass(el) {
    const mode = localStorage.getItem('smartdocs.theme') || 'dark';
    if (mode === 'light' || (mode === 'system' && matchMedia('(prefers-color-scheme: light)').matches)) el.classList.add('light');
  }
  function drawPage(page, maxSide, clean) {
    const b = page.bitmap;
    const scale = Math.min(1, maxSide / Math.max(b.width, b.height));
    const w = Math.max(1, Math.round(b.width * scale)), h = Math.max(1, Math.round(b.height * scale));
    const turned = page.rotate % 180 !== 0;
    const canvas = document.createElement('canvas');
    canvas.width = turned ? h : w;
    canvas.height = turned ? w : h;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    // 'color' sharpens text but keeps seal, logo and signature ink in colour;
    // 'bw' is the old black-and-white look, best for plain typed pages.
    if (clean === 'color') ctx.filter = 'contrast(1.22) brightness(1.06) saturate(1.15)';
    else if (clean === 'bw') ctx.filter = 'grayscale(1) contrast(1.45) brightness(1.08)';
    ctx.translate(canvas.width / 2, canvas.height / 2);
    ctx.rotate(page.rotate * Math.PI / 180);
    ctx.drawImage(b, -w / 2, -h / 2, w, h);
    return canvas;
  }
  window.smartdocsScan = function () {
    return new Promise((resolve) => {
      const pages = [];
      let clean = 'color';
      const dialog = document.createElement('dialog');
      dialog.className = 'sd-import sd-scan';
      themeClass(dialog);
      dialog.setAttribute('aria-labelledby', 'scan-title');
      dialog.innerHTML = `
        <h2 id="scan-title">Camera scan</h2>
        <p>প্রতিটা পাতার ছবি তুলুন। পাতাগুলো এই ক্রমে একটা PDF হবে।</p>
        <div class="sd-pages" aria-live="polite"></div>
        <label class="sd-check">Look <select data-clean>
          <option value="color" selected>রঙিন: লেখা পরিষ্কার, সিল-লোগো-স্বাক্ষরের রঙ ঠিক থাকে</option>
          <option value="bw">সাদা-কালো: শুধু লেখা</option>
          <option value="none">Original photo</option>
        </select></label>
        <div class="sd-tools"><button data-camera>📷 Take photo</button><button data-gallery>Choose photos</button></div>
        <div class="sd-tools"><button data-back>Cancel</button><button data-import disabled>Make PDF</button></div>`;
      const find = (q) => dialog.querySelector(q);
      const list = find('.sd-pages');
      const make = find('[data-import]');
      function render() {
        list.innerHTML = '';
        if (!pages.length) {
          list.innerHTML = '<span class="sd-summary">এখনো কোনো পাতা নেই।</span>';
        }
        pages.forEach((page, i) => {
          const card = document.createElement('figure');
          const thumb = drawPage(page, 260, clean);
          thumb.setAttribute('role', 'img');
          thumb.setAttribute('aria-label', 'Page ' + (i + 1));
          const cap = document.createElement('figcaption');
          cap.innerHTML = '<span>Page ' + (i + 1) + '</span>';
          const turn = document.createElement('button');
          turn.textContent = '↻';
          turn.title = 'Turn page ' + (i + 1);
          turn.setAttribute('aria-label', 'Turn page ' + (i + 1));
          turn.onclick = () => { page.rotate = (page.rotate + 90) % 360; render(); };
          const drop = document.createElement('button');
          drop.textContent = '✕';
          drop.title = 'Remove page ' + (i + 1);
          drop.setAttribute('aria-label', 'Remove page ' + (i + 1));
          drop.onclick = () => { pages.splice(i, 1); render(); };
          cap.append(turn, drop);
          card.append(thumb, cap);
          list.append(card);
        });
        make.disabled = !pages.length;
        make.textContent = pages.length > 1 ? 'Make PDF (' + pages.length + ' pages)' : 'Make PDF';
      }
      function pick(camera) {
        const input = document.createElement('input');
        input.type = 'file';
        input.accept = 'image/*';
        if (camera) input.capture = 'environment';
        else input.multiple = true;
        input.onchange = async () => {
          let failed = 0;
          for (const file of Array.from(input.files || [])) {
            if (file.size > MAX_BYTES) { failed++; continue; }
            try {
              pages.push({ bitmap: await createImageBitmap(file, { imageOrientation: 'from-image' }), rotate: 0 });
            } catch (_) { failed++; }
          }
          if (failed) window.alert(failed + ' photo(s) could not be read. Use JPG or PNG.');
          render();
        };
        input.click();
      }
      const finish = async (ok) => {
        if (!ok) { dialog.close(); dialog.remove(); resolve([]); return; }
        make.disabled = true;
        make.textContent = 'PDF বানানো হচ্ছে…';
        const out = [];
        for (const page of pages) {
          const canvas = drawPage(page, SCAN_MAX, clean);
          const blob = await new Promise((r) => canvas.toBlob(r, 'image/jpeg', 0.86));
          if (blob) out.push({ bytes: new Uint8Array(await blob.arrayBuffer()), width: canvas.width, height: canvas.height });
          page.bitmap.close && page.bitmap.close();
        }
        dialog.close();
        dialog.remove();
        resolve(out);
      };
      find('[data-clean]').onchange = (e) => { clean = e.target.value; render(); };
      find('[data-camera]').onclick = () => pick(true);
      find('[data-gallery]').onclick = () => pick(false);
      find('[data-back]').onclick = () => finish(false);
      make.onclick = () => finish(true);
      dialog.addEventListener('cancel', (e) => { e.preventDefault(); finish(false); });
      document.body.appendChild(dialog);
      render();
      dialog.showModal();
    });
  };


  // ---- Fix page: straighten a photographed page, keep its full resolution --
  // The person drags four corners onto the paper's corners (found for them
  // when the paper stands out from the background). The page is then
  // un-tilted with a perspective warp from the original pixels, never from
  // a smaller copy, so the result is as sharp as the photo allows.
  const FIX_MAX_PIXELS = 16e6;   // what phone browsers can hold in one canvas
  const FIX_LOOKS = {
    none: '',
    color: 'contrast(1.18) brightness(1.05) saturate(1.1)',
    bw: 'grayscale(1) contrast(1.45) brightness(1.08)',
  };

  // Finds the paper in a small copy: the biggest bright region, if it is
  // clearly a sheet and not the whole photo. Corners as fractions, or null.
  function findPaper(small) {
    const w = small.width, h = small.height;
    const px = small.getContext('2d').getImageData(0, 0, w, h).data;
    const lum = new Uint8Array(w * h);
    const hist = new Array(256).fill(0);
    for (let i = 0; i < w * h; i++) {
      const v = (px[i * 4] * 299 + px[i * 4 + 1] * 587 + px[i * 4 + 2] * 114) / 1000 | 0;
      lum[i] = v; hist[v]++;
    }
    // Otsu threshold
    let sum = 0; for (let i = 0; i < 256; i++) sum += i * hist[i];
    let sumB = 0, wB = 0, best = 0, t = 128;
    for (let i = 0; i < 256; i++) {
      wB += hist[i]; if (!wB) continue;
      const wF = w * h - wB; if (!wF) break;
      sumB += i * hist[i];
      const mB = sumB / wB, mF = (sum - sumB) / wF;
      const between = wB * wF * (mB - mF) * (mB - mF);
      if (between > best) { best = between; t = i; }
    }
    const seen = new Uint8Array(w * h);
    let bestArea = 0, bestCorners = null;
    const stack = new Int32Array(w * h);
    for (let start = 0; start < w * h; start++) {
      if (seen[start] || lum[start] <= t) continue;
      let top = 0, area = 0;
      stack[top++] = start; seen[start] = 1;
      let tl = start, br = start, tr = start, bl = start;
      let tlv = Infinity, brv = -Infinity, trv = -Infinity, blv = Infinity;
      while (top) {
        const p = stack[--top]; area++;
        const x = p % w, y = (p / w) | 0;
        if (x + y < tlv) { tlv = x + y; tl = p; }
        if (x + y > brv) { brv = x + y; br = p; }
        if (x - y > trv) { trv = x - y; tr = p; }
        if (x - y < blv) { blv = x - y; bl = p; }
        const n = [x > 0 ? p - 1 : -1, x < w - 1 ? p + 1 : -1, y > 0 ? p - w : -1, y < h - 1 ? p + w : -1];
        for (const q of n) if (q >= 0 && !seen[q] && lum[q] > t) { seen[q] = 1; stack[top++] = q; }
      }
      if (area > bestArea) {
        bestArea = area;
        bestCorners = [tl, tr, br, bl].map((p) => ({ x: (p % w + 0.5) / w, y: (((p / w) | 0) + 0.5) / h }));
      }
    }
    if (!bestCorners) return null;
    const share = bestArea / (w * h);
    if (share < 0.18 || share > 0.97) return null;
    return bestCorners;
  }

  // Solves the 8 unknowns of the perspective map from 4 point pairs.
  function homography(from, to) {
    const A = [], b = [];
    for (let i = 0; i < 4; i++) {
      const { x, y } = from[i], { x: u, y: v } = to[i];
      A.push([x, y, 1, 0, 0, 0, -u * x, -u * y]); b.push(u);
      A.push([0, 0, 0, x, y, 1, -v * x, -v * y]); b.push(v);
    }
    for (let c = 0; c < 8; c++) {
      let piv = c;
      for (let r = c + 1; r < 8; r++) if (Math.abs(A[r][c]) > Math.abs(A[piv][c])) piv = r;
      [A[c], A[piv]] = [A[piv], A[c]]; [b[c], b[piv]] = [b[piv], b[c]];
      if (Math.abs(A[c][c]) < 1e-12) return null;
      for (let r = 0; r < 8; r++) {
        if (r === c) continue;
        const f = A[r][c] / A[c][c];
        if (!f) continue;
        for (let k = c; k < 8; k++) A[r][k] -= f * A[c][k];
        b[r] -= f * b[c];
      }
    }
    return b.map((v, i) => v / A[i][i]);
  }

  // Warps the quad (in source pixels, TL TR BR BL) to an upright W×H image.
  async function warp(srcData, sw, sh, quad, W, H, onProgress) {
    const m = homography([{ x: 0, y: 0 }, { x: W, y: 0 }, { x: W, y: H }, { x: 0, y: H }], quad);
    if (!m) throw new Error('corners are in a line');
    const src = srcData.data;
    const out = new ImageData(W, H);
    const d = out.data;
    for (let v = 0; v < H; v++) {
      if (v % 64 === 0) { if (onProgress) onProgress(v / H); await window.smartdocsYield(); }
      const vy = v + 0.5;
      for (let u = 0; u < W; u++) {
        const ux = u + 0.5;
        const den = m[6] * ux + m[7] * vy + 1;
        let x = (m[0] * ux + m[1] * vy + m[2]) / den - 0.5;
        let y = (m[3] * ux + m[4] * vy + m[5]) / den - 0.5;
        if (x < 0) x = 0; else if (x > sw - 1) x = sw - 1;
        if (y < 0) y = 0; else if (y > sh - 1) y = sh - 1;
        const x0 = x | 0, y0 = y | 0, x1 = x0 < sw - 1 ? x0 + 1 : x0, y1 = y0 < sh - 1 ? y0 + 1 : y0;
        const fx = x - x0, fy = y - y0;
        const i00 = (y0 * sw + x0) * 4, i10 = (y0 * sw + x1) * 4, i01 = (y1 * sw + x0) * 4, i11 = (y1 * sw + x1) * 4;
        const o = (v * W + u) * 4;
        for (let k = 0; k < 3; k++) {
          const top = src[i00 + k] + (src[i10 + k] - src[i00 + k]) * fx;
          const bot = src[i01 + k] + (src[i11 + k] - src[i01 + k]) * fx;
          d[o + k] = top + (bot - top) * fy;
        }
        d[o + 3] = 255;
      }
    }
    return out;
  }

  window.smartdocsFixPage = function (name, type, bytes) {
    return new Promise(async (resolve) => {
      let bitmap;
      try {
        bitmap = await createImageBitmap(new Blob([bytes], { type }), { imageOrientation: 'from-image' });
      } catch (_) { resolve(null); return; }
      // Very large photos are brought down to what one canvas can hold.
      const fit = Math.min(1, Math.sqrt(FIX_MAX_PIXELS / (bitmap.width * bitmap.height)));
      const sw = Math.max(1, Math.round(bitmap.width * fit)), sh = Math.max(1, Math.round(bitmap.height * fit));
      // Small copy for the screen and for finding the paper.
      const view = document.createElement('canvas');
      const vs = Math.min(1, 1100 / Math.max(sw, sh));
      view.width = Math.round(sw * vs); view.height = Math.round(sh * vs);
      view.getContext('2d').drawImage(bitmap, 0, 0, view.width, view.height);
      const tiny = document.createElement('canvas');
      const ts = Math.min(1, 360 / Math.max(sw, sh));
      tiny.width = Math.max(1, Math.round(sw * ts)); tiny.height = Math.max(1, Math.round(sh * ts));
      tiny.getContext('2d').drawImage(bitmap, 0, 0, tiny.width, tiny.height);
      const full = [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 1, y: 1 }, { x: 0, y: 1 }];
      const found = findPaper(tiny);
      let corners = (found || full).map((c) => ({ ...c }));
      let turn = 0, look = 'color', format = 'pdf';

      const dialog = document.createElement('dialog');
      dialog.className = 'sd-import sd-fix';
      themeClass(dialog);
      dialog.setAttribute('aria-labelledby', 'fix-title');
      dialog.innerHTML = `
        <h2 id="fix-title">Fix page</h2>
        <p>নীল কোণাগুলো টেনে কাগজের চার কোণায় বসান। নিচে দেখুন A4-এ কেমন হবে।</p>
        <div class="sd-fix-stage">
          <div class="sd-fix-edit"><canvas data-edit aria-label="Drag the four corners"></canvas></div>
          <figure class="sd-fix-result"><canvas data-result aria-label="Result on A4"></canvas><figcaption data-size></figcaption></figure>
        </div>
        <div class="sd-fix-row">
          <button data-auto>Auto</button><button data-reset>Full photo</button>
          <button data-left aria-label="Turn left">↺</button><button data-right aria-label="Turn right">↻</button>
          <label class="sd-check">Look <select data-look>
            <option value="color" selected>Clean</option><option value="bw">B&amp;W</option><option value="none">Original</option>
          </select></label>
          <label class="sd-check">Save as <select data-format>
            <option value="pdf" selected>A4 PDF</option><option value="jpg">JPG</option>
          </select></label>
        </div>
        <p class="sd-summary" data-status role="status"></p>
        <div class="sd-tools"><button data-back>Cancel</button><button data-import>Save</button></div>`;
      const find = (q) => dialog.querySelector(q);
      const edit = find('[data-edit]'), result = find('[data-result]'), status = find('[data-status]');
      if (!found) status.textContent = 'কাগজের কোণা নিজে খুঁজে পাওয়া যায়নি, হাতে বসিয়ে দিন।';
      const ectx = edit.getContext('2d');
      let drag = -1, scale = 1;

      const quadPx = () => corners.map((c) => ({ x: c.x * sw, y: c.y * sh }));
      const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
      function outSize() {
        const q = quadPx();
        let W = Math.max(dist(q[0], q[1]), dist(q[3], q[2]));
        let H = Math.max(dist(q[0], q[3]), dist(q[1], q[2]));
        const k = Math.min(1, Math.sqrt(FIX_MAX_PIXELS / Math.max(1, W * H)));
        return { W: Math.max(16, Math.round(W * k)), H: Math.max(16, Math.round(H * k)) };
      }
      // The quad with its corners turned, so the warp also turns the page.
      const turnedQuad = (q) => { const r = (4 - turn / 90) % 4; return q.slice(r).concat(q.slice(0, r)); };

      function drawEdit() {
        const box = find('.sd-fix-edit');
        const maxW = Math.max(200, box.clientWidth), maxH = Math.max(220, Math.min(window.innerHeight * 0.55, 620));
        scale = Math.min(maxW / view.width, maxH / view.height);
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        edit.style.width = Math.round(view.width * scale) + 'px';
        edit.style.height = Math.round(view.height * scale) + 'px';
        edit.width = Math.round(view.width * scale * dpr);
        edit.height = Math.round(view.height * scale * dpr);
        const k = edit.width / view.width;
        ectx.setTransform(1, 0, 0, 1, 0, 0);
        ectx.drawImage(view, 0, 0, edit.width, edit.height);
        const pts = corners.map((c) => ({ x: c.x * edit.width, y: c.y * edit.height }));
        ectx.save();
        ectx.fillStyle = '#05070F80';
        ectx.beginPath();
        ectx.rect(0, 0, edit.width, edit.height);
        ectx.moveTo(pts[0].x, pts[0].y); for (const p of [pts[3], pts[2], pts[1]]) ectx.lineTo(p.x, p.y); ectx.closePath();
        ectx.fill('evenodd');
        ectx.strokeStyle = '#2FC4F0'; ectx.lineWidth = 2 * dpr;
        ectx.beginPath(); ectx.moveTo(pts[0].x, pts[0].y); for (const p of pts.slice(1)) ectx.lineTo(p.x, p.y); ectx.closePath(); ectx.stroke();
        pts.forEach((p, i) => {
          ectx.beginPath(); ectx.arc(p.x, p.y, (drag === i ? 15 : 12) * dpr, 0, Math.PI * 2);
          ectx.fillStyle = drag === i ? '#2FC4F0' : '#3D6BFFCC'; ectx.fill();
          ectx.lineWidth = 3 * dpr; ectx.strokeStyle = '#fff'; ectx.stroke();
        });
        // Loupe: while a corner moves, a magnified view of it in the far corner.
        if (drag >= 0) {
          const p = pts[drag], r = 54 * dpr, z = 3;
          const lx = p.x < edit.width / 2 ? edit.width - r - 8 * dpr : r + 8 * dpr, ly = r + 8 * dpr;
          ectx.save();
          ectx.beginPath(); ectx.arc(lx, ly, r, 0, Math.PI * 2); ectx.clip();
          const sx = corners[drag].x * view.width, sy = corners[drag].y * view.height, half = r / (z * k);
          ectx.drawImage(view, sx - half, sy - half, half * 2, half * 2, lx - r, ly - r, r * 2, r * 2);
          ectx.strokeStyle = '#2FC4F0'; ectx.lineWidth = 1.5 * dpr;
          ectx.beginPath(); ectx.moveTo(lx - 10 * dpr, ly); ectx.lineTo(lx + 10 * dpr, ly); ectx.moveTo(lx, ly - 10 * dpr); ectx.lineTo(lx, ly + 10 * dpr); ectx.stroke();
          ectx.restore();
          ectx.beginPath(); ectx.arc(lx, ly, r, 0, Math.PI * 2); ectx.lineWidth = 3 * dpr; ectx.strokeStyle = '#fff'; ectx.stroke();
        }
        ectx.restore();
      }

      let resultTimer = 0;
      function drawResultSoon() { clearTimeout(resultTimer); resultTimer = setTimeout(drawResult, drag >= 0 ? 120 : 30); }
      async function drawResult() {
        // A small warp from the screen copy, placed on an A4 sheet.
        const { W, H } = outSize();
        const k = Math.min(1, 260 / Math.max(W, H));
        const w = Math.max(8, Math.round(W * k)), h = Math.max(8, Math.round(H * k));
        const q = turnedQuad(corners.map((c) => ({ x: c.x * view.width, y: c.y * view.height })));
        const vd = view.getContext('2d').getImageData(0, 0, view.width, view.height);
        const ow = turn % 180 ? h : w, oh = turn % 180 ? w : h;
        let img;
        try { img = await warp(vd, view.width, view.height, q, ow, oh); } catch (_) { return; }
        const tmp = document.createElement('canvas'); tmp.width = ow; tmp.height = oh;
        tmp.getContext('2d').putImageData(img, 0, 0);
        const landscape = ow > oh;
        const pw = landscape ? 297 : 210, ph = landscape ? 210 : 297;
        const R = 230 / Math.max(pw, ph);
        result.width = Math.round(pw * R); result.height = Math.round(ph * R);
        const rc = result.getContext('2d');
        rc.fillStyle = '#fff'; rc.fillRect(0, 0, result.width, result.height);
        const m = format === 'pdf' ? 5 * R : 0;
        const fitK = format === 'pdf' ? Math.min((result.width - 2 * m) / ow, (result.height - 2 * m) / oh) : Math.min(result.width / ow, result.height / oh);
        const dw = ow * fitK, dh = oh * fitK;
        rc.filter = FIX_LOOKS[look] || 'none';
        rc.drawImage(tmp, (result.width - dw) / 2, (result.height - dh) / 2, dw, dh);
        rc.filter = 'none';
        const full = outSize();
        const fw = turn % 180 ? full.H : full.W, fh = turn % 180 ? full.W : full.H;
        find('[data-size]').textContent = (format === 'pdf' ? 'A4 ' + (landscape ? 'landscape' : 'portrait') + ' · ' : '') + fw + ' × ' + fh + ' px';
      }

      function pointAt(e) {
        const r = edit.getBoundingClientRect();
        return { x: (e.clientX - r.left) / r.width, y: (e.clientY - r.top) / r.height, rw: r.width, rh: r.height };
      }
      edit.addEventListener('pointerdown', (e) => {
        const p = pointAt(e);
        let best = -1, bestD = 34;
        corners.forEach((c, i) => { const d = Math.hypot((c.x - p.x) * p.rw, (c.y - p.y) * p.rh); if (d < bestD) { bestD = d; best = i; } });
        if (best < 0) return;
        drag = best; edit.setPointerCapture(e.pointerId); e.preventDefault(); drawEdit();
      });
      edit.addEventListener('pointermove', (e) => {
        if (drag < 0) return;
        const p = pointAt(e);
        corners[drag] = { x: Math.min(1, Math.max(0, p.x)), y: Math.min(1, Math.max(0, p.y)) };
        drawEdit(); drawResultSoon(); e.preventDefault();
      });
      const endDrag = () => { if (drag >= 0) { drag = -1; drawEdit(); drawResultSoon(); } };
      edit.addEventListener('pointerup', endDrag);
      edit.addEventListener('pointercancel', endDrag);
      edit.style.touchAction = 'none';

      find('[data-auto]').onclick = () => {
        if (!found) { status.textContent = 'কাগজের কোণা নিজে খুঁজে পাওয়া যায়নি, হাতে বসিয়ে দিন।'; return; }
        corners = found.map((c) => ({ ...c })); status.textContent = ''; drawEdit(); drawResultSoon();
      };
      find('[data-reset]').onclick = () => { corners = full.map((c) => ({ ...c })); drawEdit(); drawResultSoon(); };
      find('[data-left]').onclick = () => { turn = (turn + 270) % 360; drawResultSoon(); };
      find('[data-right]').onclick = () => { turn = (turn + 90) % 360; drawResultSoon(); };
      find('[data-look]').onchange = (e) => { look = e.target.value; drawResultSoon(); };
      find('[data-format]').onchange = (e) => { format = e.target.value; drawResultSoon(); };

      const done = (value) => {
        window.removeEventListener('resize', onResize);
        dialog.close(); dialog.remove();
        try { bitmap.close && bitmap.close(); } catch (_) {}
        resolve(value);
      };
      const onResize = () => { drawEdit(); };
      window.addEventListener('resize', onResize);
      find('[data-back]').onclick = () => done(null);
      dialog.addEventListener('cancel', (e) => { e.preventDefault(); done(null); });
      const save = find('[data-import]');
      save.onclick = async () => {
        save.disabled = true;
        for (const b of dialog.querySelectorAll('button,select')) b.disabled = true;
        try {
          status.textContent = 'Page সোজা করা হচ্ছে…';
          const src = document.createElement('canvas');
          src.width = sw; src.height = sh;
          const sctx = src.getContext('2d');
          sctx.drawImage(bitmap, 0, 0, sw, sh);
          const srcData = sctx.getImageData(0, 0, sw, sh);
          src.width = src.height = 0;
          const { W, H } = outSize();
          const ow = turn % 180 ? H : W, oh = turn % 180 ? W : H;
          const img = await warp(srcData, sw, sh, turnedQuad(quadPx()), ow, oh,
            (f) => { status.textContent = 'Page সোজা করা হচ্ছে… ' + Math.round(f * 100) + '%'; });
          const out = document.createElement('canvas');
          out.width = ow; out.height = oh;
          out.getContext('2d').putImageData(img, 0, 0);
          let final = out;
          if (FIX_LOOKS[look]) {
            final = document.createElement('canvas');
            final.width = ow; final.height = oh;
            const fctx = final.getContext('2d');
            fctx.filter = FIX_LOOKS[look];
            fctx.drawImage(out, 0, 0);
            out.width = out.height = 0;
          }
          status.textContent = 'Saving…';
          const blob = await canvasBlob(final, 'image/jpeg', 0.92);
          final.width = final.height = 0;
          if (!blob) throw new Error('no image');
          done({ bytes: new Uint8Array(await blob.arrayBuffer()), width: ow, height: oh, format });
        } catch (err) {
          console.warn('SmartDocs: fix page failed', err);
          status.textContent = 'Page ঠিক করা গেল না: ' + String((err && err.message) || err).slice(0, 120);
          for (const b of dialog.querySelectorAll('button,select')) b.disabled = false;
        }
      };
      document.body.appendChild(dialog);
      dialog.showModal();
      drawEdit();
      drawResult();
      window.smartdocsFixPageState = () => ({ corners: corners.map((c) => ({ ...c })), found: !!found, sw, sh, turn });
      window.smartdocsFixPageSetCorners = (c) => { corners = c.map((p) => ({ ...p })); drawEdit(); drawResultSoon(); };
    });
  };

  // ---- Text: PDF text layer, OCR for images --------------------------------
  let pdfjs = null;
  async function loadPdfJs() {
    if (!pdfjs) {
      pdfjs = await import(base('vendor/pdfjs/pdf.min.js'));
      pdfjs.GlobalWorkerOptions.workerSrc = base('vendor/pdfjs/pdf.worker.min.js');
    }
    return pdfjs;
  }

  // Text lines of a PDF page: its own text when it has some, OCR otherwise.
  async function pdfLines(lib, page, canvas) {
    const vp = page.getViewport({ scale: 1 });
    const lines = [];
    try {
      const content = await page.getTextContent();
      for (const item of content.items || []) {
        const text = String(item.str || '').trim();
        if (!text) continue;
        const t = lib.Util.transform(vp.transform, item.transform);
        const h = Math.hypot(t[2], t[3]);
        lines.push({ text, x: t[4] / vp.width, y: (t[5] - h) / vp.height, w: (item.width || h * text.length * 0.5) / vp.width, h: h / vp.height });
      }
    } catch (_) { /* fall back to OCR */ }
    if (lines.length) return lines;
    return ocrLines(canvas, canvas.width, canvas.height);
  }

  // ---- In-app preview: PDF pages, photos and Word text, no download -------
  window.smartdocsPreview = function (name, type, bytes, text, textMode) {
    return new Promise((resolve) => {
      const dialog = document.createElement('dialog');
      dialog.className = 'sd-import sd-viewer';
      const mode = localStorage.getItem('smartdocs.theme') || 'dark';
      if (mode === 'light' || (mode === 'system' && matchMedia('(prefers-color-scheme: light)').matches)) dialog.classList.add('light');
      dialog.setAttribute('aria-label', 'Preview ' + name);
      dialog.innerHTML = `
        <div class="sd-viewer-bar">
          <strong class="sd-viewer-title"></strong>
          <span class="sd-viewer-info" role="status"></span>
          <span class="sd-viewer-tools">
            <button type="button" data-zoom-out aria-label="Zoom out">−</button>
            <button type="button" data-fit aria-label="Fit width">Fit</button>
            <button type="button" data-zoom-in aria-label="Zoom in">+</button>
            <button type="button" data-text aria-pressed="false" title="Select and copy the text">Text</button>
            <button type="button" data-copy hidden>Copy</button>
            <button type="button" data-save aria-label="Download">Download</button>
            <button type="button" data-close aria-label="Close preview">✕</button>
          </span>
        </div>
        <div class="sd-viewer-body" tabindex="0"></div>`;
      dialog.querySelector('.sd-viewer-title').textContent = name;
      const body = dialog.querySelector('.sd-viewer-body');
      const info = dialog.querySelector('.sd-viewer-info');
      let zoom = 1, task = null, url = null, rerender = () => {};
      let textOn = false, turnText = async () => {};
      const pageText = new Map();
      const textBtn = dialog.querySelector('[data-text]');
      const copyBtn = dialog.querySelector('[data-copy]');
      const allText = () => [...pageText.keys()].sort((a, b) => a - b)
        .map((k) => pageText.get(k).map((l) => l.text).join('\n')).join('\n\n');
      textBtn.onclick = async () => {
        textOn = !textOn;
        textBtn.setAttribute('aria-pressed', String(textOn));
        copyBtn.hidden = !textOn;
        dialog.classList.toggle('sd-text-on', textOn);
        try { await turnText(textOn); } catch (err) { console.warn('SmartDocs: text layer failed', err); }
      };
      copyBtn.onclick = async () => {
        const sel = String(window.getSelection ? window.getSelection() : '').trim();
        const value = sel || allText();
        try {
          await navigator.clipboard.writeText(value);
          copyBtn.textContent = 'Copied';
        } catch (_) { copyBtn.textContent = 'Not copied'; }
        setTimeout(() => { copyBtn.textContent = 'Copy'; }, 1600);
      };
      const isPdf = type === 'application/pdf' || /\.pdf$/i.test(name);
      const isImg = /^image\//.test(type) && !/hei[cf]/i.test(type);
      const close = () => dialog.close();
      dialog.addEventListener('close', () => {
        try { if (task && task.destroy) task.destroy(); } catch (_) { /* gone */ }
        if (url) URL.revokeObjectURL(url);
        dialog.remove();
        resolve(true);
      });
      dialog.addEventListener('click', (e) => { if (e.target === dialog) close(); });
      dialog.querySelector('[data-close]').onclick = close;
      dialog.querySelector('[data-save]').onclick = () => window.smartdocsDownload(name, bytes, type);
      const setZoom = (z) => { zoom = Math.min(4, Math.max(0.4, z)); rerender(); };
      dialog.querySelector('[data-zoom-in]').onclick = () => setZoom(zoom * 1.25);
      dialog.querySelector('[data-zoom-out]').onclick = () => setZoom(zoom / 1.25);
      dialog.querySelector('[data-fit]').onclick = () => setZoom(1);
      document.body.append(dialog);
      dialog.showModal();

      if (isImg) {
        url = URL.createObjectURL(new Blob([bytes], { type }));
        const wrap = document.createElement('div');
        wrap.className = 'sd-text-wrap';
        const img = document.createElement('img');
        img.alt = name;
        img.src = url;
        img.className = 'sd-viewer-img';
        wrap.append(img);
        body.append(wrap);
        rerender = () => { wrap.style.width = (zoom * 100) + '%'; fitTextLayer(wrap); };
        rerender();
        info.textContent = 'Photo';
        turnText = async (on) => {
          const old = wrap.querySelector('.sd-text-layer');
          if (!on) { if (old) old.remove(); info.textContent = 'Photo'; return; }
          if (old) return;
          info.textContent = 'লেখা পড়ছি…';
          if (!img.complete || !img.naturalWidth) await img.decode().catch(() => {});
          if (!pageText.has(1)) pageText.set(1, await ocrLines(new Blob([bytes], { type }), img.naturalWidth, img.naturalHeight));
          if (!textOn || wrap.querySelector('.sd-text-layer')) return;
          textLayer(wrap, pageText.get(1));
          info.textContent = pageText.get(1).length ? 'Text: select & copy' : 'কোনো লেখা পাওয়া যায়নি';
        };
      } else if (isPdf) {
        info.textContent = 'Opening…';
        (async () => {
          try {
            const lib = await loadPdfJs();
            task = lib.getDocument({ data: bytes.slice(), isEvalSupported: false, enableXfa: false });
            const doc = await task.promise;
            info.textContent = doc.numPages + (doc.numPages === 1 ? ' page' : ' pages');
            const holders = [];
            for (let i = 1; i <= doc.numPages; i++) {
              const holder = document.createElement('div');
              holder.className = 'sd-viewer-page';
              holder.dataset.page = String(i);
              holder.setAttribute('aria-label', 'Page ' + i);
              body.append(holder);
              holders.push(holder);
            }
            const first = await doc.getPage(1);
            const base = first.getViewport({ scale: 1 });
            const drawn = new Map();
            async function draw(holder) {
              const n = Number(holder.dataset.page);
              const width = Math.max(200, Math.min(body.clientWidth - 34, 860) * zoom);
              const key = n + '@' + Math.round(width);
              if (drawn.get(holder) === key) return;
              drawn.set(holder, key);
              const page = await doc.getPage(n);
              const vp1 = page.getViewport({ scale: 1 });
              const scale = width / vp1.width;
              const dpr = Math.min(window.devicePixelRatio || 1, 2);
              const vp = page.getViewport({ scale: scale * dpr });
              const canvas = document.createElement('canvas');
              canvas.width = Math.ceil(vp.width);
              canvas.height = Math.ceil(vp.height);
              canvas.style.width = Math.round(vp.width / dpr) + 'px';
              await page.render({ canvasContext: canvas.getContext('2d'), viewport: vp }).promise;
              if (drawn.get(holder) !== key) return;
              holder.replaceChildren(canvas);
              holder.style.minHeight = '';
              if (textOn) {
                if (!pageText.has(n)) pageText.set(n, await pdfLines(lib, page, canvas));
                if (textOn && drawn.get(holder) === key && !holder.querySelector('.sd-text-layer')) textLayer(holder, pageText.get(n));
              }
              page.cleanup();
            }
            const size = () => {
              const width = Math.max(200, Math.min(body.clientWidth - 34, 860) * zoom);
              for (const h of holders) {
                if (!h.firstChild) h.style.minHeight = Math.round(width * base.height / base.width) + 'px';
                h.style.width = Math.round(width) + 'px';
              }
            };
            const seen = new IntersectionObserver((entries) => {
              for (const e of entries) if (e.isIntersecting) draw(e.target).catch(() => {});
            }, { root: body, rootMargin: '600px 0px' });
            size();
            for (const h of holders) seen.observe(h);
            rerender = () => {
              size();
              for (const h of holders) {
                const r = h.getBoundingClientRect(), b = body.getBoundingClientRect();
                if (r.bottom > b.top - 600 && r.top < b.bottom + 600) draw(h).catch(() => {});
              }
            };
            turnText = async (on) => {
              if (!on) {
                for (const h of holders) { const l = h.querySelector('.sd-text-layer'); if (l) l.remove(); }
                info.textContent = doc.numPages + (doc.numPages === 1 ? ' page' : ' pages');
                return;
              }
              info.textContent = 'লেখা পড়ছি…';
              drawn.clear();
              rerender();
              setTimeout(() => { if (textOn) info.textContent = 'Text: select & copy'; }, 400);
            };
            if (textMode) textBtn.click();
          } catch (err) {
            info.textContent = '';
            const p = document.createElement('p');
            p.textContent = 'এই PDF টা দেখানো গেল না। Download করে খুলে দেখুন।';
            body.append(p);
          }
        })();
      } else {
        const pre = document.createElement('div');
        pre.className = 'sd-viewer-text';
        pre.textContent = text || 'এই ধরনের file-এর ভেতরের লেখা দেখানো যাচ্ছে না। Download করে খুলে দেখুন।';
        body.append(pre);
        info.textContent = /\.docx$/i.test(name) ? 'Word · text only' : '';
        textBtn.hidden = true;
        rerender = () => { pre.style.fontSize = (14 * zoom) + 'px'; };
      }
      body.focus();
      if (textMode && isImg) textBtn.click();
    });
  };

  // The real pages of a PDF as JPEGs, for the review screen and thumbnails.
  window.smartdocsPdfPages = async function (bytes, maxPages, width) {
    let task = null;
    const out = [];
    try {
      const lib = await loadPdfJs();
      task = lib.getDocument({ data: bytes.slice(), isEvalSupported: false, enableXfa: false });
      const doc = await task.promise;
      const n = Math.min(doc.numPages, Math.max(1, maxPages | 0));
      for (let i = 1; i <= n; i++) {
        const page = await doc.getPage(i);
        const vp1 = page.getViewport({ scale: 1 });
        const vp = page.getViewport({ scale: Math.min(3, (width || 900) / vp1.width) });
        const canvas = document.createElement('canvas');
        canvas.width = Math.ceil(vp.width);
        canvas.height = Math.ceil(vp.height);
        const ctx = canvas.getContext('2d');
        ctx.fillStyle = '#fff';
        ctx.fillRect(0, 0, canvas.width, canvas.height);
        try {
          await page.render({ canvasContext: ctx, viewport: vp }).promise;
          const blob = await canvasBlob(canvas, 'image/jpeg', 0.86);
          if (blob) out.push(new Uint8Array(await blob.arrayBuffer()));
        } finally {
          canvas.width = canvas.height = 0;
          page.cleanup();
        }
      }
    } catch (err) {
      console.warn('SmartDocs: PDF pages could not be drawn', err);
    } finally {
      try { if (task && task.destroy) await task.destroy(); } catch (_) { /* gone */ }
    }
    return out;
  };

  window.smartdocsPdfText = async function (bytes) {
    let task = null;
    try {
      const lib = await loadPdfJs();
      task = lib.getDocument({ data: bytes.slice(), isEvalSupported: false, enableXfa: false });
      const doc = await task.promise;
      const pages = Math.min(doc.numPages, 5);
      let text = '';
      for (let i = 1; i <= pages; i++) {
        const page = await doc.getPage(i);
        const content = await page.getTextContent();
        let pageText = content.items.map((it) => it.str || '').join(' ');
        // Only rasterize & OCR scanned pages when the PDF text layer is effectively empty.
        if (!pageText.trim() && i <= 2 && text.trim().length < 25) {
          const size = page.getViewport({ scale: 1 });
          const viewport = page.getViewport({ scale: Math.min(2, 1600 / Math.max(size.width, size.height)) });
          const canvas = document.createElement('canvas');
          canvas.width = Math.ceil(viewport.width);
          canvas.height = Math.ceil(viewport.height);
          try {
            await page.render({ canvasContext: canvas.getContext('2d'), viewport }).promise;
            const blob = await canvasBlob(canvas, 'image/jpeg', 0.88);
            if (blob) pageText = await window.smartdocsOcr(new Uint8Array(await blob.arrayBuffer()), 'image/jpeg');
          } finally { canvas.width = canvas.height = 0; }
        }
        text += pageText + '\n';
        page.cleanup();
      }
      window.smartdocsLastTextError = '';
      return text;
    } catch (err) {
      console.warn('SmartDocs: PDF text extraction failed', err);
      window.smartdocsLastTextError = 'PDF: ' + String((err && err.message) || err).slice(0, 200);
      return '';
    } finally {
      // Free the worker's copy of the document; ignore clean-up errors.
      try { if (task && task.destroy) await task.destroy(); } catch (_) { /* already gone */ }
    }
  };

  let ocrWorker = null;
  const OCR_MAX_SIDE = 1600;
  const OCR_MIN_DIM = 120;
  function loadScript(src) {
    return new Promise((resolve, reject) => {
      const s = document.createElement('script');
      s.src = src;
      s.onload = resolve;
      s.onerror = () => reject(new Error('could not load ' + src));
      document.head.appendChild(s);
    });
  }

  // Downscale large photos (e.g. 12MP) to 1600px grayscale/high-contrast before
  // Tesseract WASM (~3-5x faster & sharper) and skip tiny web icons/thumbnails.
  async function prepareImageForOcr(blob) {
    if (typeof createImageBitmap !== 'function') return blob;
    let bitmap = null;
    try {
      bitmap = await createImageBitmap(blob, { imageOrientation: 'from-image' });
      const w = bitmap.width || 0;
      const h = bitmap.height || 0;
      if (w < OCR_MIN_DIM && h < OCR_MIN_DIM) return null;
      const maxDim = Math.max(w, h);
      const scale = maxDim > OCR_MAX_SIDE ? (OCR_MAX_SIDE / maxDim) : 1;
      const tw = Math.max(1, Math.round(w * scale));
      const th = Math.max(1, Math.round(h * scale));
      const canvas = document.createElement('canvas');
      canvas.width = tw;
      canvas.height = th;
      try {
        const ctx = canvas.getContext('2d');
        ctx.fillStyle = '#fff';
        ctx.fillRect(0, 0, tw, th);
        ctx.filter = 'grayscale(1) contrast(1.22)';
        ctx.drawImage(bitmap, 0, 0, tw, th);
        const out = await canvasBlob(canvas, 'image/jpeg', 0.88);
        return out || blob;
      } finally {
        canvas.width = canvas.height = 0;
      }
    } catch (_) {
      return blob;
    } finally {
      try { if (bitmap && bitmap.close) bitmap.close(); } catch (_) {}
    }
  }

  async function getOcrWorker() {
    if (!ocrWorker) {
      if (!window.Tesseract) await loadScript(base('vendor/tesseract/tesseract.min.js'));
      ocrWorker = await window.Tesseract.createWorker(['ben', 'eng'], 1, {
        workerPath: base('vendor/tesseract/worker.min.js'),
        corePath: base('vendor/tesseract/core'),
        langPath: base('vendor/tesseract/lang'),
        gzip: true,
      });
    }
    return ocrWorker;
  }

  // Lines of text with their place on the page, as fractions of the page's
  // width and height, for a selectable text layer over a picture or a page.
  async function ocrLines(source, width, height) {
    let img = source;
    const scale = Math.min(1, 2000 / Math.max(width, height));
    if (scale < 1 || !(source instanceof Blob)) {
      const c = document.createElement('canvas');
      c.width = Math.max(1, Math.round(width * scale));
      c.height = Math.max(1, Math.round(height * scale));
      const ctx = c.getContext('2d');
      ctx.fillStyle = '#fff';
      ctx.fillRect(0, 0, c.width, c.height);
      ctx.drawImage(source instanceof Blob ? await createImageBitmap(source, { imageOrientation: 'from-image' }) : source, 0, 0, c.width, c.height);
      img = (await canvasBlob(c, 'image/png')) || c;
      c.width = c.height = 0;
      width = Math.round(width * scale); height = Math.round(height * scale);
    }
    const result = await (await getOcrWorker()).recognize(img, {}, { text: true, blocks: true });
    const lines = [];
    for (const block of (result.data && result.data.blocks) || []) {
      for (const para of block.paragraphs || []) {
        for (const line of para.lines || []) {
          const text = String(line.text || '').replace(/\s+/g, ' ').trim();
          const b = line.bbox;
          if (!text || !b) continue;
          lines.push({ text, x: b.x0 / width, y: b.y0 / height, w: (b.x1 - b.x0) / width, h: (b.y1 - b.y0) / height });
        }
      }
    }
    return lines;
  }

  // Transparent text placed over a page: it looks like the picture, but a
  // finger or mouse can select and copy it.
  function textLayer(holder, lines) {
    const layer = document.createElement('div');
    layer.className = 'sd-text-layer';
    for (const l of lines) {
      const span = document.createElement('span');
      span.textContent = l.text;
      span.style.left = (l.x * 100) + '%';
      span.style.top = (l.y * 100) + '%';
      span.dataset.w = String(l.w);
      span.dataset.h = String(l.h);
      layer.append(span, document.createElement('br'));
    }
    holder.append(layer);
    fitTextLayer(holder);
    return layer;
  }
  function fitTextLayer(holder) {
    const layer = holder.querySelector('.sd-text-layer');
    if (!layer) return;
    const W = holder.clientWidth, H = holder.clientHeight;
    if (!W || !H) return;
    for (const span of layer.querySelectorAll('span')) {
      const w = Number(span.dataset.w) * W, h = Number(span.dataset.h) * H;
      span.style.fontSize = Math.max(4, h * 0.86) + 'px';
      span.style.transform = 'none';
      const natural = span.getBoundingClientRect().width;
      if (natural > 0) span.style.transform = 'scaleX(' + (w / natural).toFixed(4) + ')';
    }
  }

  window.smartdocsOcr = async function (bytes, type) {
    try {
      const rawBlob = new Blob([bytes], { type: type || 'image/jpeg' });
      const prepared = await prepareImageForOcr(rawBlob);
      if (prepared === null) {
        window.smartdocsLastTextError = '';
        return '';
      }
      const result = await (await getOcrWorker()).recognize(prepared);
      window.smartdocsLastTextError = '';
      return (result && result.data && result.data.text) || '';
    } catch (err) {
      console.warn('SmartDocs: OCR failed', err);
      window.smartdocsLastTextError = 'OCR: ' + String((err && err.message) || err).slice(0, 200);
      return '';
    }
  };

  // ---- Originals in IndexedDB ---------------------------------------------
  let dbPromise = null;
  function db() {
    if (!dbPromise) {
      dbPromise = new Promise((resolve, reject) => {
        const req = indexedDB.open('smartdocs', 1);
        req.onupgradeneeded = () => req.result.createObjectStore('originals');
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => reject(req.error);
      });
    }
    return dbPromise;
  }
  function tx(mode, fn) {
    return db().then((d) => new Promise((resolve, reject) => {
      const t = d.transaction('originals', mode);
      const r = fn(t.objectStore('originals'));
      t.oncomplete = () => resolve(r && r.result);
      t.onerror = () => reject(t.error);
    }));
  }
  window.smartdocsIdbPut = (id, bytes) => tx('readwrite', (s) => s.put(bytes, id)).then(() => true);
  window.smartdocsIdbGet = (id) => tx('readonly', (s) => s.get(id)).then((v) => v || null);
  window.smartdocsIdbDelete = (id) => tx('readwrite', (s) => s.delete(id)).then(() => true);

  // ---- Save a file to the user's computer ---------------------------------
  window.smartdocsDownload = function (name, bytes, type) {
    const url = URL.createObjectURL(new Blob([bytes], { type: type || 'application/octet-stream' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = name;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
  };

  // ---- Google Drive ---------------------------------------------------------
  const DRIVE = 'https://www.googleapis.com/drive/v3/files';
  const UPLOAD = 'https://www.googleapis.com/upload/drive/v3/files';

  window.smartdocsDriveToken = async function (clientId) {
    folderCache.clear();
    if (!(window.google && google.accounts && google.accounts.oauth2)) {
      await loadScript('https://accounts.google.com/gsi/client');
    }
    return new Promise((resolve, reject) => {
      const client = google.accounts.oauth2.initTokenClient({
        client_id: clientId,
        scope: 'https://www.googleapis.com/auth/drive.file',
        callback: (r) => (r && r.access_token ? resolve(r.access_token) : reject(new Error((r && r.error) || 'no token'))),
        error_callback: (e) => reject(new Error((e && e.type) || 'popup closed')),
      });
      client.requestAccessToken({ prompt: '' });
    });
  };

  // One-time code for a lasting Drive link (exchanged by the drive-token
  // Edge Function, which keeps Google's refresh token in Supabase Vault).
  window.smartdocsDriveCode = async function (clientId) {
    folderCache.clear();
    if (!(window.google && google.accounts && google.accounts.oauth2)) {
      await loadScript('https://accounts.google.com/gsi/client');
    }
    return new Promise((resolve, reject) => {
      const client = google.accounts.oauth2.initCodeClient({
        client_id: clientId,
        scope: 'https://www.googleapis.com/auth/drive.file openid email',
        ux_mode: 'popup',
        callback: (r) => (r && r.code ? resolve(r.code) : reject(new Error((r && r.error) || 'no code'))),
        error_callback: (e) => reject(new Error((e && e.type) || 'popup closed')),
      });
      client.requestCode();
    });
  };

  async function api(token, url, options) {
    const res = await fetch(url, Object.assign({}, options, {
      headers: Object.assign({ Authorization: 'Bearer ' + token }, (options && options.headers) || {}),
    }));
    if (!res.ok) throw new Error('Drive ' + res.status + ': ' + (await res.text()).slice(0, 300));
    return res.json();
  }

  const folderCache = new Map();
  async function ensureFolder(token, name, parent) {
    const key = JSON.stringify([parent, name]);
    if (folderCache.has(key)) return folderCache.get(key);
    const safe = name.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
    const q = "mimeType='application/vnd.google-apps.folder' and trashed=false and name='" + safe + "' and '" + parent + "' in parents";
    const found = await api(token, DRIVE + '?fields=files(id)&spaces=drive&q=' + encodeURIComponent(q));
    let id = found.files && found.files[0] && found.files[0].id;
    if (!id) {
      const made = await api(token, DRIVE + '?fields=id', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ name, mimeType: 'application/vnd.google-apps.folder', parents: [parent] }),
      });
      id = made.id;
    }
    folderCache.set(key, id);
    return id;
  }

  async function findFolder(token, name, parent) {
    const key = JSON.stringify([parent, name]);
    if (folderCache.has(key)) return folderCache.get(key);
    const safe = name.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
    const q = "mimeType='application/vnd.google-apps.folder' and trashed=false and name='" + safe + "' and '" + parent + "' in parents";
    const found = await api(token, DRIVE + '?fields=files(id)&spaces=drive&q=' + encodeURIComponent(q));
    const id = found.files && found.files[0] && found.files[0].id;
    if (id) folderCache.set(key, id);
    return id || null;
  }

  window.smartdocsDriveUpload = async function (token, foldersJson, name, type, bytes) {
    try {
      return await driveUploadOnce(token, foldersJson, name, type, bytes);
    } catch (e) {
      // A folder may have been deleted in Drive since it was cached: look again once.
      if (!/Drive 404/.test(String(e && e.message))) throw e;
      folderCache.clear();
      return driveUploadOnce(token, foldersJson, name, type, bytes);
    }
  };

  async function driveUploadOnce(token, foldersJson, name, type, bytes) {
    let parent = 'root';
    for (const f of JSON.parse(foldersJson)) parent = await ensureFolder(token, f, parent);
    const boundary = 'smartdocs' + Math.random().toString(36).slice(2);
    const meta = JSON.stringify({ name, parents: [parent] });
    const body = new Blob([
      '--' + boundary + '\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n' + meta + '\r\n',
      '--' + boundary + '\r\nContent-Type: ' + (type || 'application/octet-stream') + '\r\n\r\n',
      bytes,
      '\r\n--' + boundary + '--',
    ]);
    const res = await api(token, UPLOAD + '?uploadType=multipart&fields=id,md5Checksum,webViewLink', {
      method: 'POST',
      headers: { 'Content-Type': 'multipart/related; boundary=' + boundary },
      body,
    });
    return JSON.stringify({ id: res.id, md5: res.md5Checksum || '', link: res.webViewLink || '' });
  }

  // Sends a file this app made to Drive's trash (restorable there for 30 days).
  window.smartdocsDriveTrash = async function (token, fileId) {
    await api(token, DRIVE + '/' + encodeURIComponent(fileId) + '?fields=id', {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify({ trashed: true }),
    });
  };

  // Moves a file this app made into another folder path and renames it.
  window.smartdocsDriveMove = async function (token, fileId, foldersJson, name) {
    let parent = 'root';
    for (const f of JSON.parse(foldersJson)) parent = await ensureFolder(token, f, parent);
    const id = encodeURIComponent(fileId);
    const now = await api(token, DRIVE + '/' + id + '?fields=parents');
    const old = (now.parents || []).filter((p) => p !== parent).join(',');
    const query = '?fields=id&addParents=' + encodeURIComponent(parent) + (old ? '&removeParents=' + encodeURIComponent(old) : '');
    await api(token, DRIVE + '/' + id + query, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify({ name }),
    });
    return null;
  };

  window.smartdocsDriveListBackups = async function (token, foldersJson) {
    let parent = 'root';
    for (const f of JSON.parse(foldersJson)) {
      parent = await findFolder(token, f, parent);
      if (!parent) return '[]';
    }
    const q = "trashed=false and '" + parent + "' in parents";
    const res = await api(
      token,
      DRIVE + '?fields=files(id,name,size,modifiedTime,md5Checksum)&orderBy=modifiedTime%20desc&pageSize=30&spaces=drive&q=' + encodeURIComponent(q),
    );
    const limit = 128 * 1024 * 1024;
    const out = [];
    for (const f of (res.files || [])) {
      const name = String(f.name || '');
      const size = Number(f.size || 0);
      if ((name.endsWith('.smartdocs') || name.endsWith('.smartdocs.enc')) && size > 0 && size <= limit) {
        out.push({
          id: f.id,
          name,
          size,
          modifiedTime: f.modifiedTime || '',
          md5: f.md5Checksum || '',
          encrypted: name.endsWith('.smartdocs.enc'),
        });
      }
    }
    return JSON.stringify(out);
  };

  window.smartdocsDriveDownload = async function (token, fileId, maxBytes) {
    if (!/^[A-Za-z0-9_-]{10,200}$/.test(String(fileId || ''))) throw new Error('Invalid Drive file id');
    const res = await fetch(DRIVE + '/' + encodeURIComponent(fileId) + '?alt=media', {
      headers: { Authorization: 'Bearer ' + token },
      cache: 'no-store',
    });
    if (!res.ok) throw new Error('Drive download ' + res.status);
    const chunks = [];
    let total = 0;
    const reader = res.body.getReader();
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.length;
      if (total > maxBytes) {
        await reader.cancel();
        throw new Error('Backup exceeds size limit');
      }
      chunks.push(value);
    }
    const out = new Uint8Array(total);
    let offset = 0;
    for (const c of chunks) {
      out.set(c, offset);
      offset += c.length;
    }
    return out;
  };

  window.smartdocsStorageQuota = async function () {
    if (!(navigator.storage && navigator.storage.estimate)) return '';
    try {
      const est = await navigator.storage.estimate();
      return JSON.stringify({ used: Number(est.usage || 0), quota: Number(est.quota || 0) });
    } catch (_) {
      return '';
    }
  };

  // ---- Client-side SDEC v1 Backup Encryption (PBKDF2-HMAC-SHA256 + AES-256-GCM) ----
  const SDEC_MAGIC = [0x53, 0x44, 0x45, 0x43]; // "SDEC"
  const SDEC_HEADER = 37;
  const SDEC_ITERS = 310000;

  async function deriveAesKey(passphrase, salt, iterations) {
    const baseKey = await crypto.subtle.importKey(
      'raw',
      new TextEncoder().encode(passphrase),
      'PBKDF2',
      false,
      ['deriveKey'],
    );
    return crypto.subtle.deriveKey(
      { name: 'PBKDF2', salt, iterations, hash: 'SHA-256' },
      baseKey,
      { name: 'AES-GCM', length: 256 },
      false,
      ['encrypt', 'decrypt'],
    );
  }

  window.smartdocsEncrypt = async function (plaintext, passphrase) {
    if (!passphrase || passphrase.length < 8) throw new Error('Passphrase must be at least 8 characters');
    const salt = crypto.getRandomValues(new Uint8Array(16));
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const header = new Uint8Array(SDEC_HEADER);
    header.set(SDEC_MAGIC, 0);
    header[4] = 1;
    new DataView(header.buffer).setUint32(5, SDEC_ITERS, false);
    header.set(salt, 9);
    header.set(iv, 25);
    const key = await deriveAesKey(passphrase, salt, SDEC_ITERS);
    const cipherBuf = await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv, additionalData: header, tagLength: 128 },
      key,
      plaintext,
    );
    const out = new Uint8Array(SDEC_HEADER + cipherBuf.byteLength);
    out.set(header, 0);
    out.set(new Uint8Array(cipherBuf), SDEC_HEADER);
    return out;
  };

  window.smartdocsDecrypt = async function (envelope, passphrase) {
    if (!envelope || envelope.length <= SDEC_HEADER + 16) throw new Error('Invalid encrypted backup');
    for (let i = 0; i < 4; i++) if (envelope[i] !== SDEC_MAGIC[i]) throw new Error('Not an encrypted backup');
    if (envelope[4] !== 1) throw new Error('Unsupported encryption version');
    const header = envelope.subarray(0, SDEC_HEADER);
    const iterations = new DataView(envelope.buffer, envelope.byteOffset, SDEC_HEADER).getUint32(5, false);
    if (iterations < 10000 || iterations > 2000000) throw new Error('Invalid key parameters');
    const salt = envelope.subarray(9, 25);
    const iv = envelope.subarray(25, 37);
    const ciphertext = envelope.subarray(SDEC_HEADER);
    const key = await deriveAesKey(passphrase, salt, iterations);
    const plainBuf = await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv, additionalData: header, tagLength: 128 },
      key,
      ciphertext,
    );
    return new Uint8Array(plainBuf);
  };
})();

;(() => {
  const redirect = 'https://files.freebangla.com/';
  const client_id = '823f6126-28bb-4a67-b4e4-f4d4efe7ebd5';
  const authority = 'https://login.microsoftonline.com/common/oauth2/v2.0/';
  const graph = 'https://graph.microsoft.com/v1.0';
  const scope = 'https://graph.microsoft.com/Files.ReadWrite.AppFolder offline_access';
  const limit = 128 * 1024 * 1024;
  // A browser app's Microsoft refresh token lasts at most a day; keeping it
  // lets uploads go on after the one-hour access token ends, without a pop-up.
  const rtKey = 'smartdocs.onedrive.rt.v1';
  const keepRefresh = rt => { try { if (rt) localStorage.setItem(rtKey, rt); } catch (_) {} };
  const forgetRefresh = () => { try { localStorage.removeItem(rtKey); } catch (_) {} };
  // QuickXorHash: the checksum OneDrive reports for every file (SHA-256 is
  // no longer given), so the copy can be checked without downloading it.
  function quickXorHash(bytes) {
    const W = 160, state = new Uint8Array(20), n = bytes.length, lanes = new Uint8Array(W);
    for (let j = 0; j < n; j++) lanes[j % W] ^= bytes[j];
    for (let i = 0; i < Math.min(n, W); i++) {
      const b = lanes[i];
      if (!b) continue;
      const off = (11 * i) % W;
      for (let k = 0; k < 8; k++) if ((b >> k) & 1) { const p = (off + k) % W; state[p >> 3] ^= 1 << (p & 7); }
    }
    let len = n;
    for (let i = 0; i < 8; i++) { state[12 + i] ^= len % 256; len = Math.floor(len / 256); }
    let out = '';
    for (const c of state) out += String.fromCharCode(c);
    return btoa(out);
  }
  window.smartdocsQuickXorHash = quickXorHash;
  const encode = bytes => btoa(String.fromCharCode(...bytes)).replaceAll('+','-').replaceAll('/','_').replace(/=+$/, '');
  const random = () => encode(crypto.getRandomValues(new Uint8Array(32)));
  const digest = async bytes => encode(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)));
  const sha256Hex = async bytes => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)), b => b.toString(16).padStart(2, '0')).join('');
  const isEncryptedBytes = bytes => bytes && bytes.length >= 5 && bytes[0] === 0x53 && bytes[1] === 0x44 && bytes[2] === 0x45 && bytes[3] === 0x43;
  const safeSegment = s => {
    const clean = String(s || '').replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').trim().replace(/[. ]+$/g, '');
    return (!clean || clean === '.' || clean === '..') ? '_' : clean;
  };
  function choose(title, entries) {
    return new Promise(resolve => {
      const modal = document.createElement('dialog');
      modal.className = 'sd-import';
      const h = document.createElement('h2');
      h.textContent = title;
      modal.append(h);
      let choice = null;
      for (const [label,value] of [...entries,['Cancel',null]]) {
        const button = document.createElement('button');
        button.style.cssText = 'display:block;margin:12px 0;overflow-wrap:anywhere;width:100%';
        button.textContent = label;
        button.onclick = () => {
          choice = typeof value === 'function' ? value() : value;
          modal.close();
        };
        modal.append(button);
      }
      modal.onclose = () => { modal.remove(); resolve(choice); };
      document.body.append(modal);
      modal.showModal();
    });
  }
  function makeApi(token) {
    return async (path, options={}) => {
      if (!path.startsWith(graph+'/me/drive/')) throw Error('Invalid Graph URL');
      const res = await fetch(path,{...options,redirect:'error',cache:'no-store',
        headers:{Authorization:'Bearer '+token,...options.headers}});
      if (!res.ok) {
        let code = '';
        try { code = ((await res.json()).error || {}).code || ''; } catch (_) {}
        throw Error('OneDrive '+res.status+(code ? ' '+code : ''));
      }
      return res.json();
    };
  }
  async function requestToken() {
    if (location.origin + '/' !== redirect) throw Error('OneDrive sign-in requires ' + redirect);
    const code_verifier = random(), state = 'sd1.' + random();
    const challenge = await digest(new TextEncoder().encode(code_verifier));
    const query = new URLSearchParams({client_id,scope,state,redirect_uri:redirect,
      response_type:'code',response_mode:'fragment',prompt:'select_account',
      code_challenge:challenge,code_challenge_method:'S256'});
    const popup = await choose('OneDrive · allow pop-ups', [
      ['Choose Microsoft account', () => window.open(authority+'authorize?'+query,'_blank','popup,width=520,height=690')]
    ]);
    if (!popup) throw Error('Pop-up blocked or cancelled');
    const code = await new Promise((resolve,reject) => {
      const finish = value => {
        clearInterval(check);
        window.removeEventListener('message',receive);
        popup.close();
        if (value) resolve(value); else reject(Error('Sign-in cancelled'));
      };
      const receive = event => {
        if (event.origin===location.origin && event.source===popup && event.data?.state===state) finish(event.data.code);
      };
      window.addEventListener('message',receive);
      const end = Date.now()+180000;
      const check = setInterval(()=>{ if (popup.closed || Date.now()>end) finish(null); },800);
    });
    const response = await fetch(authority+'token',{method:'POST',redirect:'error',
      body:new URLSearchParams({client_id,code_verifier,code,scope,redirect_uri:redirect,grant_type:'authorization_code'})});
    if (!response.ok) throw Error('Token exchange failed');
    const answer = await response.json();
    const token = answer.access_token;
    if (!token) throw Error('No OneDrive token');
    keepRefresh(answer.refresh_token);
    return token;
  }
  async function renewToken() {
    let rt = null;
    try { rt = localStorage.getItem(rtKey); } catch (_) {}
    if (!rt) return '';
    try {
      const response = await fetch(authority+'token',{method:'POST',redirect:'error',
        body:new URLSearchParams({client_id,scope,refresh_token:rt,grant_type:'refresh_token'})});
      if (!response.ok) {
        if (response.status === 400 || response.status === 401) forgetRefresh();
        return '';
      }
      const answer = await response.json();
      keepRefresh(answer.refresh_token);
      return answer.access_token || '';
    } catch (_) {
      return '';
    }
  }
  window.smartdocsOneDriveRenew = () => renewToken();
  window.smartdocsOneDriveRenewable = () => { try { return Boolean(localStorage.getItem(rtKey)); } catch (_) { return false; } };
  window.smartdocsOneDriveForget = () => forgetRefresh();
  async function signIn() {
    return makeApi(await requestToken());
  }
  const item = id => graph+'/me/drive/items/'+encodeURIComponent(id);
  async function readBackBytes(api,file) {
    const meta = await api(item(file.id));
    const url = meta['@microsoft.graph.downloadUrl'];
    if (!url || new URL(url).protocol!=='https:') throw Error('OneDrive gave no download link to check the copy');
    if (meta.size!==file.size || meta.size>limit) throw Error('OneDrive copy size did not match');
    const response = await fetch(url,{credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});
    if (!response.ok) throw Error('OneDrive read-back '+response.status);
    const bytes = new Uint8Array(meta.size);
    const reader = response.body.getReader();
    let offset = 0;
    while(true) {
      const {done,value} = await reader.read();
      if(done) break;
      if(offset+value.length>bytes.length) { await reader.cancel(); throw Error(); }
      bytes.set(value,offset);
      offset+=value.length;
    }
    if(offset!==bytes.length) throw Error();
    return bytes;
  }
  async function verified(api,file,hash) {
    const bytes = await readBackBytes(api,file);
    if(await digest(bytes)!==hash) throw Error();
    return bytes;
  }
  async function uploadToPath(api, root, encodedPath, mime, bytes, conflictBehavior) {
    if (bytes.length <= 4 * 1024 * 1024) {
      return api(root+':/'+encodedPath+':/content?@microsoft.graph.conflictBehavior='+conflictBehavior,
        {method:'PUT',body:bytes,headers:{'Content-Type':mime || 'application/octet-stream'}});
    }
    const session = await api(root+':/'+encodedPath+':/createUploadSession', {
      method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({item:{'@microsoft.graph.conflictBehavior':conflictBehavior}}),
    });
    const uploadUrl = session.uploadUrl;
    if (!uploadUrl || new URL(uploadUrl).protocol !== 'https:') throw Error('Invalid upload session');
    const chunkSize = 3276800; // 10 * 320 KiB (Graph API multiple requirement)
    let saved = null;
    for (let start = 0; start < bytes.length; start += chunkSize) {
      const end = Math.min(start + chunkSize, bytes.length);
      const chunk = bytes.subarray(start, end);
      const res = await fetch(uploadUrl, {
        method:'PUT',
        credentials:'omit',
        cache:'no-store',
        headers:{'Content-Range':'bytes '+start+'-'+(end-1)+'/'+bytes.length},
        body:chunk,
      });
      if (!res.ok) throw Error('Chunk upload failed: '+res.status);
      if (end === bytes.length) saved = await res.json();
    }
    if (!saved) throw Error('Upload session did not complete');
    return saved;
  }

  window.smartdocsOneDriveToken = () => requestToken();

  window.smartdocsOneDriveUpload = async function (token, foldersJson, name, mime, bytes) {
    if (bytes.length > limit) throw Error('File exceeds 128 MiB limit');
    const api = makeApi(token);
    const root = item((await api(graph+'/me/drive/special/approot')).id);
    const segments = [...JSON.parse(foldersJson), name].map(safeSegment);
    const encodedPath = segments.map(encodeURIComponent).join('/');
    const saved = await uploadToPath(api, root, encodedPath, mime, bytes, 'replace');
    if (saved.size !== bytes.length) throw Error('OneDrive copy size did not match');
    const hashes = (saved.file && saved.file.hashes) || {};
    let remoteSha = hashes.sha256Hash ? String(hashes.sha256Hash).toLowerCase() : '';
    if (!remoteSha && hashes.quickXorHash) {
      // Same bytes on both sides: report the local SHA-256 so the app's
      // check passes. If the two differ, read the copy back to be sure.
      if (hashes.quickXorHash === quickXorHash(bytes)) remoteSha = await sha256Hex(bytes);
    }
    if (!remoteSha) {
      const back = await readBackBytes(api, saved);
      remoteSha = await sha256Hex(back);
    }
    return JSON.stringify({ id: saved.id, sha256: remoteSha, link: saved.webUrl || '' });
  };

  window.sdOneDrive = async bytes => {
    const api = await signIn();
    const root = item((await api(graph+'/me/drive/special/approot')).id);
    if (bytes) {
      const encrypted = isEncryptedBytes(bytes);
      const promptTitle = encrypted
        ? 'Upload an encrypted SmartDocs backup to the selected OneDrive?'
        : 'Upload an unencrypted copy with originals and OCR to the selected OneDrive?';
      if (!await choose(promptTitle, [['Upload backup',true]])) return null;
      const hash = await digest(bytes);
      const ext = encrypted ? '.smartdocs.enc' : '.smartdocs';
      const name = 'SmartDocs-'+Date.now()+'-'+hash+ext;
      const saved = await uploadToPath(api, root, encodeURIComponent(name), 'application/octet-stream', bytes, 'fail');
      if (saved.size!==bytes.length) throw Error();
      await verified(api,saved,hash);
      return new Uint8Array(0);
    }
    let next = root+'/children?$select=id,name,size,file';
    const choices = [];
    while(next) {
      const page = await api(next);
      for(const f of page.value) {
        const match = /^SmartDocs-(\d{13})-([\w-]{43})\.smartdocs(\.enc)?$/.exec(f.name);
        if (match && f.file && f.size>0 && f.size<=limit) choices.push([Number(match[1]),f,match[2],Boolean(match[3])]);
      }
      next = page['@odata.nextLink'];
    }
    choices.sort((a,b)=>b[0]-a[0]);
    const pick = await choose(choices.length?'Select a backup':'No SmartDocs backups found',
      choices.map(([date,file,hash,enc])=>[(enc?'🔒 ':'')+new Date(date).toLocaleString()+' · '+file.size+' bytes · '+hash.slice(0,6),[file,hash]]));
    return pick ? verified(api,...pick) : null;
  };
})();
