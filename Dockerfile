# syntax=docker/dockerfile:1
FROM node:24-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6 AS base
ENV NVIM_APPNAME=review LANG=C.UTF-8 COLORTERM=truecolor \
    PATH=/opt/tools/node_modules/.bin:$PATH
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates git libgomp1 ripgrep && rm -rf /var/lib/apt/lists/*

FROM base AS plugins
RUN apt-get update && apt-get install -y --no-install-recommends curl build-essential
COPY docker/plugins.sh docker/parsers.lua /build/
ARG TARGETARCH
RUN sh /build/plugins.sh "$TARGETARCH"

FROM base AS tools
WORKDIR /opt/tools
COPY docker/package*.json ./
RUN npm ci --ignore-scripts --no-audit --no-fund

FROM base AS runtime
COPY --from=tools /opt/tools /opt/tools
COPY --from=plugins /opt/nvim /opt/nvim
COPY --from=plugins /opt/site /opt/site
ENV PATH=/opt/nvim/bin:$PATH HOME=/home/node SHELL=/bin/bash \
    GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 GIT_NO_LAZY_FETCH=1
RUN git config --system safe.directory /workspace && \
    git config --system init.defaultBranch main
USER node
WORKDIR /workspace
COPY nvim/ /home/node/.config/review/
ENTRYPOINT ["nvim"]
