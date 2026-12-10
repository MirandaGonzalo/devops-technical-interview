# Revisión 1 — Prueba 2 (Django + React con docker-compose)

> Los números de línea de esta revisión corresponden a los archivos al momento de revisarlos; muchos cambiaron después.

- **Fecha:** 2026-12-05
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Commit revisado:** `ddcb64f` (rama `develop`)
- **Alcance:** requisitos base de la consigna (`prueba-tecnica.pdf`, sección "Prueba 2 — Deployment Django + React.js"). El desafío adicional de Kubernetes queda fuera porque todavía no está hecho.
- **Hallazgos comprobados a mano:** B1, I1, I2, I5 e I6. Los cinco se confirman.

## Validación

- `docker compose --env-file .env.example config` (desde `prueba-2/`): **valida sin errores**.
  - Postgres y backend no exponen puertos; el frontend publica `3000:8080`.
  - Hay un volumen nombrado y `depends_on` con `condition: service_healthy`.
  - `--env-file` solo cambia la interpolación `${...}`, es decir, el servicio `db`. El `env_file: .env` del backend leyó el `.env` local. En una máquina limpia sin `.env`, el compose falla con "env file not found": es lo esperado si el README indica copiarlo.
- **hadolint no corrió.** No está instalado, y el control de permisos bloqueó la descarga de su imagen Docker. Los Dockerfiles se revisaron solo a mano.
- actionlint no está instalado y no aplica a esta prueba. kubectl está instalado, pero tampoco aplica: Kubernetes es el desafío adicional.
- `.gitattributes` fuerza LF y `entrypoint.sh` está en LF con modo 100755.

## 1. Bloqueantes

