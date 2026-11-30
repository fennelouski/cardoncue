import { timingSafeEqual } from 'node:crypto';

export function isWebsiteBrandRequest(header: string | null, secret: string | undefined) {
  if (!secret || !/^[a-f0-9]{64}$/.test(secret) || !header || !/^Bearer [a-f0-9]{64}$/.test(header)) return false;
  return timingSafeEqual(Buffer.from(header.slice(7), 'hex'), Buffer.from(secret, 'hex'));
}

export function parseWebsiteBrandEdit(body: unknown) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return null;
  const row = body as Record<string, unknown>;
  const keys = ['id', 'displayName', 'website', 'description', 'category'] as const;
  if (Object.keys(row).length !== keys.length || !keys.every(key => typeof row[key] === 'string')) return null;
  const { id, displayName, website, description, category } = row as Record<typeof keys[number], string>;
  if (!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id)) return null;
  if (!displayName.trim() || displayName.length > 150 || website.length > 2048 || description.length > 1500 || category.length > 80) return null;
  if (website) {
    try {
      const url = new URL(website);
      if (url.protocol !== 'https:' || url.username || url.password) return null;
    } catch { return null; }
  }
  return { id, displayName: displayName.trim(), website: website.trim() || null, description: description.trim() || null, category: category.trim() || null };
}
