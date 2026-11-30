import approvedFiles from '@/data/brand-catalog/approved-artwork.json';
import { currentPublication } from '@/lib/brand-catalog/bundled';
import { serveReviewedArtwork } from '@/lib/brand-catalog/artwork.mjs';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

export function GET(request: Request, context: { params: { asset: string } }) {
  return serveReviewedArtwork(request, context.params.asset, currentPublication, approvedFiles);
}
