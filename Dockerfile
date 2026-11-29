FROM node:22-bookworm-slim

WORKDIR /app/backend

# Install production dependencies only
COPY backend/package*.json ./
RUN npm ci --omit=dev

# Copy backend source and SQLite migrations only
COPY backend/src ./src
COPY database/migrations /app/database/migrations

# Persistent SQLite volume mount directory
RUN mkdir -p /data

ENV NODE_ENV=production
ENV HOST=0.0.0.0
ENV DATABASE_PATH=/data/sentinel_ward.db

CMD ["node", "src/server.js"]
