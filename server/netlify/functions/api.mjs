// The API on Netlify. It is the same one that "npm start" runs on a PC (src/app.js).
import { configFrom } from '../../src/config.js';
import { reason } from '../../src/db.js';
import { roomsAt } from '../../src/rooms.js';
import { openApi } from '../../src/serve.js';

let opening; // Kept while this copy of the API stays awake, so only its first request waits for the database.

function open() {
  const config = configFrom(process.env);
  const rooms = config.roomsUrl && config.roomsSecret ? roomsAt({ address: config.roomsUrl, secret: config.roomsSecret }) : null;
  return openApi(config, rooms);
}

export default async (request, context) => {
  try {
    opening ??= open();
    const { app } = await opening;
    const { pathname, search } = new URL(request.url);
    const answer = await app.inject({
      method: request.method, url: pathname + search, headers: Object.fromEntries(request.headers), remoteAddress: context.ip,
      payload: ['GET', 'HEAD'].includes(request.method) ? undefined : Buffer.from(await request.arrayBuffer()),
    });
    return new Response(answer.rawPayload, { status: answer.statusCode, headers: answer.headers });
  } catch (error) {
    opening = undefined;
    console.error(error);
    const why = reason(error); // "npm run check" passes this on. The error itself may hold secrets, so it stays in Netlify's log.
    return Response.json({ error: 'server_error', why: why === 'other' ? `other: ${error?.name} ${error?.code ?? ''}`.trim() : why }, { status: 503 });
  }
};

export const config = {
  path: '/*',
  preferStatic: true,
  // Nobody needs more than this. It keeps one wild phone from using up the free month.
  rateLimit: { windowLimit: 240, windowSize: 60, aggregateBy: ['ip', 'domain'] },
};
