# Релизы 2fa

Релизная обвязка: сборка пакетов, подпись и публикация `apt` / `apk` /
Homebrew-tap в S3 через сервис `repo-pub`. Никакого `rsync`/`ssh` и Gitea
Packages: каждый джоб читает и пишет только S3 по presigned URL, а `repo-pub`
выдаёт планы загрузки, публикует и чистит.

```
prepare → build ─────────────┬→ sign-apt  ─┐
        → build-gui-arm64 ────┤            │
        → build-darwin-gui ───┘            ├→ publish → smoke
        → build-apk ───────────────────────┘
                                            └→ tap (только stable, CLI + GUI darwin)
prune (schedule / workflow_dispatch)
```

## 0. Матрица артефактов

| Артефакт | Где собирается | Раннер / образ | Каталог |
|---|---|---|---|
| CLI `.deb` amd64 + arm64 | `build` | `gitea-gui-wails` (trixie, Go) | apt |
| GUI `.deb` amd64 | `build` | `gitea-gui-wails` | apt |
| GUI `.deb` arm64 | `build-gui-arm64` (кросс) | `gitea-gui-wails-arm64` | apt |
| CLI darwin `tar.gz` amd64/arm64 | `build` | `gitea-gui-wails` (кросс-компиляция Go) | tap |
| GUI darwin `tar.gz` amd64/arm64 | `build-darwin-gui` | `macos-arm64` (нативный macOS) | tap |
| `.apk` x86_64/aarch64 | `build-apk` | `gitea-apk` | apk |

Правило: **arm64 GUI для Linux собирается кросс-образом на amd64**, а macOS GUI —
только на macOS-раннере (cgo/AppKit/SDK). GUI darwin-архив — это `tar.gz` с
бинарником `2fau`, не `.app`-бандл.

## 1. Раскладка и доступ

Bucket `slink-artifacts`, префиксы:

```
staging/2fa/<run>/...        сырые артефакты build-джобы (lifecycle 14 дней)
signed/2fa/<run>/<repo>/...  подписанные, вход для publish
live/2fa/<repo>/...          публичное, иммутабельно
```

`<run>` = `<run_number>-<sha7>`; `<repo>` = `apt` | `apk` | `tap`.

Публичное чтение — по bucket policy только `live/*`:

```
https://firsts3.ru/slink-artifacts/live/2fa/apt/...
https://firsts3.ru/slink-artifacts/live/2fa/apk/...
https://firsts3.ru/slink-artifacts/live/2fa/tap/...
```

База вынесена в `ARTIFACTS_BASE_URL` (`release/settings.env`), а `APT_BASE_URL`
/ `APK_BASE_URL` / `TAP_BASE_URL` — производные. Когда появятся домены
`apt.slink.ws`/`apk.slink.ws`, достаточно переопределить их переменными, код
менять не нужно.

`repo-pub` (`REPO_PUB_URL`, по умолчанию `https://repo.slink.ws`) принимает
`Authorization: Bearer <token>` и умеет:

| Метод | Роль | Что |
|---|---|---|
| `POST /v1/upload-plan` | build (staging), sign (signed) | presigned PUT |
| `POST /v1/download-plan` | sign, publish | presigned GET |
| `POST /v1/publish` | publish | `signed/<run>/<repo>/*` → `live/2fa/<repo>/*`, индексы последними |
| `POST /v1/list` | publish, prune, sign | листинг `live/2fa/...` |
| `POST /v1/delete` | prune | удаление версий под `live/2fa/...` |

## 2. Каналы и версии

| Канал | Ветки / ref | apt suite | deb | apk | tap |
|---|---|---|---|---|---|
| stable | `master`, тег `v*` | `stable` | `X.Y.Z-R` | `X.Y.Z` + `pkgrel=R` | публикуется |
| unstable | `develop`, `feature/*`, `fix/*`, `chore/*`, `refactor/*` | `unstable` | `X.Y.Z~dev-R` | `X.Y.Z` + `pkgrel=R` | не публикуется |

Guard в `prepare` падает до сборки, если ветка не соответствует каналу.
`VERSION` обязан совпадать с тегом для stable (`v0.1.0` ↔ `0.1.0`); для
unstable версия берётся из `VERSION`.

`R` — максимальная существующая ревизия этой версии + 1. Считается в
`prepare` до сборки: `POST /v1/list` по `live/2fa/apt/pool/<suite>/`,
`live/2fa/apk/<suite>/` и `live/2fa/tap/`, разбор имён `2fa_X.Y.Z-R_*.deb`,
`2fa-X.Y.Z-rR.apk` и `2fa[-gui]-X.Y.Z[.R]-darwin-*.tar.gz`. Ревизия общая
для всех трёх поддеревьев (максимум + 1): tap не чистится `prune`, и его имена
иммутабельны, иначе повторный выпуск той же версии упрётся в 409. Вход `rev`
переопределяет её для всех репозиториев.

