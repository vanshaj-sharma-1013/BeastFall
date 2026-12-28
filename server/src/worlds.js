import { randomBytes, randomInt } from 'node:crypto';
import { onceMore } from './db.js';

const LETTERS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // None that look alike.
const CODE_LENGTH = 8;
const INVITE_MS = 10 * 60_000;
const VISIT_MS = 12 * 3_600_000;
const MOST_FRIENDS = 50;
const CARD = { projection: { code: 1, 'profile.display_name': 1, 'profile.level': 1 } };

const newCode = () => Array.from({ length: CODE_LENGTH }, () => LETTERS[randomInt(LETTERS.length)]).join('');
/** Players may type a code with small letters, spaces and dashes. */
const tidy = (code) => code.toUpperCase().replace(/[^A-Z0-9]/g, '');
const pairOf = (a, b) => [a, b].sort().join(':');

/** What other players may know about somebody. */
const cardOf = ({ code, profile }) => ({
  code, name: (profile?.display_name ?? '').replace(/[\p{C}<>[\]]/gu, '').trim().slice(0, 24) || 'Hunter', level: profile?.level ?? 1,
});

/**
 * Own worlds: every player has one, and may let others in. Players know each other by a code. Going
 * there takes a yes from both sides: an invite, or a question that is answered with yes.
 * @param rooms from roomsAt(), or null when the live rooms are not set up
 */
