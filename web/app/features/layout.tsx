import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/features',
  'CardOnCue Features',
  'Scan, save and automatically surface your membership and library cards.',
  'Illustrated stack of passes beside a summary of CardOnCue features.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
