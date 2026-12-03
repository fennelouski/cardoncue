import type { ReactNode } from 'react'
import { shareMetadata } from '../share-metadata'

export const metadata = shareMetadata(
  '/android',
  'CardOnCue for Android',
  'Sign up to get updates about CardOnCue for Android.',
  'CardOnCue share card inviting users to sign up for Android updates.',
)

export default function PageLayout({ children }: { children: ReactNode }) {
  return children
}