**B1. Al README le faltan tres de los cuatro entregables que pide la consigna** ([prueba-2/README.md:3](../../prueba-2/README.md#L3)). Hoy solo documenta las variables de entorno y las versiones. Falta:

- **Cómo levantarlo en local:** `cp .env.example .env`, `docker compose up --build -d`, cómo comprobar que anda (`docker compose ps`, login, `curl` a `/api/users/login`) y con qué usuario entrar. El fixture crea `test@admin.com`, pero su contraseña no figura en ningún lado.
- **Cómo desplegarlo en AWS o GCP:** alcanza con una descripción, por ejemplo imágenes en ECR, ECS Fargate, RDS en lugar del contenedor de Postgres, secretos en Secrets Manager o SSM y un ALB delante.
- **La justificación del enfoque**, que la consigna pide explícitamente:
  - por qué un proceso por contenedor y no supervisor;
  - por qué gunicorn y por qué nginx como proxy de `/api/`;
  - por qué healthcheck en vez del loop con `nc`;
  - por qué se sacaron `flush` y `makemigrations` del arranque.
- Hoy esas decisiones solo están en `docs/ai-usage.md`, que no es donde el evaluador las va a buscar.

**B2. Ningún README enlaza a [docs/ai-usage.md](../ai-usage.md)** ([README.md:1-5](../../README.md#L1-L5)). La consigna (página 1) pide documentar el uso de IA: prompts, herramientas, MCPs y conceptos aplicados. Alcanza con un link desde el README raíz y una línea que diga si se usaron MCPs o no.

## 2. Importantes

**I1. Código muerto en `constant.js`** ([prueba-2/frontend/src/config/constant.js:29](../../prueba-2/frontend/src/config/constant.js#L29)). El commit agregó `API_SERVER: 'http://localhost:8000/api/'` dentro de `CONFIG`, pero la app solo usa el `API_SERVER` de la línea 5. Apunta a `:8000`, un puerto que justamente no se expone. Hay que revertir esa línea para que el cambio sobre el código de la app sea mínimo.

**I2. [docs/ai-usage.md:16](../ai-usage.md#L16) dice "Es el único cambio que hice al código de la app", y no es exacto.** También se cambiaron:

- `requirements.txt`: `psycopg2` pasó de 2.9.0 a 2.9.9, sin justificación, y se agregó `gunicorn`;
- `entrypoint.sh`: se sacó `flush --no-input`, que borraba la base en cada arranque. Es una buena decisión, pero cambia el comportamiento y conviene dejarla escrita.

Un evaluador que compare el diff con lo que se declara lo va a notar.

**I3. `loaddata` corre en cada arranque** ([prueba-2/backend/entrypoint.sh:7](../../prueba-2/backend/entrypoint.sh#L7)). El fixture usa `pk=1`, así que cada reinicio (con `restart: unless-stopped`) vuelve a poner la contraseña original del admin aunque alguien la haya cambiado. Para la prueba es aceptable, pero hay que documentarlo o correrlo solo la primera vez o como comando aparte.

**I4. El backend no tiene healthcheck** ([prueba-2/docker-compose.yml:19-32](../../prueba-2/docker-compose.yml#L19-L32)). El frontend depende del backend sin `service_healthy`, así que mientras corren `migrate` y `loaddata`, nginx devuelve 502. Además rompe la regla del CLAUDE.md, que la base de datos sí cumple. Una opción: un `python -c` con `urllib` contra `/api/users/login` por GET devuelve 405, lo que prueba que gunicorn responde.

**I5. Al `.dockerignore` del frontend le faltan los `.env*`** ([prueba-2/frontend/.dockerignore](../../prueba-2/frontend/.dockerignore)). CRA lee los `.env` al compilar y mete las variables `REACT_APP_*` en el bundle JS, que es público. Un `.env` local entraría a la imagen y podría pisar `REACT_APP_API_SERVER`. El `.dockerignore` del backend sí los excluye.

**I6. El código queda con dueño `app`** ([prueba-2/backend/Dockerfile:32](../../prueba-2/backend/Dockerfile#L32)). Por `COPY --chown=app:app`, el proceso puede reescribir su propio código. Sin el `--chown`, el código queda de root y el usuario `app` solo puede leerlo, así que un proceso comprometido no puede modificar la aplicación. `useradd` y `USER app` están bien.

## 3. Sugerencias

- **S1. Variables `POSTGRES_*` y `SQL_*` duplicadas** ([.env.example:1-10](../../prueba-2/.env.example#L1-L10)). No son una sola fuente de verdad: son dos valores que hay que mantener iguales a mano. Las dos opciones son defendibles:
  - **(a)** Dejarlo como está y ajustar la justificación.
  - **(b)** Mapear en el compose `SQL_USER: ${POSTGRES_USER}` (y lo mismo para DB y PASSWORD) y sacar los `SQL_*` del `.env`.
- **S2. Usar `pg_isready -h localhost`** ([docker-compose.yml:13](../../prueba-2/docker-compose.yml#L13)). En el primer arranque, Postgres levanta un servidor temporal que solo escucha por socket unix, y `pg_isready` sin `-h` puede dar "healthy" antes del arranque real. Suma, no es sobreingeniería.
- **S3. Variables obligatorias** ([docker-compose.yml:7-9](../../prueba-2/docker-compose.yml#L7-L9)): `${POSTGRES_PASSWORD:?definir en .env}` falla con un mensaje claro si falta la variable.
- **S4. nginx resuelve la IP de `backend` una sola vez** ([prueba-2/frontend/nginx.conf:9](../../prueba-2/frontend/nginx.conf#L9)). Si se recrea solo el backend, nginx da 502 hasta reiniciar el frontend. La solución (`resolver 127.0.0.11` + `proxy_pass` con variable) es sobreingeniería para esta prueba; alcanza con saber explicarlo.
- **S5. `pytest-django` en la imagen de producción** ([backend/requirements.txt:7](../../prueba-2/backend/requirements.txt#L7)). Se puede mencionar como deuda técnica junto con Python 3.10.
- **S6. Hay un `backend/.env` viejo en el disco.** No está versionado (lo ignoran `.gitignore` y `.dockerignore`), así que no afecta la entrega, pero todavía tiene `DATABASE=` y puede confundir.
- **S7. `backend` en `DJANGO_ALLOWED_HOSTS` sobra** ([.env.example:14](../../prueba-2/.env.example#L14)). nginx reenvía `Host $host`, así que Django recibe `localhost`. Solo haría falta si algo llamara al backend directo por su nombre de servicio, por ejemplo el healthcheck de I4.

### Lo que está bien

- **Backend:** multi-stage con wheels y sin herramientas de compilación en la imagen final; `libpq5` en runtime; gunicorn con `exec "$@"`, que propaga bien las señales.
- **Frontend:** multi-stage de node a `nginx-unprivileged` (no corre como root, puerto 8080); `npm ci` con lockfile antes de `COPY . .`, buen orden de capas para la caché.
- **nginx:** `try_files` para el routing de React; caché inmutable en `/static/`; proxy de `/api/` en el mismo origen, sin CORS y sin exponer el backend.
- **Compose:** volumen nombrado; healthcheck de db con `$$` bien escapado; db sin puertos al host; ruta de volumen correcta para Postgres 18.
- **Entrypoint:** sacar `flush` y `makemigrations` del arranque fue la decisión correcta.
- **Versiones:** criterio documentado con honestidad (Node 22 por el lockfile, Python 3.10 como deuda técnica).

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## Estado de los hallazgos

Decisiones del autor registradas en [docs/ai-usage.md](../ai-usage.md), entrada 10.

- **Aplicados:** B1, B2, I1, I2, I4, I5, I6, S1 (opción b), S2, S3 y S7.
- **Solo documentados en el README:** I3 y S5.
- **No aplicado:** S4 (sobreingeniería para esta prueba).
