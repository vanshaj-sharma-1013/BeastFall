import { signPass } from './pass.js';

/** Cloudflare turns away programs that do not say what they are. */
export const CALLER = { 'user-agent': 'Mozilla/5.0 (compatible; Beastfall-API/1.0)' };

/**
 * How the API talks to the live rooms (rooms/worker.js). When they do not answer, friends and invites
 * still work: a player then sees an invite when they open their friends list.
 * @param address where this API reaches the rooms
 * @param secret  the key both sides know
 * @param shown   func(request) -> the address for phones, when that is another one
 */
export function roomsAt({ address, secret, shown = () => address, log = console.error }) {
  async function call(path, body, otherwise) {
    try {
      const answer = await fetch(address + path, {
        method: 'POST', body: JSON.stringify(body), signal: AbortSignal.timeout(5000),
        headers: { ...CALLER, authorization: `Bearer ${await signPass({ role: 'api' }, secret)}`, 'content-type': 'application/json' },
      });
      if (!answer.ok) throw new Error(`The rooms answered ${answer.status} to ${path}.`);
      return await answer.json();
    } catch (error) {
      log(error);
      return otherwise;
    }
  }
  return {
    /** A phone needs these two to get into a room. */
    async pass(request, claims) {
      return { url: `${shown(request).replace(/^http/, 'ws')}/room`, pass: await signPass(claims, secret) };
    },
    /** Tells a player's phone something. Returns "home", "visiting" or "away". */
    tell: async (code, event) => (await call('/tell', { room: code, event }, { state: 'away' })).state,
    status: (codes) => (codes.length ? call('/status', { rooms: codes }, {}) : {}),
    drop: (code, visitor) => call('/drop', { room: code, visitor }, {}),
    /** Whether they answer and know the same key. */
    work: async () => Boolean(await call('/status', { rooms: [] }, null)),
  };
}
