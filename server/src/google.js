/**
 * Google sign-in with the ordinary web flow. Only the "openid" permission is asked for: the game
 * learns a number that identifies the player, not their name or email address.
 */
export function googleLogin({ clientId, clientSecret, redirectUri }, fetchFn = fetch) {
  return {
    url(state, nonce) {
      return 'https://accounts.google.com/o/oauth2/v2/auth?' + new URLSearchParams({
        client_id: clientId, redirect_uri: redirectUri, response_type: 'code', scope: 'openid',
        prompt: 'select_account', state, nonce,
      });
    },
    /** Trades the code from the browser for the player's Google id. */
    async identify(code, nonce) {
      const answer = await fetchFn('https://oauth2.googleapis.com/token', {
        method: 'POST',
        body: new URLSearchParams({
          code, client_id: clientId, client_secret: clientSecret, redirect_uri: redirectUri, grant_type: 'authorization_code',
        }),
        signal: AbortSignal.timeout(10_000),
      });
      const body = await answer.json();
      if (!answer.ok) throw new Error(`Google refused the login: ${body.error}`);
      // The token comes straight from Google over HTTPS, so its signature needs no separate check.
      const claims = JSON.parse(Buffer.from(body.id_token.split('.')[1], 'base64url').toString());
      const issuers = ['https://accounts.google.com', 'accounts.google.com'];
      if (claims.aud !== clientId || !issuers.includes(claims.iss) || claims.nonce !== nonce || claims.exp * 1000 < Date.now() || !claims.sub) {
        throw new Error('Google sent a login that is not for this game.');
      }
      return claims.sub;
    },
  };
}
