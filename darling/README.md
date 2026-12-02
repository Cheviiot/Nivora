# Darling

Darling запускает совместимые программы macOS в Linux. Пакет Nivora содержит среду для программ командной строки. Совместимость конкретной программы можно проверить в [базе приложений Darling](https://appdb.darlinghq.org/).

ALT Linux p11 · x86_64

## Установка

**Лицензия проекта** — [GNU GPL 3.0](https://github.com/darlinghq/darling/blob/v0.1.20260608/LICENSE). У отдельных компонентов свои лицензии. Пакет собран из [официального релиза Darling](https://github.com/darlinghq/darling/releases/tag/v0.1.20260608).

```bash
sudo stplr install nivora/darling
```

## Запуск

От обычного пользователя выполните `darling shell uname`. При первом запуске Darling создаст окружение в `~/.darling`. Если запуск прошёл успешно, команда выведет `Darwin`.

Укажите абсолютный путь в `DPREFIX`, если хотите хранить окружение в другом месте. Разместите его на локальной файловой системе с поддержкой OverlayFS. Чтобы открыть интерактивную оболочку, выполните `darling shell`. Команда `darling shutdown` останавливает окружение. [Документация оболочки](https://docs.darlinghq.org/darling-shell.html)

## Образы DMG и пакеты APP

Для совместимого образа выполните `hdiutil attach LinuxHome/Downloads/SomeApp.dmg` внутри `darling shell`. Команда покажет путь подключения в `/Volumes`. Из него можно скопировать каталог `SomeApp.app` и обратиться к совместимой программе по пути внутри `Contents/MacOS`. Подключение образа или копирование `.app` само по себе не подтверждает совместимость приложения. Пакет Nivora рассчитан на работу из оболочки. [Установка программ в Darling](https://docs.darlinghq.org/installing-software.html)

[Подключение Nivora](../.github/docs/installation.md) · [Каталог приложений](../README.md)

В релизе `v0.1.20260608` отсутствуют `darling-desktop` и обработчик DMG для файлового менеджера. Они появились в [более новой ревизии upstream](https://github.com/darlinghq/darling/tree/075d09fd2d322821ce2eb1054ab0aa91b7601561/src/desktop-integration). Пакет использует проверяемые готовые DEB релиза. Графический компонент этих DEB требует версии библиотек FFmpeg, отличающиеся от поставляемых p11.
