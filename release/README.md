# Релизы 2fa

Здесь лежит вся релизная обвязка: сборка пакетов, подпись и публикация
apt/apk/Homebrew-tap на публичный статический сервер.

Схема из двух этапов:

1. **GitHub Actions** собирает GitHub Release: CLI для Linux/macOS/Windows,
   GUI для Linux/macOS/Windows, `SHA256SUMS`.
2. **Gitea Actions** (репозиторий-зеркало) собирает Linux-пакеты и публикует
   их на сервер `repo.slink.ws`:
   - apt: CLI `2fa` (amd64/arm64) + GUI `2fa-gui` (amd64);
   - apk: CLI `2fa` (x86_64/aarch64), без GUI;
   - Homebrew tap: формулы `twofa` и `twofa-gui` для macOS.

Почему два этапа: GitHub-hosted runners не видят приватный `git.slink.ws`
(192.168.90.250), а Gitea-раннеры не собирают macOS/Windows GUI. Поэтому
GitHub делает кросс-платформенные артефакты, а Gitea — Linux-пакеты и
публикацию.

## Структура

```
release/
  settings.env          единая конфигурация (хост, пути, URL, имена пакетов)
  ci/                   сборка и публикация
    common.sh
    import-secrets.sh
    pkgs.sh             Gitea Packages Generic — обмен артефактами между jobs
                        (2fa-release-deb/darwin/apk)
    build-deb.sh
    build-darwin.sh
    build-apk.sh
    publish-apt.sh
    publish-apk.sh
    publish-tap.sh
  apt/index.sh          серверный индексатор apt (2fa-apt-index)
  apk/index.sh          серверный индексатор apk (2fa-apk-index)
  apk/APKBUILD
  tap/                  генерация формул и серверная ротация (2fa-prune-tap)
  linux/                .desktop и сборка GUI .deb
  macos/make-app.sh     .app + icns + ad-hoc подпись
  keys/generate.sh      генерация SSH/GPG/APK-ключей
  server/               установка серверных скриптов и Caddy
  gitea-dispatch.sh     mirror-sync + workflow_dispatch в Gitea
```

`settings.env` — единственное место, где меняются адреса и пути. Секретов в
нём нет.

## 1. Подготовка GitHub

Репозиторий: `mvkvl/2fa`, публичный. Нужен тег вида `v0.1.0`.

Workflow `.github/workflows/release.yml` срабатывает на push тега `v*` или
вручную (`workflow_dispatch`, вход `tag`). Он собирает:

- CLI: `linux/amd64`, `linux/arm64`, `darwin/amd64`, `darwin/arm64`,
  `windows/amd64`, `windows/arm64`;
- GUI Linux amd64: `.deb` и `.tar.gz`;
- GUI macOS: `.app.zip` и `.app.tar.gz` для arm64/amd64, ad-hoc подпись;
- GUI Windows amd64: `.zip`.

Имена ассетов, на которые рассчитывает Gitea:

```
2fa_<VERSION>_<os>_<arch>.tar.gz|zip
2fa-gui_<VERSION>-1_<arch>.deb
2fa-gui_<VERSION>_linux_amd64.tar.gz
2fa-gui_<VERSION>_darwin_<arch>.app.tar.gz
2fa-gui_<VERSION>_darwin_<arch>.zip
2fa-gui_<VERSION>_windows_amd64.zip
SHA256SUMS
```

`VERSION` — тег без `v`; версия deb — `<VERSION>-1`.

## 2. Подготовка Gitea

Нужен репозиторий `mvkvl/2fa` в Gitea. Два варианта:

- **pull mirror** GitHub → Gitea (как в примере `wirescale`). Push тега в
  GitHub не запускает workflow в pull-mirror, поэтому публикация запускается
  вручную через `workflow_dispatch` (см. `gitea-dispatch.sh`);
- **обычный репозиторий**, куда вы пушите тег из GitHub. Тогда сработает
  `on: push: tags: v*`.

Включите Actions и создайте раннеры с метками:

