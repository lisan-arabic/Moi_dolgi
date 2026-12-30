let extractFn = null;
async function buf(u) { const r = await fetch(u); if (!r.ok) throw new Error(u + ' ' + r.status); return r.arrayBuffer(); }
async function boot() {
  try {
    const py = await loadPyodide({ indexURL: './', packageBaseUrl: './', stdout: (s) => Native.log(s), stderr: (s) => Native.log(s) });
    const cfg = JSON.parse(await (await fetch('config.json')).text());
    for (const w of cfg.wheels) {
      py.FS.writeFile('/' + w.split('/').pop(), new Uint8Array(await buf(w)));
      py.runPython('import sys; sys.path.insert(0, "/' + w.split('/').pop() + '")');
    }
    py.FS.writeFile('/home/pyodide/engine.py', await (await fetch('engine.py')).text());
    const ver = py.runPython('import engine; engine.VERSION');
    extractFn = py.globals.get('engine').extract;
    Native.ready(true, String(ver));
  } catch (e) { Native.ready(false, String(e && e.message || e).slice(-800)); }
}
function run(id, url, opts) {
  setTimeout(() => {
    let r;
    try { r = extractFn(url, opts); } catch (e) { r = JSON.stringify({ ok: false, error: String(e).slice(-600) }); }
    Native.result(id, r);
  }, 0);
}
boot();
