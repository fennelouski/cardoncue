import { join } from 'node:path';
import { catalogAssetIndex, serveAsset } from '@/lib/brand-catalog/assets.mjs';
import { currentPublication } from '@/lib/brand-catalog/bundled';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const assets = catalogAssetIndex(currentPublication);
const directory = join(process.cwd(), 'data', 'brand-catalog', 'assets');

export function GET(request: Request, { params }: { params: { name: string } }) {
  return serveAsset(request, params.name, assets, directory);
}
