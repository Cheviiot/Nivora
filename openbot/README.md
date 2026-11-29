# OpenBot Desktop

Настольное приложение для работы с ИИ-агентами. Пакет Nivora перепаковывает готовый Linux DEB из CI проекта OpenBot. Исполняемый файл, пункт меню и значки взяты из DEB.

ALT Linux p11 · x86_64

## Установка

**Лицензия** клиента — [MIT](https://github.com/CopilotKit/OpenBot/blob/v1.2.2/LICENSE).

```bash
sudo stplr install nivora/openbot
```

Откройте **OpenBot** из меню приложений или выполните `openbot`. Чтобы подключиться к своему серверу OpenBot, выберите **Connect to it**.

## Источник пакета

Версия рецепта соответствует полю `releaseVersion` производителя. Для тега `v1.2.2` upstream CI выпустил Linux DEB с внутренним номером `1.2.3-internal.1698.gbf3c31dacafc`. Этот номер показывает само приложение. У артефактов Actions ограничен срок хранения, поэтому Nivora хранит копию исходного DEB с проверкой SHA-256. [Сборка upstream](https://github.com/CopilotKit/OpenBot/actions/runs/46101544520) · [Копия DEB](https://github.com/Cheviiot/Nivora/releases/tag/openbot-desktop-v1.2.2)
