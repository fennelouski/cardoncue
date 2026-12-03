import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/contact',
  'Contact CardOnCue',
  'Send feedback or ask the CardOnCue team a question.',
  'CardOnCue contact share card with a map and stacked passes.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
