FROM node:24-bookworm-slim AS web-build
WORKDIR /app/web
COPY web/package*.json ./
RUN npm ci
COPY web/ ./
RUN npm run build

FROM node:24-bookworm-slim

# Native build toolchain required by node-gyp when npm ci evaluates better-sqlite3's binding.gyp
RUN apt-get update \
  && apt-get install -y --no-install-recommends python3 make g++ \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /app/backend

# Install production dependencies only
COPY backend/package*.json ./
RUN npm ci --omit=dev

# Copy backend source and SQLite migrations only
COPY backend/src ./src
COPY database/migrations /app/database/migrations
COPY --from=web-build /app/web/dist /app/web/dist

# Persistent SQLite volume mount directory
RUN mkdir -p /data

ENV NODE_ENV=production
ENV HOST=0.0.0.0
ENV WEB_DIRECTORY=/app/web/dist
ENV DATABASE_PATH=/data/sentinel_ward.db

CMD ["node", "src/server.js"]
