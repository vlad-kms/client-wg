# wg-mgr.sh — POSIX-менеджер развертывания WireGuard / AmneziaWG и nftables

*[Read in English](README.en.md)*

Комплект скриптов для автоматизации развертывания VPN-сервера на базе **WireGuard** (`wg`) или **AmneziaWG** (`awg`) с продвинутой обфускацией DPI и комплексной защитой периметра на базе **nftables**.

Главный управляющий скрипт `wg-mgr.sh` написан на чистом POSIX `/bin/sh` без зависимости от `bash` и совместим как с полноценными дистрибутивами (**Debian 10+**, **Ubuntu 18.04+**, **Raspbian 10+**), так и с минималистичными окружениями (**Alpine Linux**, контейнеры LXC/LXD, BusyBox `ash`).

---

## Состав проекта

* **`wg-mgr.sh`** — основной POSIX-менеджер для подготовки конфигов, установки пакетов, настройки сервиса `wg-quick`/`awg-quick` и управления клиентами.
* **`nft.rules`** *(шаблон для `-r`)* — комплексный модуль генерации правил `nftables` с атомарной проверкой синтаксиса (`nft -c`), резервным откатом при ошибках и поддержкой пользовательских расширений (`custom_rules.sh`).
* **`apply_rules.sh`** — автоматически собираемый при установке скрипт файервола, подключаемый в `PostUp` / `PostDown` конфигурации интерфейса.

---

## Ключевые возможности

### 1. Управление VPN (`wg-mgr.sh`)
* **Поддержка WireGuard и AmneziaWG (включая параметры v2):** Единый интерфейс для классического `wg` и `awg` с поддержкой обфускации заголовков (`S1–S4`, `H1–H4`), мусорных пакетов (`Jc`, `Jmin`, `Jmax`), пакетов маскировки под QUIC/DNS (`I1–I5`), а также `HeaderProtectionKey`, `RandomTrailers`, `ContentPaddingAddition`, `DisableCookies` и сессионных таймеров.
* **Двухэтапное развертывание (`prepare` → `install`):** Позволяет заранее сгенерировать и отредактировать `vars4install.conf` перед применением в системе.
* **Полноценное управление клиентами (`client`):**
  * Генерация клиентских (`<name>-client.conf`) и серверных (`<name>-server.conf`) конфигов.
  * Создание QR-кодов в формате PNG и консольном ANSI UTF-8 (`<name>-qrcode.png`, `<name>-qrcode.png.ansiutf8`).
  * Список пиров (`list`, включая добавленных вручную через `--all`), подсчет активных сессий за последние 3 минуты (`count`) и безопасное удаление (`del`).
* **Режим симуляции и отладки:** Предпросмотр всех действий без изменения системы (`--dry-run`), маскирование приватных ключей и секретов в логах (`--debug`) и встроенный раннер модульных тестов (`test <func>`).

### 2. Архитектура файервола (`nft.rules` → `apply_rules.sh`)
При передаче шаблона `nft.rules` через флаг `-r` скрипт автоматически внедряет в него пути к `params.conf` и `hand_params.conf`, удаляет мусорные строки до первого шебанга и подключает вызовы `apply_rules.sh add` / `apply_rules.sh delete` в интерфейс VPN:

* **Атомарное применение и откат (`safe_apply_rules`):** Перед применением правила проверяются через `nft -c -f`, текущий ruleset сохраняется в бэкап, и при любой ошибке система автоматически откатывается к рабочему состоянию.
* **Сегментация доступа через побитовые метки (`awg_mangle` + `ct mark`):**
  * `0x100` — разрешение выхода в интернет (SNAT/Masquerade).
  * `0x200` — разрешение доступа в локальные сети / между VPN-клиентами.
  * Комбинация масок позволяет гибко разделять клиентов на группы: *только интернет*, *интернет + LAN* (`NFT_LIST_VPN`), *только LAN без интернета* (`NFT_LIST_VPN_ONLY`) и *полный запрет WAN* (`NFT_LIST_INET_DROP`).
* **Защита от сканирования портов и авто-разбан:**
  * Обращение к любым закрытым портам на внешнем или VPN-интерфейсе, а также аномальные TCP-флаги (FIN/Xmas/Null scan) отправляют IP атакующего в динамический сет `awg_portscan` на **24 часа**.
  * Белый список исключений (`NFT_MAP_ALLOWED_SERVICE_SRC`, например, для QUIC/HTTP3-ответов от `udp/443`).
  * **Умный авто-разбан (`FLAG_REMOVE_BAN_AFTER_RESPONSE=1`):** Если клиент попал в `awg_portscan`, но затем успешно установил сессию с сервером WG/AWG, правило в цепочке `output` автоматически удаляет его IP из черного списка при отправке ответного пакета.
