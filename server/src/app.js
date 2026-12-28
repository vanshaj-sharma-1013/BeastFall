import Fastify from 'fastify';
import { createHash, randomBytes, randomInt } from 'node:crypto';
import { onceMore, SESSION_DAYS } from './db.js';
import { addWorlds } from './worlds.js';

const LOGIN_MS = 5 * 60_000;
const SAVE_BYTES = 256 * 1024;

const newToken = () => randomBytes(32).toString('base64url');
const hash = (text) => createHash('sha256').update(text).digest('hex');

const page = (body) => `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Beastfall</title><style>body{font:20px system-ui;background:#171f1c;color:#eee;text-align:center;padding:12vh 20px}
b{display:block;font-size:52px;letter-spacing:6px;color:#f2c76b;margin:20px}button{font:inherit;padding:14px 34px;border:0;border-radius:10px;background:#f2c76b}</style>${body}</html>`;

/** The save must look like one, and MongoDB must be able to store and search it safely. */
export function saveProblem(profile) {
  const whole = (n, least) => Number.isSafeInteger(n) && n >= least;
  if (profile.schema_version !== 1) return 'bad_version';
  if (typeof profile.display_name !== 'string' || profile.display_name.length > 40) return 'bad_name';
  if (!whole(profile.level, 1) || !whole(profile.xp, 0) || !whole(profile.coins, 0) || !whole(profile.meat, 0)) return 'bad_numbers';
  if (!Array.isArray(profile.squad) || !profile.owned_warriors || typeof profile.owned_warriors !== 'object') return 'bad_warriors';
  if (!profile.squad.every((id) => typeof id === 'string' && Object.hasOwn(profile.owned_warriors, id))) return 'bad_squad';
  const keysAreSafe = (value, depth) => depth < 12 && (value === null || typeof value !== 'object'
    || Object.entries(value).every(([key, inner]) => !key.startsWith('$') && !key.includes('.') && keysAreSafe(inner, depth + 1)));
  return keysAreSafe(profile, 0) ? '' : 'bad_keys';
}

/**
 * The API. It keeps nothing in memory between two requests, because on Netlify the next one may be
 * answered by another copy: whatever has to be remembered goes into MongoDB.
 * @param db     MongoDB database
 * @param google from googleLogin(), or null when it is not set up
 * @param rooms  from roomsAt(), or null when the live rooms are not set up
 */
