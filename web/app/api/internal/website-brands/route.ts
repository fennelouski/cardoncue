import { NextResponse } from 'next/server';
import { getCanonicalRegistryPool } from '@/lib/brand-catalog/registry-pool.mjs';
import { isWebsiteBrandRequest, parseWebsiteBrandEdit } from '@/lib/websiteBrandBridge';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const json = (body: object, status = 200) => NextResponse.json(body, {
  status, headers: { 'Cache-Control': 'private, no-store' },
});

export async function GET(req: Request) {
  if (!isWebsiteBrandRequest(req.headers.get('authorization'), process.env.CARDONCUE_BRAND_BRIDGE_SECRET)) return json({ error: 'Unauthorized' }, 401);
  const { searchParams } = new URL(req.url);
  const offset = Number(searchParams.get('offset') ?? '0');
  const search = searchParams.get('search') ?? '';
  if (!Number.isSafeInteger(offset) || offset < 0 || offset > 100000 || search.length > 150) return json({ error: 'Invalid search' }, 400);
  try {
    const result = await getCanonicalRegistryPool().query(
      `SELECT id, name, display_name AS "displayName", website, description, category
       FROM brands
       WHERE strpos(lower(display_name), lower($1)) > 0 OR strpos(lower(name), lower($1)) > 0 OR $1 = ''
       ORDER BY display_name, id LIMIT 51 OFFSET $2`,
      [search, offset]
    );
    return json({ brands: result.rows.slice(0, 50), hasMore: result.rows.length > 50 });
  } catch {
    return json({ error: 'Brand registry unavailable' }, 503);
  }
}

export async function PATCH(req: Request) {
  if (!isWebsiteBrandRequest(req.headers.get('authorization'), process.env.CARDONCUE_BRAND_BRIDGE_SECRET)) return json({ error: 'Unauthorized' }, 401);
  if (req.headers.get('content-type')?.split(';')[0] !== 'application/json') return json({ error: 'Expected JSON' }, 415);
  const raw = await req.text().catch(() => '');
  if (raw.length > 4096) return json({ error: 'Invalid brand update' }, 400);
  let body: unknown;
  try { body = JSON.parse(raw); } catch { return json({ error: 'Invalid JSON' }, 400); }
  const edit = parseWebsiteBrandEdit(body);
  if (!edit) return json({ error: 'Invalid brand update' }, 400);
  try {
    const result = await getCanonicalRegistryPool().query(
      `UPDATE brands SET display_name = $2, website = $3, description = $4, category = $5
       WHERE id = $1 RETURNING id`,
      [edit.id, edit.displayName, edit.website, edit.description, edit.category]
    );
    return result.rows.length === 1 ? json({ id: edit.id }) : json({ error: 'Brand not found' }, 404);
  } catch {
    return json({ error: 'Brand registry unavailable' }, 503);
  }
}
