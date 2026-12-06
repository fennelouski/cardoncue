/** @type {import('next').NextConfig} */
const nextConfig = {
  images: {
    domains: ['images.clerk.dev', 'img.clerk.com'],
  },
  experimental: {
    outputFileTracingIncludes: {
      '/api/catalog/v1/assets/*': ['./data/brand-catalog/assets/**/*'],
    },
  },
};

module.exports = nextConfig;
