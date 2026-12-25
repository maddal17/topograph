#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function parseArgs(argv) {
  const args = { theme: 'light', json: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--dir' || a === '-d') args.dir = argv[++i];
    else if (a === '--input' || a === '-i') args.input = argv[++i];
    else if (a === '--view' || a === '-v') args.view = argv[++i];
    else if (a === '--output' || a === '-o') args.output = argv[++i];
    else if (a === '--all-views-dir') args.allViewsDir = argv[++i];
    else if (a === '--theme') args.theme = argv[++i];
    else if (a === '--json') args.json = true;
  }
  return args;
}

function findProjectRoot(startDir) {
  let cur = path.resolve(startDir);
  for (let i = 0; i < 3; i++) {
    if (fs.existsSync(path.join(cur, 'likec4.config.json'))) return cur;
    const parent = path.dirname(cur);
    if (parent === cur) break;
    cur = parent;
  }
  return path.resolve(startDir);
}

function collectC4Files(rootDir) {
  const results = [];
  const skip = new Set(['.git', 'node_modules', 'dist', 'rendered']);
  function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (skip.has(entry.name)) continue;
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (/\.(c4|likec4)$/i.test(entry.name)) {
        results.push({
          path: path.relative(rootDir, full).replace(/\\/g, '/'),
          content: fs.readFileSync(full, 'utf8'),
        });
      }
    }
  }
  walk(rootDir);
  results.sort((a, b) => a.path.localeCompare(b.path));
  return results;
}

function loadEngine() {
  const engineCode = fs.readFileSync(path.join(__dirname, 'likec4-engine.min.js'), 'utf8');
  const rendererCode = fs.readFileSync(path.join(__dirname, 'likec4-svg-renderer.js'), 'utf8');
  const sandbox = {
    window: {}, self: {}, globalThis: {},
    console, setTimeout, clearTimeout, setInterval, clearInterval, queueMicrotask,
    URL, URLSearchParams, TextEncoder, TextDecoder, WebAssembly, Uint8Array, ArrayBuffer, DataView,
    Promise, Map, Set, WeakMap, WeakSet, Symbol, Proxy, Reflect, Error, TypeError, RangeError,
    AbortController, AbortSignal, Blob, DOMException, Event, EventTarget, Response, Request, Headers,
    performance, crypto, atob, btoa, fetch, structuredClone, navigator: { userAgent: 'Safari' },
  };
  sandbox.window = sandbox;
  sandbox.self = sandbox;
  sandbox.globalThis = sandbox;
  vm.runInNewContext(engineCode, sandbox, { filename: 'likec4-engine.min.js' });
  vm.runInNewContext(rendererCode, sandbox, { filename: 'likec4-svg-renderer.js' });
  return sandbox;
}

function safeFileName(viewId) {
  return String(viewId).replace(/[^a-zA-Z0-9._-]+/g, '-').replace(/_/g, '-').toLowerCase();
}

const args = parseArgs(process.argv.slice(2));
const rootDir = args.dir
  ? path.resolve(args.dir)
  : (args.input ? findProjectRoot(path.dirname(path.resolve(args.input))) : process.cwd());

const files = collectC4Files(rootDir);
if (files.length === 0) {
  console.error(JSON.stringify({ ok: false, error: `No .c4/.likec4 files found in ${rootDir}` }));
  process.exit(1);
}

const t0 = performance.now();
const sandbox = loadEngine();
const compiled = await sandbox.TopographLikeC4Engine.compileLikeC4Files(files);
const durationMs = Math.round(performance.now() - t0);

if (compiled.diagnostics.length > 0) {
  const errPayload = { ok: false, diagnostics: compiled.diagnostics, renderDurationMs: durationMs };
  if (args.json) console.log(JSON.stringify(errPayload, null, 2));
  else for (const d of compiled.diagnostics) console.error(`${d.file}:${d.line}:${d.column}: ${d.message}`);
  process.exit(2);
}

if (args.allViewsDir) {
  fs.mkdirSync(args.allViewsDir, { recursive: true });
  const outputs = [];
  for (const diag of compiled.diagrams) {
    const rendered = sandbox.TopographLikeC4Renderer.renderLikeC4DiagramToSVG(diag, {
      theme: args.theme,
      includeHeader: true,
      includeBackground: true,
    });
    const outFile = path.join(args.allViewsDir, `${safeFileName(diag.id)}.svg`);
    fs.writeFileSync(outFile, rendered.svg, 'utf8');
    outputs.push({ id: diag.id, title: diag.title, file: outFile, width: rendered.width, height: rendered.height, bytes: Buffer.byteLength(rendered.svg, 'utf8') });
  }
  const summary = { ok: true, diagnostics: [], viewCount: outputs.length, renderDurationMs: durationMs, views: outputs };
  if (args.json) console.log(JSON.stringify(summary, null, 2));
  else console.log(`Rendered ${outputs.length} LikeC4 views to ${args.allViewsDir} in ${durationMs}ms`);
  process.exit(0);
}

const chosen = args.view
  ? compiled.diagrams.find(d => d.id === args.view)
  : (compiled.diagrams.find(d => d.id === 'index') || compiled.diagrams[0]);

if (!chosen) {
  console.error(`View not found: ${args.view || '(default)'}. Available: ${compiled.diagrams.map(d => d.id).join(', ')}`);
  process.exit(1);
}

const rendered = sandbox.TopographLikeC4Renderer.renderLikeC4DiagramToSVG(chosen, {
  theme: args.theme,
  includeHeader: true,
  includeBackground: true,
});

if (args.output && args.output !== '-') {
  fs.mkdirSync(path.dirname(path.resolve(args.output)), { recursive: true });
  fs.writeFileSync(args.output, rendered.svg, 'utf8');
  const payload = {
    ok: true,
    view: chosen.id,
    title: chosen.title,
    outputPath: path.resolve(args.output),
    pixelWidth: rendered.width,
    pixelHeight: rendered.height,
    bytes: Buffer.byteLength(rendered.svg, 'utf8'),
    renderDurationMs: durationMs,
    viewIds: compiled.diagrams.map(d => d.id),
  };
  if (args.json) console.log(JSON.stringify(payload, null, 2));
  else console.log(`Rendered ${chosen.id} -> ${args.output} (${rendered.width}x${rendered.height})`);
} else {
  process.stdout.write(rendered.svg);
}