* **Защита SSH от брутфорса:** Ограничение числа одновременных сессий (`ct count`) и лимит скорости новых подключений (`meter ssh_meter`) с автоматическим баном в `awg_ssh_ban` на **4 часа**.
* **Защита от ARP-спуфинга (`arp awg_table_arp`):** Опциональная фильтрация ARP-ответов (`NFT_USE_ARP_TABLE=1`), разрешающая `arp reply` только от легитимного MAC-адреса шлюза провайдера (`PROVIDER_GW_MAC`).
* **Проброс портов (DNAT) с автоматическим ACL:** На основе одной карты `NFT_MAP_DNAT` скрипт автоматически генерирует правила проброса в `ip nat prerouting` и разрешающую карту `map_forward_acl_dnat` в `inet filter forward`, поддерживая дополнительные правила фильтрации до (`BEFORE_DNAT`) и после (`AFTER_DNAT`) трансляции.
* **Интеграция с `systemd-resolved` и `custom_rules.sh`:** Автоматическая привязка локального DNS-сервера (`NFT_DNS_LOCALNET`) и доменов поиска (`NFT_SEARCH_DOMAIN_LOCALNET`) к интерфейсу VPN, а также подгрузка пользовательского скрипта `custom_rules.sh` для кастомной маршрутизации (например, multi-hop или split-tunneling).

---

## Требования

* **ОС:** Debian 10+, Ubuntu 18.04+, Raspbian 10+ или Alpine Linux.
* **Виртуализация:** KVM / выделенный сервер / VM. OpenVZ блокируется; для LXC/LXD требуется флаг `-x` (`--allow-lxc`).
* **Права:** Запуск от имени суперпользователя (`root`).
* **Зависимости:** `wireguard` / `amneziawg`, `nftables`, `iptables`, `qrencode`, `ipcalc`, `coreutils` (недостающие пакеты `wg-mgr.sh` устанавливает автоматически через `apt-get` или `apk`).

---

## Быстрый старт

1. Сделайте основной скрипт исполняемым:
   ```sh
   chmod +x wg-mgr.sh
   ```

2. **(Опционально)** Сгенерируйте шаблон установочных переменных для AmneziaWG:
   ```sh
   ./wg-mgr.sh prepare -s awg -i awg0 --ip4 10.9.8.1/24 -u
   ```

3. Выполните установку сервера с подключением шаблона правил `nft.rules`:
   ```sh
   ./wg-mgr.sh install -s awg -i awg0 \
     --ip4 10.9.8.1/24 \
     -m 1280 \
     -r ./nft.rules \
     -t "SSH_PORT=22; NFT_USE_ARP_TABLE=1; FLAG_REMOVE_BAN_AFTER_RESPONSE=1" \
     -u
   ```
   > **Примечание:** Флаг `-u` (`--update-args`) сохраняет выбранный протокол (`-s awg`), пути и базовые параметры в `./last-args.conf` для последующих запусков.

4. Создайте первого клиента:
   ```sh
   ./wg-mgr.sh client -a add -n phone_user --ip4 10.9.8.2/32 -k 25
   ```

5. Перезагрузите интерфейс (чтобы применились правила `PostUp` / `apply_rules.sh`):
   ```sh
   systemctl restart awg-quick@awg0
   # или для Alpine Linux:
   # rc-service awg-quick.awg0 restart
   ```

---

## Примеры использования

### Управление клиентами (`client`)
* **Добавить клиента** с индивидуальным DNS и Keepalive:
  ```sh
  ./wg-mgr.sh client -a add -n laptop --ip4 10.9.8.3/32 --dns 1.1.1.1,9.9.9.9 -k 25 -m 1280
  ```
* **Показать список управляемых клиентов** (или всех пиров с `--all`):
  ```sh
  ./wg-mgr.sh client -a list
  ./wg-mgr.sh client -a list --all
  ```
* **Проверить количество активных подключений** (рукопожатие ≤ 3 минут назад):
  ```sh
  ./wg-mgr.sh client -a count
  ```
* **Удалить клиента** из конфига сервера и каталога `clients/`:
  ```sh
  ./wg-mgr.sh client -a del -n laptop
  ```

