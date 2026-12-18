# ---------- Stage 1: build the app (TypeScript + browserify) ----------
# Full Node image (includes git, needed by the todomvc-common dependency).
FROM node:22 AS build
WORKDIR /app

# Skip the Cypress binary: not needed to serve the app
ENV CYPRESS_INSTALL_BINARY=0

COPY package.json package-lock.json .npmrc ./
RUN npm ci --no-audit --no-fund

COPY . .
RUN npm run build

# ---------- Stage 2: lightweight final image (static nginx) ----------
FROM nginx:1.30-alpine-slim
RUN apk upgrade --no-cache

ARG VERSION=dev
LABEL org.opencontainers.image.title="todomvc" \
      org.opencontainers.image.version="${VERSION}"

COPY nginx.conf /etc/nginx/conf.d/default.conf

# Only the files loaded by index.html, at the same paths
WORKDIR /usr/share/nginx/html
COPY --from=build /app/index.html                                 ./
COPY --from=build /app/js/bundle.js                               js/
COPY --from=build /app/node_modules/todomvc-common/base.css       node_modules/todomvc-common/
COPY --from=build /app/node_modules/todomvc-app-css/index.css     node_modules/todomvc-app-css/
COPY --from=build /app/node_modules/director/build/director.js    node_modules/director/build/

EXPOSE 80
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1/healthz || exit 1