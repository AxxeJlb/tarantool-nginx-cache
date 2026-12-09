#!/usr/bin/env bash
# Тестер на curl. Запуск: ./test.sh  или  ./test.sh full (+ ожидание 5 минут)
URL="${URL:-http://localhost:8082}"
PASS=0; FAIL=0

hdr()  { curl -s -D - -o /dev/null "$URL$1" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-cache"{print $2}'; }
body() { curl -s "$URL$1"; }
stat() { curl -s "$URL/_stats" | sed -E "s/.*\"$1\":([0-9]+).*/\1/"; }
ok()   { if [ "$2" == "$3" ]; then echo "[PASS] $1"; PASS=$((PASS+1)); else echo "[FAIL] $1 (ожидали '$2', получили '$3')"; FAIL=$((FAIL+1)); fi; }

curl -s -X POST "$URL/_purge" >/dev/null
echo "== 1. Очистка кеша и сброс состояния"
ok "в кеше 0 записей" "0" "$(stat entries)"

echo "== 2. /unique: MISS, затем HIT с тем же телом"
A=$(body /unique)
ok "после первого запроса записей: 1" "1" "$(stat entries)"
B=$(body /unique)
ok "тело из кеша совпадает" "$A" "$B"
ok "заголовок HIT" "HIT" "$(hdr /unique)"

echo "== 3. Разные query-параметры = разные ключи"
C=$(body "/unique?x=1")
ok "/unique?x=1 отличается от /unique" "different" "$([ "$A" != "$C" ] && echo different || echo same)"

echo "== 4. Счётчики"
ok "misses = 2" "2" "$(stat misses)"
ok "hits >= 2" "yes" "$([ "$(stat hits)" -ge 2 ] && echo yes || echo no)"

echo "== 5. 404 не кешируется"
ok "/missing BYPASS" "BYPASS" "$(hdr /missing)"
ok "/missing снова BYPASS" "BYPASS" "$(hdr /missing)"

echo "== 6. Backend остановлен, кеш отдаёт"
docker compose stop backend >/dev/null 2>&1
ok "/unique HIT без backend" "$A" "$(body /unique)"
docker compose start backend >/dev/null 2>&1; sleep 2

echo "== 7. Purge сбрасывает кеш"
curl -s -X POST "$URL/_purge" >/dev/null
ok "после purge MISS" "MISS" "$(hdr /unique)"

if [ "$1" == "full" ]; then
    echo "== 8. Истечение через 5 минут (ждём 305 сек)"
    D=$(body /page.html); sleep 305
    ok "/page.html после TTL снова MISS" "MISS" "$(hdr /page.html)"
fi

echo "-----------------------"
echo "Успешно: $PASS, провалено: $FAIL"
[ "$FAIL" -eq 0 ]
