/** The settings, from the environment. Throws with a message that says what to do. */
export function configFrom(env) {
  if (!env.MONGODB_URI) throw new Error('MONGODB_URI is empty. Copy server/.env.example to server/.env and paste your Atlas connection string there.');
  if (/<[^>]*>/.test(env.MONGODB_URI)) throw new Error('MONGODB_URI still has a <placeholder> in it. Replace it, including the < and >, with your database password.');
  return {
    mongoUri: env.MONGODB_URI,
    mongoDb: env.MONGODB_DB || 'beastfall',
    googleId: env.GOOGLE_CLIENT_ID || '',
    googleSecret: env.GOOGLE_CLIENT_SECRET || '',
    roomsUrl: (env.ROOMS_URL || '').replace(/\/+$/, ''),
    roomsSecret: env.ROOMS_SECRET || '',
    // Netlify tells its own address in URL.
    publicUrl: (env.PUBLIC_URL || env.URL || 'http://localhost:8080').replace(/\/+$/, ''),
    host: env.HOST || '0.0.0.0',
    port: Number(env.PORT || 8080),
    roomsPort: Number(env.ROOMS_PORT || 8787),
    godotBin: env.GODOT_BIN || '',
  };
}
