import { convertV4MiniflareOptions, Miniflare } from 'miniflare';
import { readFileSync } from 'node:fs';

const FILES = ['rooms/worker.js', 'src/pass.js']; // The first one is where it starts.

/** The rooms on this PC, run by the same engine that Cloudflare uses. For "npm start" and the tests. */
export async function startRooms({ secret, host = '127.0.0.1', port = 0 }) {
  const rooms = new Miniflare(convertV4MiniflareOptions({
    name: 'rooms', compatibilityDate: '2026-12-01', host, port, cf: false,
    modules: FILES.map((path) => ({ type: 'ESModule', path, contents: readFileSync(new URL(`../${path}`, import.meta.url), 'utf8') })),
    durableObjects: { ROOMS: { className: 'Room', useSQLite: true } }, bindings: { ROOMS_SECRET: secret },
  }));
  const url = await rooms.ready;
  return { url: `http://127.0.0.1:${url.port}`, port: Number(url.port), close: () => rooms.dispose() };
}
