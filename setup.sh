#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# Django + PostgreSQL + Gunicorn + Docker + Nginx Reverse Proxy
# ============================================================

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

warn() {
    echo -e "${YELLOW}[WARNING]${NC} $*"
}

error() {
    echo -e "${RED}[ERROR]${NC} $*" >&2
    exit 1
}

section() {
    echo -e "\n${BLUE}========== $* ==========${NC}"
}

trap 'error "Script failed at line $LINENO."' ERR

# ============================================================
# 1. Check requirements
# ============================================================

section "Checking requirements"

command -v python3 >/dev/null 2>&1 || error "Python3 is required."
command -v openssl >/dev/null 2>&1 || error "OpenSSL is required."

python3 -m venv --help >/dev/null 2>&1 || {
    error "Install python3-venv first: sudo apt install python3-venv"
}

# ============================================================
# 2. Get project information
# ============================================================

section "Project configuration"

read -r -p "Parent directory [$(pwd)]: " PARENT_DIR
PARENT_DIR="${PARENT_DIR:-$(pwd)}"
PARENT_DIR="${PARENT_DIR/#\~/$HOME}"

mkdir -p "$PARENT_DIR"
PARENT_DIR="$(cd "$PARENT_DIR" && pwd)"

read -r -p "Project name: " PROJECT_NAME

[[ -n "$PROJECT_NAME" ]] || error "Project name cannot be empty."

[[ "$PROJECT_NAME" =~ ^[a-zA-Z][a-zA-Z0-9_]*$ ]] || {
    error "Invalid Django project name."
}

PROJECT_DIR="$PARENT_DIR/$PROJECT_NAME"

[[ ! -e "$PROJECT_DIR" ]] || {
    error "Project directory already exists."
}

read -r -p "Django internal port [8000]: " DJANGO_PORT
DJANGO_PORT="${DJANGO_PORT:-8000}"

[[ "$DJANGO_PORT" =~ ^[0-9]+$ ]] &&
(( DJANGO_PORT >= 1 && DJANGO_PORT <= 65535 )) ||
error "Invalid Django port."

read -r -p "Nginx public port [80]: " NGINX_PORT
NGINX_PORT="${NGINX_PORT:-80}"

[[ "$NGINX_PORT" =~ ^[0-9]+$ ]] &&
(( NGINX_PORT >= 1 && NGINX_PORT <= 65535 )) ||
error "Invalid Nginx port."

read -r -p "PostgreSQL database [django_db]: " POSTGRES_DB
POSTGRES_DB="${POSTGRES_DB:-django_db}"

read -r -p "PostgreSQL user [django_user]: " POSTGRES_USER
POSTGRES_USER="${POSTGRES_USER:-django_user}"

read -r -s -p "PostgreSQL password [123456]: " POSTGRES_PASSWORD
echo

POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-123456}"

for value in "$POSTGRES_DB" "$POSTGRES_USER" "$POSTGRES_PASSWORD"; do
    [[ "$value" != *$'\n'* && "$value" != *$'\r'* ]] ||
        error "Database values cannot contain newlines."
done

# ============================================================
# 3. Create Django project
# ============================================================

section "Creating Django project"

mkdir -p "$PROJECT_DIR"
cd "$PROJECT_DIR"

python3 -m venv venv

source venv/bin/activate

python -m pip install --upgrade pip

python -m pip install Django 'psycopg[binary]' python-dotenv gunicorn

django-admin startproject "$PROJECT_NAME" .

# ============================================================
# 4. Extract Django SECRET_KEY
# ============================================================

SECRET_KEY="$(python - "$PROJECT_NAME/settings.py" <<'PY'
import ast
import sys
from pathlib import Path

tree = ast.parse(Path(sys.argv[1]).read_text())

for node in tree.body:
    if isinstance(node, ast.Assign):
        for target in node.targets:
            if isinstance(target, ast.Name) and target.id == "SECRET_KEY":
                print(ast.literal_eval(node.value))
                raise SystemExit(0)

raise SystemExit("SECRET_KEY not found.")
PY
)"

# ============================================================
# 5. Create environment files
# ============================================================

section "Creating environment files"

cat > .env <<EOF
DEBUG=True
SECRET_KEY=$SECRET_KEY

