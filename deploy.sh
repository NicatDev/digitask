#!/usr/bin/env bash
# Digitask deploy: backend update + restart services + frontend build.
# Usage (on server, as root):  bash /app/deploy.sh
#
# Ardıcıllıq bilərəkdəndir: əvvəl backend və servislər (təhlükəsizlik və API düzəlişləri
# frontend-dən asılı olmadan tətbiq olunur), sonra frontend. Frontend alınmasa
# köhnə sayt olduğu kimi qalır və skript sonda xəta kodu ilə bitir.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRONTEND_DIR="$APP_DIR/frontend"
BACKEND_DIR="$APP_DIR/backend"

log() { echo -e "\n\033[1;32m==> $*\033[0m"; }
warn() { echo -e "\n\033[1;33m!!! $*\033[0m"; }

# --- Backend --------------------------------------------------------------
cd "$BACKEND_DIR"

# Tətbiqin (gunicorn) işlədiyi istifadəçi və Python — paketlər məhz onun görəcəyi yerə qurulmalıdır.
SERVICE_USER="$(systemctl show -p User --value digitask.service 2>/dev/null || true)"
SERVICE_USER="${SERVICE_USER:-root}"

VENV=""
for d in "$BACKEND_DIR/venv" "$BACKEND_DIR/.venv" "$BACKEND_DIR/env" "$APP_DIR/venv" "$APP_DIR/.venv" "$APP_DIR/env"; do
    if [ -x "$d/bin/python" ]; then VENV="$d"; break; fi
done

PIP_AS=()
PIP_USER_FLAG=()
if [ -n "$VENV" ]; then
    PY="$VENV/bin/python"
    log "Backend: virtualenv $VENV"
else
    PY="$(command -v python3)"
    if [ "$SERVICE_USER" != "root" ]; then
        # Tətbiq istifadəçisinin paketləri (~/.local) — root kimi işlədilən manage.py də onları görsün
        SERVICE_HOME="$(getent passwd "$SERVICE_USER" | cut -d: -f6)"
        export PYTHONUSERBASE="$SERVICE_HOME/.local"
        PIP_AS=(sudo -u "$SERVICE_USER" -H)
        PIP_USER_FLAG=(--user)
    fi
    log "Backend: python $PY (xidmət istifadəçisi: $SERVICE_USER)"
fi

# Yalnız ÇATIŞMAYAN paketlər qurulur. Mövcud paketlər (məs. Django) heç vaxt avtomatik yenilənmir.
log "Backend: çatışmayan paketlər"
MISSING="$("${PIP_AS[@]}" "$PY" - requirements.txt <<'PYEOF'
import re, sys
from importlib import metadata
missing = []
for line in open(sys.argv[1], encoding="utf-8"):
    req = line.split("#", 1)[0].strip()
    if not req:
        continue
    name = re.split(r"[<>=!~\[; ]", req, maxsplit=1)[0]
    try:
        metadata.version(name)
    except metadata.PackageNotFoundError:
        missing.append(req)
print(" ".join(missing))
PYEOF
)"
if [ -n "$MISSING" ]; then
    echo "Quraşdırılır: $MISSING"
    # shellcheck disable=SC2086
    "${PIP_AS[@]}" "$PY" -m pip install "${PIP_USER_FLAG[@]}" $MISSING
else
    echo "Hamısı quraşdırılıb."
fi
"$PY" -c "import openpyxl, django; print('openpyxl', openpyxl.__version__, '| django', django.get_version())"

# SECRET_KEY repoda deyil — ilk deploy-da serverdə yaradılır (JWT tokenləri bununla imzalanır)
KEY_FILE="$BACKEND_DIR/.secret_key"
if [ ! -s "$KEY_FILE" ]; then
    log "Backend: yeni SECRET_KEY yaradılır (bütün istifadəçilər yenidən daxil olmalıdır)"
    (umask 077; "$PY" -c "import secrets; print(secrets.token_urlsafe(64))" > "$KEY_FILE")
fi
DAPHNE_USER="$(systemctl show -p User --value daphne.service 2>/dev/null || true)"
chown "$SERVICE_USER" "$KEY_FILE"
if [ -n "$DAPHNE_USER" ] && [ "$DAPHNE_USER" != "root" ] && [ "$DAPHNE_USER" != "$SERVICE_USER" ]; then
    chmod 644 "$KEY_FILE"   # daphne başqa istifadəçi ilə işləyir
