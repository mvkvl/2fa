# builder/apk — сборка .apk (x86_64 + aarch64) для 2fa.
# Alpine = целевая платформа пакетов; abuild подписывает ключом из секретов.
# Ключи в образ не попадают: import-secrets.sh --apk кладёт их в job.
FROM alpine:3.20

ARG TARGETARCH
ARG GO_VERSION=1.27.1

ENV PATH=/usr/local/go/bin:$PATH

RUN apk add --no-cache \
      ca-certificates \
      curl \
      git \
      bash \
      sudo \
      fakeroot \
      abuild \
      apk-tools \
      openssl \
      nodejs \
      tar \
      xz \
 && rm -rf /var/cache/apk/*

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

# abuild отказывается работать от root; раннер-контейнер стартует как builder.
RUN adduser -D -h /home/builder builder \
 && echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder \
 && chmod 440 /etc/sudoers.d/builder \
 && mkdir -p /build \
 && chown builder:builder /build

# Проверка инструментов на сборке образа, а не в CI.
RUN abuild -h >/dev/null 2>&1 || true; \
    apk --version; \
    git --version; \
    node --version

USER builder
WORKDIR /build
