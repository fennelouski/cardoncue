import { publishedSnapshots } from '@/lib/brand-catalog/bundled';
import { serveSnapshot } from '@/lib/brand-catalog/publication.mjs';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export function GET(request: Request, context: { params: { artifact: string } }) {
  return serveSnapshot(request, context.params.artifact, publishedSnapshots);
}
