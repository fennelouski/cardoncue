import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/search',
  'Find a Place | CardOnCue',
  'Search for participating locations and card networks.',
  'Illustrated map and pass stack beside a prompt to find a place.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
