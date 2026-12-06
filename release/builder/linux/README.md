# builder/linux — образ для сборки 2fa (CLI + GUI) и упаковки deb.

База `debian:trixie-slim` (amd64). Внутри:

- Go (с go.dev, версия пинится `ARG GO_VERSION`);
- `dpkg-dev`, `fakeroot`, `build-essential` — deb и cgo;
- `pkg-config`, `libgtk-4-dev`, `libwebkitgtk-6.0-dev`, `libx11-dev` — GUI (`2fau`);
- `git`, `nodejs` — `actions/checkout@v4` внутри job-контейнера;
- `gnupg` — подпись индексов (ключ НЕ в образе, импортируется из секрета).

GUI собирается только нативно под amd64: cgo + GTK4/WebKitGTK 6.0.
Кросс-сборка GUI в arm64 требует отдельного образа с `:arm64`-пакетами и
кросс-тулчейном; пока не делаем.

```bash
docker build -t cr.slink.ws/slink/2fa-builder-linux:1 .
```
