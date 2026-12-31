FROM node:22-bookworm-slim AS client
WORKDIR /src

COPY package.json yarn.lock .npmrc ./
COPY scripts/public-files.sh ./scripts/public-files.sh
# Optional deps carry the native lightningcss and Tailwind binaries; keep them.
RUN yarn install --frozen-lockfile

COPY . .
# When the arg is empty it must stay unset: Vite lets an empty process env var
# beat the value in .env.
ARG VITE_BRAND_NAME
RUN if [ -n "$VITE_BRAND_NAME" ]; then export VITE_BRAND_NAME; else unset VITE_BRAND_NAME; fi && yarn build:client

FROM golang:1.26-alpine AS backend
WORKDIR /app

COPY backend/go.mod backend/go.sum ./
RUN go mod download
COPY backend/*.go backend/settings-schema.json ./
COPY --from=client /src/dist ./dist
RUN CGO_ENABLED=0 GOOS=linux go build -a -installsuffix cgo -o main .

FROM alpine:3.21
RUN apk add --no-cache ca-certificates su-exec \
  && adduser -D -H -u 10001 logspy \
  && mkdir -p /app/data /app/log \
  && chown -R logspy:logspy /app
WORKDIR /app
COPY --from=backend --chown=logspy:logspy /app/main /app/main
COPY scripts/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod 755 /usr/local/bin/docker-entrypoint.sh
# Starts as root only to take over volumes of older images, then runs the server
# as logspy.
ENTRYPOINT ["docker-entrypoint.sh"]
# Panel and API share this port. Logs live in /app/log, the database in /app/data.
EXPOSE 6752
CMD ["/app/main"]
