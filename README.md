# Репутационная блокировка IP с помощью ipset + iptables

Простой и переносимый набор для защиты открытых портов (например, 443) с использованием готовых репутационных списков.

- **Три надёжных источника**: blocklist.de, Spamhaus DROP, Emerging Threats.
- **Атомарное обновление** ipset без разрывов.
- **Переживает ребут**: `ipset-persistent` (плагин `10-ipset`) восстанавливает наборы из `/etc/iptables/ipsets` до загрузки правил; скрипт обновления сам синхронизирует этот дамп.
- **Логирование** только новых соединений с ограничением частоты.

## Быстрый старт

```bash
cd ~
git clone https://github.com/CherMet90/ipset-reputation-blocking.git
cd ipset-reputation-blocking
chmod +x install.sh
sudo ./install.sh
```

При первом запуске `install.sh` скопирует `config.env.example` → `config.env` и попросит отредактировать его под себя (порты, белый список IP). Откройте и настройте:

```bash
sudo nano config.env
# или: sudo vi config.env
```

После правок запустите `install.sh` ещё раз:

```bash
sudo ./install.sh
```

Далее — примените правила iptables (см. раздел «Интеграция iptables»).

## Автозагрузка после ребута (обязательно)

Правила, ссылающиеся на ipset, не переживут ребут без плагинов `netfilter-persistent`:

- `ipset-persistent` — плагин `10-ipset`: восстанавливает наборы из `/etc/iptables/ipsets` **до** загрузки правил;
- `iptables-persistent` — плагин `15-ip4tables`: загружает `/etc/iptables/rules.v4` (и `rules.v6`).

Порядок плагинов `10-ipset` → `15-ip4tables` критичен: если наборов в ядре ещё нет,
`iptables-restore` падает с `Set reputation_blocklist doesn't exist` и правила не загружаются.

`install.sh` ставит `ipset-persistent` (тянет `netfilter-persistent`). `iptables-persistent`
поставьте сами, если он ещё не установлен:

```bash
sudo apt install iptables-persistent
```

Сохранение текущего состояния (правила + наборы):

```bash
sudo netfilter-persistent save
```

`update-blocklist.sh` после каждого обновления сам перезаписывает `/etc/iptables/ipsets`
(дамп всех наборов) — ночной cron держит boot-снимок актуальным.

⚠️ **Тихий провал 15-ip4tables.** При `IPTABLES_TEST_RULESET=yes` (значение по умолчанию в
`/etc/default/netfilter-persistent`) плагин при ошибке печатает
`Error: IPv4 rules failed test load. New rules NOT loaded` и делает `return` — статус выхода 0
(`echo`). `netfilter-persistent.service` при этом = `success`, а правил в ядре нет: INPUT открыт.
После каждого ребута проверяйте:

```bash
sudo ipset list -n                     # наборы на месте (reputation_blocklist, ...)
sudo iptables -S INPUT | head -1       # должно быть: -P INPUT DROP
sudo journalctl -b -u netfilter-persistent --no-pager
```

## Интеграция iptables

Цепочка логгирования дропов (создаётся один раз)
```
sudo iptables -N BLOCKLIST_LOG_DROP
sudo iptables -A BLOCKLIST_LOG_DROP -m conntrack --ctstate NEW -m limit --limit 1/min --limit-burst 5 -j LOG --log-prefix "IPTABLES-REPBLOCK: " --log-level 4
sudo iptables -A BLOCKLIST_LOG_DROP -j DROP
```

Правила INPUT. Порядок важен:

1. **Доверенное — выше всего**: `lo`, адреса пира (IKE/NAT-T), админские адреса SSH. Если адрес
   пира/админа попадёт в репутационный список (ложные срабатывания бывают), он не должен оборвать
   туннель/доступ.
2. **Set-правила** — до `RELATED,ESTABLISHED` и до ACCEPT сервисов: режем любые порты, включая
   уже установленные сессии с адресов из списков.
