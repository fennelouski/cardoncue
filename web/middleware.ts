import { authMiddleware } from '@clerk/nextjs/server'

export default authMiddleware({
  beforeAuth(req) {
    // The bridge verifies its own service credential before any registry access.
    if (req.nextUrl.pathname === '/api/internal/website-brands') return false;
  },
  publicRoutes: [
    '/',
    '/features',
    '/search',
    '/support',
    '/contact',
    '/privacy',
    '/terms',
    '/android',
    '/api/v1/search',
    '/api/catalog/v1/manifest.json',
    '/api/catalog/v1/manifests/global.json',
    '/api/catalog/v1/snapshots/cardoncue/GLOBAL/(.*)',
    '/api/catalog/v1/assets/(.*)',
    '/api/catalog/v1/snapshots/cardoncue/NL/(.*)',
    '/api/v1/place/(.*)',
    '/api/v1/networks/(.*)',
    '/api/v1/region-refresh',
    '/api/contact',
    '/api/android-request',
  ],
})

export const config = {
  matcher: [
    // Skip Next.js internals and all static files, unless found in search params
    '/((?!_next|[^?]*\\.(?:html?|css|js(?!on)|jpe?g|webp|png|gif|svg|ttf|woff2?|ico|csv|docx?|xlsx?|zip|webmanifest)).*)',
    // Always run for API routes
    '/(api|trpc)(.*)',
  ],
}