### Ручное управление правилами файервола (`apply_rules.sh`)
Скрипт `apply_rules.sh` поддерживает ручной запуск для отладки правил без перезапуска VPN-туннеля:
```sh
# Применить правила (создать таблицы awg_table_arp, awg_mangle и правила в filter/nat)
/etc/amnezia/amneziawg/apply_rules.sh add

# Полностью очистить правила, таблицы и множества VPN (вернуть policy accept)
/etc/amnezia/amneziawg/apply_rules.sh del

# Перезапустить только пользовательский скрипт custom_rules.sh
ONLY_CUSTOM=1 /etc/amnezia/amneziawg/apply_rules.sh del
/etc/amnezia/amneziawg/apply_rules.sh add
```

### Симуляция и тестирование
```sh
# Проверка создания клиента без записи в конфиг сервера
./wg-mgr.sh client -a add -n test_user --ip4 10.9.8.99/32 --dry-run --debug

# Запуск внутренней функции скрипта для отладки
./wg-mgr.sh test check_ip_addr_mask_4 10.9.8.1/24
```

---

## Справочник опций `wg-mgr.sh`

| Опция | Описание |
| :--- | :--- |
| `-s, --service <wg\|awg>` | Протокол: `wg` (WireGuard, по умолчанию) или `awg` (AmneziaWG). |
| `-i, --wg-nic <name>` | Имя сетевого интерфейса (по умолчанию `wg0`). |
| `--ip4 <addr/mask>` | IPv4-адрес сервера или клиента (по умолчанию для сервера `10.66.66.1/24`). |
| `--ip6 <addr/mask>` | IPv6-адрес сервера или клиента. |
| `-6, --use-ipv6` | Включить IPv6 в клиентских конфигах *(в доработке для правил файервола)*. |
| `-a, --action <act>` | Действие для `client`: `add` (`a`, `new`), `del` (`d`, `delete`), `list` (`l`), `count` (`c`). |
| `-n, --name <name>` | Имя клиента (записывается как `# NAME = <name>`). |
| `-m, --mtu <value>` | Значение `MTU` (диапазон `576–9000`, при IPv6 — `1280–9000`). |
| `-k, --keepalive <sec>` | Интервал `PersistentKeepalive` в секундах (по умолчанию `0`). |
| `--dns <dns1,dns2>` | DNS-серверы для клиента (по умолчанию `1.1.1.1,1.0.0.1`). |
| `-e, --allowed-ips <net>` | Дополнительные подсети в `AllowedIPs` пира на сервере (для site-to-site маршрутизации). |
| `-t, --option "K=V; ..."` | Передача произвольных переменных (`SERVER_PORT`, `AWG_*`, `NFT_*`). Значения с `;` или пробелами заключаются в одинарные кавычки. |
| `-w, --wg-path <path>` | Рабочий каталог конфигов (по умолчанию `/etc/wireguard` или `/etc/amnezia/amneziawg`). |
| `-o, --out-path <path>` | Каталог сохранения клиентских конфигов и QR-кодов (по умолчанию `./clients` внутри рабочего каталога). |
| `-c, --config <file>` | Файл предварительной конфигурации (по умолчанию `vars4install.conf`). |
| `-p, --params <file>` | Файл итоговых параметров сервера (по умолчанию `params.conf`). |
| `-d, --hand-params <file>` | Файл ручных настроек и политик файервола (по умолчанию `hand_params.conf`). |
| `-r, --rules-iptables <file>` | Путь к шаблону скрипта правил файервола (`nft.rules`). |
| `-u, --update-args` | Обновить `./last-args.conf` аргументами текущего запуска. |
| `-x, --allow-lxc` | Разрешить установку внутри контейнеров LXC/LXD. |
| `--all` | Выводить всех пиров в `client -a list`, включая добавленных вручную. |
| `--dry-run` | Режим симуляции без изменения файлов и системы. |
| `--debug` | Подробный отладочный вывод (ключи и секреты автоматически маскируются). |

---

## Конфигурационные файлы (`params.conf` и `hand_params.conf`)

### 1. `params.conf` — параметры сервера и обфускации
Формируется автоматически при `install`:
* **Сеть и ключи:** `SERVER_PUB_NIC`, `SERVER_PUB_IP`, `SERVER_WG_NIC`, `SERVER_WG_IPV4`, `SERVER_WG_IPV4_MASK`, `SERVER_PORT`, `SERVER_PRIV_KEY`, `SERVER_PUB_KEY`, `CLIENT_DNS`, `ALLOWED_IPS`, `CLIENT_MTU`.
* **Параметры AmneziaWG (`AWG_*`):**
  * Общие для сервера и клиента: `AWG_S1–S4`, `AWG_H1–H4`, `AWG_HeaderProtectionKey`, `AWG_RandomTrailers`.
  * Клиентские (переопределяемые через `-t`): `AWG_Jc`, `AWG_Jmin`, `AWG_Jmax`, `AWG_I1–I5`, `AWG_ContentPaddingAddition`, `AWG_DisableCookies`.
  * Сессионные таймеры: `AWG_RekeyAfterTime`, `AWG_RekeyTimeout`, `AWG_RejectAfterTime`, `AWG_KeepaliveTimeout`, `AWG_MaxHandshakeAttempts`.

