# Tarantool HTTP cache in front of nginx (v2)

Запуск: `docker compose up -d --build`

- http://localhost:8082 - вход через кеш (TTL 5 минут, заголовок X-Cache)
- http://localhost:8082/_stats - статистика hits/misses
- `curl -X POST http://localhost:8082/_purge` - очистить кеш
- http://localhost:8085 - backend напрямую

Тесты: `./test.sh` или `./test.sh full`
