# HakiOS и QEMU на Linux x86-64

Проверка 26 декабря 2026 года. Отдельный тест ARM64 с открытым XNU выполнялся
в RAM на Debian 12 с QEMU 7.2.22, AAVMF и программной трансляцией TCG.
Физические телефоны и USB для этой загрузки не нужны.

## HackiOS и HakiOS

[Инструкция wintrymichi/hackios](https://github.com/wintrymichi/hackios/blob/96ffbc532e970f3540885755d457e401e04d4707/docs/getting-started/qemu.md)
ссылается на `oosexgang/hakios-xnu-kernel`. Указатель main и ревизия форка различаются.
Проверенные файлы `prebuilt/SHA256SUMS` в обеих ревизиях совпали побайтно.

## Ветка main

В [руководстве ветки main](https://github.com/oosexgang/hakios-xnu-kernel/blob/main/docs/getting-started/qemu.md)
предусмотрены два варианта. Цель `make qemu-open` собирает ядро, демонстрационный
загрузчик и тестовое окружение. Для графической системы с Apple-приложениями
авторы указывают отдельную подготовку из собственного IPSW iPhone X с iOS 16.5.
Эта графическая система не проверялась.

Локально проверен короткий путь с готовыми артефактами main. Для повторения
нужны git, python3, qemu-system-arm и qemu-efi-aarch64.

```sh
git clone --branch main --depth 1 https://github.com/oosexgang/hakios-xnu-kernel.git hakios-main
cd hakios-main
git rev-parse HEAD
sha256sum --check --ignore-missing prebuilt/SHA256SUMS
python3 xnuloader/mkpayload.py -o qemu/payload.bin kernel=prebuilt/hakios-kernel ramdisk=prebuilt/userland/hello --cmdline 'cpus=1'
qemu/run.sh 110 -net none
```

Проверен [коммит 63fc2b46](https://github.com/oosexgang/hakios-xnu-kernel/commit/63fc2b4633bac3af8e57dadab9f5a8d4cb940438). Проверка SHA-256 прошла для всех перечисленных файлов, строка заголовка в манифесте даёт предупреждение.

В [выдержке журнала](darwin-check.txt) видны XNULOADER v3, Darwin 22.5.0
и выход в пользовательский процесс. Встроенный hello заканчивается с кодом 0.
После завершения PID 1 ядро ожидаемо остановилось с panic. Во втором
прогоне hello из исходников этой же ревизии запущен с `hello_wait=120`.
Он работал до внешнего ограничения в 58 секунд. При запросе версии через
sysctl тестовая программа сообщила, что параметр недоступен. Версия ядра
прочитана из баннера.

## Ветка common

На момент проверки обычный clone выбирал common, ревизию
`af2c28996adea7dabcc63fe323a8170e1e8b9dd3`.
[Её документация](https://github.com/oosexgang/hakios-xnu-kernel/blob/common/Documentation/qemu.md)
использует `make kernel-check` и `make qemu` с LLVM 20. Это другой набор
целей. Для OpenCode, собранного под armv7 iOS 6 или 9, нужен соответствующий
пользовательский стек и UIKit. Для тестов выбрали [Brighton 2.0.0](https://github.com/sqmrak/brighton/releases/tag/v2.0.0-stable).
