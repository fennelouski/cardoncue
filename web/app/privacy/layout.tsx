import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/privacy',
  'CardOnCue Privacy Policy',
  'Learn how CardOnCue handles your information.',
  'Share card for the CardOnCue privacy policy.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
