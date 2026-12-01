/** @jest-environment node */
import { getCanonicalRegistryPool } from '@/lib/brand-catalog/registry-pool.mjs';
import { GET, PATCH } from '@/app/api/internal/website-brands/route';

jest.mock('@/lib/brand-catalog/registry-pool.mjs', () => ({ getCanonicalRegistryPool: jest.fn() }));
const query = jest.fn();
(getCanonicalRegistryPool as jest.Mock).mockReturnValue({ query });
const key = 'ab'.repeat(32);
const id = '00000000-0000-4000-8000-000000000001';
const endpoint = 'https://cardoncue.nathanfennel.com/api/internal/website-brands';
const edit = { id, displayName: 'Erie Test', website: 'https://example.org', description: '', category: 'library' };
const req = (method: string, auth?: string, body?: unknown, search = '') => new Request(endpoint + search, {
  method,
  headers: { ...(auth ? { Authorization: auth } : {}), ...(body === undefined ? {} : { 'Content-Type': 'application/json' }) },
  body: body === undefined ? undefined : JSON.stringify(body),
});

beforeEach(() => {
  process.env.CARDONCUE_BRAND_BRIDGE_SECRET = key;
  query.mockReset();
});
afterAll(() => { delete process.env.CARDONCUE_BRAND_BRIDGE_SECRET; });

test('unauthenticated or bad-key requests never reach Postgres', async () => {
  expect((await GET(req('GET'))).status).toBe(401);
  expect((await PATCH(req('PATCH', 'Bearer ' + 'cd'.repeat(32), edit))).status).toBe(401);
  expect(query).not.toHaveBeenCalled();
});

test('returns one uncached page and uses bound search inputs', async () => {
  query.mockResolvedValue({ rows: Array.from({ length: 51 }, () => ({ id })) });
  const response = await GET(req('GET', 'Bearer ' + key, undefined, '?search=Erie&offset=50'));
  expect(response.status).toBe(200);
  expect(response.headers.get('cache-control')).toBe('private, no-store');
  expect(await response.json()).toEqual({ brands: Array.from({ length: 50 }, () => ({ id })), hasMore: true });
  expect(query.mock.calls[0][1]).toEqual(['Erie', 50]);
});

test('rejects extra fields and updates only allowed columns by canonical ID', async () => {
  expect((await PATCH(req('PATCH', 'Bearer ' + key, { ...edit, verified: true }))).status).toBe(400);
  expect(query).not.toHaveBeenCalled();
  query.mockResolvedValue({ rows: [{ id }] });
  const res = await PATCH(req('PATCH', 'Bearer ' + key, edit));
  expect(res.status).toBe(200);
  expect(query.mock.calls[0][1]).toEqual([id, 'Erie Test', 'https://example.org', null, 'library']);
  expect(query.mock.calls[0][0]).not.toMatch(/verified|logo_url|DELETE|INSERT/i);
});

test('does not report success if the brand is missing or the database fails', async () => {
  query.mockResolvedValueOnce({ rows: [] }).mockRejectedValueOnce(new Error('Database unavailable'));
  expect((await PATCH(req('PATCH', 'Bearer ' + key, edit))).status).toBe(404);
  expect((await PATCH(req('PATCH', 'Bearer ' + key, edit))).status).toBe(503);
});
