// The live rooms, on Cloudflare. Every player has one, the front door of their own world:
// - their phone stays connected to it while they play, so an invite reaches them at once;
// - friends who visit connect to it too, and it passes the game's messages between the phones.
// It stores nothing. Whoever comes in shows a pass that the API has signed (src/pass.js).
import { DurableObject } from 'cloudflare:workers';
import { readPass } from '../src/pass.js';

const MOST_VISITORS = 3;
/** How long visitors wait when the host's phone loses its connection. */
const HOST_AWAY_MS = 30_000;
const MOST_MESSAGES_PER_S = 60;
const MOST_BYTES = 64 * 1024;
/**
 * Close code of every goodbye. Just before it, a message says why, because that always arrives at once.
 * A host who closes their world hangs up with this too. After any other code they may come back.
 */
const GOODBYE = 4000;
/** A phone says "ping" every 20 seconds. One that has been quiet for this long is not there any more. */
const QUIET_MS = 60_000;
const HOST_REASONS = ['silent', 'host_left', 'update_needed'];

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === '/health') return Response.json({ ok: true, ready: Boolean(env.ROOMS_SECRET) });
    const claims = await readPass((request.headers.get('authorization') ?? '').replace(/^Bearer /, ''), env.ROOMS_SECRET);
    const room = (code) => env.ROOMS.get(env.ROOMS.idFromName(String(code)));
    if (pathname === '/room') {
      if (request.headers.get('upgrade')?.toLowerCase() !== 'websocket') return new Response('This address is for the game.', { status: 426 });
      if (claims?.role !== 'owner' && claims?.role !== 'visitor') return sayGoodbye('bad_pass');
      return room(claims.room).fetch(new Request(request, { headers: { upgrade: 'websocket', 'x-claims': encodeURIComponent(JSON.stringify(claims)) } }));
    }
    if (claims?.role !== 'api' || request.method !== 'POST') return new Response('Not allowed.', { status: 403 });
    const body = await request.json();
    switch (pathname) {
      case '/tell':
        return Response.json({ state: await room(body.room).tell(body.event) });
      case '/status':
        return Response.json(Object.fromEntries(await Promise.all(body.rooms.map(async (code) => [code, await room(code).status()]))));
      case '/drop':
        return Response.json({ dropped: await room(body.room).drop(body.visitor) });
      default:
        return new Response('Not found.', { status: 404 });
    }
  },
};

/** Lets somebody in only to tell them why they cannot stay: a refused connection would not say. */
function sayGoodbye(reason) {
  const [client, server] = Object.values(new WebSocketPair());
  server.accept();
  hangUp(server, reason);
  return new Response(null, { status: 101, webSocket: client });
}

function hangUp(socket, reason) {
  send(socket, { event: 'goodbye', reason });
  try {
    socket.close(GOODBYE, reason);
  } catch { /* It was closed already. */ }
}

function send(socket, message) {
  try {
    socket.send(typeof message === 'string' || message instanceof ArrayBuffer || ArrayBuffer.isView(message) ? message : JSON.stringify(message));
  } catch { /* It is just closing. */ }
}

export class Room extends DurableObject {
  /** Socket -> who it is. Kept with the socket as well, because a quiet room is taken out of memory. */
  #known = new WeakMap();
  #heat = new WeakMap();
  #lastId = 0;

  constructor(ctx, env) {
    super(ctx, env);
    // Answered without waking the room, so a player who hunts alone costs next to nothing.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
  }