`~dev` сортируется ниже стабильной версии: stable-хост увидит апгрейд до
stable, а unstable-версию — никогда.

## 3. Файлы

```
release/
  settings.env          адреса, каналы, раскладка (без секретов)
  ci/
    common.sh           версия, канал, run id, maxrev
    s3.sh               curl+jq обёртка repo-pub (plan/upload/fetch/publish/list/delete)
    upload.sh           sha256 + s3.sh upload
    site.sh             рендер версий из индексов + PUT /v1/site
    apt-index.sh        Packages/Release + gpg-подпись → дерево apt/
    apk-index.sh        merge APKINDEX + abuild-sign → дерево apk/
    prune.sh            ротация live по KEEP_CUR_REVS / KEEP_PREV_VERS
    import-secrets.sh   ключи подписи Gitea → FS джобы (--gpg / --apk)
    build-deb.sh        CLI deb amd64/arm64
    build-darwin.sh     CLI tar.gz darwin amd64/arm64
    build-apk.sh        Alpine .apk x86_64/aarch64 (подпись abuild)
    jq_compat.py        python3-fallback для jq (macOS-раннер)
  linux/make-deb.sh     GUI deb (ARCH=amd64|arm64)
  apk/APKBUILD          рецепт Alpine
  tap/                  формулы Homebrew
site/                    лендинг 2fa.slink.ws (index.html, style.css, app.js)
.gitea/workflows/release.yml
.gitea/workflows/site.yml   отдельная выкатка сайта (ручной запуск)
```

## 4. Секреты и переменные

Секреты (Gitea → Settings → Secrets):

| Секрет | Для чего |
|---|---|
| `REPO_PUB_TOKEN_BUILD` | presigned PUT в `staging` (build) |
| `REPO_PUB_TOKEN_SIGN` | чтение staging, PUT в `signed` (sign) |
| `REPO_PUB_TOKEN_PUBLISH` | `download-plan`, `publish`, `list` |
| `REPO_PUB_TOKEN_PRUNE` | `list` + `delete` в `live` |
| `REPO_GPG_KEY` | base64 приватного GPG-ключа `slink` (sign-apt) |
| `APK_SIGN_KEY` | base64 приватного RSA для `.apk`/APKINDEX (build-apk) |
| `TAP_GITHUB_TOKEN` | push в GitHub-репозиторий tap |

Переменные (vars), необязательные:

| Переменная | По умолчанию |
|---|---|
| `REPO_PUB_URL` | `https://repo.slink.ws` |
| `ARTIFACTS_BASE_URL` | `https://firsts3.ru/slink-artifacts` |
| `GITHUB_REPO` | `mvkvl/2fa` |
| `TAP_REPO_SLUG` | `slink-ws/homebrew-tap` |

Токены и presigned URL передаются `curl` через конфиг на stdin, поэтому не
попадают в argv. Ключи подписи есть только в sign-джобах; build их не видит.

## 5. Метки раннеров

Сборка идёт в общих builder-образах из корня инфраструктурного репозитория
(`builder/`), ключи в образ не входят:

```
gitea-gui-wails:docker://cr.slink.ws/builder/gitea-gui-wails:1
gitea-gui-wails-arm64:docker://cr.slink.ws/builder/gitea-gui-wails-arm64:1
gitea-go:docker://cr.slink.ws/builder/gitea-go:1
gitea-apk:docker://cr.slink.ws/builder/gitea-apk:1
```

`build` — `gitea-gui-wails` (Go + GUI GTK4/WebKitGTK 6.0 + nodejs);
`build-gui-arm64` — `gitea-gui-wails-arm64` (кросс: amd64-хост, arm64 dev-пакеты,
`aarch64-linux-gnu-gcc`); `sign-apt`, `publish` — `gitea-go`; `build-apk`, `tap` —
`gitea-apk` (Go + abuild); `prepare`, `prune` — `linux-lite` (нужны `curl`, `jq`,
`apt-get`).

`build-darwin-gui` — раннер с меткой `macos-arm64` (нативный macOS, не образ).
Требования к нему:

- Xcode Command Line Tools (`clang`, `codesign` не нужен — подписи нет);
- Go (тот же мажор, что в builder-образах) в `PATH`;
- `git`, `tar`;
- `jq` **или** `python3` (`release/ci/s3.sh` берёт jq, иначе `jq_compat.py`);
- GNU `sha256sum` не обязателен: используется `shasum -a 256`.

