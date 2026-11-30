import { currentPublication } from '@/lib/brand-catalog/bundled';
import { serveManifest } from '@/lib/brand-catalog/publication.mjs';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export function GET(request: Request) {
  return serveManifest(request, currentPublication);
}
