# Changelog

## [Unreleased]
### Added
- `AGENTS.md` — правило публичного репозитория: всё, что попадает в git, должно быть обезличено
  (без локальных путей, внутренних хостов и ссылок на документы вне репозитория)
- `check-public.sh` — проверка отслеживаемых файлов на признаки внутренних данных
  (`--staged` — проверка индекса); CI: `.github/workflows/public-check.yml`
- `hooks/pre-commit` — локальный хук с той же проверкой (`git config core.hooksPath hooks`)
- `.gitignore`: запрещены к добавлению файлы-заметки (TODO) и бэкапы (`*.bak`, `*.bak-*`)

## [1.2.0] – 2026-12-19
### Changed
- `update-blocklist.sh`: измененён список базовых источников: Spamhaus DROP + Emerging Threats compromised +
  Tor exit nodes (SecOps mirror)
- Tor exit: берутся только IPv4-строки (список содержит IPv6, набор `hash:net` = `family inet`)
- `install.sh`: больше не ставит `ipset-persistent` молча — проверяет триплет
  (`netfilter-persistent`, `ipset-persistent`, `iptables-persistent`) и предлагает установить
  недостающие (интерактивный запрос; при отказе — подсказка команды)
- переработан README
- переработан `rules.v4.example`: только блокировка по `reputation_blocklist`/`whitelist`
  при политике `INPUT ACCEPT`; убраны allow-правила SSH/IPsec/443, `*mangle` (MSS clamp),
  политика `DROP`, плейсхолдеры
- `install.sh` + `config.env.example`: набор `whitelist` создаётся всегда, `WHITELIST`
  по умолчанию — `127.0.0.1` (набор существует без ручной настройки)

### Fixed
- `rules.v4.example`: добавлено правило `-m set --match-set whitelist src -j ACCEPT` — набор из
  `WHITELIST` не использовался в варианте 1 (чистые iptables, шаблон целиком)

### Added
- Опциональные generic-фиды в `config.env`: `BLOCKLIST_DE=1` (blocklist.de, атаки за 48 ч) и
  `CINS=1` (CI Army, top-15 000); по умолчанию оба выключены
- `update-blocklist.sh`: защита от пустого набора — при 0 записей скрипт завершается с ошибкой,
  не подменяя ipset

## [1.1.0] – 2026-12-18
### Added
- `rules.v4.example`: шаблон фильтра — политика DROP, доверенные allow выше репутации, `BLOCKLIST_LOG_DROP`, блок `*mangle` с MSS clamp
- README, «Автозагрузка после ребута»: `ipset-persistent` → `10-ipset` → `15-ip4tables`, предупреждение о тихом провале `15-ip4tables`, проверки после ребута
- README, «Интеграция iptables»: порядок INPUT (доверенное → set-правила → `RELATED,ESTABLISHED` → сервисы)
- `install.sh`: установка `ipset-persistent` (плагин `10-ipset`)

### Fixed
- `update-blocklist.sh`: после обновления синхронизирует `/etc/iptables/ipsets` — boot-источник плагина `10-ipset` (раньше boot-снимок старел или отсутствовал, и после ребута правила не загружались)
- `update-blocklist.sh`: `ipset create` основного набора перед `swap` — суточный cron сам поднимает набор, если на старте он не восстановился

## [1.0.0] – 2026-06-04
### Added
- Автоматическая настройка rsyslog и logrotate в install.sh
- Документация по управлению правилами iptables с номерами строк

### Fixed
- Неверный URL клонирования в README

## [0.1.0] – начальный коммит
### Added
- Базовая функциональность: ipset, обновление списков, cron
- Шаблон правил iptables (rules.v4)