import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/support',
  'CardOnCue Support',
  'Find answers about getting started, adding cards, location alerts and more.',
  'CardOnCue support share card with a map and stacked passes.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
