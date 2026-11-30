import { NextRequest, NextResponse } from 'next/server';
import { kv } from '@vercel/kv';
import pilot from '@/data/merchant-directory/albert-heijn-nl.json';
import { PILOT_KEY } from '@/lib/merchant-directory/discovery.mjs';
import { readDirectory, redisRegistryStore } from '@/lib/merchant-directory/registry.mjs';

export const runtime = 'nodejs';

// Conservative default: serve the vetted fixture unless the existing shared
// registry is explicitly configured. HTTP requests never trigger discovery.
export async function GET(request: NextRequest) {
  if (request.nextUrl.search || request.body !== null) {
    return NextResponse.json({ error: 'This endpoint accepts no query or body' }, { status: 400 });
  }
  const store = process.env.CARDONCUE_DIRECTORY_READ_KV === 'true' ? redisRegistryStore(kv) : null;
  const directory = await readDirectory(store, PILOT_KEY, pilot);
  return NextResponse.json(directory, {
    headers: { 'Cache-Control': 'public, max-age=900, s-maxage=3600' },
  });
}
