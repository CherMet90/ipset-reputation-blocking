# Changelog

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