ALLOWED_HOSTS=localhost,127.0.0.1
CSRF_TRUSTED_ORIGINS=http://localhost,http://127.0.0.1

POSTGRES_DB=$POSTGRES_DB
POSTGRES_USER=$POSTGRES_USER
POSTGRES_PASSWORD=$POSTGRES_PASSWORD
POSTGRES_HOST=db
POSTGRES_PORT=5432
EOF

cat > .env.example <<EOF
DEBUG=False
SECRET_KEY=replace-this-secret-key

ALLOWED_HOSTS=localhost,127.0.0.1,example.com
CSRF_TRUSTED_ORIGINS=http://localhost,https://example.com

POSTGRES_DB=$POSTGRES_DB
POSTGRES_USER=$POSTGRES_USER
POSTGRES_PASSWORD=change-me
POSTGRES_HOST=db
POSTGRES_PORT=5432
EOF

chmod 600 .env

# ============================================================
# 6. Configure Django settings
# ============================================================

section "Configuring Django settings"

python - "$PROJECT_NAME/settings.py" <<'PY'
import re
import sys
from pathlib import Path

settings_path = Path(sys.argv[1])
text = settings_path.read_text()

text = text.replace(
    "from pathlib import Path",
    "from pathlib import Path\nimport os\nfrom dotenv import load_dotenv",
    1
)

text = text.replace(
    "BASE_DIR = Path(__file__).resolve().parent.parent",
    'BASE_DIR = Path(__file__).resolve().parent.parent\nload_dotenv(BASE_DIR / ".env")',
    1
)

text, count = re.subn(
    r"^SECRET_KEY\s*=.*$",
    'SECRET_KEY = os.getenv("SECRET_KEY", "")',
    text,
    count=1,
    flags=re.MULTILINE
)

if count != 1:
    raise SystemExit("SECRET_KEY update failed.")

text, count = re.subn(
    r"^DEBUG\s*=.*$",
    'DEBUG = os.getenv("DEBUG", "False").lower() in ("1", "true", "yes", "on")',
    text,
    count=1,
    flags=re.MULTILINE
)

if count != 1:
    raise SystemExit("DEBUG update failed.")

text, count = re.subn(
    r"^ALLOWED_HOSTS\s*=.*$",
    'ALLOWED_HOSTS = [x.strip() for x in os.getenv("ALLOWED_HOSTS", "").split(",") if x.strip()]',
    text,
    count=1,
    flags=re.MULTILINE
)

if count != 1:
    raise SystemExit("ALLOWED_HOSTS update failed.")

database_config = '''DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.postgresql",
        "NAME": os.getenv("POSTGRES_DB", "django_db"),
        "USER": os.getenv("POSTGRES_USER", "django_user"),
        "PASSWORD": os.getenv("POSTGRES_PASSWORD", "123456"),
        "HOST": os.getenv("POSTGRES_HOST", "db"),
        "PORT": os.getenv("POSTGRES_PORT", "5432"),
    }
}'''

text, count = re.subn(
    r"^DATABASES\s*=\s*\{.*?^\}",
    database_config,
    text,
    count=1,
    flags=re.MULTILINE | re.DOTALL
)

if count != 1:
    raise SystemExit("DATABASES update failed.")

text += '''

# Docker and Nginx configuration

CSRF_TRUSTED_ORIGINS = [
    origin.strip()
    for origin in os.getenv("CSRF_TRUSTED_ORIGINS", "").split(",")
    if origin.strip()
]

STATIC_URL = "/static/"
STATIC_ROOT = BASE_DIR / "staticfiles"

MEDIA_URL = "/media/"
MEDIA_ROOT = BASE_DIR / "media"

SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
'''

settings_path.write_text(text)
PY

# ============================================================
# 7. Requirements
# ============================================================

python -m pip freeze > requirements.txt

# ============================================================
# 8. Dockerfile
# ============================================================

section "Creating Dockerfile"

mkdir -p dockerfile/dev/django

cat > dockerfile/dev/django/Dockerfile <<EOF
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /app

RUN apt-get update \\
    && apt-get install -y --no-install-recommends libpq5 \\
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .

RUN pip install --no-cache-dir -r requirements.txt

COPY . .

RUN mkdir -p /app/staticfiles /app/media

EXPOSE $DJANGO_PORT

