#!/bin/bash
# check-public.sh — публичный репозиторий: проверка файлов на внутренние данные.
#
# Сканирует текст отслеживаемых файлов на признаки, привязанные к приватной
# инфраструктуре: абсолютные локальные пути, внутренние доменные зоны,
# hostname-подобные имена, ссылки на документы вне репозитория, файлы-заметки.
# Внутренние значения в скрипт не зашиваются — только обобщённые классы.
#
# Использование:
#   ./check-public.sh           — проверить отслеживаемые файлы в HEAD (CI, вручную)
#   ./check-public.sh --staged  — проверить индекс (pre-commit хук)
#
# Исключения: .gitignore (список масок имён, а не документация) и строки
# с маркером public-check:allow (когда литерал нужен намеренно).
set -uo pipefail

MODE="head"
case "${1:-}" in
  --staged) MODE="staged" ;;
  "") ;;
  *) echo "Использование: $0 [--staged]" >&2; exit 2 ;;
esac

# Запрещённые шаблоны ERE: только классы, без конкретных внутренних значений.
GREP_ARGS=(
  -e '(^|[^[:alnum:]+.-])[A-Za-z]:[\\/]'   # абсолютный путь Windows (не URL-схема)
  -e '\\\\[A-Za-z0-9._-]+\\'               # UNC-путь
  -e '/home/[A-Za-z0-9._-]+/'              # домашний каталог Linux
  -e '/Users/[A-Za-z0-9._-]+/'             # домашний каталог macOS
  -e '/root[/]'                            # домашний каталог root
  -e '\.(internal|corp|lan|local)\b'       # внутренние DNS-зоны
  -e '\b[a-z]{2,4}[0-9]{5,}\b'             # hostname-подобные имена: 2-4 буквы + >=5 цифр
  -e 'TODO\.md'                            # файлы-заметки не должны попадать в репозиторий
)

list_files() {
  if [[ "$MODE" == "staged" ]]; then
    git ls-files --cached
  else
    git ls-tree -r --name-only HEAD
  fi
}

read_content() {
  if [[ "$MODE" == "staged" ]]; then
    git show ":$1" 2>/dev/null
  else
    git show "HEAD:$1" 2>/dev/null
  fi
}

findings=()

while IFS= read -r f; do
  [[ -n "$f" ]] || continue
  [[ "$f" == ".gitignore" ]] && continue

  content="$(read_content "$f")" || true
  [[ -n "$content" ]] || continue

  # 1. Запрещённые шаблоны (построчно, с фильтром маркера-исключения)
  while IFS= read -r hit; do
    findings+=("$f:$hit")
  done < <(printf '%s\n' "$content" | grep -nIE "${GREP_ARGS[@]}" | grep -vF 'public-check:allow')

  # 2. Ссылки на *.md / *.txt с путём, которого нет в репозитории
  #    (URL пропускаются; токены без '/' не проверяются).
  while IFS= read -r hit; do
    [[ -n "$hit" ]] || continue
    ln="${hit%%:*}"
    text="${hit#*:}"
    case "$text" in *public-check:allow*) continue ;; esac
    while IFS= read -r token; do
      case "$token" in
        http://*|https://*|ftp://*|//*) continue ;;
      esac
      case "$token" in
        */*) ;;
        *) continue ;;
      esac
      if ! git ls-files --error-unmatch -- "$token" >/dev/null 2>&1; then
        findings+=("$f:$ln:$text")
        break
      fi
    done < <(printf '%s\n' "$text" | grep -oE '[A-Za-z0-9_./:-]+\.(md|txt)\b' || true)
  done < <(printf '%s\n' "$content" | grep -nIE '[A-Za-z0-9_./:-]+\.(md|txt)\b' || true)

done < <(list_files)

if (( ${#findings[@]} > 0 )); then
  echo "check-public: найдены признаки внутренних данных (${#findings[@]}) — исправьте перед коммитом:" >&2
  printf '  %s\n' "${findings[@]}" >&2
  exit 1
fi

echo "check-public: OK — внутренних данных не найдено (mode=$MODE)"