  async fetch(request) {
    const claims = JSON.parse(decodeURIComponent(request.headers.get('x-claims')));
    const owner = this.#owner();
    const visitors = this.#visitors();
    if (claims.role === 'visitor') {
      const others = visitors.filter((socket) => this.#who(socket).code !== claims.code);
      if (!owner && !visitors.length) return sayGoodbye('host_left');
      if (others.length >= MOST_VISITORS) return sayGoodbye('room_full');
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, [claims.role]);
    if (claims.role === 'owner') await this.#welcomeOwner(server, claims, owner, visitors);
    else this.#welcomeVisitor(server, claims, owner, visitors);
    return new Response(null, { status: 101, webSocket: client });
  }

  async #welcomeOwner(socket, { name, level, session }, before, visitors) {
    this.#remember(socket, { role: 'owner', name, level, session, busy: false, since: Date.now() });
    // The same phone comes back after losing its connection. Another phone takes over.
    if (before) this.#close(before, this.#who(before).session === session ? 'replaced' : 'played_elsewhere');
    if (visitors.length) await this.ctx.storage.deleteAlarm();
    send(socket, { event: 'hello', visitors: visitors.map((visitor) => this.#card(visitor)) });
    for (const visitor of visitors) send(visitor, { event: 'host', here: true });
  }

  #welcomeVisitor(socket, { code, name, level, host }, owner, visitors) {
    const ids = visitors.map((visitor) => this.#who(visitor).id);
    this.#lastId = Math.max(this.#lastId, ...ids) % 60_000 + 1;
    for (const visitor of visitors) if (this.#who(visitor).code === code) this.#dismiss(visitor, 'replaced');
    this.#remember(socket, { role: 'visitor', id: this.#lastId, code, name, level });
    send(socket, { event: 'hello', id: this.#lastId, host, here: Boolean(owner) });
    if (owner) send(owner, { event: 'arrived', ...this.#card(socket) });
  }

  webSocketMessage(socket, message) {
    const who = this.#who(socket);
    if (who.gone) return;
    if (this.#isTooMuch(socket, message)) {
      this.#dismiss(socket, 'too_fast');
    } else if (typeof message === 'string') {
      if (who.role === 'owner') this.#obey(socket, message);
    } else if (who.role === 'owner') {
      this.#handOut(message);
    } else {
      const owner = this.#owner();
      if (!owner) return;
      const out = new Uint8Array(2 + message.byteLength);
      new DataView(out.buffer).setUint16(0, who.id, true);
      out.set(new Uint8Array(message), 2);
      send(owner, out);
    }
  }

  /** What the host sends holds a part for every visitor: their id (2 bytes), its size (4) and the messages. */
  #handOut(message) {
    const view = new DataView(message);
    const visitors = new Map(this.#visitors().map((socket) => [this.#who(socket).id, socket]));
    for (let at = 0; at + 6 <= message.byteLength;) {
      const size = view.getUint32(at + 2, true);
      const end = at + 6 + size;
      if (end > message.byteLength) return;
      const visitor = visitors.get(view.getUint16(at, true));
      if (visitor) send(visitor, message.slice(at + 6, end));
      at = end;
    }
  }

  #obey(socket, message) {
    let order;
    try {
      order = JSON.parse(message);
    } catch {
      return;
    }
    if (order.do === 'busy') {
      this.#remember(socket, { ...this.#who(socket), busy: Boolean(order.value) });
    } else if (order.do === 'drop' && HOST_REASONS.includes(order.reason)) {
      for (const visitor of this.#visitors()) {
        if (order.id === undefined || this.#who(visitor).id === order.id) this.#dismiss(visitor, order.reason);
      }
    }
  }

  async webSocketClose(socket, code) {
    try {
      socket.close(1000); // Completes the goodbye, or the phone would wait for it.
    } catch { /* It was cut off. */ }
    const who = this.#who(socket);
    if (who.gone) return;
    this.#remember(socket, { ...who, gone: true });
    if (who.role === 'owner' && code === GOODBYE) this.alarm();
    else await this.#left(who);
  }

  async webSocketError(socket) {
    await this.webSocketClose(socket);
  }

  /** The host will not come back, or not in time. */
  alarm() {
    if (!this.#owner()) for (const visitor of this.#visitors()) this.#dismiss(visitor, 'host_left');
  }

  // --- For the API -------------------------------------------------------------------------------------

  /** Sends the owner's phone an event. Returns the same as status(). */
  tell(event) {
    const owner = this.#owner();
    if (owner) send(owner, event);
    return this.status();
  }

  /** "home": playing in their own world. "visiting": in somebody else's. "away": not playing. */
  status() {
    const owner = this.#owner();
    if (!owner) return 'away';
    const { since, busy } = this.#who(owner);
    const heard = this.ctx.getWebSocketAutoResponseTimestamp(owner)?.getTime() ?? since;
    if (Date.now() - Math.max(heard, since) > QUIET_MS) return 'away';
    return busy ? 'visiting' : 'home';
  }

  drop(code) {
    const found = this.#visitors().filter((socket) => this.#who(socket).code === code);
    for (const visitor of found) this.#dismiss(visitor, 'sent_home');
    return found.length > 0;
  }

  // --- Who is here --------------------------------------------------------------------------------------

  #open(role) {
    return this.ctx.getWebSockets(role).filter((socket) => socket.readyState === WebSocket.OPEN && !this.#who(socket)?.gone);
  }

  #owner() {
    return this.#open('owner')[0];
  }

  #visitors() {
    return this.#open('visitor');
  }

  #who(socket) {
    if (!this.#known.has(socket)) this.#known.set(socket, socket.deserializeAttachment());
    return this.#known.get(socket);
  }

  #remember(socket, who) {
    this.#known.set(socket, who);
    socket.serializeAttachment(who);
  }

  /** What the host may know about a visitor. */
  #card(socket) {
    const { id, code, name, level } = this.#who(socket);
    return { id, code, name, level };
  }

  #close(socket, reason) {
    this.#remember(socket, { ...this.#who(socket), gone: true });
    hangUp(socket, reason);
  }

  #dismiss(socket, reason) {
    const who = this.#who(socket);
    this.#close(socket, reason);
    return this.#left(who);
  }

  async #left(who) {
    const owner = this.#owner();
    if (who.role === 'visitor') {
      if (owner) send(owner, { event: 'left', id: who.id });
    } else if (!owner && this.#visitors().length) {
      for (const visitor of this.#visitors()) send(visitor, { event: 'host', here: false });
      await this.ctx.storage.setAlarm(Date.now() + HOST_AWAY_MS);
    }
  }

  /** One phone gone wild must not use up the free messages of everybody. */
  #isTooMuch(socket, message) {
    const second = Math.floor(Date.now() / 1000);
    const heat = this.#heat.get(socket);
    const count = heat?.second === second ? heat.count + 1 : 1;
    this.#heat.set(socket, { second, count });
    return count > MOST_MESSAGES_PER_S || (message.byteLength ?? message.length) > MOST_BYTES;
  }
}
