# Сервер раздачи 2fa

Сервер отдаёт три статических дерева:

| URL | Каталог | Что внутри |
|---|---|---|
| `https://apt.slink.ws` | `/opt/2fa/apt` | `pool/`, `dists/`, `2fa-repo.gpg` |
| `https://apk.slink.ws` | `/opt/2fa/apk` | `stable/<arch>/*.apk`, `APKINDEX.tar.gz`, `2fa-apk.rsa.pub` |
| `https://tap.slink.ws` | `/opt/2fa/tap` | `2fa-*.tar.gz`, `2fa-gui-*.tar.gz`, `.sha256` |

`repo.slink.ws` — DNS-имя самого хоста (для SSH); `apt/apk/tap.slink.ws` —
HTTP-алиасы. Все имена должны указывать на один сервер.

## 1. DNS и TLS

A-записи:

```
repo.slink.ws      -> 185.221.155.88   (DNS only, для SSH)
apt.slink.ws       -> 185.221.155.88
apk.slink.ws       -> 185.221.155.88
tap.slink.ws       -> 185.221.155.88
```

Если используется Cloudflare, для `repo.slink.ws` включите DNS-only (SSH
через прокси не работает). Для HTTP-имён можно включить прокси, но тогда
убедитесь, что кэш не держит `dists/` и `APKINDEX.tar.gz` (Caddyfile уже
отдаёт для них `no-cache`).

TLS: Caddy сам получит сертификаты. Если используется wildcard
`*.slink.ws`, настройте DNS-01 или подложите существующий сертификат.

## 2. Пользователь и SSH

```bash
useradd -m -s /bin/bash ci-2fa
install -d -m 700 -o ci-2fa -g ci-2fa /home/ci-2fa/.ssh
# с локальной машины:
#   ssh-copy-id -i release/keys/2fa_deploy.pub ci-2fa@repo.slink.ws
```

Проверка:

```bash
ssh -i release/keys/2fa_deploy ci-2fa@repo.slink.ws 'id; ls -ld /opt/2fa'
```

Если SSH на нестандартном порту, задайте `TWOFA_SSH_PORT`/`REPO_SSH_PORT`.

## 3. Пакеты на сервере

Debian/Ubuntu:

```bash
apt-get update
apt-get install -y apt-utils rsync openssh-server ca-certificates curl
```

Для apk-индексатора нужен `apk` или `apk.static`. На Debian/Ubuntu проще
всего положить статический бинарник Alpine в `/usr/local/bin/apk.static`:

```bash
# пример; версию/архитектуру подставьте под сервер
curl -fL -o /usr/local/bin/apk.static \
  https://dl-cdn.alpinelinux.org/alpine/v3.22/main/x86_64/apk-tools-static-2.14.4-r0.apk
# это .apk, его нужно распаковать:
mkdir -p /tmp/apk-static && tar -xzf /usr/local/bin/apk.static -C /tmp/apk-static
install -m 755 /tmp/apk-static/sbin/apk.static /usr/local/bin/apk.static
```

Либо используйте Alpine-хост и установите `apk-tools`.

GPG на сервере не нужен: apt-метаданные подписываются в CI. `abuild` на
сервере тоже не нужен: apk-пакеты и APKINDEX подписываются в CI.

## 4. Установка скриптов и каталогов

Из корня репозитория (можно скопировать `release/` на сервер):

```bash
sudo bash release/server/install.sh
```

Скрипт:

- создаёт `/opt/2fa/{apt,apk,tap}` и подкаталоги;
- ставит `/usr/local/bin/2fa-apt-index`, `2fa-apk-index`, `2fa-prune-tap`;
- выставляет владельца `ci-2fa`.

Проверка:

```bash
command -v 2fa-apt-index 2fa-apk-index 2fa-prune-tap
ls -la /opt/2fa/apt /opt/2fa/apk /opt/2fa/tap
```

## 5. Caddy

`release/server/Caddyfile` — три site-блока. Подключите его к основному
Caddyfile:

```caddyfile
import /etc/caddy/2fa.caddy
```

или скопируйте содержимое в `/etc/caddy/Caddyfile`. Проверка и перезагрузка:

```bash
caddy validate --config /etc/caddy/Caddyfile
systemctl reload caddy
```

Caddy должен читать `/opt/2fa` (обычно он работает от root или от группы,
которой доступны каталоги). Если Caddy в Docker — смонтируйте `/opt/2fa`
в контейнер и поправьте `root`.

## 6. Первая публикация

После первого запуска `publish-apt` появятся:

```
/opt/2fa/apt/pool/stable/main/2/2fa/2fa_0.1.0-1_amd64.deb
/opt/2fa/apt/pool/stable/main/2/2fa-gui/2fa-gui_0.1.0-1_amd64.deb
/opt/2fa/apt/dists/stable/Release
/opt/2fa/apt/dists/stable/InRelease
/opt/2fa/apt/2fa-repo.gpg
```

`publish-apk` создаст:

```
/opt/2fa/apk/stable/x86_64/2fa-0.1.0-r1.apk
/opt/2fa/apk/stable/x86_64/APKINDEX.tar.gz
/opt/2fa/apk/2fa-apk.rsa.pub
```

`publish-tap` создаст архивы в `/opt/2fa/tap/`.

## 7. Права и ротация

- `pool/` и `*.apk`/`*.tar.gz` — иммутабельные файлы; старые версии удаляет
  серверный индексатор (3 ревизии текущей версии, по одной ревизии двух
  предыдущих версий).
- `dists/` и `APKINDEX.tar.gz` пересоздаются при каждой публикации.
- Не редактируйте `dists/` и `APKINDEX.tar.gz` вручную: их перезапишет
  следующая публикация.
