# syntax=docker/dockerfile:1

# ---------------------------------------------------------------------------
# Stage 1: build the static site with Hugo
# ---------------------------------------------------------------------------
# Official Hugo image: includes Dart Sass (needed for the theme's SCSS) and git.
# Keep this in step with the Hugo version used locally.
ARG HUGO_VERSION=0.172.3
ARG NGINX_VERSION=1.30

FROM ghcr.io/gohugoio/hugo:v${HUGO_VERSION} AS builder

# Override at build time if you want absolute URLs, e.g. https://sedadigital.studio/
ARG HUGO_BASEURL=/
ARG HUGO_ENV=production

# Theme is a git submodule. Coolify normally clones submodules; if it did not,
# the build fetches the theme at this pinned commit instead of failing.
ARG THEME_REPO=https://github.com/zerostaticthemes/hugo-serif-theme.git
ARG THEME_COMMIT=4abfc966ff5459041863d941682fe516d7af98cc

# The builder stage is thrown away, so running it as root is harmless and
# avoids permission problems with the copied files.
USER root
WORKDIR /src

COPY . .

RUN set -eux; \
    if [ ! -f themes/hugo-serif-theme/theme.toml ]; then \
      rm -rf themes/hugo-serif-theme; \
      git init -q themes/hugo-serif-theme; \
      git -C themes/hugo-serif-theme remote add origin "$THEME_REPO"; \
      git -C themes/hugo-serif-theme fetch -q --depth 1 origin "$THEME_COMMIT"; \
      git -C themes/hugo-serif-theme checkout -q FETCH_HEAD; \
    fi; \
    HUGO_ENVIRONMENT="$HUGO_ENV" hugo build \
      --gc \
      --minify \
      --cleanDestinationDir \
      --baseURL "$HUGO_BASEURL" \
      --destination /public; \
    # Netlify-only file; Nginx handles 404s itself.
    rm -f /public/_redirects

# ---------------------------------------------------------------------------
# Stage 2: serve the generated files with Nginx
# ---------------------------------------------------------------------------
FROM nginx:${NGINX_VERSION}-alpine AS runtime

# Drop the default site and the stock HTML pages.
RUN rm -rf /etc/nginx/conf.d/default.conf /usr/share/nginx/html/*

COPY docker/nginx.conf /etc/nginx/conf.d/site.conf
COPY --from=builder /public /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget -q --spider http://127.0.0.1/healthz || exit 1

# The base image's entrypoint and CMD (nginx -g 'daemon off;') are kept.