`sudo`/`brew install` в job не выполняются: при отсутствии инструментов job
падает с перечнем недостающих. Описание образов и пересборка — `builder/README.md`.
`sign-apt` привязан к `environment: signing` — туда кладутся `REPO_GPG_KEY`
и `REPO_PUB_TOKEN_SIGN`.

## 6. Индексы

Индексы собирает sign-джоба из уже опубликованного live-индекса + новых
артефактов, без кэша архивов:

- **apt** (`apt-index.sh`): раскладка `pool/<suite>/main/<letter>/<pkg>/`;
  старый `dists/<suite>/main/binary-<arch>/Packages` берётся публичным GET
  (404 = пусто), новые записи добавляются через `apt-ftparchive packages`,
  затем `apt-ftparchive release` и подпись `Release.gpg` + `InRelease`.
- **apk** (`apk-index.sh`): старый `APKINDEX.tar.gz` — публичным GET
  (404 = пусто), записи с тем же `pkgver` заменяются, `apk index` поверх
  распакованного индекса + новых `.apk`, подпись `abuild-sign`.

Старые записи индекса, чей артефакт уже удалён `prune` из `live/`, при сборке
отбрасываются: apt — по `Filename` против листинга `live/2fa/apt/`, apk — по
имени `2fa-<V>.apk` против `live/2fa/apk/<suite>/<arch>/`. В `live` пакет
лежит под каноническим именем `<pkg>-<ver>-r<rel>.apk` — именно такой URL
строит `apk`; суффикс арки (`-x86_64`) остаётся только у файлов в `dist`.
Листинг
берётся `s3.sh list ... sign`; если он недоступен — предупреждение и прежнее
слияние, без падения. Поэтому мёртвые записи не накапливаются и не дают 404
на `apt-get download`/`apk fetch` старой версии.

`publish` копирует артефакты, затем индексы (`Packages*`, `Release*`,
`APKINDEX*`) последними. Объект, который уже лежит в `live` с теми же байтами
(размер и MD5-ETag), пропускается — повтор того же `publish` это no-op.
Конфликт (`409`) возникает только если на том же ключе лежат другие байты;
для нового релиза всё равно меняется `R`, поэтому имена файлов новые.

## 6.1 Сайт проекта

После `publish` apt/apk (и для stable, и для unstable) job `publish` запускает
`release/ci/site.sh`. Сайт — статические `site/index.html`, `site/style.css`,
`site/app.js`; они грузятся в бакет `slink-sites` под ключом `2fa/<path>` через
`PUT /v1/site` (роль/токен `publish`). Публично отдаётся на `https://2fa.slink.ws/`.

Версии скрипт берёт из публичных индексов, а не из входов workflow:

| Плейсхолдер | Источник |
|---|---|
| `{{STABLE_VERSION}}`, `{{STABLE_REV}}` | `apt.slink.ws/2fa/dists/stable/main/binary-amd64/Packages`, первая `Version: X.Y.Z-R` |
| `{{UNSTABLE_VERSION}}` | то же для `dists/unstable` (например `0.1.0~dev-3`) |
| `{{TAP_VER}}` | `tap.slink.ws/2fa/index.json`, самый свежий `2fa-gui-*-darwin-arm64.tar.gz`; fallback — env `TAP_VER` |
| `{{UPDATED_AT}}` | `date -u` на момент рендера |

Недоступный индекс оставляет значение пустым (в HTML отображается «—»).
`DRY_RUN=1` печатает версии и целевые URL без запросов; `SITE_DIR` переопределяет
каталог шаблонов (по умолчанию `<repo>/site`).

Сайт можно выкатить отдельно, без релиза: Actions → `site` → **Run workflow**
(`.gitea/workflows/site.yml`). Пайплайн запускает тот же `release/ci/site.sh`
с `REPO_PUB_TOKEN_PUBLISH` и не собирает пакеты; вход `dry_run` печатает версии
и URL без загрузки. Шаг `publish site` в `release.yml` сохранён — после релиза
сайт обновляется автоматически.

## 7. Запуск

Только вручную: Actions → `release` → **Run workflow**. На push и теги
сборка не запускается — релиз это осознанное действие.

| Вход | Значение |
|---|---|
| `channel` | `unstable` (по умолчанию) или `stable` |
| `ref` | ветка/тег; пусто — ветка, из которой запущен workflow |
| `rev` | переопределить `R` (оба репозитория) |
| `publish` | `false` — только сборка, без sign/publish/tap |
| `task` | `release` или `prune` |