- `linux-lite` — prepare/publish-gate (лёгкие задачи);
- `linux-cli` — сборка deb и darwin-архивов (Go, dpkg-deb);
- `linux-apk` — Alpine-раннер с `abuild`, `apk`, `abuild-sign`; на нём же
  выполняются публикации (нужны `rsync`, `gpg`, `curl`, `openssh-client`).

Если метки отличаются, поправьте `runs-on` в `.gitea/workflows/publish.yml`.

### Secrets

| Секрет | Что это |
|---|---|
| `PACKAGES_TOKEN` | Gitea PAT: `read:repository`, `write:package`. Нужен для Gitea Packages и клонирования приватного репозитория. |
| `REPO_SSH_KEY` | base64 приватного SSH-ключа deploy-пользователя сервера. |
| `REPO_GPG_KEY` | base64 приватного GPG-ключа `2fa-repo` (подпись apt). |
| `APK_SIGN_KEY` | base64 приватного RSA-ключа `2fa-apk.rsa` (подпись apk). |
| `TAP_GITHUB_TOKEN` | GitHub PAT с правом `contents:write` на tap-репозиторий. |

### Переменные репозитория (vars)

| Переменная | По умолчанию |
|---|---|
| `REPO_SSH_PORT` | `22` |
| `GITHUB_REPO` | `mvkvl/2fa` |
| `TAP_REPO_SLUG` | `mvkvl/homebrew-tap` |
| `PKG_OWNER` | `mvkvl` |

`PACKAGES_TOKEN` можно не давать право на Actions: dispatch делает локальный
скрипт с отдельным токеном.

## 3. Сервер раздачи

Подразумевается хост `repo.slink.ws` (185.221.155.88) с публичными
HTTP-алиасами:

- `https://apt.slink.ws` → `/opt/2fa/apt`
- `https://apk.slink.ws` → `/opt/2fa/apk`
- `https://tap.slink.ws` → `/opt/2fa/tap`

Если используется другой сервер/домены — поменяйте `REPO_HOST`, `*_DIR`,
`*_BASE_URL` в `release/settings.env` и Caddyfile.

Подробная установка — в `release/server/README.md`. Кратко:

```bash
# на сервере, от root
useradd -m -s /bin/bash ci-2fa
install -d -m 700 -o ci-2fa -g ci-2fa /home/ci-2fa/.ssh
# добавить публичный ключ release/keys/2fa_deploy.pub в authorized_keys
bash release/server/install.sh
```

Скрипт `install.sh` ставит `2fa-apt-index`, `2fa-apk-index`,
`2fa-prune-tap` в `/usr/local/bin` и создаёт каталоги. Caddyfile — рядом,
в `release/server/Caddyfile`.

## 4. Ключи

```bash
cd release
./keys/generate.sh
```

Скрипт создаёт:

- `release/keys/2fa_deploy` + `.pub` — SSH deploy-ключ;
- `release/keys/gpg/` — GNUPGHOME с ключом `2fa-repo`;
- `release/keys/2fa-repo.asc` / `.asc.pub` — приватный/публичный GPG;
- `release/keys/2fa-apk.rsa` + `.pub` — RSA для apk;
- `release/keys/secrets.env` — base64-значения для секретов Gitea.

Публичные ключи копируются в `release/apt/2fa-repo.gpg` и
`release/apk/2fa-apk.rsa.pub`. Приватные файлы и `secrets.env` уже в
`.gitignore` — не коммитьте их.

Добавьте `release/keys/2fa_deploy.pub` в `authorized_keys` пользователя
`ci-2fa` на сервере. Значения из `secrets.env` перенесите в Gitea Secrets.

## 5. Homebrew tap

Создайте публичный репозиторий `mvkvl/homebrew-tap` с каталогом `Formula/`.
Токен `TAP_GITHUB_TOKEN` должен уметь пушить в него.

Формулы:

- `Formula/twofa.rb` — CLI, устанавливает бинарник `2fa`;
- `Formula/twofa-gui.rb` — GUI, устанавливает `2fa.app` и обёртку
  `2fa-gui`.

Имя `twofa`, а не `2fa`, потому что Homebrew не умеет классы, начинающиеся
с цифры. Пользователь ставит `brew install twofa`, а запускает `2fa`.

## 6. Выпуск

