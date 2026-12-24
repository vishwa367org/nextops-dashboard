
# Stage 1: Build React + TypeScript + Vite
FROM node:24-alpine AS builder

WORKDIR /app

# Install dependencies using the lockfile
COPY package.json package-lock.json ./
RUN npm ci --include=dev

# Copy application source
COPY . .

# Generate production build
RUN npm run build


# Stage 2: Serve static frontend using non-root Nginx
FROM nginxinc/nginx-unprivileged:stable-alpine

# Copy custom Nginx configuration
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Copy compiled frontend assets
COPY --from=builder /app/dist/ /usr/share/nginx/html/

USER 101

EXPOSE 8080

# Container health check
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8080/healthz || exit 1

CMD ["nginx", "-g", "daemon off;"]
