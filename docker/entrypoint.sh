#!/bin/sh
set -e

cd /var/www/html

# Buat direktori writable
mkdir -p storage/app/public \
    storage/framework/cache/data \
    storage/framework/sessions \
    storage/framework/views \
    storage/logs \
    bootstrap/cache


# Storage link
if [ ! -L public/storage ]; then
    ln -sf $(pwd)/storage/app/public $(pwd)/public/storage
fi

chown -R www-data:www-data storage bootstrap/cache public/storage 2>/dev/null || chmod -R ug+rwX storage bootstrap/cache public/storage

# Marker untuk track DB initialization
MARKER_FILE="storage/.db_initialized"

if [ ! -f "$MARKER_FILE" ]; then
    echo "Menunggu MySQL siap..."
    
    if [ -n "${DB_HOST}" ] && [ -n "${DB_USERNAME}" ] && [ -n "${DB_PASSWORD}" ]; then
        MAX_TRIES=30
        COUNT=0
        while [ "$COUNT" -lt "$MAX_TRIES" ]; do
            if mysqladmin ping -h"${DB_HOST}" -u"${DB_USERNAME}" -p"${DB_PASSWORD}" --ssl-mode=DISABLED --silent 2>/dev/null; then
                echo "MySQL siap."
                break
            fi
            echo "DB wait... ($((COUNT + 1))/$MAX_TRIES)"
            sleep 2
            COUNT=$((COUNT + 1))
        done
    fi
    
    echo "Menjalankan migrations & seeders..."
    if php artisan migrate:fresh --seed --force 2>&1; then
        touch "$MARKER_FILE"
        echo "✓ DB initialized."
    else
        echo "✗ Migration/seed gagal. Check logs."
    fi
else
    echo "Database sudah initialized."
fi

# ─────────────────────────────────────────────────────────────────────────────
# Generate APP_KEY jika belum di-set
# ─────────────────────────────────────────────────────────────────────────────
if [ -z "$APP_KEY" ] || [ "$APP_KEY" = "SomeRandomString" ]; then
    php artisan key:generate --ansi --force
fi

# ─────────────────────────────────────────────────────────────────────────────
# Bersihkan cache config lama agar Laravel membaca .env terbaru
# ─────────────────────────────────────────────────────────────────────────────
rm -f /var/www/html/bootstrap/cache/config.php
php artisan config:clear --no-interaction || true

# ─────────────────────────────────────────────────────────────────────────────
# Jalankan migrasi
# ─────────────────────────────────────────────────────────────────────────────
php artisan migrate --force --no-interaction

# ─────────────────────────────────────────────────────────────────────────────
# Jalankan seeder — hanya sekali (ditandai file .seeded)
# ─────────────────────────────────────────────────────────────────────────────
if [ ! -f /var/www/html/storage/.seeded ]; then
    echo "==> Running seeders..."
    php artisan db:seed --force --no-interaction && touch /var/www/html/storage/.seeded
fi

# ─────────────────────────────────────────────────────────────────────────────
# Optimasi Laravel untuk production
# ─────────────────────────────────────────────────────────────────────────────
echo "==> Optimizing Laravel..."
php artisan config:cache
php artisan route:cache
php artisan view:cache

echo "==> Starting services via Supervisor..."

exec "$@"