1. Убедитесь, что `VERSION` совпадает с будущим тегом (`0.1.0`).
2. Смержите `develop` в `master` (релиз идёт с `master`).
3. Поставьте тег и запушьте:

```bash
git tag -a v0.1.0 -m "2fa 0.1.0"
git push origin master
git push origin v0.1.0
```

4. Дождитесь GitHub Release. Проверьте, что в релизе есть все ассеты.
5. Запустите публикацию в Gitea:

```bash
export GITEA_TOKEN=...            # write:repository
./release/gitea-dispatch.sh v0.1.0
```

или вручную: Actions → `publish` → Run workflow → `tag=v0.1.0`,
`publish=true`, `with_gui=true`.

Workflow можно перезапускать: build-джобы складывают артефакты в Gitea
Packages `2fa-release-deb`, `2fa-release-darwin` и `2fa-release-apk`
версии `<VERSION>-1` (через `pkgs.sh replace`), publish-джобы можно
запускать по отдельности (`publish-apt`, `publish-apk`, `publish-tap`).

## 7. Проверка

```bash
curl -fsS https://apt.slink.ws/dists/stable/Release | head
curl -fsS https://apk.slink.ws/stable/x86_64/APKINDEX.tar.gz | tar -tzf - | head
curl -fsS https://tap.slink.ws/2fa-0.1.0-darwin-arm64.tar.gz | tar -tzf - | head
```

apt:

```bash
docker run --rm -it ubuntu:24.04 bash
# внутри:
apt-get update
apt-get install -y ca-certificates curl gnupg
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://apt.slink.ws/2fa-repo.gpg > /etc/apt/keyrings/2fa-repo.gpg
echo "deb [signed-by=/etc/apt/keyrings/2fa-repo.gpg] https://apt.slink.ws stable main" > /etc/apt/sources.list.d/2fa.list
apt-get update && apt-get install -y 2fa && 2fa --version
```

apk:

```bash
docker run --rm -it alpine:3.22 sh
# внутри:
wget -O /etc/apk/keys/2fa-apk.rsa.pub https://apk.slink.ws/2fa-apk.rsa.pub
echo "https://apk.slink.ws/stable" >> /etc/apk/repositories
apk update && apk add 2fa && 2fa --version
```

Homebrew — на macOS:

```bash
brew tap mvkvl/tap
brew install twofa
2fa --version
```

## 8. Если что-то сломалось

- **В Gitea нет тега после mirror-sync.** Повторите `gitea-dispatch.sh`;
  проверьте, что mirror синхронизирован и токен имеет `write:repository`.
- **`PACKAGES_TOKEN` 401/403.** Проверьте срок и scopes: `read:repository`,
  `write:package`.
- **`Permission denied (publickey)`.** Проверьте `REPO_SSH_KEY`, пользователя
  `ci-2fa`, порт `REPO_SSH_PORT`, `authorized_keys`.
- **`gpg: no secret key`.** Секрет `REPO_GPG_KEY` должен быть base64
  armored private key; `import-secrets.sh --gpg` импортирует его.
- **`abuild: command not found` / `abuild-sign`.** Нужен Alpine-раннер с
  `abuild`, `apk`, `abuild-sign`; ключ — `APK_SIGN_KEY`.
- **`apt-ftparchive: command not found`.** На сервере установите `apt-utils`.
- **`apk index` не найден.** На Debian/Ubuntu положите `apk.static` в PATH
  (из Alpine) или используйте Alpine-хост.
- **Homebrew не видит формулу.** Проверьте, что репозиторий называется
  `homebrew-tap`, файлы лежат в `Formula/`, а классы — `Twofa`/`TwofaGui`.

## Ограничения

- macOS-приложение подписано ad-hoc, без нотаризации Apple. Для распространения
  без предупреждений Gatekeeper нужен Developer ID и нотаризация.
- Windows GUI не подписан; SmartScreen может предупреждать.
- Linux GUI собирается только для amd64. arm64 потребует отдельного
  runner/кросс-сборки с GTK/WebKit.
- apt/apk/tap публикуются независимо: атомарности между тремя репозиториями
  нет. Если publish-джоба упала, её можно перезапустить.
