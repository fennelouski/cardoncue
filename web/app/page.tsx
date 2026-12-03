import type { Metadata } from 'next'
import HomePage from './home'
import { shareMetadata } from './share-metadata'

export const metadata: Metadata = {
  ...shareMetadata(
    '/',
    'CardOnCue - Location-Aware Digital Cards',
    'Automatically show your membership cards, library cards, and barcodes when you enter relevant locations.',
    'CardOnCue app icon beside an illustrated stack of cards and a location pin.',
  ),
  description: 'Automatically show your membership cards, library cards, and barcodes when you enter relevant locations. Available on iOS with Android coming soon.',
  keywords: 'digital cards, membership cards, library cards, barcode, QR code, location-aware, iOS app',
  authors: [{ name: 'CardOnCue Team' }],
}

export default function Page() {
  return <HomePage />
}
