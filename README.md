# Django Docker Starter

A Bash script to automatically create and configure Django projects using Docker, PostgreSQL, Gunicorn, and Nginx.

With a single command, you can generate a ready-to-start Django project with its required configurations and Docker infrastructure.

## Features

- Automated Django project creation
- Python virtual environment setup
- PostgreSQL database integration
- Environment variable management using `.env`
- Automatic Django settings configuration
- Dockerfile generation
- Docker Compose configuration
- Gunicorn application server
- Nginx reverse proxy
- Static and media file configuration
- PostgreSQL persistent volume
- Automatic dependency installation
- Django configuration validation
- Docker Compose configuration validation

## Tech Stack

- Python 3.12
- Django
- PostgreSQL 16
- Gunicorn
- Docker
- Docker Compose
- Nginx
- python-dotenv

## Requirements

Make sure the following tools are installed:

- Linux
- Python 3
- Python venv
- OpenSSL
- Docker
- Docker Compose

On Ubuntu/Debian:

```bash
sudo apt update
sudo apt install python3 python3-venv openssl
```

Docker and Docker Compose must be installed separately.

## Installation

Clone the repository:

```bash
git clone https://github.com/Ghazicode/django-docker-starter.git
```

Navigate to the repository:

```bash
cd django-docker-starter
```

Make the script executable:

```bash
chmod +x setup.sh
```

## Usage

Run the setup script:

```bash
./setup.sh
```

The script will interactively ask you for the following information:

| Configuration | Default | Description |
|---|---|---|
| Parent Directory | Current directory | Project destination |
| Project Name | - | Django project name |
| Django Port | 8000 | Internal application port |
| Nginx Port | 80 | Public application port |
| PostgreSQL Database | django_db | Database name |
| PostgreSQL User | django_user | Database username |
| PostgreSQL Password | 123456 | Database password |

You can press Enter to use the default values.

The PostgreSQL password is entered silently and will not be displayed in the terminal.

## Generated Project Structure

For a project named `myproject`, the generated structure will look like this:

```text
myproject/
│
├── dockerfile/
│   └── dev/
│       └── django/
│           └── Dockerfile
│
├── nginx/
│   └── default.conf
│
├── myproject/
│   ├── __init__.py
│   ├── asgi.py
│   ├── settings.py
│   ├── urls.py
│   └── wsgi.py
│
├── .dockerignore
├── .env
├── .env.example
├── .gitignore
├── docker-compose.yml
├── manage.py
└── requirements.txt
```

## Running the Project

Navigate to your generated project directory:

```bash
cd myproject
```

Build and start the containers:

```bash
docker compose up --build -d
```

Check running containers:

```bash
docker compose ps
```

View application logs:

```bash
docker compose logs -f
```

Open your browser:

```text
http://localhost:80
```

If you selected a different Nginx port during setup, use that port instead.

## Useful Docker Commands

### Stop Containers

```bash
docker compose down
```

### Rebuild Containers

```bash
docker compose up --build -d
```

### View Logs

```bash
docker compose logs -f
```

### Access Django Container

```bash
docker compose exec web sh
```

### Create Django Superuser

```bash
docker compose exec web python manage.py createsuperuser
```

### Run Migrations

```bash
docker compose exec web python manage.py makemigrations
docker compose exec web python manage.py migrate
```

### Remove Containers and Volumes

```bash
docker compose down -v
```

**Warning:** This command permanently deletes the PostgreSQL data stored in the Docker volume.

## Environment Variables

The script generates two environment files:

- `.env`: Contains actual project configuration and credentials.
- `.env.example`: Provides an example configuration template.

Important variables include:

```env
DEBUG=True
SECRET_KEY=your-secret-key

ALLOWED_HOSTS=localhost,127.0.0.1
CSRF_TRUSTED_ORIGINS=http://localhost,http://127.0.0.1

POSTGRES_DB=django_db
POSTGRES_USER=django_user
POSTGRES_PASSWORD=123456
POSTGRES_HOST=db
POSTGRES_PORT=5432
```

The `.env` file is excluded from Git to prevent accidental exposure of sensitive information.

## Important Notes

- This setup is intended as a development-oriented starting point.
- The default PostgreSQL password is not suitable for production.
- The generated Nginx configuration uses HTTP.
- HTTPS/TLS configuration must be handled separately.
- Configure `DEBUG=False`, `ALLOWED_HOSTS`, and `CSRF_TRUSTED_ORIGINS` before public deployment.
- Never commit your `.env` file.
- Review the generated configuration before deploying to production.

## Contributing

Contributions, suggestions, and bug reports are welcome.

Feel free to open an issue or submit a pull request.

## License

A license has not been specified yet. Add a license file before distributing this project.