Guard канала: `stable` требует `ref` = `master` или тег `vX.Y.Z`
(`VERSION` обязан совпасть с тегом); `unstable` — `develop`, `feature/*`,
`fix/*`, `chore/*`, `refactor/*`. Несовпадение падает в `prepare`.

`schedule` (еженедельно) выполняет только `prune`.

### Actions из Gitea, не с GitHub

Workflow использует `actions/checkout@v4`, но Gitea должен брать его из
собственного инстанса: `[actions] DEFAULT_ACTIONS_URL = self` в `app.ini`.
Перед первым запуском в Gitea должны быть импортированы репозитории
`actions/checkout` (и другие используемые actions) — обычным импортом, без
режима зеркала, публичные. Ничего с GitHub во время сборки не скачивается.

Локально (dry-run, без сети):

```bash
export DRY_RUN=1 RUN=42-abc1234
release/ci/s3.sh plan staging dist/2fa_0.1.0-1_amd64.deb
release/ci/s3.sh upload staging dist/2fa_0.1.0-1_amd64.deb
release/ci/s3.sh publish apt
```

## 8. Приватность и ротация

- `staging/*` истекает по lifecycle (14 дней); `live/*` не трогается.
- `prune` (`KEEP_CUR_REVS=3`, `KEEP_PREV_VERS=2`): текущую версию храним в
  трёх ревизиях, две предыдущие — по одной. Единица ретенции — **ревизия**, а
  не файл: все архитектуры выбранной ревизии сохраняются или удаляются вместе
  (иначе остаётся половина ревизии и установка ломается на одном из архов).
  Удаляются только артефакты (`pool/**`, `*.apk`); индексы prune не трогает —
  их пересобирает следующий sign→publish, отбрасывая записи на отсутствующие
  артефакты.
- Откат — повторный `publish` предыдущего подписанного run (если live не
  пересекается) либо `delete` новой версии prune-токеном.

## 9. Проверка установки

```bash
curl -fsS "$ARTIFACTS_BASE_URL/live/2fa/apt/dists/stable/Release" | head
curl -fsS "$ARTIFACTS_BASE_URL/live/2fa/apk/stable/x86_64/APKINDEX.tar.gz" | tar -tzf - | head
```

apt:

```bash
docker run --rm -it ubuntu:24.04 bash
apt-get update && apt-get install -y ca-certificates curl gnupg
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://firsts3.ru/slink-artifacts/live/2fa/apt/slink.gpg \
  > /etc/apt/keyrings/slink.gpg
echo "deb [signed-by=/etc/apt/keyrings/slink.gpg] \
https://firsts3.ru/slink-artifacts/live/2fa/apt stable main" \
  > /etc/apt/sources.list.d/2fa.list
apt-get update && apt-get install -y 2fa && 2fa --version
```

apk:

```bash
docker run --rm -it alpine:3.22 sh
wget -O /etc/apk/keys/slink-apk.rsa.pub \
  https://firsts3.ru/slink-artifacts/live/2fa/apk/slink-apk.rsa.pub
echo "https://firsts3.ru/slink-artifacts/live/2fa/apk/stable" >> /etc/apk/repositories
apk update && apk add 2fa && 2fa --version
```

## 10. Legacy

Серверные индексаторы и Caddy старой схемы rsync/ssh удалены
(`release/apt/index.sh`, `release/apk/index.sh`, `release/server/`); индексы
собирают `release/ci/apt-index.sh` и `release/ci/apk-index.sh`.

Осталось, но в новом пайплайне не используется:

- `release/tap/prune.sh` (`2fa-prune-tap`) — серверная ротация tap-архивов
  (tap не прунится: архивы мелкие и нужны формулам);
- `release/keys/generate.sh` — генерация ключей (SSH-часть устарела, нужны
  только GPG и APK).

## 11. Известные ограничения

- GUI macOS-архивы собираются в Gitea на раннере `macos-arm64` (нативно, amd64 и
  arm64) и публикуются в `live/2fa/tap` как `tar.gz` с бинарником `2fau`.
  Формула `twofa-gui` ставит `2fau` через `bin.install` (не `.app`-бандл).
- GUI Linux arm64 собирается кросс-образом `gitea-gui-wails-arm64` (amd64-хост +
  arm64 dev-пакеты); GUI darwin — только на macOS-раннере.
- `publish` выполняет smoke на `gitea-go` (debian, без `apk`), поэтому
  apk-smoke пропускается с предупреждением (apt-smoke и `gpg --verify` идут
  всегда).
