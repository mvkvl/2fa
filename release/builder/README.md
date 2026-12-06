# Builder-образы 2fa

Задача: сборка идёт в контейнере, а не на хосте раннера. Раннер остаётся
универсальным; конкретная среда сборки задаётся образом через метку.

## Образы

| Образ | База | Для чего |
|---|---|---|
| `cr.slink.ws/slink/2fa-builder-linux:<tag>` | debian trixie | CLI (Go), GUI `2fau` (cgo, GTK4/WebKitGTK 6.0), упаковка deb |
| `cr.slink.ws/slink/2fa-builder-apk:<tag>` | alpine 3.20 | CLI (Go) и упаковка/подпись `.apk` через abuild |

## Как подключить к Gitea

Gitea Runner умеет привязывать метку к образу: `label:docker://image`.
На раннере добавьте метки:

```
2fa-linux:docker://cr.slink.ws/slink/2fa-builder-linux:1
2fa-apk:docker://cr.slink.ws/slink/2fa-builder-apk:1
```

и используйте в workflow:

```yaml
jobs:
  build-debian:
    runs-on: [2fa-linux]
  build-alpine:
    runs-on: [2fa-apk]
```

Джоб выполняется внутри образа; зависимости хоста не нужны. `actions/checkout`
работает (в обоих образах есть `git` и `nodejs`).

## Ключи

Ключи подписи в образ не попадают. Они импортируются в job из секретов
(`release/ci/import-secrets.sh`), как и раньше.

## Пересборка

```bash
# сборка + push (podman по умолчанию)
podman login --tls-verify=false cr.slink.ws
release/builder/build.sh          # оба образа
release/builder/build.sh linux    # только linux
release/builder/build.sh apk      # только apk

# только собрать локально
BUILDER_PUSH=0 release/builder/build.sh apk

# явно docker
BUILDER_ENGINE=docker release/builder/build.sh linux
```

Скрипт сам выбирает podman, если он есть, иначе docker. Образ собирается
под `linux/amd64` (`BUILDER_PLATFORM`), push в HTTP-регистри идёт с
`--tls-verify=false` (`BUILDER_INSECURE=0` для HTTPS-регистри). Если
`cr.slink.ws` не резолвится на хосте сборки, передайте
`BUILDER_ADD_HOST=cr.slink.ws:<ip>`.

После обновления Go или dev-пакетов поднимите тег (`BUILDER_TAG=2`) и
поправьте `runs-on`/label, чтобы джобы не подхватили старый образ.