### 2. `hand_params.conf` — политики `nftables` и маршрутизации
Подключается в `apply_rules.sh` поверх `params.conf` (позволяет переопределить даже `SERVER_PORT`):

| Переменная | Описание и пример формата |
| :--- | :--- |
| `SSH_PORT`, `WG_PROTO`, `WG_NET` | Порт SSH (`22`), протокол транспорта (`udp`) и CIDR подсети VPN (`10.9.8.0/24`). |
| `PROVIDER_GW_MAC`, `PROVIDER_GW_IP` | MAC и IP шлюза провайдера для защиты от ARP-спуфинга (`NFT_USE_ARP_TABLE='1'`). |
| `NFT_COUNTER` | Включение счетчиков пакетов в правилах (`'counter'` или `''`). |
| `NFT_NAT_NET` | Дополнительные подсети (через запятую), которым разрешен выход в интернет через NAT. |
| `NFT_LIST_TRUST_WAN` | Доверенные внешние IP/домены (не блокируются анти-портсканом на WAN, разрешен SSH). |
| `NFT_LIST_TRUST_VPN` | Доверенные IP/подсети внутри VPN/LAN (полный доступ без ограничений анти-портскана). |
| `NFT_LIST_VPN` | Адреса VPN-клиентов, которым разрешен доступ и в интернет, и в локальные сети. |
| `NFT_LIST_VPN_ONLY` | Адреса VPN-клиентов, которым разрешен доступ **только** в локальные сети (без выхода в интернет). |
| `NFT_LIST_INET_DROP` | Адреса/подсети, которым запрещен выход в интернет. |
| `NFT_DNS_LOCALNET` | IP локального DNS-сервера для настройки `systemd-resolved` на интерфейсе VPN. |
| `NFT_SEARCH_DOMAIN_LOCALNET` | Локальные домены поиска через пробел (например, `'home.lan office.lan'`). |
| `NFT_MAP_DNAT` | Карта проброса портов: `'tcp . 443 : 192.168.15.79 . 443, tcp . 80 : 192.168.15.79 . 80'`. |
| `NFT_MAP_FORWARD_ACL_BEFORE_DNAT` | Явные правила `accept`/`drop` в цепочке `forward` **до** правил DNAT (`ip . proto . port : verdict`). |
| `NFT_MAP_FORWARD_ACL_AFTER_DNAT` | Явные правила `accept`/`drop` в цепочке `forward` **после** правил DNAT. |
| `NFT_ALLOWED_SERVICES` | Разрешенные входящие сервисы на внешнем интерфейсе (`'tcp . 80, tcp . 443'`). |
| `NFT_ALLOWED_SERVICES_VPN` | Разрешенные входящие сервисы на внутреннем VPN-интерфейсе. |
| `NFT_MAP_ALLOWED_SERVICE_SRC` | Исключения для сканера портов по `src_ip . proto . sport` (например, `'142.250.0.0/15 . udp . 443 : return'`). |
| `NFT_FILENAME_CUSTOM_RULES` | Имя файла пользовательских правил `nftables` (по умолчанию `'custom_rules.sh'`). Вызывается с `action="del"` при остановке. |
| `FLAG_REMOVE_BAN_AFTER_RESPONSE` | `1` — снимать бан `awg_portscan` с IP после успешного ответа от сервера WG/AWG; `0` — отключено. |

---

## Рекомендации по безопасности при публикации

Перед загрузкой репозитория на GitHub убедитесь, что в `.gitignore` добавлены рабочие файлы с приватными ключами, реальными IP-адресами и конфигурациями клиентов:
```gitignore
params.conf
hand_params.conf
vars4install.conf
last-args.conf
apply_rules.sh
clients/
*.conf
*.png
*.ansiutf8
```

---

## В планах (Roadmap)

* Реализация команды `uninstall` для полного удаления пакетов и конфигураций.
* Поддержка передачи CLI-аргументов в формате `--arg=value` наравне с `--arg value`.
* Флаги `--update-pkg` (управление запуском `apt-get update` / `apk update`) и `--backup` (автоматическое резервирование конфигов перед изменением).
* Полноценная поддержка IPv6 в правилах `nftables`.
