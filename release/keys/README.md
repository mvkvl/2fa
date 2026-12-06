# Ключи 2fa

Нужны два ключа — оба только для подписи артефактов:

| Ключ | Что подписывает | Куда |
|---|---|---|
| GPG `2fa-repo` | `Release`, `Release.gpg`, `InRelease` (apt) | `REPO_GPG_KEY` (base64) |
| RSA `2fa-apk.rsa` | `.apk` и `APKINDEX` (apk) | `APK_SIGN_KEY` (base64) |

SSH-ключ не нужен: публикация идёт через S3 + `repo-pub`.

## Генерация

```bash
cd release/keys
./generate.sh
```

Скрипт идемпотентен: существующие ключи не трогает. Пересоздать с нуля —
`./generate.sh --force` (необратимо: клиенты с прежними ключами перестанут
принимать репозиторий).

Флаги:

- `--out DIR` — куда положить приватные файлы (по умолчанию `release/keys/`);
- `--force` — удалить и сгенерировать заново.

## Что появится

```
release/keys/            (в .gitignore, кроме README и generate.sh)
  gpg/                   GNUPGHOME с ключом 2fa-repo
  2fa-repo.asc           приватный GPG-ключ (armored, для бэкапа)
  2fa-repo.gpg           публичный GPG-ключ (binary)
  2fa-repo.asc.pub       публичный GPG-ключ (armored)
  2fa-apk.rsa            приватный RSA-ключ apk
  2fa-apk.rsa.pub        публичный RSA-ключ
  secrets.env            base64-значения для Gitea Secrets (0600)
```

Публичные ключи дополнительно копируются в `release/apt/` и `release/apk/`;
при публикации джобы экспортируют их в S3, так что коммитить их не обязательно.

## Секреты Gitea

Репозиторий `slink/2fa` → Settings → Actions → Secrets:

| Секрет | Значение |
|---|---|
| `REPO_GPG_KEY` | base64 содержимого `2fa-repo.asc` |
| `APK_SIGN_KEY` | base64 содержимого `2fa-apk.rsa` |

Взять из `secrets.env`:

```bash
grep '^REPO_GPG_KEY=' secrets.env | cut -d= -f2- | pbcopy   # macOS
grep '^APK_SIGN_KEY=' secrets.env | cut -d= -f2- | pbcopy
```

`REPO_SSH_KEY` и `PACKAGES_TOKEN` от старой схемы больше не используются —
удалите их из секретов.

## Важно

- `release/keys/` не коммитится (кроме README и `generate.sh`).
- GPG-ключ создаётся без пароля: это sign-only ключ для метаданных apt, не для
  переписки. Пароль в CI всё равно некому вводить.
- Без приватных ключей нельзя выпустить новый релиз; без резервной копии
  потеря ключа означает смену ключей у всех клиентов.
- Проверить, что ключ читается: `gpg --list-secret-keys` (с
  `GNUPGHOME=release/keys/gpg`) и `openssl rsa -in 2fa-apk.rsa -check`.
