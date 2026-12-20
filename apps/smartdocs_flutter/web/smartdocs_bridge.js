// Browser side of lib/platform/bridge_web.dart. Everything here runs in the
// user's own browser: files are read locally, text is extracted locally
// (pdf.js, tesseract.js served from this site), originals are kept in
// IndexedDB, and Google Drive is called directly with a token that only
// reaches files this app creates (drive.file scope).
(function () {
  'use strict';

  const ACCEPT = /^(image\/(jpeg|png|webp|gif|bmp|tiff|heic|heif)|application\/pdf)$/i;
  const EXT = /\.(jpe?g|png|webp|gif|bmp|tiff?|heic|heif|pdf)$/i;
  const MAX_BYTES = 50 * 1024 * 1024;
  const base = (p) => new URL(p, document.baseURI).href;

  function mimeOf(file) {
    if (file.type) return file.type;
    const n = file.name.toLowerCase();
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (/\.jpe?g$/.test(n)) return 'image/jpeg';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (/\.hei[cf]$/.test(n)) return 'image/heic';
    return 'application/octet-stream';
  }

  function wanted(file) {
    return (ACCEPT.test(mimeOf(file)) || EXT.test(file.name)) && file.size > 0 && file.size <= MAX_BYTES;
  }

  async function toRecords(files) {
    const out = [];
    for (const f of files) {
      if (!wanted(f.file)) continue;
      out.push({
        name: f.file.name,
        path: f.path || f.file.webkitRelativePath || f.file.name,
        type: mimeOf(f.file),
        bytes: new Uint8Array(await f.file.arrayBuffer()),
      });
    }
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
        input.accept = 'image/*,application/pdf,.pdf';
      }
      input.style.display = 'none';
      let done = false;
      const finish = async () => {
        if (done) return;
        done = true;
        const files = Array.from(input.files || []).map((file) => ({ file }));
        input.remove();
        resolve(await toRecords(files));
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
      const records = await toRecords(files);
      if (records.length) callback(records);
    }, false);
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
        text += content.items.map((it) => it.str || '').join(' ') + '\n';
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
    const key = parent + '/' + name;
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
})();
