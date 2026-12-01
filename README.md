# MoonTrader Core Installer

[English](#english) | [Русский](#русский)

Official MoonTrader website: [moontrader.com](https://moontrader.com)  
Contact: Telegram [@Ruzor](https://t.me/Ruzor)

Unofficial project. This installer is not an official MoonTrader installation script. It was created by the author for personal use.

Неофициальный проект. Это не официальный скрипт установки MoonTrader; он сделан автором для собственного использования.

## English

Automatic MoonTrader Core installer for Ubuntu 22.04 x86_64 or newer VPS.

The script automates the manual Linux VPS setup flow: it updates the system, installs required libraries, creates compatibility files for `libtommath.so.0` and `libncurses.so.5`, downloads the x86-64 archive, unpacks the core, and starts `./MTCore` inside `tmux`.

After installation, the script creates a systemd service. This means MTCore will automatically start again inside the `mt` tmux session after a VPS reboot.

### Requirements

- Ubuntu 22.04 x86_64 or newer VPS.
- A user with `sudo`, or a `root` session.
- systemd.
- Internet access to download the MoonTrader archive.

### Quick Install

Download the installer directly from GitHub and run it:

```bash
wget -O install.sh https://raw.githubusercontent.com/RuzorSL/moontrader-core-installer/main/install.sh
bash install.sh
```

Or download the repository and run the file manually:

```bash
bash install.sh
```

By default, the core is installed directly in the selected user's home directory:

```text
~
```

For `root`, this is `/root`; for the `ubuntu` user, this is `/home/ubuntu`. Therefore, after logging in as that user, `./MTCore` starts the core directly.

After installation, the script automatically opens `tmux` with:

```bash
./MTCore
```

Continue the initial MoonTrader Core setup in that tmux session.

### Reconnect After Leaving SSH

```bash
tmux a -t mt
```

Detach from `tmux` without stopping MTCore:

```text
Ctrl+B, then D
```

### Autostart After VPS Reboot

The installer creates and enables this service:

```text
moontrader-core.service
```

Check status:

```bash
sudo systemctl status moontrader-core.service
```

Restart MTCore:

```bash
sudo systemctl restart moontrader-core.service
```

Stop MTCore:

```bash
sudo systemctl stop moontrader-core.service
```

### Uninstall

Stop MTCore, disable autostart, and remove the systemd service:

```bash
bash uninstall.sh
```

MoonTrader files in the user's home directory will be kept. The uninstall helper never removes a user's home directory.

For a dedicated installation such as the older `~/MoonTrader` layout, use:

```bash
bash uninstall.sh --purge-files --dir "$HOME/MoonTrader"
```

Purge uses Python 3 and downloads the current x86_64 release from the MoonTrader CDN as a reference. For an older release or offline use, add `--archive /path/to/original.tar.xz`. The executable must match the archive before the service stops. Purge removes matching release files and empty package directories, leaving logs, extra files and modified contents available for inspection. Purge requires a dedicated directory outside system trees (including `/usr`, `/var` and `/tmp`), with no symlinks in its path. Existing installations need no marker or reinstall.

### Notes

- The script is intended only for Ubuntu 22.04 x86_64 or newer.
- The script does not store or request exchange API keys, and does not request or store Moontrader license keys.
- The script downloads the MoonTrader archive from MoonTrader CDN.
- If you close SSH after installation, reconnect with `tmux a -t mt`.

## Русский

Автоматическая установка ядра MoonTrader на Ubuntu 22.04 x86_64 и выше.

Скрипт автоматизирует ручную установку на Linux VPS: обновляет систему, ставит нужные библиотеки, создает совместимые файлы `libtommath.so.0` и `libncurses.so.5`, скачивает x86-64 архив, распаковывает ядро и запускает `./MTCore` внутри `tmux`.

После установки создается systemd-сервис, поэтому после перезапуска VPS ядро снова стартует в `tmux`-сессии `mt`.

### Требования

- Ubuntu 22.04 x86_64 и выше.
- Пользователь с `sudo` или запуск от `root`.
- systemd.
- Доступ в интернет для скачивания архива MoonTrader.

### Быстрая установка

Скачать установщик напрямую с GitHub и запустить:

```bash
wget -O install.sh https://raw.githubusercontent.com/RuzorSL/moontrader-core-installer/main/install.sh
bash install.sh
```

Или скачайте репозиторий и запустите файл вручную:

```bash
bash install.sh
```

По умолчанию ядро устанавливается непосредственно в домашнюю папку выбранного пользователя:

```text
~
```

Для `root` это `/root`, для пользователя `ubuntu` это `/home/ubuntu`. Поэтому после входа под этим пользователем команда `./MTCore` сразу запускает ядро.

После установки скрипт автоматически откроет `tmux` с запущенным:

```bash
./MTCore
```

Дальше можно выполнить первичную настройку ядра MoonTrader прямо в открывшейся сессии.

### Подключение к ядру после выхода из SSH

```bash
tmux a -t mt
```

Отключиться от `tmux`, не останавливая ядро:

```text
Ctrl+B, затем D
```

### Автозапуск после перезагрузки VPS

Установщик создает и включает сервис:

```text
moontrader-core.service
```

Проверить статус:

```bash
sudo systemctl status moontrader-core.service
```

Перезапустить ядро:

```bash
sudo systemctl restart moontrader-core.service
```

Остановить ядро:

```bash
sudo systemctl stop moontrader-core.service
```

### Удаление

Остановить ядро, отключить автозапуск и удалить systemd-сервис:

```bash
bash uninstall.sh
```

Файлы MoonTrader в домашней папке пользователя останутся на месте. Скрипт удаления никогда не удаляет домашнюю папку пользователя.

Для установки в отдельную папку, например в `~/MoonTrader` у прежних версий, выполните:

```bash
bash uninstall.sh --purge-files --dir "$HOME/MoonTrader"
```

Для очистки скрипт использует Python 3 и скачивает текущий релиз x86_64 с CDN MoonTrader для сверки. Для старой версии или работы без сети добавьте `--archive /путь/к/исходному.tar.xz`. До остановки службы скрипт проверяет совпадение исполняемого файла с архивом. Он удаляет совпавшие файлы поставки и пустые каталоги пакета, сохраняя логи, посторонние и изменённые файлы. Очистка доступна для отдельной папки вне системных деревьев (включая `/usr`, `/var` и `/tmp`), без символических ссылок в пути. Переустановка и файл-маркер для существующих установок не требуются.

### Что важно знать

- Скрипт рассчитан только на Ubuntu 22.04 x86_64 и выше.
- Скрипт не хранит и не запрашивает API-ключи биржи, а так же не запрашивает и не хранит ключи лицензий Moontrader.
- Скрипт скачивает архив MoonTrader с CDN MoonTrader.
- Если после установки вы закрыли SSH, вернуться к ядру можно командой `tmux a -t mt`.

## License

MIT. MoonTrader and its binary files are not included in this repository and belong to their respective rights holders.

