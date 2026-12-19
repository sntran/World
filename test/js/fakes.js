// A fake VM and a fake R2 bucket for the tests of handler.js and mcp.js.
import assert from 'node:assert/strict';

export const HASH = '0123456789abcdef0123456789abcdef';

// The blueprints of the fake VM.
export const BLUEPRINTS = [{ name: 'box', doc: 'A box.', options: [{ name: 'size', type: 'float', default: 1, unit: 'm' }] }];

// A bucket in memory, with the API of R2 that handler.js and order_store.js use.
// clock(): the upload time of a put (ms).
export function bucket({ clock = () => Date.now() } = {}) {
  const items = new Map();
  const types = new Map();
  const uploaded = new Map();
  const customs = new Map();
  // The version of each key, its ETag for a put with onlyIf (as R2).
  const versions = new Map();
  return {
    items,
    async get(key) {
      if (!items.has(key)) return null;
      const bytes = items.get(key);
      return {
        httpEtag: `"${key.length}-${bytes.byteLength}"`,
        etag: `v${versions.get(key)}`,
        body: bytes,
        uploaded: uploaded.get(key),
        httpMetadata: { contentType: types.get(key) },
        customMetadata: customs.get(key),
        async arrayBuffer() { return bytes.slice().buffer; },
        async json() { return JSON.parse(new TextDecoder().decode(bytes)); },
        async text() { return new TextDecoder().decode(bytes); },
      };
    },
    async put(key, value, options) {
      const only = options?.onlyIf;
      if (only?.etagMatches && `v${versions.get(key)}` !== only.etagMatches) return null;
      if (only?.etagDoesNotMatch === '*' && items.has(key)) return null;
      items.set(key, typeof value === 'string' ? new TextEncoder().encode(value) : new Uint8Array(value));
      versions.set(key, (versions.get(key) ?? 0) + 1);
      uploaded.set(key, new Date(clock()));
      if (options?.customMetadata) customs.set(key, options.customMetadata);
      if (options) types.set(key, options.httpMetadata?.contentType);
      return { etag: `v${versions.get(key)}` };
    },
    async head(key) {
      return items.has(key) ? {} : null;
    },
    async delete(key) {
      items.delete(key);
      uploaded.delete(key);
    },
    // The keys in their order, `limit` of them after the cursor (the index of the next key).
    async list({ limit = 1000, cursor, prefix = '', include = [], startAfter = '' } = {}) {
      const keys = [...items.keys()].filter((k) => k.startsWith(prefix) && k > startAfter).sort();
      const start = Number(cursor ?? 0);
      const page = keys.slice(start, start + limit);
      const objects = page.map((key) => ({
        key,
        size: items.get(key).byteLength,
        uploaded: uploaded.get(key),
        etag: `v${versions.get(key)}`,
        ...(include.includes('customMetadata') ? { customMetadata: customs.get(key) ?? {} } : {}),
      }));
      const truncated = start + limit < keys.length;
      return { objects, truncated, cursor: truncated ? String(start + limit) : undefined };
    },
    types,
    uploaded,
    customs,
  };
}

// A VM that checks an order with a blueprint "box", keeps the orders of
// /orders (by their hash), answers /mcp, and counts the builds.
// The hash of a set with an atlas that the fake VM has.
export const SET = 'c'.repeat(32);

export function vm() {
  const calls = [];
  const orders = new Map();
  const fn = async (request, hash) => {
    const url = new URL(request.url);
    calls.push(url.pathname + url.search);
    fn.last = request;
    // The builder of an order of /orders is its hash; of a URL /m/, the
    // SHA of the URL.
    if (url.pathname === '/build') assert.match(hash, url.searchParams.has('hash') ? new RegExp(`^${HASH}$`) : /^[0-9a-f]{64}$/);
    if (url.pathname === '/blueprints') return Response.json(BLUEPRINTS);
    // The files of a set with an atlas at a level: the fake set SET has two at far, and one at mid
    // that builds on.
    if (url.pathname === '/set') {
      const name = url.searchParams.get('name');
      if (!name.startsWith(SET)) return Response.json({ errors: [{ path: '', message: 'no such file of a set' }] }, { status: 404 });
      if (name.includes('.mid.')) return Response.json({ building: 'set' }, { status: 202, headers: { 'retry-after': '15' } });
      // (A photo of the set: in the files of the first level that has it, with the files of that level.)
      if (name.includes('.photo.')) {
        return new Response('glTF 0far.colorphoto', {
          headers: { 'x-world-files': `${SET}/0.far.glb 6,${SET}.far.color.png 9,${SET}.photo.${'ab'.repeat(32)}.jpg 5` },
        });
      }
      return new Response('glTF 0far.color', { headers: { 'x-world-files': `${SET}/0.far.glb 6,${SET}.far.color.png 9` } });
    }
    if (url.pathname === '/mcp') {
      if (request.method !== 'POST') return Response.json({ jsonrpc: '2.0', id: null, error: { code: -32000 } }, { status: 405, headers: { allow: 'POST' } });
      const message = await request.json();
      if (!('id' in message)) return new Response('', { status: 202 });
      return Response.json({ jsonrpc: '2.0', id: message.id, result: { version: request.headers.get('mcp-protocol-version') } });
    }
    // The constructions and the streams: a stream of one event.
    if (url.pathname.startsWith('/p/')) return new Response('glTF built', { headers: { 'content-type': 'model/gltf-binary', 'retry-after': '15' } });
    if (url.pathname === '/events' || url.pathname === '/census' || url.pathname.startsWith('/builds')) {
      return new Response('id: 1\ndata: {"id":1}\n\n', { headers: { 'content-type': 'text/event-stream', 'cache-control': 'no-cache' } });
    }
    if (url.searchParams.has('hash')) {
      if (!orders.has(url.searchParams.get('hash'))) return Response.json({ errors: [{ path: '', message: 'no such order' }] }, { status: 404 });
      return new Response(`${url.searchParams.get('level')} ${url.searchParams.get('file')}`);
    }
    let order;
    try {
      order = await request.json();
    } catch {
      return Response.json({ errors: [{ path: '', message: 'the body is not JSON' }] }, { status: 400 });
    }
    if (order.blueprint !== 'box') return Response.json({ errors: [{ path: 'blueprint', message: 'no' }] }, { status: 422 });
    if (url.pathname === '/check') return Response.json({ hash: HASH, order: { ...order, full: true } });
    if (url.pathname === '/orders') {
      orders.set(HASH, order);
      const origin = request.headers.get('x-world-origin');
      return Response.json({ hash: HASH, order, files: { glb: `${origin}/o/${HASH}.glb` }, replay: `${origin}/replay.html?order=${HASH}` });
    }
    if (order.joints?.bad) return Response.json({ errors: [{ path: 'joints.bad', message: 'no' }] }, { status: 422 });
    return new Response(`${url.searchParams.get('level')} ${url.searchParams.get('file')}`, { headers: { 'x-world-order': HASH } });
  };
  fn.calls = calls;
  fn.orders = orders;
  return fn;
}
