#!/usr/bin/env bash
set -euo pipefail

# Run this script INSIDE Debian (proot-distro login debian), not in plain Termux.
if ! grep -qi debian /etc/os-release 2>/dev/null; then
  echo "Открой Debian командой: proot-distro login debian"
  exit 1
fi

echo "[1/6] Устанавливаю системные пакеты..."
apt-get update
apt-get install -y ca-certificates curl gnupg unzip postgresql postgresql-client openssl

echo "[2/6] Устанавливаю Node.js 20..."
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg
echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_20.x nodistro main" > /etc/apt/sources.list.d/nodesource.list
apt-get update
apt-get install -y nodejs
node --version
npm --version

echo "[3/6] Скачиваю исходники Rolly..."
mkdir -p "$HOME/rolly-phone"
cd "$HOME/rolly-phone"
curl -fL "https://github.com/mrdankee-max/rolly/raw/refs/heads/main/rolly.zip" -o rolly.zip
rm -rf project
mkdir project
unzip -oq rolly.zip -d project
ROOT="$HOME/rolly-phone/project/rolly"
if [ ! -d "$ROOT/backend" ]; then
  ROOT="$(find "$HOME/rolly-phone/project" -mindepth 1 -maxdepth 3 -type d -name backend -print -quit | xargs -r dirname)"
fi
if [ -z "${ROOT:-}" ] || [ ! -d "$ROOT/backend" ]; then
  echo "Не нашёл папку backend в архиве Rolly."
  exit 1
fi

echo "[4/6] Запускаю PostgreSQL..."
pg_lsclusters
PGVER="$(pg_lsclusters --no-header | awk 'NR==1 {print $1}')"
if [ -z "$PGVER" ]; then
  echo "PostgreSQL cluster не найден."
  exit 1
fi
pg_ctlcluster "$PGVER" main start || true
su postgres -s /bin/bash -c "psql -tc \"SELECT 1 FROM pg_roles WHERE rolname='rolly'\"" | grep -q 1 || su postgres -s /bin/bash -c "psql -c \"CREATE ROLE rolly LOGIN PASSWORD 'rolly'\""
su postgres -s /bin/bash -c "psql -lqt" | cut -d '|' -f 1 | tr -d ' ' | grep -qx rolly || su postgres -s /bin/bash -c "createdb -O rolly rolly"

echo "[5/6] Настраиваю и собираю backend..."
cd "$ROOT/backend"
if [ ! -f .env ]; then cp .env.example .env; fi
cat > .env <<'ENV'
NODE_ENV=production
PORT=4000
HOST=127.0.0.1
DATABASE_URL=postgresql://rolly:rolly@127.0.0.1:5432/rolly?schema=public
REDIS_URL=
JWT_ACCESS_SECRET=rolly-local-access-secret-change-this-123456
JWT_REFRESH_SECRET=rolly-local-refresh-secret-change-this-654321
ACCESS_TTL_SECONDS=900
REFRESH_TTL_DAYS=30
UPLOAD_DIR=./uploads
MAX_UPLOAD_MB=50
CORS_ORIGINS=
ALLOW_LAN_ORIGINS=true
ENV
npm install
npx prisma generate
npx prisma db push
npm run build

echo "[6/6] Запускаю сервер..."
mkdir -p uploads
echo "Rolly API: http://127.0.0.1:4000"
echo "Не закрывай Termux, пока пользуешься приложением. Для следующего запуска снова войди в Debian и выполни:"
echo "pg_ctlcluster $PGVER main start"
echo "cd $ROOT/backend && npm start"
npm start