export async function buildApp({ db, google, rooms = null, logger = { level: 'warn' } }) {
  const app = Fastify({ logger, bodyLimit: SAVE_BYTES });
  const [users, sessions, profiles, logins, limits] = ['users', 'sessions', 'profiles', 'logins', 'limits'].map((name) => db.collection(name));
  const refuse = (reply, status, error) => reply.code(status).send({ error });

  app.setErrorHandler((error, request, reply) => {
    const status = error.statusCode ?? 500;
    if (status >= 500) request.log.error(error);
    refuse(reply, status, status >= 500 ? 'server_error' : 'bad_request');
  });
  app.setNotFoundHandler((_request, reply) => refuse(reply, 404, 'not_found'));

  /** Counts how often `who` does something. True when it is more than `most` times in so many seconds. */
  async function tooMany(what, who, most, seconds) {
    const part = Math.floor(Date.now() / 1000 / seconds);
    const { count } = await onceMore(() => limits.findOneAndUpdate({ _id: hash(`${what} ${who} ${part}`) },
      { $inc: { count: 1 }, $setOnInsert: { expires_at: new Date((part + 1) * seconds * 1000) } }, { upsert: true, returnDocument: 'after' }));
    return count > most;
  }
  /** Signing in makes something new in the database, so one address may only do it so often. */
  const slowly = {
    preHandler: async (request, reply) => {
      if (await tooMany('login', request.ip, 20, 60)) return refuse(reply, 429, 'too_many_requests');
    },
  };

  /** Finds the user with this google_id or guest_key, or makes one. */
  const userWith = async (field, value) => (await onceMore(() => users.findOneAndUpdate({ [field]: value },
    { $setOnInsert: { _id: randomBytes(12).toString('hex'), created_at: new Date() } }, { upsert: true, returnDocument: 'after' })))._id;

  async function openSession(userId) {
    const token = newToken();
    await onceMore(() => profiles.updateOne({ _id: userId }, { $setOnInsert: { revision: 0, writer: '', profile: null } }, { upsert: true }));
    await sessions.insertOne({ _id: hash(token), user_id: userId, expires_at: new Date(Date.now() + SESSION_DAYS * 86_400_000) });
    return { token, account_id: userId };
  }

  async function sessionOf(request) {
    const [kind, token] = (request.headers.authorization ?? '').split(' ');
    if (kind !== 'Bearer' || !token) return null;
    return sessions.findOne({ _id: hash(token), expires_at: { $gt: new Date() } });
  }

  const signedIn = {
    preHandler: async (request, reply) => {
      request.session = await sessionOf(request);
      if (!request.session) return refuse(reply, 401, 'session_expired');
    },
  };

  app.get('/health', async () => ({ ok: true, google: Boolean(google), rooms: rooms ? await rooms.work() : false }));

  // --- Signing in ---------------------------------------------------------------------------------

  app.post('/auth/guest', {
    ...slowly,
    schema: { body: { type: 'object', required: ['key'], properties: { key: { type: 'string', minLength: 24, maxLength: 100 } } } },
  }, async (request) => openSession(await userWith('guest_key', hash(request.body.key))));

  app.post('/auth/logout', signedIn, async (request) => {
    await sessions.deleteOne({ _id: request.session._id });
    return { ok: true };
  });

  /**
   * The game opens `url` in the browser and then asks /auth/google/poll until the player is done.
   * The database only knows fingerprints of the secrets in between: the game's login_id, the state
   * that Google sends back, and the key of the last button.
   */
  app.post('/auth/google/start', slowly, async (request, reply) => {
    if (!google) return refuse(reply, 503, 'google_not_set_up');
    const [loginId, state, nonce] = [newToken(), newToken(), newToken()];
    const code = String(randomInt(1000, 10_000));
    const guest = (await sessionOf(request))?.user_id;
    await logins.insertOne({ _id: hash(loginId), state: hash(state), nonce, code, ...(guest && { guest }), expires_at: new Date(Date.now() + LOGIN_MS) });
    return { login_id: loginId, code, url: google.url(state, nonce) };
  });

  /** Finds a login by one of its secrets, which then stops working. */
  const takeLogin = (field, secret) => logins.findOneAndUpdate({ [field]: hash(String(secret ?? '')), expires_at: { $gt: new Date() } }, { $unset: { [field]: '' } });

  app.get('/auth/google/callback', async (request, reply) => {
    reply.type('text/html').header('referrer-policy', 'no-referrer').header('cache-control', 'no-store')
      .header('content-security-policy', "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'");
    const login = google && await takeLogin('state', request.query.state);
    if (!login) return reply.code(400).send(page('<p>This login has run out. Go back to the game and try again.</p>'));
    if (typeof request.query.code !== 'string') return reply.code(400).send(page('<p>Login cancelled. Go back to the game to try again.</p>'));
    let googleId;
    try {
      googleId = await google.identify(request.query.code, login.nonce);
    } catch (error) {
      request.log.error(error);
      return reply.code(502).send(page('<p>Google login did not work. Go back to the game and try again.</p>'));
    }
    // Without this step, a login link sent by a stranger would hand them the player's account.
    const confirm = newToken();
    await logins.updateOne({ _id: login._id }, { $set: { google_id: googleId, confirm: hash(confirm) } });
    return page(`<p>Does your game show this number?</p><b>${login.code}</b>
<form method="post" action="/auth/google/confirm?key=${confirm}"><button>Yes, log me in</button></form><p>If not, close this page.</p>`);
  });

  // The button is a plain HTML form, which sends an empty form body.
  app.addContentTypeParser('application/x-www-form-urlencoded', (_request, payload, done) => {
    payload.resume();
    done(null, null);
  });

  app.post('/auth/google/confirm', async (request, reply) => {
    reply.type('text/html');
    const login = await takeLogin('confirm', request.query.key);
    if (!login) return reply.code(400).send(page('<p>This login has run out. Go back to the game and try again.</p>'));
    let userId = (await users.findOne({ google_id: login.google_id }))?._id;
    let linked = false;
    if (!userId && login.guest) {
      // First time with Google: the guest's progress becomes the Google player's progress.
      const guest = await users.updateOne({ _id: login.guest, google_id: { $exists: false } },
        { $set: { google_id: login.google_id }, $unset: { guest_key: '' } });
      linked = guest.modifiedCount === 1;
      if (linked) userId = login.guest;
    }
    userId ??= await userWith('google_id', login.google_id);
    await logins.updateOne({ _id: login._id }, { $set: { user_id: userId, linked } });
    return page('<p>You are logged in. You can go back to the game now.</p>');
  });

  app.post('/auth/google/poll', {
    schema: { body: { type: 'object', required: ['login_id'], properties: { login_id: { type: 'string', maxLength: 100 } } } },
  }, async (request, reply) => {
    const _id = hash(request.body.login_id);
    const done = await logins.findOneAndDelete({ _id, user_id: { $exists: true }, expires_at: { $gt: new Date() } });
    if (done) return { done: true, linked: done.linked, ...await openSession(done.user_id) };
    const waiting = await logins.findOne({ _id, expires_at: { $gt: new Date() } });
    return waiting ? { done: false } : refuse(reply, 410, 'login_expired');
  });

  // --- Saves ----------------------------------------------------------------------------------------

  app.get('/profile', signedIn, async (request) => {
    const save = await profiles.findOne({ _id: request.session.user_id });
    return { revision: save.revision, profile: save.profile, mine: save.writer === request.session._id };
  });

  /**
   * `base` is the revision this save was built on. When another device has saved since, the save is
   * refused instead of wiping out what happened there.
   */
  app.put('/profile', {
    ...signedIn,
    schema: { body: { type: 'object', required: ['base', 'profile'], properties: { base: { type: 'integer', minimum: 0 }, profile: { type: 'object' } } } },
  }, async (request, reply) => {
    const { base, profile } = request.body;
    const problem = saveProblem(profile);
    if (problem) return refuse(reply, 400, problem);
    const { _id: writer, user_id: userId } = request.session;
    profile.account_id = userId;
    // The same device may always go on: its last answer may have been lost on the way.
    const saved = await profiles.findOneAndUpdate({ _id: userId, $or: [{ revision: base }, { writer }] },
      { $set: { profile, writer, updated_at: new Date() }, $inc: { revision: 1 } },
      { returnDocument: 'after', projection: { revision: 1 } });
    return saved ? { revision: saved.revision } : refuse(reply, 409, 'played_elsewhere');
  });

  addWorlds(app, { db, rooms, signedIn, tooMany, refuse });
  return app;
}