export function addWorlds(app, { db, rooms, signedIn, tooMany, refuse }) {
  const [profiles, friends, invites, visits] = ['profiles', 'friends', 'invites', 'visits'].map((name) => db.collection(name));

  /** The player's own card. Their code is made the first time it is needed. */
  async function own(id) {
    const found = await profiles.findOne({ _id: id }, CARD);
    if (found.code) return cardOf(found);
    await onceMore(() => profiles.updateOne({ _id: id, code: { $exists: false } }, { $set: { code: newCode() } }));
    return cardOf(await profiles.findOne({ _id: id }, CARD));
  }

  async function cardsOf(ids) {
    const found = await profiles.find({ _id: { $in: ids } }, CARD).toArray();
    return new Map(found.map((save) => [save._id, cardOf(save)]));
  }

  const byCode = (code) => profiles.findOne({ code: tidy(code) }, CARD);

  /** Both sides said yes: they are friends from now on, and the guest may enter the host's world. */
  async function agree({ from, to, kind }) {
    const [host, guest] = kind === 'invite' ? [from, to] : [to, from];
    const now = new Date();
    const [fromCard, toCard] = await Promise.all([own(from), own(to),
      friends.updateOne({ _id: pairOf(from, to) }, { $set: { users: [from, to], blocked_by: [] }, $min: { since: now } }, { upsert: true }),
      visits.updateOne({ _id: guest }, { $set: { host, expires_at: new Date(now.getTime() + VISIT_MS) } }, { upsert: true })]);
    await rooms?.tell(fromCard.code, { event: 'accepted', kind, ...toCard });
    return { host, card: host === from ? fromCard : toCard };
  }

  const withCode = { schema: { params: { type: 'object', properties: { code: { type: 'string', maxLength: 20 } } } } };

  app.get('/friends', signedIn, async (request) => {
    const me = request.session.user_id;
    const now = new Date();
    const [card, pairs, letters, visit] = await Promise.all([
      own(me),
      friends.find({ users: me, since: { $exists: true } }).sort({ since: -1 }).limit(MOST_FRIENDS).toArray(),
      invites.find({ to: me, expires_at: { $gt: now } }).sort({ created_at: 1 }).limit(MOST_FRIENDS).toArray(),
      visits.findOne({ _id: me, expires_at: { $gt: now } }),
    ]);
    const ids = pairs.map(({ users }) => users.find((id) => id !== me));
    const cards = await cardsOf([...ids, ...letters.map(({ from }) => from), ...(visit ? [visit.host] : [])]);
    const known = ids.map((id) => cards.get(id)).filter(Boolean);
    const states = (await rooms?.status(known.map(({ code }) => code))) ?? {};
    return {
      ...card, rooms: Boolean(rooms),
      friends: known.map((friend) => ({ ...friend, state: states[friend.code] ?? 'away' })),
      invites: letters.filter(({ from }) => cards.has(from)).map(({ _id: id, kind, from }) => ({ id, kind, ...cards.get(from) })),
      visit: cards.get(visit?.host) ?? null,
    };
  });

  /** "invite": come to my world. "ask": may I come to yours? The answer tells what the other one is doing. */
  app.post('/invites', {
    ...signedIn,
    schema: { body: { type: 'object', required: ['code', 'kind'], properties: { code: { type: 'string', maxLength: 20 }, kind: { enum: ['invite', 'ask'] } } } },
  }, async (request, reply) => {
    if (!rooms) return refuse(reply, 503, 'rooms_not_set_up');
    const me = request.session.user_id;
    const { code, kind } = request.body;
    if (await tooMany('invite', me, 20, 300)) return refuse(reply, 429, 'too_many_requests');
    const other = await byCode(code);
    if (!other) return refuse(reply, 404, 'unknown_code');
    if (other._id === me) return refuse(reply, 400, 'own_code');
    if (await tooMany('invite to', `${me} ${other._id}`, 5, 300)) return refuse(reply, 429, 'too_many_requests');
    const now = new Date();
    const [card, pair, theirs] = await Promise.all([own(me), friends.findOne({ _id: pairOf(me, other._id) }),
      // Maybe they want the same and wrote first. Then this is a yes.
      invites.findOneAndDelete({ from: other._id, to: me, kind: kind === 'ask' ? 'invite' : 'ask', expires_at: { $gt: now } })]);
    const { name } = cardOf(other);
    if (theirs) {
      const { host, card: hostCard } = await agree(theirs);
      return { name, state: 'home', agreed: true, visit: host === me ? null : hostCard };
    }
    if (pair?.blocked_by?.includes(other._id)) return { name, state: 'away', agreed: false, visit: null }; // They are not told more than that.
    const invite = await onceMore(() => invites.findOneAndUpdate({ from: me, to: other._id },
      { $set: { kind, created_at: now, expires_at: new Date(now.getTime() + INVITE_MS) }, $setOnInsert: { _id: randomBytes(9).toString('base64url') } },
      { upsert: true, returnDocument: 'after' }));
    if (pair?.blocked_by?.length) await friends.updateOne({ _id: pair._id }, { $pull: { blocked_by: me } });
    const { code: theirCode } = await own(other._id);
    const state = await rooms.tell(theirCode, { event: 'invited', id: invite._id, kind, ...card });
    return { name, state, agreed: false, visit: null };
  });

  app.post('/invites/:id/answer', {
    ...signedIn,
    schema: {
      params: { type: 'object', properties: { id: { type: 'string', maxLength: 40 } } },
      body: { type: 'object', required: ['yes'], properties: { yes: { type: 'boolean' } } },
    },
  }, async (request, reply) => {
    const me = request.session.user_id;
    const invite = await invites.findOneAndDelete({ _id: request.params.id, to: me, expires_at: { $gt: new Date() } });
    if (!invite) return refuse(reply, 404, 'invite_gone');
    if (!request.body.yes) {
      const [card, sender] = await Promise.all([own(me), own(invite.from)]);
      await rooms?.tell(sender.code, { event: 'declined', kind: invite.kind, ...card });
      return { visit: null };
    }
    const { host, card } = await agree(invite);
    return { visit: host === me ? null : card };
  });

  /** Ends a friendship. That player can no longer invite or ask, until they are invited again. */
  app.delete('/friends/:code', { ...signedIn, ...withCode }, async (request, reply) => {
    const me = request.session.user_id;
    const other = await byCode(request.params.code);
    if (!other || other._id === me) return refuse(reply, 404, 'unknown_code');
    const [card] = await Promise.all([own(me),
      friends.updateOne({ _id: pairOf(me, other._id) }, { $set: { users: [me, other._id] }, $unset: { since: '' }, $addToSet: { blocked_by: me } }, { upsert: true }),
      invites.deleteMany({ $or: [{ from: me, to: other._id }, { from: other._id, to: me }] }),
      visits.deleteMany({ $or: [{ _id: me, host: other._id }, { _id: other._id, host: me }] })]);
    await Promise.all([rooms?.drop(card.code, other.code), rooms?.drop(other.code, card.code)]);
    return { ok: true };
  });

  // --- Passes for the live rooms --------------------------------------------------------------------------

  /** For the player's own room, which invites and visitors come to. */
  app.post('/world/pass', signedIn, async (request, reply) => {
    if (!rooms) return refuse(reply, 503, 'rooms_not_set_up');
    const { code, name, level } = await own(request.session.user_id);
    return { code, ...await rooms.pass(request, { role: 'owner', room: code, name, level, session: request.session._id.slice(0, 16) }) };
  });

  /** For the room of the friend who said yes. */
  app.post('/visit/pass', signedIn, async (request, reply) => {
    if (!rooms) return refuse(reply, 503, 'rooms_not_set_up');
    const me = request.session.user_id;
    const visit = await visits.findOne({ _id: me, expires_at: { $gt: new Date() } });
    if (!visit) return refuse(reply, 404, 'visit_over');
    const [card, host] = await Promise.all([own(me), own(visit.host)]);
    return { host, ...await rooms.pass(request, { role: 'visitor', room: host.code, host: host.name, ...card }) };
  });

  app.delete('/visit', signedIn, async (request) => {
    await visits.deleteOne({ _id: request.session.user_id });
    return { ok: true };
  });

  /** The host sends a visitor home. */
  app.delete('/visitors/:code', { ...signedIn, ...withCode }, async (request, reply) => {
    const me = request.session.user_id;
    const [card, other] = await Promise.all([own(me), byCode(request.params.code)]);
    if (!other) return refuse(reply, 404, 'unknown_code');
    await visits.deleteOne({ _id: other._id, host: me });
    await rooms?.drop(card.code, other.code);
    return { ok: true };
  });
}
