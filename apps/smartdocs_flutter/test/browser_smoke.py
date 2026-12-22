"""Exercise compiled Flutter startup and the native browser picker with synthetic data."""
import functools
import http.server
import json
import os
import pathlib
import subprocess
import tempfile
import threading
import time
import urllib.request


def command(path, body=None):
    payload = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request("http://127.0.0.1:9515" + path, data=payload,
                                     headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=45) as response:
        return json.load(response)["value"]


def wait_for(condition, timeout=35):
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        if condition():
            return
        time.sleep(0.25)
    raise AssertionError("Browser condition timed out: " + str(condition))


def check(width):
    options = {"browserName": "chrome", "goog:chromeOptions": {
        "args": ["--headless=new", "--no-sandbox", "--enable-unsafe-swiftshader",
                 "--window-size=1280,900", "--disable-dev-shm-usage"]}}
    if os.environ.get("CHROME_BIN"):
        options["goog:chromeOptions"]["binary"] = os.environ["CHROME_BIN"]
    session = command("/session", {"capabilities": {"alwaysMatch": options}})["sessionId"]
    root = "/session/" + session

    def script(code):
        return command(root + "/execute/sync", {"script": code, "args": []})

    try:
        command(root + "/goog/cdp/execute", {"cmd": "Emulation.setDeviceMetricsOverride",
                "params": {"width": width, "height": 820, "deviceScaleFactor": 1, "mobile": False}})
        command(root + "/url", {"url": "http://127.0.0.1:8123/"})
        wait_for(lambda: script("return !document.querySelector('#boot') && !!document.querySelector('flutter-view')"))
        print("Flutter first frame", width, flush=True)
        # A real mouse-wheel notch over the app is held back and replayed as
        # small eased steps (Apple-style glide); trackpad-sized deltas pass.
        script("""
          window.wheelLog = [];
          document.querySelector('flutter-view').addEventListener('wheel',
            (e) => window.wheelLog.push([e.isTrusted, e.deltaY, e.wheelDeltaY]), {capture:false});
        """)
        command(root + "/goog/cdp/execute", {"cmd": "Input.dispatchMouseEvent", "params": {
            "type": "mouseWheel", "x": width // 2, "y": 400, "deltaX": 0, "deltaY": 120}})
        wait_for(lambda: script("return window.wheelLog.length >= 4 && window.smartdocsWheelGlide.pending().y === 0"), 5)
        log = script("return window.wheelLog")
        assert all(not trusted for trusted, _, _ in log), log
        assert abs(sum(d for _, d, _ in log) - 120) < 0.01, log
        assert max(d for _, d, _ in log) < 40, log
        script("window.wheelLog = []")
        command(root + "/goog/cdp/execute", {"cmd": "Input.dispatchMouseEvent", "params": {
            "type": "mouseWheel", "x": width // 2, "y": 400, "deltaX": 0, "deltaY": 7}})
        wait_for(lambda: script("return window.wheelLog.length >= 1"), 5)
        assert script("return window.wheelLog.length === 1 && window.wheelLog[0][0] === true"), script("return window.wheelLog")
        print("PASS wheel glide: notch eased into small steps, trackpad passes", width, flush=True)
        # In-app viewer: a PDF is drawn page by page and closes cleanly.
        script("""
          const pdf = '%PDF-1.4\\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\\n2 0 obj<</Type/Pages/Kids[3 0 R 4 0 R]/Count 2>>endobj\\n' +
            '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 280]>>endobj\\n4 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 280]>>endobj\\ntrailer<</Root 1 0 R>>\\n%%EOF';
          window.previewDone = false;
          window.smartdocsPreview('Deed - Plot 2 - 2023-2029.pdf', 'application/pdf', new TextEncoder().encode(pdf), '')
            .then(() => window.previewDone = true);
        """)
        wait_for(lambda: script("return document.querySelectorAll('dialog.sd-viewer .sd-viewer-page canvas').length >= 1"), 20)
        assert script("return document.querySelector('.sd-viewer-info').textContent") == "2 pages"
        assert script("return document.querySelector('.sd-viewer-title').textContent") == "Deed - Plot 2 - 2023-2029.pdf"
        script("document.querySelector('dialog.sd-viewer [data-zoom-in]').click(); document.querySelector('dialog.sd-viewer [data-close]').click()")
        wait_for(lambda: script("return window.previewDone && !document.querySelector('dialog.sd-viewer')"), 5)
        print("PASS in-app PDF preview, zoom and close", width, flush=True)
        # Text mode: the words of a page lie over it as selectable text.
        script("""
          const body = 'BT /F1 24 Tf 20 200 Td (Example TIN 1234) Tj ET';
          const pdf = '%PDF-1.4\\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\\n' +
            '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 280]/Resources<</Font<</F1 5 0 R>>>>/Contents 4 0 R>>endobj\\n' +
            '4 0 obj<</Length ' + body.length + '>>stream\\n' + body + '\\nendstream endobj\\n' +
            '5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\\ntrailer<</Root 1 0 R>>\\n%%EOF';
          window.textDone = false;
          window.smartdocsPreview('Text.pdf', 'application/pdf', new TextEncoder().encode(pdf), '', true)
            .then(() => window.textDone = true);
        """)
        wait_for(lambda: script("return !!document.querySelector('dialog.sd-viewer .sd-text-layer span')"), 25)
        layer_text = script("return document.querySelector('dialog.sd-viewer .sd-text-layer').textContent")
        assert "Example TIN 1234" in layer_text, layer_text
        assert script("return document.querySelector('dialog.sd-viewer [data-text]').getAttribute('aria-pressed')") == "true"
        assert script("return !document.querySelector('dialog.sd-viewer [data-copy]').hidden")
        script("document.querySelector('dialog.sd-viewer [data-close]').click()")
        wait_for(lambda: script("return window.textDone && !document.querySelector('dialog.sd-viewer')"), 5)
        print("PASS viewer Text mode: selectable text layer and Copy", width, flush=True)

        # Fix page: finds a tilted white sheet, warps it upright at full size.
        script("""
          window.fixResult = undefined;
          (async () => {
            const c = document.createElement('canvas'); c.width = 1600; c.height = 1200;
            const g = c.getContext('2d'); g.fillStyle = '#3a3226'; g.fillRect(0, 0, 1600, 1200);
            g.fillStyle = '#ffffff'; g.beginPath();
            g.moveTo(420, 120); g.lineTo(1250, 200); g.lineTo(1180, 1100); g.lineTo(330, 1020); g.closePath(); g.fill();
            g.fillStyle = '#000'; g.font = '48px sans-serif'; g.fillText('TIN', 600, 500);
            const blob = await new Promise((r) => c.toBlob(r, 'image/jpeg', 0.95));
            const bytes = new Uint8Array(await blob.arrayBuffer());
            const p = window.smartdocsFixPage('IMG-1.jpg', 'image/jpeg', bytes);
            await new Promise((r) => setTimeout(r, 300));
            window.fixState = window.smartdocsFixPageState();
            document.querySelector('dialog.sd-fix [data-import]').click();
            const out = await p;
            window.fixResult = out ? { w: out.width, h: out.height, format: out.format, jpeg: out.bytes[0] === 0xFF && out.bytes[1] === 0xD8 } : null;
          })().catch((e) => window.fixResult = { error: String(e) });
        """)
        wait_for(lambda: script("return window.fixResult !== undefined"), 40)
        state = script("return window.fixState")
        result = script("return window.fixResult")
        assert state["found"], state
        tl, tr, br, bl = state["corners"]
        assert abs(tl["x"] * 1600 - 420) < 30 and abs(tl["y"] * 1200 - 120) < 30, state
        assert abs(br["x"] * 1600 - 1180) < 30 and abs(br["y"] * 1200 - 1100) < 30, state
        assert result and result.get("jpeg") and result["format"] == "pdf", result
        assert 800 < result["w"] < 900 and 880 < result["h"] < 960, result
        print("PASS Fix page: paper found, warped upright at full size", result, width, flush=True)
        script("""
          window.testPick = function(count) {
            window.pickedNames = null;
            const click = HTMLInputElement.prototype.click;
            HTMLInputElement.prototype.click = function() {};
            try {
              window.smartdocsPick(true).then(rs => window.pickedNames = rs.map(x => x.name));
            } finally { HTMLInputElement.prototype.click = click; }
            const picker = document.querySelector('input[type=file]');
            const data = new DataTransfer();
            for (let i=0; i<count; i++) data.items.add(new File(['%PDF-test'], 'item'+i+'.pdf', {type:'application/pdf'}));
            picker.files = data.files;
            picker.dispatchEvent(new Event('change'));
          };
          window.testPick(4);
        """)
        assert script("const d=document.querySelector('.sd-import');return d.open && d.scrollWidth<=d.clientWidth && d.offsetWidth<=innerWidth")
        script("""
          document.querySelector('[data-none]').click();
          const query = document.querySelector('.sd-import input');
          query.value = 'item2';
          query.dispatchEvent(new Event('input'));
          document.querySelector('[data-all]').click();
          document.querySelector('[data-import]').click();
        """)
        wait_for(lambda: script("return window.pickedNames !== null"))
        assert script("return window.pickedNames") == ["item2.pdf"]
        script("window.testPick(104);")
        assert script("return document.querySelector('.sd-summary').textContent.startsWith('100 / 104')")
        script("document.querySelector('[data-back]').click()")
        wait_for(lambda: script("return window.pickedNames !== null"))
        assert script("return window.pickedNames") == []
        print("PASS browser batch select, bounds, limit and cancel", width, flush=True)

        # Smart Folder Importer v2: smart docs filter, duplicate pre-hint, streaming read & tiny-icon OCR skip.
        script("""
          window.streamCheck = null;
          window.smartdocsSetKnownFiles(['existing_tin.pdf|9']);
          const click = HTMLInputElement.prototype.click;
          HTMLInputElement.prototype.click = function() {};
          try {
            window.smartdocsPickStream(true).then(raw => window.streamMeta = JSON.parse(raw));
          } finally { HTMLInputElement.prototype.click = click; }
          const picker = document.querySelector('input[type=file]');
          const data = new DataTransfer();
          data.items.add(new File(['%PDF-1234'], 'existing_tin.pdf', {type:'application/pdf'}));
          data.items.add(new File(['%PDF-trade-license-2026'], 'Trade_License_2026.pdf', {type:'application/pdf'}));
          data.items.add(new File([new Uint8Array(20000)], 'random_photo.jpg', {type:'image/jpeg'}));
          picker.files = data.files;
          picker.dispatchEvent(new Event('change'));
        """)
        assert script("const d=document.querySelector('.sd-import');return d.open && d.scrollWidth<=d.clientWidth && d.offsetWidth<=innerWidth")
        assert script("return document.querySelector('.sd-summary').textContent.includes('1 already in vault')")
        assert script("return !!document.querySelector('[data-filter=\"smart\"]')")
        script("""
          document.querySelector('[data-filter="smart"]').click();
          document.querySelector('[data-import]').click();
        """)
        wait_for(lambda: script("return !!window.streamMeta"))
        script("""
          (async () => {
            const m = window.streamMeta;
            const b0 = await window.smartdocsReadStaged(m.token, 0);
            const b0Again = await window.smartdocsReadStaged(m.token, 0);
            window.smartdocsClearStaged(m.token);
            const c = document.createElement('canvas'); c.width = 40; c.height = 40;
            const blob = await new Promise(r => c.toBlob(r, 'image/png'));
            const tinyText = await window.smartdocsOcr(new Uint8Array(await blob.arrayBuffer()), 'image/png');
            window.smartdocsSetKnownFiles([]);
            window.streamCheck = [m.files.map(f => f.name), b0 && b0.length > 0, b0Again === null, tinyText === ''];
          })().catch(e => window.streamCheck = ['error', String(e)]);
        """)
        wait_for(lambda: script("return window.streamCheck !== null"))
        assert script("return window.streamCheck") == [['Trade_License_2026.pdf', 'random_photo.jpg'], True, True, True], script("return window.streamCheck")
        print("PASS Smart Folder Importer v2 filters, duplicate hint, streaming reader & tiny-icon OCR skip", width, flush=True)

        # Mobile web browser fallback for Scan a folder: falls back to multi-select Gallery/File Manager picker + inline note.
        script("""
          window.mobileFallbackCheck = null;
          window.smartdocsForceMobilePicker = true;
          const click = HTMLInputElement.prototype.click;
          HTMLInputElement.prototype.click = function() { window.mobileInput = this; };
          try {
            window.smartdocsPickStream(true).then(raw => window.mobileMeta = JSON.parse(raw));
          } finally { HTMLInputElement.prototype.click = click; }
          const p = window.mobileInput;
          const inputOk = !p.webkitdirectory && p.multiple && p.accept.includes('application/pdf');
          const data = new DataTransfer();
          data.items.add(new File(['%PDF-phone'], 'Phone_NID.pdf', {type:'application/pdf'}));
          p.files = data.files;
          p.dispatchEvent(new Event('change'));
          window.mobileInputOk = inputOk;
        """)
        wait_for(lambda: script("return !!document.querySelector('.sd-import [data-mobile-note]')"))
        assert script("const d=document.querySelector('.sd-import');return d.open && d.scrollWidth<=d.clientWidth && d.offsetWidth<=innerWidth")
        script("""
          document.querySelector('[data-import]').click();
          delete window.smartdocsForceMobilePicker;
        """)
        wait_for(lambda: script("return !!window.mobileMeta"))
        assert script("return [window.mobileInputOk, window.mobileMeta.files.map(f => f.name)]") == [True, ['Phone_NID.pdf']]
        script("window.smartdocsClearStaged(window.mobileMeta.token);")
        print("PASS mobile browser Scan a folder multi-select fallback", width, flush=True)

        # Camera scan: a picked photo, turned once, becomes one JPEG page.
        script("""
          window.scanned = null;
          const click = HTMLInputElement.prototype.click;
          HTMLInputElement.prototype.click = function() { window.scanInput = this; };
          window.smartdocsScan().then(p => window.scanned = p.map(x => [x.width, x.height, x.bytes[0], x.bytes[1]]));
          document.querySelector('.sd-scan [data-gallery]').click();
          HTMLInputElement.prototype.click = click;
          const c = document.createElement('canvas'); c.width = 300; c.height = 400;
          const g = c.getContext('2d'); g.fillStyle = '#c33'; g.fillRect(0, 0, 300, 400);
          c.toBlob(b => {
            const data = new DataTransfer();
            data.items.add(new File([b], 'page.png', {type: 'image/png'}));
            window.scanInput.files = data.files;
            window.scanInput.dispatchEvent(new Event('change'));
          }, 'image/png');
        """)
        wait_for(lambda: script("return !!document.querySelector('.sd-scan .sd-pages figure')"))
        assert script("const d=document.querySelector('.sd-scan');return d.open && d.offsetWidth<=innerWidth")
        script("document.querySelector('.sd-scan figcaption button').click()")
        script("document.querySelector('.sd-scan [data-import]').click()")
        wait_for(lambda: script("return window.scanned !== null"))
        assert script("return window.scanned") == [[400, 300, 255, 216]], script("return window.scanned")
        print("PASS camera scan page, turn and JPEG", width, flush=True)

        # Offline worker and share target: a shared file waits for the app.
        wait_for(lambda: script("return !!navigator.serviceWorker.controller"), timeout=30)
        script("""
          window.shareDone = null;
          const f = new FormData();
          f.append('files', new File(['%PDF-share'], 'shared.pdf', {type: 'application/pdf'}));
          fetch('share', {method: 'POST', body: f, redirect: 'manual'}).then(async () => {
            const c = await caches.open('smartdocs-share');
            const keys = await c.keys();
            const res = keys.length ? await c.match(keys[0]) : null;
            window.shareDone = [keys.length, res && decodeURIComponent(res.headers.get('x-name'))];
          }).catch(e => window.shareDone = ['error', String(e)]);
        """)
        wait_for(lambda: script("return window.shareDone !== null"))
        assert script("return window.shareDone") == [1, "shared.pdf"], script("return window.shareDone")
        print("PASS service worker and share target", width, flush=True)

        # Web Crypto SDEC v1 backup encryption: roundtrip, wrong passphrase & tamper rejection.
        script("""
          window.cryptoCheck = null;
          (async () => {
            const plain = new TextEncoder().encode('SmartDocs-secret-payload-2026');
            const enc = await window.smartdocsEncrypt(plain, 'StrongPass#2026');
            const dec = await window.smartdocsDecrypt(enc, 'StrongPass#2026');
            const roundtripOk = new TextDecoder().decode(dec) === 'SmartDocs-secret-payload-2026';
            let wrongRejected = false;
            try { await window.smartdocsDecrypt(enc, 'WrongPass#0000'); } catch (_) { wrongRejected = true; }
            const tampered = new Uint8Array(enc);
            tampered[tampered.length - 5] ^= 1;
            let tamperRejected = false;
            try { await window.smartdocsDecrypt(tampered, 'StrongPass#2026'); } catch (_) { tamperRejected = true; }
            const badHeader = new Uint8Array(enc);
            badHeader[12] ^= 1;
            let aadRejected = false;
            try { await window.smartdocsDecrypt(badHeader, 'StrongPass#2026'); } catch (_) { aadRejected = true; }
            const nativeB64 = 'U0RFQwEAACcQAAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaG8wk2sI+5e1dV3/eawSihqg+8d2mjuvp6zKVW+pnhJN3htr3NY6+fIOgQyZpapeCGN2VC38=';
            const nativeBytes = Uint8Array.from(atob(nativeB64), c => c.charCodeAt(0));
            const nativePlain = new TextDecoder().decode(await window.smartdocsDecrypt(nativeBytes, 'NativeToWeb#2026'));
            const nativeInteropOk = nativePlain === 'RAR SmartDocs Native->Web SDEC v1 OK';
            window.cryptoCheck = [roundtripOk, wrongRejected, tamperRejected, aadRejected, nativeInteropOk];
          })().catch(e => window.cryptoCheck = ['error', String(e)]);
        """)
        wait_for(lambda: script("return window.cryptoCheck !== null"))
        assert script("return window.cryptoCheck") == [True, True, True, True, True], script("return window.cryptoCheck")
        print("PASS Web Crypto AES-256-GCM backup encryption, AAD, tamper & Native->Web SDEC interop", width, flush=True)

        # A batch must keep going while the app is hidden (minimized, screen off):
        # smartdocsYield rests on a MessageChannel, not on timers that Chrome slows
        # in hidden pages; keepWorking holds a Web Lock (and a wake lock when the
        # browser allows one); canvas encoding avoids idle-time toBlob while hidden.
        script("""
          window.hiddenCheck = null;
          (async () => {
            window.smartdocsKeepWorking(true);
            await new Promise((r) => setTimeout(r, 300));
            const held = await navigator.locks.query();
            const lockHeld = held.held.some((l) => l.name === 'smartdocs-work');
            const state = window.smartdocsKeepWorkingState();
            window.smartdocsKeepWorking(false);
            await new Promise((r) => setTimeout(r, 100));
            const after = await navigator.locks.query();
            const lockFreed = !after.held.some((l) => l.name === 'smartdocs-work');
            // Wait until this tab is hidden, then time 300 rests.
            // (Old headless shells never hide a tab: give up waiting after 4 s.)
            if (document.visibilityState !== 'hidden') {
              await new Promise((r) => {
                document.addEventListener('visibilitychange', r, { once: true });
                setTimeout(r, 4000);
              });
            }
            const hidden = window.smartdocsPageHidden();
            let t = performance.now();
            for (let i = 0; i < 300; i++) await window.smartdocsYield();
            const yieldMs = performance.now() - t;
            t = performance.now();
            for (let i = 0; i < 3; i++) await new Promise((r) => setTimeout(r, 0));
            const timerMs = performance.now() - t;
            window.hiddenCheck = { lockHeld, on: state.on, lockFreed, hidden, yieldMs, timerMs };
          })().catch(e => window.hiddenCheck = { error: String(e) });
        """)
        original = command(root + "/window")
        command(root + "/window/new", {"type": "tab"})
        other = [h for h in command(root + "/window/handles") if h != original][0]
        command(root + "/window", {"handle": other})
        command(root + "/url", {"url": "about:blank"})
        time.sleep(6)
        urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:9515" + root + "/window",
                               method="DELETE"), timeout=15).close()
        command(root + "/window", {"handle": original})
        wait_for(lambda: script("return window.hiddenCheck !== null"), 20)
        hidden_check = script("return window.hiddenCheck")
        print("hidden check", hidden_check, flush=True)
        assert hidden_check.get("lockHeld") and hidden_check.get("on") and hidden_check.get("lockFreed"), hidden_check
        assert hidden_check["yieldMs"] < 1500, hidden_check
        print("PASS keep working while hidden: Web Lock, untimed rests (tab hidden: %s)"
              % hidden_check.get("hidden"), width, flush=True)

        # Live update manifest + safe Clear Cache & Reload (keeps smartdocs-share, marks What's new pending).
        script("""
          window.updateCheck = null;
          (async () => {
            const vRes = await fetch('version.json?t=' + Date.now(), { cache: 'no-store' });
            const vJson = vRes.ok ? await vRes.json() : null;
            await window.smartdocsClearCacheAndReload(true);
            const keys = await caches.keys();
            const pending = localStorage.getItem('smartdocs.whats_new.pending');
            localStorage.removeItem('smartdocs.whats_new.pending');
            window.updateCheck = [
              Boolean(vJson && vJson.version),
              !keys.includes('smartdocs-app-v1'),
              keys.includes('smartdocs-share'),
              pending === '1',
            ];
          })().catch(e => window.updateCheck = ['error', String(e)]);
        """)
        wait_for(lambda: script("return window.updateCheck !== null"))
        assert script("return window.updateCheck") == [True, True, True, True], script("return window.updateCheck")
        print("PASS version.json and safe Clear Cache & Reload", width, flush=True)
    finally:
        urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:9515" + root, method="DELETE"),timeout=15).close()


if __name__ == "__main__":
    build = pathlib.Path("build/web").resolve()
    assert (build / "main.dart.js").exists()
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(build))
    with http.server.ThreadingHTTPServer(("127.0.0.1", 8123), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        with tempfile.TemporaryDirectory() as tmp:
            driver = subprocess.Popen(["chromedriver", "--port=9515"], cwd=tmp)
            try:
                # ChromeDriver can take a few seconds to listen on a busy runner.
                def driver_ready():
                    try:
                        with urllib.request.urlopen("http://127.0.0.1:9515/status", timeout=2) as r:
                            return json.load(r)["value"].get("ready", False)
                    except OSError:
                        return False
                wait_for(driver_ready, timeout=30)
                for w in [360, 1440]:
                    check(w)
            finally:
                driver.terminate()
                driver.wait(timeout=10)
                server.shutdown()
