FROM oven/bun:1.3.5 AS base
WORKDIR /app

# Install dependencies from lockfile first for layer caching
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile

FROM base AS dev
COPY . .
EXPOSE 3000
CMD ["bun", "node_modules/.bin/next", "dev", "--hostname", "0.0.0.0", "--port", "3000"]
