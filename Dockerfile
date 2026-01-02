FROM node:20-alpine AS base

FROM base AS deps
RUN apk add --no-cache libc6-compat
WORKDIR /app

COPY package.json yarn.lock* package-lock.json* pnpm-lock.yaml* ./
RUN --mount=type=cache,target=/root/.yarn \
    --mount=type=cache,target=/root/.npm \
    --mount=type=cache,target=/root/.pnpm-store \
  if [ -f yarn.lock ]; then yarn --frozen-lockfile --network-concurrency 50; \
  elif [ -f package-lock.json ]; then npm ci; \
  elif [ -f pnpm-lock.yaml ]; then corepack enable pnpm && pnpm i --frozen-lockfile; \
  else echo "Lockfile not found." && exit 1; \
  fi

FROM base AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules

# Copy config files first (least likely to change frequently)
COPY next.config.js postcss.config.js tailwind.config.js tsconfig.json i18n.ts middleware.ts ./
COPY package.json ./

# Copy static assets (changes less frequently than source code)
COPY public ./public
COPY config ./config
COPY howto ./howto

# Copy application source code last (most likely to change)
COPY app ./app

ENV NEXT_TELEMETRY_DISABLED=1

RUN --mount=type=cache,target=/app/.next/cache \
  yarn build

FROM base AS runner
WORKDIR /app

ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1

RUN apk add --no-cache su-exec

RUN if ! getent group 1000 > /dev/null 2>&1; then \
        addgroup --system --gid 1000 appgroup; \
    fi

RUN if ! getent passwd 1000 > /dev/null 2>&1; then \
        GROUP_NAME=$(getent group 1000 | cut -d: -f1); \
        adduser --system --uid 1000 --gid "$GROUP_NAME" appuser; \
    fi

RUN mkdir -p /app/data/users /app/data/checklists /app/data/notes && \
    chown -R 1000:1000 /app/data

RUN mkdir -p /app/.next/cache && \
    chown -R 1000:1000 /app/.next

COPY --from=builder --chown=1000:1000 /app/.next/standalone ./
COPY --from=builder --chown=1000:1000 /app/.next/static ./.next/static

COPY --from=builder /app/public ./public

COPY --from=builder /app/howto ./howto

COPY docker-entrypoint.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

EXPOSE 3000

ENV PORT=3000
ENV HOSTNAME="0.0.0.0"

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["node", "server.js"]