CMD ["sh", "-c", "python manage.py migrate --noinput && python manage.py collectstatic --noinput && exec gunicorn $PROJECT_NAME.wsgi:application --bind 0.0.0.0:$DJANGO_PORT"]
EOF

# ============================================================
# 9. Nginx configuration
# ============================================================

section "Creating Nginx configuration"

mkdir -p nginx

cat > nginx/default.conf <<EOF
upstream django_app {
    server web:$DJANGO_PORT;
}

server {
    listen 80;
    server_name _;

    client_max_body_size 20M;

    location /static/ {
        alias /vol/static/;
        access_log off;
        expires 30d;
    }

    location /media/ {
        alias /vol/media/;
        access_log off;
        expires 30d;
    }

    location / {
        proxy_pass http://django_app;
        proxy_http_version 1.1;

        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;

        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }
}
EOF

# ============================================================
# 10. Docker Compose
# ============================================================

section "Creating docker-compose.yml"

cat > docker-compose.yml <<EOF
services:

  db:
    image: postgres:16-alpine
    restart: unless-stopped

    env_file:
      - .env

    environment:
      POSTGRES_DB: \${POSTGRES_DB}
      POSTGRES_USER: \${POSTGRES_USER}
      POSTGRES_PASSWORD: \${POSTGRES_PASSWORD}

    volumes:
      - postgres_data:/var/lib/postgresql/data

    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U \${POSTGRES_USER} -d \${POSTGRES_DB}"]
      interval: 5s
      timeout: 5s
      retries: 10

  web:
    build:
      context: .
      dockerfile: dockerfile/dev/django/Dockerfile

    restart: unless-stopped

    env_file:
      - .env

    expose:
      - "$DJANGO_PORT"

    volumes:
      - static_volume:/app/staticfiles
      - media_volume:/app/media

    depends_on:
      db:
        condition: service_healthy

  nginx:
    image: nginx:alpine
    restart: unless-stopped

    ports:
      - "$NGINX_PORT:80"

    volumes:
      - ./nginx/default.conf:/etc/nginx/conf.d/default.conf:ro
      - static_volume:/vol/static:ro
      - media_volume:/vol/media:ro

    depends_on:
      - web

volumes:
  postgres_data:
  static_volume:
  media_volume:
EOF

# ============================================================
# 11. Docker ignore
# ============================================================

section "Creating ignore files"

cat > .dockerignore <<'EOF'
venv/
.git/
.env
__pycache__/
*.py[cod]
*.sqlite3
staticfiles/
media/
EOF

cat > .gitignore <<'EOF'
venv/
.env
__pycache__/
*.py[cod]
*.sqlite3
staticfiles/
media/
EOF

# ============================================================
# 12. Validate project
# ============================================================

section "Validating Django project"

python manage.py check

if command -v docker >/dev/null 2>&1; then
    if docker compose version >/dev/null 2>&1; then
        docker compose config --quiet
    elif command -v docker-compose >/dev/null 2>&1; then
        docker-compose config -q
    else
        warn "Docker Compose was not found. Compose validation skipped."
    fi
fi

deactivate

# ============================================================
# 13. Finish
# ============================================================

echo
echo "=================================================="
echo -e "${GREEN}Project created successfully!${NC}"
echo "=================================================="

echo
echo "Project path : $PROJECT_DIR"
echo "Django       : $PROJECT_NAME"
echo "Django port  : $DJANGO_PORT (internal)"
echo "Nginx port   : $NGINX_PORT (public)"

echo
echo "Project structure:"
echo "$PROJECT_NAME/"
echo "├── dockerfile/"
echo "│   └── dev/"
echo "│       └── django/"
echo "│           └── Dockerfile"
echo "├── nginx/"
echo "│   └── default.conf"
echo "├── $PROJECT_NAME/"
echo "├── .env"
echo "├── .env.example"
echo "├── docker-compose.yml"
echo "├── manage.py"
echo "└── requirements.txt"

echo
echo "To run the project:"
echo
echo "cd \"$PROJECT_DIR\""
echo "docker compose up --build -d"

echo
echo "Website:"
echo "http://YOUR_SERVER_IP:$NGINX_PORT"

echo
warn "Default PostgreSQL password is only suitable for development."
warn "This setup uses HTTP. HTTPS can be configured separately."

