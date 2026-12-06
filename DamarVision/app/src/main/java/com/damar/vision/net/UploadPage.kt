package com.damar.vision.net

/** The single page served at `/`. Reads the access token from its own URL and sends it with each call. */
internal object UploadPage {
    val HTML = """
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Damar Vision – model upload</title>
<style>
  :root { --bg:#0b0f12; --panel:#101418; --line:#2a333c; --text:#e5e7eb; --muted:#9ca3af; --accent:#34d399; --bad:#f87171; }
  * { box-sizing: border-box; }
  body { margin:0; background:var(--bg); color:var(--text); font:15px/1.5 system-ui, -apple-system, Segoe UI, Roboto, sans-serif; }
  main { max-width:720px; margin:40px auto; padding:0 20px; }
  h1 { font-size:22px; margin:0 0 4px; }
  h1 span { color:var(--accent); }
  p.sub { color:var(--muted); margin:0 0 24px; }
  #drop { display:block; border:2px dashed var(--line); border-radius:14px; background:var(--panel); padding:44px 20px;
          text-align:center; cursor:pointer; transition:border-color .15s, background .15s; }
  #drop.over { border-color:var(--accent); background:#0f2a20; }
  #drop strong { color:var(--accent); }
  #drop small { display:block; color:var(--muted); margin-top:6px; }
  input[type=file] { display:none; }
  ul { list-style:none; padding:0; margin:0; }
  .uploads li { background:var(--panel); border:1px solid var(--line); border-radius:10px; padding:10px 14px; margin-top:10px; }
  .row { display:flex; justify-content:space-between; gap:12px; }
  .bar { height:6px; background:#1f262d; border-radius:3px; margin-top:8px; overflow:hidden; }
  .bar i { display:block; height:100%; width:0; background:var(--accent); transition:width .1s; }
  .err { color:var(--bad); } .ok { color:var(--accent); } .muted { color:var(--muted); }
  h2 { font-size:14px; text-transform:uppercase; letter-spacing:.06em; color:var(--accent); margin:32px 0 8px; }
  .models li { display:flex; justify-content:space-between; padding:8px 2px; border-bottom:1px solid var(--line); font-family:ui-monospace, monospace; font-size:13px; }
</style>
</head>
<body>
<main>
  <h1>Damar <span>Vision</span></h1>
  <p class="sub">Send YOLO models to the phone. They appear in the app's model list right after upload.</p>
  <label id="drop" for="file">
    <strong>Drop .tflite files here</strong> or click to choose
    <small>Add class names with a .txt file of the same name (one class per line)</small>
  </label>
  <input id="file" type="file" multiple accept=".tflite,.lite,.txt">
  <ul class="uploads" id="uploads"></ul>
  <h2>On the phone</h2>
  <ul class="models" id="models"><li class="muted">Loading…</li></ul>
</main>
<script>
  const token = new URLSearchParams(location.search).get('t') || '';
  const api = (path, extra) => path + '?t=' + encodeURIComponent(token) + (extra || '');
  const fmt = n => n < 1048576 ? (n / 1024).toFixed(0) + ' KB' : (n / 1048576).toFixed(1) + ' MB';
  const drop = document.getElementById('drop');
  const picker = document.getElementById('file');

  function el(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text) e.textContent = text; return e; }

  async function refresh() {
    const list = document.getElementById('models');
    try {
      const res = await fetch(api('/api/models'));
      if (!res.ok) throw new Error(await res.text());
      const files = await res.json();
      list.replaceChildren();
      if (!files.length) list.append(el('li', 'muted', 'No uploaded models yet'));
      for (const f of files) {
        const li = el('li');
        li.append(el('span', '', f.name), el('span', 'muted', fmt(f.size)));
        list.append(li);
      }
    } catch (e) {
      list.replaceChildren(el('li', 'err', 'Cannot reach the phone: ' + e.message));
    }
  }

  function upload(file) {
    const li = el('li');
    const row = el('div', 'row');
    const status = el('span', 'muted', 'waiting');
    row.append(el('span', '', file.name + ' · ' + fmt(file.size)), status);
    const bar = el('div', 'bar'); const fill = el('i'); bar.append(fill);
    li.append(row, bar);
    document.getElementById('uploads').prepend(li);
    return new Promise(resolve => {
      const xhr = new XMLHttpRequest();
      xhr.open('POST', api('/api/upload', '&name=' + encodeURIComponent(file.name)));
      xhr.upload.onprogress = e => {
        if (e.lengthComputable) { fill.style.width = (100 * e.loaded / e.total) + '%'; status.textContent = Math.round(100 * e.loaded / e.total) + '%'; }
      };
      xhr.onload = () => {
        let msg = xhr.responseText;
        try { const j = JSON.parse(xhr.responseText); msg = j.ok ? 'done' : j.error; } catch (_) {}
        const ok = xhr.status === 200;
        status.textContent = ok ? 'done' : msg; status.className = ok ? 'ok' : 'err';
        if (ok) fill.style.width = '100%';
        resolve();
      };
      xhr.onerror = () => { status.textContent = 'connection lost'; status.className = 'err'; resolve(); };
      xhr.send(file);
    });
  }

  async function send(files) {
    for (const f of files) await upload(f); // one at a time keeps the phone's disk and Wi-Fi happy
    refresh();
  }

  ['dragenter', 'dragover'].forEach(t => drop.addEventListener(t, e => { e.preventDefault(); drop.classList.add('over'); }));
  ['dragleave', 'drop'].forEach(t => drop.addEventListener(t, e => { e.preventDefault(); drop.classList.remove('over'); }));
  drop.addEventListener('drop', e => send([...e.dataTransfer.files]));
  picker.addEventListener('change', () => { send([...picker.files]); picker.value = ''; });
  window.addEventListener('dragover', e => e.preventDefault());
  window.addEventListener('drop', e => e.preventDefault());
  refresh();
</script>
</body>
</html>
""".trimIndent()
}
