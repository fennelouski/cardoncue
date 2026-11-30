/** @type {import('next').NextConfig} */
const nextConfig = {
  async redirects() {
    // Turn on only once the website admin and its bridge pass deployment checks.
    return process.env.CARDONCUE_WEBSITE_ADMIN_ENABLED === '1' ? [{
      source: '/admin/brands',
      destination: 'https://nathanfennel.com/admin/cardoncue',
      permanent: false,
    }] : [];
  },
  images: {
    domains: ['images.clerk.dev', 'img.clerk.com'],
  },
};

module.exports = nextConfig;
