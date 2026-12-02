# Easypanel passes every service env var as a build arg. Only the public VITE_* values are
# declared below, so secrets (BORO_CLAIM_SENDER_PRIVATE_KEY, DATABASE_URL) are runtime-only and
# never land in the image (Nixpacks wrote all of them into the image's ENV).
FROM node:22.23.5-bookworm-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb AS deps
COPY --from=oven/bun:1.4.5@sha256:3aa040e5445efa09d75bb428a64ba50db13e2b3ac9b6b0c7f145615f62b2ee18 /usr/local/bin/bun /usr/local/bin/bun
WORKDIR /app
COPY package.json bun.lock ./
COPY apps/frontend/package.json apps/frontend/
COPY apps/backend/package.json apps/backend/
RUN --mount=type=cache,target=/root/.bun/install/cache,sharing=locked bun install --frozen-lockfile

# Each app builds from its own sources, so a backend change doesn't rerun the frontend build and vice versa
FROM deps AS frontend
COPY apps/frontend apps/frontend
ARG VITE_BASE_MAINNET_BORO_ADDRESS
ARG VITE_BORO_LOCK_ADDRESS
ARG VITE_BASE_MAINNET_RPC_URL
ARG VITE_BORO_LOCK_MATURED_PAGE_SIZE
RUN bun --filter @borodutch-tools/frontend build

FROM deps AS backend
COPY apps/backend apps/backend
RUN bun --filter @borodutch-tools/backend build

# Runtime: production dependencies only (vite/vitest/postcss/tailwind and their trees stay out of the image)
FROM node:22.23.5-bookworm-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb
# Pull bookworm security fixes the base image doesn't carry yet (libpam CVE-2025-6020, libzstd1)
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*
COPY --from=oven/bun:1.4.5@sha256:3aa040e5445efa09d75bb428a64ba50db13e2b3ac9b6b0c7f145615f62b2ee18 /usr/local/bin/bun /usr/local/bin/bun
WORKDIR /app
COPY package.json bun.lock ./
COPY apps/frontend/package.json apps/frontend/
COPY apps/backend/package.json apps/backend/
RUN --mount=type=cache,target=/root/.bun/install/cache,sharing=locked bun install --frozen-lockfile --production
# bun installs and runs everything, so drop the base image's unused npm and its vulnerable bundled deps
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx
# From the backend stage, so its typecheck still gates the image
COPY --from=backend /app/apps/backend apps/backend
COPY --from=frontend /app/apps/frontend/dist apps/frontend/dist

ENV NODE_ENV=production
CMD ["bun", "run", "start"]
