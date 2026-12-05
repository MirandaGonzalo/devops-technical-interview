# Prueba 2 — Deployment Django + React.js

<!-- Borrador: se completa a medida que avanza la prueba -->

## Variables de entorno

Toda la configuración vive en un único archivo `prueba-2/.env`, generado a partir de `prueba-2/.env.example`:

```bash
cp .env.example .env
```

### Referencia de variables

| Variable | La usa | Descripción |
|---|---|---|
| `POSTGRES_DB` | Postgres | Nombre de la base que se crea al inicializar |
| `POSTGRES_USER` | Postgres | Usuario que se crea al inicializar |
| `POSTGRES_PASSWORD` | Postgres | Contraseña de ese usuario |
| `SQL_ENGINE` | Django | Motor de base de datos |
| `SQL_DATABASE` | Django | Nombre de la base (igual a `POSTGRES_DB`) |
| `SQL_USER` | Django | Usuario (igual a `POSTGRES_USER`) |
| `SQL_PASSWORD` | Django | Contraseña (igual a `POSTGRES_PASSWORD`) |
| `SQL_HOST` | Django | Host de la base: `db`, el nombre del servicio en docker-compose (DNS interno de la red de Docker) |
| `SQL_PORT` | Django | Puerto de Postgres |
| `SECRET_KEY` | Django | Clave criptográfica de Django; en un ambiente real, un valor largo y aleatorio |
| `DEBUG` | Django | `0` desactiva el modo debug (no expone trazas de error) |
| `DJANGO_ALLOWED_HOSTS` | Django | Hosts aceptados, separados por espacio. Al desplegar en un servidor hay que agregar su IP o dominio |

### Por qué un solo `.env` y no se usa `backend/.env.postgres`

El template original traía `backend/.env.postgres` con las credenciales de Postgres. Se reemplazó por un `.env` único en la raíz de `prueba-2/` por tres motivos:

1. **Una sola fuente de verdad.** Postgres y Django necesitan las mismas credenciales, pero las leen con nombres distintos: la imagen oficial de Postgres usa `POSTGRES_USER`, `POSTGRES_PASSWORD` y `POSTGRES_DB` para crear la base, y Django (`core/settings.py`) usa `SQL_USER`, `SQL_PASSWORD` y `SQL_DATABASE` para conectarse. En archivos separados es fácil que queden desincronizadas; en un mismo archivo se ven una al lado de la otra.
2. **Secretos fuera del repositorio.** `.env.postgres` estaba versionado con credenciales (`user`/`password`). Ahora solo se versiona `.env.example`, con valores de ejemplo, y el `.env` real está en `.gitignore`. En un ambiente real estos valores vendrían de un gestor de secretos (AWS Secrets Manager o SSM Parameter Store, o un `Secret` de Kubernetes) y no de un archivo.
3. **Variables que no correspondían.** `.env.postgres` incluía `DATABASE=postgres`, que la imagen de Postgres ignora: solo la leía el `entrypoint.sh` de Django para esperar a la base con un loop de `nc`. Esa espera se reemplazó por un `healthcheck` en docker-compose, así que la variable dejó de ser necesaria.

`docker compose` lee automáticamente el `.env` ubicado junto al `docker-compose.yml`. El servicio `db` recibe solo las tres variables `POSTGRES_*` (interpoladas en `environment`), y el backend recibe el archivo completo con `env_file`.

> **Nota:** la imagen de Postgres lee `POSTGRES_*` solo al inicializar un volumen vacío. Si se modifican después del primer arranque, hay que recrear el volumen con `docker compose down -v` (esto borra los datos).

## Versiones de las imágenes

Criterio: la última versión estable con soporte que sea compatible con la aplicación.

| Imagen | Versión | Justificación |
|---|---|---|
| Postgres | `postgres:18-alpine` | Última major estable. Desde la imagen 18 el volumen se monta en `/var/lib/postgresql` (antes `/var/lib/postgresql/data`). |
| Node (solo build) | `node:22-alpine` | LTS en mantenimiento, con soporte hasta abril de 2027. Se probó primero `node:24` (Active LTS), pero `npm ci` falla: el npm de Node 24 exige en el lockfile una entrada de `fsevents` que el `package-lock.json` original no tiene. Se eligió Node 22, con el que el lockfile es válido, en lugar de regenerar el lockfile, porque eso cambiaría el árbol de dependencias de la aplicación. |
| nginx | `nginxinc/nginx-unprivileged:1.30-alpine` | Rama stable vigente. Variante sin root. |
| Python | `python:3.10-slim` | Limitada por la aplicación: Django 4.0 soporta hasta Python 3.10, que ya no tiene soporte. Queda como deuda técnica: se recomienda actualizar Django a una versión LTS vigente para poder subir Python. |
