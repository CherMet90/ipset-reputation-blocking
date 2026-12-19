# Репутационная блокировка IP (ipset + iptables)

Публичные списки «плохих» IP-адресов (Spamhaus DROP, Emerging Threats compromised, Tor exit;
по желанию — blocklist.de и CINS) раз в сутки скачиваются, склеиваются в один набор и атомарно
подменяют набор адресов в ядре Linux — работающая блокировка при этом не прерывается. Правило
межсетевого экрана сверяет с этим набором адрес каждого нового входящего соединения: совпало —
пакет отброшен, в лог добавлена строка. Набор и его снимок сохраняются на диск, чтобы после
перезагрузки блокировка поднялась сама.

## Типовой сценарий использования

Общий этап — до выбора варианта:

```bash
git clone https://github.com/CherMet90/ipset-reputation-blocking.git
cd ipset-reputation-blocking && sudo ./install.sh   # 1-й запуск: создаёт config.env
sudo nano config.env                                # whitelist, доп. фиды
sudo ./install.sh                                   # установка
sudo /usr/local/sbin/update-blocklist.sh            # обновить сейчас; по cron — ежедневно
```
Далее два сценария в зависимости от состояния iptables конкретной машины

### Сценарий 1 — iptables пуст

```bash
sudo sh -c 'iptables-restore --test < rules.v4.example' && sudo sh -c 'iptables-restore < rules.v4.example'
sudo netfilter-persistent save
```

- `WHITELIST` (набор `whitelist`, по умолчанию `127.0.0.1`) уже включён в шаблон: строка
  `-m set --match-set whitelist src -j ACCEPT` стоит перед блокирующим правилом.
- шаблон ничего не открывает и не закрывает: SSH, IPsec, 443 — своими правилами (сценарий 2).

### Сценарий 2 — на хосте уже есть свои правила/цепочки

```bash
# Создаём цепочку для работы блокировки
sudo iptables -N BLOCKLIST_LOG_DROP
sudo iptables -A BLOCKLIST_LOG_DROP -m conntrack --ctstate NEW -m limit --limit 1/min --limit-burst 5 \
  -j LOG --log-prefix "IPTABLES-REPBLOCK: " --log-level 4
sudo iptables -A BLOCKLIST_LOG_DROP -j DROP

# Выбираем позицию для срабатывания блокировки: после allow доверенных, до ACCEPT сервисов
sudo iptables -L INPUT -n --line-numbers
sudo iptables -I INPUT <M> -m set --match-set whitelist src -j ACCEPT
sudo iptables -I INPUT <N> -m set --match-set reputation_blocklist src -j BLOCKLIST_LOG_DROP
sudo netfilter-persistent save
```

- Docker: опубликованные порты контейнеров идут через `FORWARD`/`DOCKER-USER` мимо `INPUT` →
  `sudo iptables -I DOCKER-USER -m set --match-set reputation_blocklist src -j BLOCKLIST_LOG_DROP`;

После ребута: `sudo ipset list -n` — набор на месте, `sudo iptables -S INPUT | grep reputation_blocklist` — правило на месте.

## Флаги (`/etc/reputation-block/config.env`)

| Флаг | Что делает | По умолчанию |
|---|---|---|
| `WHITELIST` | свои IP/подсети, которые не блокируются (набор `whitelist` создаётся всегда) | `127.0.0.1` |
| `IPSET_NAME` | имя основного набора | `reputation_blocklist` |
| `MAXELEM` | максимальный размер набора | `65536` |
| `HASHSIZE` | начальный размер хэш-таблицы | `16384` |
| `BLOCKLIST_DE` | `1` — добавить фид blocklist.de (атаки за 48 ч) | `0` |
| `CINS` | `1` — добавить фид CINS Army (top-15 000) | `0` |

`PORTS`, `LOG_PREFIX`, `LOG_FILE` из `config.env.example` скриптами не читаются — значения
зашиты в `install.sh` и `rules.v4.example`.

## Схема

```
источники: Spamhaus DROP, ET compromised, Tor exit, опц. blocklist.de/CINS
        │
        ▼
update-blocklist.sh ──► временный набор ──► swap ──► ipset «reputation_blocklist» (ядро)
        │                                                   │
        │                                                   ├──► /etc/reputation-block/ipset-save
        │                                                   └──► /etc/iptables/ipsets
        │                                                                      │
        │                                             после ребута: плагин 10-ipset
        ▼                                                                      ▼
/etc/cron.daily/update-blocklist                    iptables INPUT: -m set --match-set reputation_blocklist src
                                                                               │
                                                                               ▼
                                                      /var/log/iptables-repblock.log
```

## Где что лежит

Код и установка (репозиторий → хост):

- `update-blocklist.sh` → `/usr/local/sbin/update-blocklist.sh` — суточное обновление набора
- `install.sh` — установка компонента на хост
- `uninstall.sh` — снятие компонента

Правила репозитория (остаются в репозитории):

- `AGENTS.md` — политика обезличивания: репозиторий публичный, внутренних путей и данных в нём быть не должно
- `check-public.sh` — проверка на признаки внутренних данных (`./check-public.sh`, для индекса — `./check-public.sh --staged`)
- `hooks/pre-commit` — локальный хук с той же проверкой (`git config core.hooksPath hooks`)
- `.github/workflows/public-check.yml` — CI-проверка на push/PR

Конфигурация и правила:

- `config.env.example` → `/etc/reputation-block/config.env` — настройки
- `rules.v4.example` → `/etc/iptables/rules.v4` — шаблон правил межсетевого экрана

Данные, расписание, вывод:

- `/etc/reputation-block/ipset-save` — снимок набора, собственный формат
- `/etc/iptables/ipsets` — снимок набора для автозагрузки после ребута (плагин `10-ipset`)
- `/etc/cron.daily/update-blocklist` — ежедневный запуск обновления
- `/var/log/iptables-repblock.log` — лог отброшенных соединений

Справочно: `CHANGELOG.md` — история версий.

## Публичный репозиторий и обезличивание

Репозиторий публичный: в файлах, комментариях и сообщениях коммитов не должно быть
внутренних путей, имён хостов и ссылок на документы вне репозитория — только
зарезервированные примеры (`example.com`, `192.0.2.0/24`, `203.0.113.0/24`, `<host>`).
Полные правила — в `AGENTS.md`.

```bash
git config core.hooksPath hooks   # один раз после клона: включит hooks/pre-commit
./check-public.sh                 # проверить все отслеживаемые файлы (то же делает CI)
```
