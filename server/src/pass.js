/**
 * A pass lets one player into one live room for a short while. The API signs it and the room checks
 * the signature (rooms/worker.js), so the room needs no database and never sees anybody's login.
 */
const encoder = new TextEncoder();
const keyOf = (secret, use) => crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, [use]);
const toText = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
const toBytes = (text) => Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), (letter) => letter.charCodeAt(0));

export async function signPass(claims, secret, seconds = 120) {
  const body = toText(encoder.encode(JSON.stringify({ ...claims, until: Date.now() + seconds * 1000 })));
  return `${body}.${toText(await crypto.subtle.sign('HMAC', await keyOf(secret, 'sign'), encoder.encode(body)))}`;
}

/** What the pass says, or null when it is made up, changed or too old. */
export async function readPass(pass, secret) {
  if (!secret) return null;
  try {
    const [body, signature] = pass.split('.');
    if (!await crypto.subtle.verify('HMAC', await keyOf(secret, 'verify'), toBytes(signature), encoder.encode(body))) return null;
    const claims = JSON.parse(new TextDecoder().decode(toBytes(body)));
    return claims.until > Date.now() ? claims : null;
  } catch {
    return null;
  }
}
