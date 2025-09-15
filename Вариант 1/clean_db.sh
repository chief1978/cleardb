#!/bin/bash

# === Конфигурация ===
REQUIRED_SPACE_MB=5000                                      # Минимум 5 GB
DISK_PATH="/var/lib/docker"                                 # Раздел для проверки
DOCKER_CONTAINER="anyconnectusersandsyslog-db-1"            # Название контеёнера
DB_NAME="netflow"                                           # База данных
DB_USER="netflow"                                           # Имя пользователя БД
SCHEMA_NAME="netflow"                                       # Схема БД
TABLE_NAME="anyconnect"                                     # Таблица для очистки
DATE_COLUMN="created_at"                                    # Поле с сохраненной датой
DELETE_INTERVAL="6 months"                                  # Удаляем все что старше 6 месяцев

# === Лог-файл ===
LOG_FILE="/var/log/cleanup_$(date +'%Y%m%d').log"
exec >> "$LOG_FILE" 2>&1

echo "=== $(date '+%Y-%m-%d %H:%M:%S') ==="
echo "Порог: ${REQUIRED_SPACE_MB} MB | Дата удаления: ${DELETE_BEFORE_DATE}"

AVAILABLE_SPACE_MB=$(df "$DISK_PATH" | awk 'NR==2 {print int($4 / 1024)}')
echo "Свободное место на разделе $DISK_PATH: ${AVAILABLE_SPACE_MB} MB"

if [ "$AVAILABLE_SPACE_MB" -lt "$REQUIRED_SPACE_MB" ]; then
    echo "Места мало — начинаем очистку."

    COUNT_SQL="SELECT count(*) FROM ${SCHEMA_NAME}.${TABLE_NAME} WHERE ${DATE_COLUMN} < CURRENT_DATE - INTERVAL '${DELETE_INTERVAL}';"
    COUNT=$(docker exec -i "$DOCKER_CONTAINER" psql -U "$DB_USER" -d "$DB_NAME" -t -c "$COUNT_SQL" | tr -d '[:space:]')
    echo "Записей к удалению: $COUNT"

    DELETE_SQL="DELETE FROM ${SCHEMA_NAME}.${TABLE_NAME} WHERE ${DATE_COLUMN} < CURRENT_DATE - INTERVAL '${DELETE_INTERVAL}';"
    docker exec -i "$DOCKER_CONTAINER" psql -U "$DB_USER" -d "$DB_NAME" -c "$SQL"

    if [ $? -eq 0 ]; then
        echo "Удаление успешно. Запускаем VACUUM..."
        docker exec -i "$DOCKER_CONTAINER" psql -U "$DB_USER" -d "$DB_NAME" -c "VACUUM (VERBOSE, ANALYZE) ${SCHEMA_NAME}.${TABLE_NAME};"
    else
        echo "Ошибка при удалении!" >&2
        exit 1
    fi
else
    echo "Достаточно места. Очистка не требуется."
fi
