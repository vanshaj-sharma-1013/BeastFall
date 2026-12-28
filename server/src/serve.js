import { buildApp } from './app.js';
import { connect } from './db.js';
import { googleLogin } from './google.js';

/** Puts the API together from the settings. */
export async function openApi(config, rooms) {
  const { client, db } = await connect(config.mongoUri, config.mongoDb);
  const google = config.googleId && config.googleSecret ? googleLogin({
    clientId: config.googleId, clientSecret: config.googleSecret, redirectUri: `${config.publicUrl}/auth/google/callback`,
  }) : null;
  return { client, db, app: await buildApp({ db, google, rooms }) };
}
