import { MongoClient } from 'mongodb';

export const SESSION_DAYS = 180;

const when = (field) => ({ unique: true, partialFilterExpression: { [field]: { $exists: true } } });
const RUNS_OUT = [{ expires_at: 1 }, { expireAfterSeconds: 0 }]; // MongoDB throws these away by itself.
/**
 * Everything the game remembers is in here:
 *   users     who can sign in: { _id, google_id?, guest_key?, created_at }
 *   sessions  signed-in devices: { _id: hash of the token, user_id, expires_at }
 *   profiles  one save per user: { _id: user id, code, revision, writer, profile, updated_at }
 *   friends   one per pair: { _id: both ids, users, since?, blocked_by? }
 *   invites   { _id, from, to, kind: "invite" or "ask", created_at, expires_at }
 *   visits    whose world a player may enter: { _id: user id, host, expires_at }
 *   logins    Google logins in progress: { _id, state, confirm, code, nonce, guest?, google_id?, user_id?, expires_at }
 *   limits    how often somebody tried something: { _id, count, expires_at }
 */
const INDEXES = {
  users: [[{ google_id: 1 }, when('google_id')], [{ guest_key: 1 }, when('guest_key')]],
  sessions: [RUNS_OUT],
  profiles: [[{ code: 1 }, when('code')]],
  friends: [[{ users: 1 }]],
  invites: [[{ from: 1, to: 1 }, { unique: true }], [{ to: 1 }], RUNS_OUT],
  visits: [[{ host: 1 }], RUNS_OUT],
  logins: [[{ state: 1 }], [{ confirm: 1 }], RUNS_OUT],
  limits: [RUNS_OUT],
};
/** The collections worth a backup. The others only matter for a short while. */
export const LASTING = ['users', 'profiles', 'friends'];

export async function connect(uri, name) {
  // On Netlify many small copies of the API can run at once, and the free database takes 500 connections.
  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 8000, maxPoolSize: 5, maxIdleTimeMS: 60_000 });
  await client.connect();
  return { client, db: client.db(name) };
}

/** Makes the indexes. Needed once for a new database; doing it again changes nothing. */
export async function prepare(db) {
  await Promise.all(Object.entries(INDEXES).flatMap(([name, indexes]) =>
    indexes.map(([keys, options]) => db.collection(name).createIndex(keys, options))));
}

/** Two requests at the same moment can both try to add the same thing. The second one then finds it. */
export async function onceMore(run) {
  try {
    return await run();
  } catch (error) {
    if (error.code !== 11000) throw error;
    return run();
  }
}

/** Why the database did not open, in a word that anybody may see: "settings", "address", "password", "network" or "other". */
export function reason(error) {
  const text = `${error?.name} ${error?.message ?? error}`;
  if (/MONGODB_URI|MongoParseError/.test(text)) return 'settings';
  if (/^query/.test(error?.syscall ?? '') || /ENOTFOUND|querySrv|queryTxt|EAI_AGAIN/i.test(text)) return 'address';
  if ([18, 8000].includes(error?.code) || /auth/i.test(text)) return 'password';
  if (/timed ?out|ServerSelection|MongoNetwork|ECONN|SSL|TLS/i.test(text)) return 'network';
  return 'other';
}

/** Turns a connection error into something a person can act on. */
export function explain(error) {
  return {
    password: 'The database user name or password is wrong. Check it under Atlas > Database Access.',
    address: 'The database address was not found. Check the connection string and your internet.',
    network: 'Atlas did not answer. Add 0.0.0.0/0 under Atlas > Network Access, so that Netlify and this PC may connect.',
  }[reason(error)] ?? String(error?.message ?? error);
}