else
    chmod 600 "$KEY_FILE"
fi

# Migration faylları git-də saxlanılmır (.gitignore) — serverdə yaradılır
log "Backend: makemigrations"
"$PY" manage.py makemigrations --noinput

log "Backend: migrate"
"$PY" manage.py migrate --noinput

log "Backend: collectstatic"
"$PY" manage.py collectstatic --noinput

# --- Restart services -----------------------------------------------------
log "Restarting services"
systemctl daemon-reload
systemctl restart redis
systemctl restart digitask.socket digitask.service
systemctl restart daphne

# --- Frontend -------------------------------------------------------------
# Vite 7 tələbi: Node ^20.19 və ya >=22.12. Sistemdəki (məs. v12) köhnə ola bilər,
# ona görə nvm / n / /usr/local / /opt yollarında uyğun olan ən yeni versiya axtarılır.
node_ok() {
    local v major minor
    v="$("$1" -v 2>/dev/null)" || return 1
    v="${v#v}"; major="${v%%.*}"; minor="${v#*.}"; minor="${minor%%.*}"
    [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]] || return 1
    { [ "$major" -eq 20 ] && [ "$minor" -ge 19 ]; } ||
        { [ "$major" -eq 22 ] && [ "$minor" -ge 12 ]; } ||
        [ "$major" -ge 23 ]
}

find_node() {
    local cand best="" best_v="" v
    shopt -s nullglob
    for cand in \
        "${DEPLOY_NODE:-}" \
        "$(command -v node 2>/dev/null || true)" \
        /usr/local/bin/node /usr/bin/node \
        /root/.nvm/versions/node/*/bin/node \
        /home/*/.nvm/versions/node/*/bin/node \
        /usr/local/n/versions/node/*/bin/node \
        /opt/node*/bin/node /opt/nodejs*/bin/node; do
        [ -n "$cand" ] && [ -x "$cand" ] || continue
        node_ok "$cand" || continue
        v="$("$cand" -v)"
        if [ -z "$best" ] || [ "$(printf '%s\n%s\n' "${best_v#v}" "${v#v}" | sort -V | tail -n1)" = "${v#v}" ]; then
            best="$cand"; best_v="$v"
        fi
    done
    shopt -u nullglob
    [ -n "$best" ] && echo "$best"
}

FRONTEND_STATUS="ok"
NODE_BIN="$(find_node || true)"
if [ -z "$NODE_BIN" ]; then
    FRONTEND_STATUS="Uyğun Node tapılmadı (lazımdır: 20.19+ və ya 22.12+; mövcud: $(node -v 2>/dev/null || echo yoxdur))"
else
    export PATH="$(dirname "$NODE_BIN"):$PATH"
    log "Frontend: Node $(node -v) ($NODE_BIN), npm $(npm -v)"
    cd "$FRONTEND_DIR"
    # Yeni build ayrıca qovluğa yığılır; yalnız uğurlu olanda köhnə dist ilə əvəzlənir.
    # Beləliklə build yarımçıq qalsa, sayt köhnə versiya ilə işləməyə davam edir.
    rm -rf dist.new
    if npm install && npm run build -- --outDir dist.new --emptyOutDir && [ -f dist.new/index.html ]; then
        rm -rf dist.old
        [ -d dist ] && mv dist dist.old
        mv dist.new dist
        rm -rf dist.old
    else
        rm -rf dist.new
        FRONTEND_STATUS="npm install / build alınmadı (köhnə sayt saxlanıldı)"
    fi
fi

log "Nginx: config test + reload"
nginx -t
systemctl reload nginx

log "Service status"
for s in redis digitask daphne nginx; do
    printf "  %-10s %s\n" "$s" "$(systemctl is-active "$s" || true)"
done

if [ "$FRONTEND_STATUS" != "ok" ]; then
    warn "Backend yeniləndi, AMMA frontend yenilənmədi: $FRONTEND_STATUS"
    warn "Node qurmaq üçün (bir dəfə):  curl -fsSL https://deb.nodesource.com/setup_22.x | bash - && apt-get install -y nodejs"
    exit 2
fi

log "Deploy finished"
