import { generateKeyPairSync, sign } from 'node:crypto';
process.env.OIDC_ISSUER = 'https://identity.example.test/realms/atlas';
process.env.OIDC_AUDIENCE = 'atlas-api';
process.env.OIDC_JWKS_URL = 'https://identity.example.test/realms/atlas/certs';
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwk = publicKey.export({ format: 'jwk' });
globalThis.fetch = async () => new Response(JSON.stringify({ keys: [{ ...jwk, kid: 'smoke-key', use: 'sig', alg: 'RS256' }] }), { status: 200, headers: { 'content-type': 'application/json' } });
const { authenticateOidc } = await import('../control-plane/src/auth.ts');
const now = Math.floor(Date.now() / 1000);
function token(claims = {}) {
  const h = Buffer.from(JSON.stringify({ alg: 'RS256', kid: 'smoke-key' })).toString('base64url');
  const p = Buffer.from(JSON.stringify({ iss: process.env.OIDC_ISSUER, aud: 'atlas-api', sub: 'smoke-user', tenant_id: 'tenant_a', scope: 'tasks:read', iat: now, exp: now + 300, ...claims })).toString('base64url');
  const input = `${h}.${p}`;
  return `${input}.${sign('RSA-SHA256', Buffer.from(input), privateKey).toString('base64url')}`;
}
const checks = [
  ['valid signed token', await authenticateOidc(token(), 'tasks:read') !== null],
  ['wrong audience rejected', await authenticateOidc(token({ aud: 'wrong' }), 'tasks:read') === null],
  ['missing iat rejected', await authenticateOidc(token({ iat: undefined }), 'tasks:read') === null],
  ['excessive lifetime rejected', await authenticateOidc(token({ exp: now + 7200 }), 'tasks:read') === null],
  ['future iat rejected', await authenticateOidc(token({ iat: now + 600 }), 'tasks:read') === null],
  ['missing permission rejected', await authenticateOidc(token({ scope: 'tasks:write' }), 'tasks:read') === null],
];
for (const [name, ok] of checks) console.log(`${ok ? 'PASS' : 'FAIL'} ${name}`);
if (checks.some(([, ok]) => !ok)) process.exitCode = 1;
