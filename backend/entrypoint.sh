#!/bin/sh
set -e

mkdir -p /app/katago/logs

if [ "${RUN_MIGRATIONS:-true}" = "true" ]; then
	echo "Applying database migrations..."
	alembic upgrade head
fi

exec "$@"
