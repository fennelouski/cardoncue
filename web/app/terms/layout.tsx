import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/terms',
  'CardOnCue Terms of Service',
  'Read the terms for using CardOnCue.',
  'Share card for the CardOnCue terms of service.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