3. **`RELATED,ESTABLISHED`**.
4. **Открытые сервисы** (443 и т.д.).

Порядок «сначала `--dport 443 -j ACCEPT`, потом set-правило» — ошибка: трафик на 443 до
set-правила не доходит, блокировка 443 не работает.

```
sudo iptables -A INPUT -i lo -j ACCEPT
sudo iptables -A INPUT -s <peer-ip> -p udp -m multiport --dports 500,4500 -j ACCEPT
sudo iptables -A INPUT -s <admin-ip> -p tcp --dport 22 -j ACCEPT
sudo iptables -A INPUT -m set --match-set whitelist src -j ACCEPT
sudo iptables -A INPUT -m set --match-set reputation_blocklist src -j BLOCKLIST_LOG_DROP
sudo iptables -A INPUT -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
sudo iptables -A INPUT -p icmp --icmp-type 8 -j ACCEPT
sudo iptables -A INPUT -p tcp --dport 443 -m conntrack --ctstate NEW -j ACCEPT
```

(Правило `whitelist` — только если набор создан: он появляется, когда `WHITELIST` в
`config.env` не пуст.)

Готовый шаблон с политикой DROP — `rules.v4.example`. Замените плейсхолдеры `<peer-ip>`,
`<admin-ip>`, при необходимости уберите лишнее; ⚠️ перед применением сверьте свой текущий
адрес (`echo "$SSH_CONNECTION"`) — он должен быть в SSH-allow, иначе оборвёте себе доступ:

```bash
sudo sh -c 'iptables-restore --test < rules.v4.example' && sudo sh -c 'iptables-restore < rules.v4.example'
sudo netfilter-persistent save
```

## Логирование

Заблокированные соединения пишутся в `/var/log/iptables-repblock.log` (ротация по logrotate по умолчанию).

Просмотр в реальном времени:

```bash
sudo tail -f /var/log/iptables-repblock.log
```

## Проверка работы

- Посмотреть размер набора: `sudo ipset list reputation_blocklist | head`
- Статистика iptables: `sudo iptables -L INPUT -n -v`
- Протестировать блокировку (добавьте свой IP в набор, стукните по порту, удалите):

```bash
sudo ipset add reputation_blocklist <YOUR_IP>
# попробуйте подключиться к вашему серверу на защищённый порт
sudo ipset del reputation_blocklist <YOUR_IP>
sudo cat /var/log/iptables-repblock.log
```

- проверить крон

```
ls -la /etc/cron.daily/update-blocklist
```

## Обновление списков

По умолчанию — ежедневно через `/etc/cron.daily/update-blocklist`.

Принудительное обновление:

```bash
sudo /usr/local/sbin/update-blocklist.sh
```

Скрипт обновления **атомарен**: создаёт временный набор, загружает в него данные, затем меняет местами с основным. Блокировка работает непрерывно. Если основного набора в ядре нет (не восстановился после ребута), скрипт создаст его перед `swap`. После обновления обновляются оба дампа — `/etc/reputation-block/ipset-save` и `/etc/iptables/ipsets` (boot-источник для `10-ipset`).

## Удаление

```bash
sudo ./uninstall.sh
```

Удаляет ipset‑наборы, скрипты, cron, конфиги в `/etc/reputation-block/`. Правила iptables удалите вручную (или оставьте — они просто перестанут срабатывать без ipset). Дамп `/etc/iptables/ipsets` не удаляется (в нём могут быть чужие наборы) — проверьте вручную.

## Ограничения

- Защищает только от IP из репутационных списков (~26 000). Не защищает от DDoS с «чистых» адресов.
- Не заменяет полноценную IDS/IPS.
- Логируются только первые пакеты новых соединений (защита от переполнения логов).

---

**Источники списков:**

- [blocklist.de](https://www.blocklist.de/en/api.html)
- [Spamhaus DROP](https://www.spamhaus.org/drop/)
- [Emerging Threats compromised IPs](https://rules.emergingthreats.net/blockrules/compromised-ips.txt)