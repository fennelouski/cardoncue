import { authMiddleware } from '@clerk/nextjs/server'
import { NextResponse, type NextFetchEvent, type NextRequest } from 'next/server'

const clerkMiddleware = authMiddleware({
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
    '/api/v1/place/(.*)',
    '/api/v1/networks/(.*)',
    '/api/v1/region-refresh',
    '/api/contact',
    '/api/android-request',
  ],
})

export default function middleware(request: NextRequest, event: NextFetchEvent) {
  const path = request.nextUrl.pathname
  if (path === '/api/catalog/v1/manifest.json' ||
      /^\/api\/catalog\/v1\/(?:snapshots\/cardoncue\/NL|assets)\/[^/]+$/.test(path)) {
    return NextResponse.next()
  }
  return clerkMiddleware(request, event)
}

export const config = {
  matcher: [
    // Skip Next.js internals and all static files, unless found in search params
    '/((?!_next|[^?]*\\.(?:html?|css|js(?!on)|jpe?g|webp|png|gif|svg|ttf|woff2?|ico|csv|docx?|xlsx?|zip|webmanifest)).*)',
    // Always run for API routes
    '/(api|trpc)(.*)',
  ],
}
