// Browser side of lib/platform/bridge_web.dart. Everything here runs in the
// user's own browser: files are read locally, text is extracted locally
// (pdf.js, tesseract.js served from this site), originals are kept in
// IndexedDB, and Google Drive is called directly with a token that only
// reaches files this app creates (drive.file scope).
(function () {
  'use strict';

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

  const ACCEPT = /^(image\/(jpeg|png|webp|gif|bmp|tiff|heic|heif)|application\/pdf|text\/vcard)$/i;
  const EXT = /\.(jpe?g|png|webp|gif|bmp|tiff?|heic|heif|pdf)$/i;
  const MAX_BYTES = 50 * 1024 * 1024;
  const base = (p) => new URL(p, document.baseURI).href;

  function mimeOf(file) {
    if (/\.vcf$/i.test(file.name)) return 'text/vcard';
    if (file.type && file.type !== 'application/octet-stream') return file.type;
    const n = file.name.toLowerCase();
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (/\.jpe?g$/.test(n)) return 'image/jpeg';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (/\.hei[cf]$/.test(n)) return 'image/heic';
    return 'application/octet-stream';
  }

  function wanted(file) {
    return (ACCEPT.test(mimeOf(file)) || ((!file.type || file.type === 'application/octet-stream') && EXT.test(file.name))) && file.size > 0 && file.size <= MAX_BYTES;
  }

  // Review directory contents before allocating buffers or running OCR.
  const batchLimit = 128 * 1024 * 1024;
  const relativeName = (entry) => entry.path || entry.file.webkitRelativePath || entry.file.name;
  function confirmBatch(entries, skipped) {
    return new Promise((resolve) => {
      const dialog = document.createElement('dialog');
      dialog.className = 'sd-import';
      const mode = localStorage.getItem('smartdocs.theme') || 'dark';
      if (mode === 'light' || (mode === 'system' && matchMedia('(prefers-color-scheme: light)').matches)) {
        dialog.classList.add('light');
      }
      dialog.setAttribute('aria-labelledby', 'import-title');
      dialog.innerHTML = `
        <h2 id="import-title">Choose documents</h2>
        <p>Local copies · Connected Drive sessions also sync filed items. Originals stay unchanged.</p>
        <input type="search" placeholder="Filter by filename or folder" aria-label="Filter files">
        <div class="sd-tools"><button data-all>Select visible</button><button data-none>Clear visible</button></div>
        <div class="sd-files"></div>
        <span class="sd-summary" role="status"></span>
        <div class="sd-tools"><button data-back>Cancel</button><button data-import>Import selected</button></div>`;
      const find = (selector) => dialog.querySelector(selector);
      const selected = new Set();
      let total = 0;
      for (const entry of entries) {
        if (total + entry.file.size <= batchLimit && selected.size < 100) {
          selected.add(entry);
          total += entry.file.size;
        }
      }
      function update() {
        const tooLarge = total > batchLimit || selected.size > 100;
        find('[data-import]').disabled = tooLarge || !selected.size;
        find('.sd-summary').textContent = selected.size + ' / ' + entries.length + ' selected · ' +
          (total / 1048576).toFixed(1) + ' MiB · Limit 100 files / 128 MiB' +
          (skipped ? ' · ' + skipped + ' unsupported, empty or over 50 MiB' : '') +
          (tooLarge ? ' · Reduce selection to continue' : '');
      }
      const query = find('input');
      const filtered = () => entries.filter((e) => relativeName(e).toLowerCase().includes(query.value.trim().toLowerCase()));
      const select = (e, value) => {
        if (selected.has(e) === value) return;
        if (value) selected.add(e); else selected.delete(e);
        total += value ? e.file.size : -e.file.size;
      };
      let page = 0;
      function render() {
        const list = find('.sd-files');
        list.replaceChildren();
        const all = filtered();
        const current = all.slice(page * 50, (page + 1) * 50);
        if (!current.length) list.textContent = 'No matching files';
        for (const entry of current) {
          const row = document.createElement('label');
          const check = document.createElement('input');
          check.type = 'checkbox';
          check.checked = selected.has(entry);
          check.onchange = () => { select(entry, check.checked); update(); };
          row.append(check, document.createTextNode(relativeName(entry)));
          list.append(row);
        }
        for (const delta of [-1, 1]) {
          if (page + delta < 0 || (page + delta) * 50 >= all.length) continue;
          const control = document.createElement('button');
          control.textContent = delta < 0 ? 'Previous' : 'Next';
          control.onclick = () => { page += delta; render(); list.scrollTop = 0; };
          list.append(control);
        }
        update();
      }
      query.oninput = () => { page = 0; render(); };
      for (const on of [true, false]) {
        find(on ? '[data-all]' : '[data-none]').onclick = () => {
          for (const entry of filtered().slice(page * 50, (page + 1) * 50)) select(entry, on);
          render();
        };
      }
      find('[data-back]').onclick = () => dialog.close();
      find('[data-import]').onclick = () => dialog.close('ok');
      dialog.onclose = () => {
        dialog.remove();
        resolve(dialog.returnValue === 'ok' ? entries.filter((e) => selected.has(e)) : []);
      };
      document.body.append(dialog);
      render();
      dialog.showModal();
    });
  }

  async function toRecords(files, review) {
    const valid = files.filter((e) => wanted(e.file) &&
      !/(^|\/)(?:\.git|\.ssh|\.aws|AppData|Windows|System Volume Information|node_modules)(?:\/|$)/i.test(relativeName(e)));
    if (!valid.length) {
      if (files.length) window.alert('No supported images or PDFs up to 50 MiB.');
      return [];
    }
    const chosen = review || files.length > 1
      ? await confirmBatch(valid, files.length - valid.length) : valid;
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

  // ---- Picking -----------------------------------------------------------
  window.smartdocsPick = function (folder) {
    return new Promise((resolve) => {
      const input = document.createElement('input');
      input.type = 'file';
      input.multiple = true;
      if (folder) {
        input.webkitdirectory = true;
      } else {
        input.accept = 'image/*,application/pdf,.pdf,.vcf,text/vcard';
      }
      input.style.display = 'none';
      let done = false;
      const finish = async () => {
        if (done) return;
        done = true;
        const files = Array.from(input.files || []).map((file) => ({ file }));
        input.remove();
        resolve(await toRecords(files, folder));
      };
      input.addEventListener('change', finish);
      input.addEventListener('cancel', () => { done = true; input.remove(); resolve([]); });
      document.body.appendChild(input);
      input.click();
    });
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
    if (clean) ctx.filter = 'grayscale(1) contrast(1.45) brightness(1.08)';
    ctx.translate(canvas.width / 2, canvas.height / 2);
    ctx.rotate(page.rotate * Math.PI / 180);
    ctx.drawImage(b, -w / 2, -h / 2, w, h);
    return canvas;
  }
  window.smartdocsScan = function () {
    return new Promise((resolve) => {
      const pages = [];
      let clean = true;
      const dialog = document.createElement('dialog');
      dialog.className = 'sd-import sd-scan';
      themeClass(dialog);
      dialog.setAttribute('aria-labelledby', 'scan-title');
      dialog.innerHTML = `
        <h2 id="scan-title">Camera scan</h2>
        <p>প্রতিটা পাতার ছবি তুলুন। পাতাগুলো এই ক্রমে একটা PDF হবে।</p>
        <div class="sd-pages" aria-live="polite"></div>
        <label class="sd-check"><input type="checkbox" data-clean checked> Document look: সাদা-কালো, লেখা আরও পরিষ্কার</label>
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
      find('[data-clean]').onchange = (e) => { clean = e.target.checked; render(); };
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


  // ---- Text: PDF text layer, OCR for images --------------------------------
  let pdfjs = null;
  async function loadPdfJs() {
    if (!pdfjs) {
      pdfjs = await import(base('vendor/pdfjs/pdf.min.js'));
      pdfjs.GlobalWorkerOptions.workerSrc = base('vendor/pdfjs/pdf.worker.min.js');
    }
    return pdfjs;
  }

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
        if (!pageText.trim() && i <= 2) {
          const size = page.getViewport({scale: 1});
          const viewport = page.getViewport({scale: Math.min(2, 1800 / Math.max(size.width, size.height))});
          const canvas = document.createElement('canvas');
          canvas.width = Math.ceil(viewport.width);
          canvas.height = Math.ceil(viewport.height);
          try {
            await page.render({canvasContext: canvas.getContext('2d'), viewport}).promise;
            const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/png'));
            if (blob) pageText = await window.smartdocsOcr(new Uint8Array(await blob.arrayBuffer()), 'image/png');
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
  function loadScript(src) {
    return new Promise((resolve, reject) => {
      const s = document.createElement('script');
      s.src = src;
      s.onload = resolve;
      s.onerror = () => reject(new Error('could not load ' + src));
      document.head.appendChild(s);
    });
  }

  window.smartdocsOcr = async function (bytes, type) {
    try {
      if (!ocrWorker) {
        if (!window.Tesseract) await loadScript(base('vendor/tesseract/tesseract.min.js'));
        ocrWorker = await window.Tesseract.createWorker(['ben', 'eng'], 1, {
          workerPath: base('vendor/tesseract/worker.min.js'),
          corePath: base('vendor/tesseract/core'),
          langPath: base('vendor/tesseract/lang'),
          gzip: true,
        });
      }
      const blob = new Blob([bytes], { type: type || 'image/jpeg' });
      const result = await ocrWorker.recognize(blob);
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
  const scope = 'https://graph.microsoft.com/Files.ReadWrite.AppFolder';
  const limit = 128 * 1024 * 1024;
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
      if (!res.ok) throw Error('OneDrive '+res.status);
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
    const token = (await response.json()).access_token;
    if (!token) throw Error('No OneDrive token');
    return token;
  }
  async function signIn() {
    return makeApi(await requestToken());
  }
  const item = id => graph+'/me/drive/items/'+encodeURIComponent(id);
  async function readBackBytes(api,file) {
    const meta = await api(item(file.id)+'?$select=id,size,@microsoft.graph.downloadUrl');
    const url = meta['@microsoft.graph.downloadUrl'];
    if (!url || new URL(url).protocol!=='https:' || meta.size!==file.size || meta.size>limit) throw Error();
    const response = await fetch(url,{credentials:'omit',cache:'no-store',referrerPolicy:'no-referrer'});
    if (!response.ok) throw Error();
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
    if (saved.size !== bytes.length) throw Error('Size mismatch');
    let remoteSha = saved.file && saved.file.hashes && saved.file.hashes.sha256Hash
      ? String(saved.file.hashes.sha256Hash).toLowerCase()
      : '';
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
