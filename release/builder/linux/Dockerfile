# builder/linux — сборка 2fa (CLI + GUI) в deb.
# amd64, cgo для GUI. Ключи подписи в образ не кладём.
FROM debian:trixie-slim

ARG TARGETARCH
ARG GO_VERSION=1.27.1

ENV DEBIAN_FRONTEND=noninteractive \
    PATH=/usr/local/go/bin:$PATH \
    LANG=C.UTF-8

RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      ca-certificates \
      curl \
      git \
      nodejs \
      build-essential \
      dpkg-dev \
      fakeroot \
      gnupg \
      pkg-config \
      libgtk-4-dev \
      libwebkitgtk-6.0-dev \
      libx11-dev \
      xz-utils \
      file \
 && rm -rf /var/lib/apt/lists/*

# Go: тарболл с go.dev, SHA по TARGETARCH.
RUN set -eux; \
    case "${TARGETARCH:-amd64}" in \
      amd64) GO_ARCH=amd64; GO_SHA=63d339f0da5ab53635a56f2490a7984dfe12dfcff22ad749f63edaf590168445 ;; \
      arm64) GO_ARCH=arm64; GO_SHA=3450b45a3f9ee8568792736a5c5e70a1f2e9b36c35a8f74958c03e51d7d92bec ;; \
      *) echo "unsupported arch: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${GO_ARCH}.tar.gz" -o /tmp/go.tgz; \
    echo "${GO_SHA}  /tmp/go.tgz" | sha256sum -c -; \
    tar -C /usr/local -xzf /tmp/go.tgz; \
    rm /tmp/go.tgz; \
    go version

# Проверка, что GUI-зависимости на месте (падает на сборке образа, а не в CI).
RUN pkg-config --exists gtk4 \
 && pkg-config --exists webkitgtk-6.0 \
 && pkg-config --exists x11 \
 && echo "gtk4/webkitgtk-6.0/x11 ok"

WORKDIR /build
