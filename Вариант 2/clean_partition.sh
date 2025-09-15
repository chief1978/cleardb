#!/bin/bash

# === Конфигурация ===
REQUIRED_SPACE_MB=5000                                      # Минимум 5 GB
DISK_PATH="/var/lib/docker"                                 # Раздел для проверки
DOCKER_CONTAINER="my_postgres_container"                    # Название контеёнера
DB_NAME="my_database"                                       # База данных
DB_USER="postgres"                                          # Имя пользователя БД
SCHEMA_NAME="public"                                        # Схема БД
PARENT_TABLE="my_table"                                     # Таблица "верхнего" уровня
DELETE_INTERVAL="6 months"                                  # Удаляем все что старше 6 месяцев

# === Лог-файл ===
LOG_FILE="./partition_cleanup_$(date +'%Y%m%d').log"
exec >> "$LOG_FILE" 2>&1

echo "=== Очистка старых партиций: $(date) ==="

# === Проверка доступного места ===
AVAILABLE_SPACE_MB=$(df "$DISK_PATH" | awk 'NR==2 {print int($4 / 1024)}')
echo "Свободное место на $DISK_PATH: ${AVAILABLE_SPACE_MB} MB"
echo "Требуется минимум: ${REQUIRED_SPACE_MB} MB"

if [ "$AVAILABLE_SPACE_MB" -lt "$REQUIRED_SPACE_MB" ]; then
    echo "Места недостаточно. Ищем старые партиции для удаления..."

    # SQL: найти партиции старше 6 месяцев
    FIND_PARTITIONS_SQL="
        SELECT inhrelid::regclass::text
        FROM pg_inherits
        JOIN pg_class parent ON pg_inherits.inhparent = parent.oid
        JOIN pg_class child ON pg_inherits.inhrelid = child.oid
        JOIN pg_namespace ns ON ns.oid = child.relnamespace
        WHERE parent.relname = '${PARENT_TABLE}' AND ns.nspname = '${SCHEMA_NAME}'
        AND child.relname ~ '.*p[0-9]{6}'
        AND to_date(substr(child.relname, length(child.relname) - 5, 6), 'YYYYMM') < CURRENT_DATE - INTERVAL '${DELETE_INTERVAL}';
    "

    # Получаем список старых партиций
    OLD_PARTITIONS=$(docker exec -i "$DOCKER_CONTAINER" psql -U "$DB_USER" -d "$DB_NAME" -At -c "$FIND_PARTITIONS_SQL")

    if [ -z "$OLD_PARTITIONS" ]; then
        echo "Нет партиций старше 6 месяцев для удаления."
    else
        echo "Старые партиции для удаления:"
        echo "$OLD_PARTITIONS"
        
        for PART in $OLD_PARTITIONS; do
            echo "Удаляю партицию $PART..."
            DROP_SQL="DROP TABLE IF EXISTS ${SCHEMA_NAME}.\"$PART\" CASCADE;"
            docker exec -i "$DOCKER_CONTAINER" psql -U "$DB_USER" -d "$DB_NAME" -c "$DROP_SQL"
        done

        echo "Удаление завершено."
    fi
else
    echo "Места достаточно, очистка не требуется."
fi
