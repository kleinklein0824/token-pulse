# syntax=docker/dockerfile:1.7
# TokenPulse cloud server image. Build from the repository root:
#   docker build -f packages/server/Dockerfile -t token-pulse-server .

FROM node:22-bookworm-slim AS builder
ARG APT_MIRROR=deb.debian.org
ARG NPM_REGISTRY=https://registry.npmjs.org
ARG NODE_MIRROR=https://npmmirror.com/mirrors/node
ENV PNPM_HOME=/pnpm
ENV PATH=$PNPM_HOME:$PATH
ENV NPM_CONFIG_REGISTRY=${NPM_REGISTRY}
# Build better-sqlite3 with the Node headers already bundled in the official
# image, so node-gyp never needs to download from nodejs.org (blocked or slow
# on some mainland China servers). NODE_MIRROR is the fallback header source.
ENV npm_config_nodedir=/usr/local \
    npm_config_disturl=${NODE_MIRROR}
RUN if [ -f /etc/apt/sources.list.d/debian.sources ]; then sed -i "s|deb.debian.org|${APT_MIRROR}|g" /etc/apt/sources.list.d/debian.sources; fi \
 && if [ -f /etc/apt/sources.list ]; then sed -i "s|deb.debian.org|${APT_MIRROR}|g" /etc/apt/sources.list; fi \
 && apt-get update \
 && apt-get install -y --no-install-recommends python3 make g++ ca-certificates \
 && rm -rf /var/lib/apt/lists/*
RUN npm install -g pnpm@11.21.0 --registry="${NPM_REGISTRY}"
WORKDIR /repo
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml tsconfig.base.json ./
COPY packages ./packages
RUN pnpm install --frozen-lockfile --registry="${NPM_REGISTRY}"
RUN pnpm --filter @token-pulse/shared build && pnpm --filter @token-pulse/server build

FROM node:22-bookworm-slim AS runtime
ENV NODE_ENV=production \
    PORT=8787 \
    HOST=0.0.0.0 \
    DATABASE_PATH=/data/tokenpulse.sqlite
WORKDIR /app
COPY --from=builder /repo/package.json /repo/pnpm-workspace.yaml /repo/pnpm-lock.yaml /repo/tsconfig.base.json ./
COPY --from=builder /repo/node_modules ./node_modules
COPY --from=builder /repo/packages/shared/package.json ./packages/shared/package.json
COPY --from=builder /repo/packages/shared/node_modules ./packages/shared/node_modules
COPY --from=builder /repo/packages/shared/dist ./packages/shared/dist
COPY --from=builder /repo/packages/server/package.json ./packages/server/package.json
COPY --from=builder /repo/packages/server/node_modules ./packages/server/node_modules
COPY --from=builder /repo/packages/server/dist ./packages/server/dist
COPY --from=builder /repo/packages/server/migrations ./packages/server/migrations
RUN mkdir -p /data && chown -R node:node /data
USER node
EXPOSE 8787
VOLUME ["/data"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || '8787') + '/health').then((r) => { if (!r.ok) process.exit(1); }).catch(() => process.exit(1));"
WORKDIR /app/packages/server
CMD ["node", "dist/index.js"]
