# DevOps Interview — Prueba Técnica

> **Importante:** la prueba técnica completa debe ser entregada en un único repositorio.
>
> El enunciado original de cada prueba se encuentra en [`prueba-tecnica.pdf`](prueba-tecnica.pdf).

## Índice

- [Prueba 1 — Diagrama de red en AWS](#prueba-1--diagrama-de-red-en-aws)
- [Prueba 2 — Deployment Django + React.js](#prueba-2--deployment-django--reactjs)
- [Prueba 3 — CI/CD](#prueba-3--cicd)
- [Uso de IA](#uso-de-ia)

---

## Prueba 1 — Diagrama de red en AWS

Pendiente.

---

## Prueba 2 — Deployment Django + React.js

Backend Django servido con gunicorn, frontend React compilado y servido por nginx, y Postgres. Todo se levanta con un único [`prueba-2/docker-compose.yml`](prueba-2/docker-compose.yml).

```
navegador ──► frontend (nginx :8080, publicado en :3000)
                 ├── /        → build estático de React
                 └── /api/    → backend (gunicorn :8000) ──► db (Postgres :5432)
```

Solo el frontend publica un puerto en el host. El backend y Postgres quedan accesibles únicamente dentro de la red de Docker.

### Cómo levantarlo en local

Requisitos: Docker con el plugin Compose v2 (`docker compose`) y Git.

```bash
git clone <url-del-repositorio>
cd <repositorio>/prueba-2
cp .env.example .env
docker compose up --build -d
```

El primer build tarda unos minutos porque compila el frontend y las dependencias de Python. Los valores de `.env.example` sirven para probar en local; en cualquier otro ambiente hay que cambiar al menos `POSTGRES_PASSWORD` y `SECRET_KEY`.

#### Cómo verificarlo

1. Los tres servicios tienen que figurar como `healthy` (db y backend) o `running` (frontend):

   ```bash
   docker compose ps
   ```

2. Abrir <http://localhost:3000> e iniciar sesión con el usuario de prueba que carga el fixture:

   - **Email:** `test@admin.com`
   - **Contraseña:** `12345678`

3. Probar la API a través de nginx (la respuesta incluye un token JWT):

   ```bash
   curl -X POST http://localhost:3000/api/users/login \
     -H "Content-Type: application/json" \
     -d '{"email": "test@admin.com", "password": "12345678"}'
   ```

4. Si algo falla, revisar los logs:

   ```bash
   docker compose logs -f backend
   ```

#### Cómo bajarlo

```bash
docker compose down      # detiene y borra los contenedores; los datos quedan en el volumen
docker compose down -v   # además borra el volumen de Postgres
```

### Variables de entorno

Toda la configuración vive en un único archivo `prueba-2/.env`, generado a partir de `prueba-2/.env.example`. El `.env` real está en `.gitignore`; solo se versiona el ejemplo.

| Variable | La usa | Descripción |
|---|---|---|
| `POSTGRES_DB` | Postgres y Django | Nombre de la base. El compose se la pasa a Django como `SQL_DATABASE` |
| `POSTGRES_USER` | Postgres y Django | Usuario de la base. El compose se lo pasa a Django como `SQL_USER` |
| `POSTGRES_PASSWORD` | Postgres y Django | Contraseña de ese usuario. El compose se la pasa a Django como `SQL_PASSWORD` |
| `SQL_ENGINE` | Django | Motor de base de datos |
| `SQL_HOST` | Django | Host de la base: `db`, el nombre del servicio en docker-compose (DNS interno de la red de Docker) |
| `SQL_PORT` | Django | Puerto de Postgres |
| `SECRET_KEY` | Django | Clave criptográfica de Django; en un ambiente real, un valor largo y aleatorio |
| `DEBUG` | Django | `0` desactiva el modo debug (no expone trazas de error) |
| `DJANGO_ALLOWED_HOSTS` | Django | Hosts aceptados, separados por espacio. Al desplegar en un servidor hay que agregar su IP o dominio |

Las tres variables `POSTGRES_*` son obligatorias: si falta alguna, `docker compose` se detiene con un mensaje que indica cuál definir (sintaxis `${VAR:?mensaje}`), en lugar de levantar un Postgres que no arranca por una contraseña vacía.

> **Nota:** la imagen de Postgres lee `POSTGRES_*` solo al inicializar un volumen vacío. Si se modifican después del primer arranque, hay que recrear el volumen con `docker compose down -v` (esto borra los datos).

#### Por qué un solo `.env` y no se usa `backend/.env.postgres`

El template original traía `backend/.env.postgres` con las credenciales de Postgres. Se reemplazó por un `.env` único en `prueba-2/` por tres motivos:

1. **Una sola fuente de verdad.** Postgres y Django necesitan las mismas credenciales, pero las leen con nombres distintos: la imagen oficial de Postgres usa `POSTGRES_USER`, `POSTGRES_PASSWORD` y `POSTGRES_DB` para crear la base, y Django (`core/settings.py`) usa `SQL_USER`, `SQL_PASSWORD` y `SQL_DATABASE` para conectarse. Cada credencial se define una sola vez, como `POSTGRES_*`, y el `docker-compose.yml` la mapea al nombre que espera Django en el `environment` del backend. Así no hay dos valores que mantener iguales a mano.
2. **Secretos fuera del repositorio.** `.env.postgres` estaba versionado con credenciales (`user`/`password`). Ahora solo se versiona `.env.example`, con valores de ejemplo. En un ambiente real estos valores vendrían de un gestor de secretos (ver [despliegue en AWS](#cómo-desplegarlo-en-aws)) y no de un archivo.
3. **Variables que no correspondían.** `.env.postgres` incluía `DATABASE=postgres`, que la imagen de Postgres ignora: solo la leía el `entrypoint.sh` de Django para esperar a la base con un loop de `nc`. Esa espera se reemplazó por un `healthcheck`, así que la variable dejó de ser necesaria.

`docker compose` lee automáticamente el `.env` ubicado junto al `docker-compose.yml`. El servicio `db` recibe solo las tres variables `POSTGRES_*`, y el backend recibe el archivo completo con `env_file`, más el mapeo a `SQL_*`.

### Versiones

Criterio: la última versión estable con soporte que sea compatible con la aplicación.

| Componente | Versión | Justificación |
|---|---|---|
| Postgres | `postgres:18-alpine` | Última major estable. Desde la imagen 18 el volumen se monta en `/var/lib/postgresql` (antes `/var/lib/postgresql/data`). |
| Node (solo build) | `node:22-alpine` | LTS en mantenimiento, con soporte hasta abril de 2027. Se probó primero `node:24` (Active LTS), pero `npm ci` falla: el npm de Node 24 exige en el lockfile una entrada de `fsevents` que el `package-lock.json` original no tiene. Se eligió Node 22, con el que el lockfile es válido, en lugar de regenerar el lockfile, porque eso cambiaría el árbol de dependencias de la aplicación. |
| nginx | `nginxinc/nginx-unprivileged:1.30-alpine` | Rama stable vigente. Variante sin root. |
| Python | `python:3.10-slim` | Limitada por la aplicación: Django 4.0 soporta hasta Python 3.10, que ya no tiene soporte. Queda como deuda técnica: se recomienda actualizar Django a una versión LTS vigente para poder subir Python. |
| psycopg2 | `2.9.9` (la app traía `2.9.0`) | Actualización de parche dentro de la misma rama 2.9: no cambia la API, solo suma correcciones. Entre ellas, un arreglo de compilación cuando `pg_config` devuelve vacío (2.9.7) y los códigos de error de PostgreSQL 15 (2.9.4). No era obligatoria: se comprobó que 2.9.0 también compila en `python:3.10-slim`. Se subió porque el driver se compila contra un libpq actual y se conecta a Postgres 18, y la 2.9.0 es anterior a esas versiones. |
| gunicorn | `23.0.0` | Agregado: servidor WSGI de producción. La app no traía ninguno. |

### Justificación del deployment

**Un proceso por contenedor, sin supervisor.** La consigna menciona supervisor como opción. Se descartó en favor de un contenedor por proceso (nginx, gunicorn, Postgres):

- cada servicio escala por separado (por ejemplo, más réplicas del backend sin duplicar el frontend);
- los logs de cada proceso salen por stdout del contenedor y se ven con `docker compose logs <servicio>`;
- las señales de apagado (`SIGTERM`) llegan directo al proceso, sin un intermediario;
- reinicios y healthchecks los maneja el orquestador (Docker Compose acá, ECS o Kubernetes en la nube), que es justamente el rol que cumpliría supervisor dentro de un contenedor.

**gunicorn en lugar de `runserver`.** `manage.py runserver` es el servidor de desarrollo de Django: un solo proceso, sin control de workers y no pensado para tráfico real. gunicorn es un servidor WSGI de producción que corre varios workers (3 en este caso). El `entrypoint.sh` termina con `exec "$@"`, así gunicorn reemplaza al shell como PID 1 y recibe las señales de apagado.

**nginx como servidor estático y reverse proxy.** React se compila (`npm run build`) en una etapa del Dockerfile, y la imagen final solo contiene nginx con los archivos estáticos: ni Node ni `node_modules` llegan a producción. nginx además reenvía `/api/` al backend:

- el navegador habla con un único origen, así que no hace falta configurar CORS;
- el backend no expone puertos al host;
- el frontend usa la ruta relativa `/api/`, por lo que la misma imagen sirve en cualquier dominio sin recompilar.

**Healthchecks en lugar del loop de `nc`.** El `entrypoint.sh` original esperaba a Postgres con un loop de `nc` y `sleep`. Eso solo comprueba que el puerto esté abierto y mezcla la orquestación con el código de la app. Ahora cada dependencia declara cuándo está lista y Compose ordena el arranque con `depends_on: condition: service_healthy`:

- **db:** `pg_isready -h localhost`. El `-h localhost` fuerza la conexión por TCP: durante la primera inicialización, Postgres levanta un servidor temporal que solo escucha por socket unix, y sin `-h` el healthcheck podía dar `healthy` antes del arranque real.
- **backend:** un one-liner de Python que abre un socket a `localhost:8000`, porque la imagen slim no trae `curl`. Como gunicorn arranca recién después de `migrate` y `loaddata`, que el puerto acepte conexiones significa que el backend está listo. Así el frontend no devuelve 502 mientras corren las migraciones.

**Por qué se sacaron `makemigrations` y `flush` del entrypoint.**

- `makemigrations` genera archivos de migración nuevos a partir de los modelos. Es una tarea de desarrollo: las migraciones se generan, se revisan y se versionan junto con el código. Correrlo en cada arranque podría crear migraciones distintas en cada contenedor, que no están en el repositorio. En el arranque solo se aplica `migrate`.
- `flush --no-input` **borraba todos los datos de la base en cada arranque**. Con `restart: unless-stopped`, cualquier reinicio del contenedor perdía la información.

### Limitaciones conocidas y deuda técnica

- **`loaddata` corre en cada arranque.** El fixture `initial_data.json` crea el usuario de prueba con `pk=1`, así que cada reinicio del backend vuelve a dejar ese usuario con los valores del fixture (por ejemplo, restaura la contraseña si alguien la cambió). Es aceptable para esta prueba porque garantiza el usuario de demo, pero no para un ambiente real: ahí la carga inicial se haría una sola vez, como tarea aparte.
- **`pytest-django` queda en la imagen de producción.** Es una dependencia de tests que está en `requirements.txt` junto con las de ejecución. Lo correcto sería separarla en un `requirements-dev.txt`; no se cambió para no tocar las dependencias de la aplicación.
- **Dependencias del frontend sin uso.** `package.json` declara paquetes que el código de `src/` no importa:
  - `eslintrc`: tiene un nombre parecido al paquete oficial `@eslint/eslintrc`, pero no es ese, y arrastra ESLint 4 como dependencia;
  - `jquery`;
  - `react-nvd3`;
  - `styled-components`.

  El build multi-stage evita que lleguen a la imagen final, porque solo se copia el resultado de `npm run build`. Igual se recomienda al equipo de desarrollo eliminarlos: suman superficie de ataque y tiempo de instalación en cada build.
- **Python 3.10 sin soporte.** Ver [Versiones](#versiones).

### Cómo desplegarlo en AWS

Propuesta con servicios administrados, para no operar servidores ni la base de datos:

1. **Imágenes en Amazon ECR.** Se crea un repositorio por imagen (backend y frontend) y se suben taggeadas con el SHA del commit (nunca solo `latest`), para saber exactamente qué versión corre y poder volver atrás.
2. **Contenedores en Amazon ECS con Fargate.** Un servicio ECS por componente, con su task definition, corriendo en subnets privadas de al menos dos zonas de disponibilidad. Fargate elimina la gestión de instancias EC2. El backend se escala por separado del frontend.
3. **Base de datos en Amazon RDS for PostgreSQL** (Multi-AZ) en lugar del contenedor de Postgres. RDS resuelve backups automáticos, parches y failover. El security group de RDS solo acepta conexiones desde el security group del backend.
4. **Secretos en AWS Secrets Manager.** `POSTGRES_PASSWORD` y `SECRET_KEY` se guardan como secretos y la task definition los inyecta como variables de entorno al arrancar el contenedor. El rol de ejecución de la tarea tiene permiso para leer solo esos secretos. El resto de la configuración (`SQL_HOST` con el endpoint de RDS, `DJANGO_ALLOWED_HOSTS` con el dominio) va como variables de entorno normales.
5. **Application Load Balancer** en subnets públicas, como único punto de entrada, con HTTPS mediante un certificado de AWS Certificate Manager. Hay dos formas de rutear:
   - **Simple:** el ALB envía todo al servicio del frontend y nginx sigue haciendo de proxy de `/api/` hacia el backend (con Service Connect o Cloud Map, para que el nombre `backend` se resuelva igual que en Compose).
   - **Alternativa:** una regla del ALB envía `/api/*` directo al servicio del backend y el resto al frontend. Así nginx deja de hacer de proxy.

**Migraciones:** con varias réplicas del backend, correr `migrate` en el entrypoint de cada una puede generar una carrera. En ECS conviene correrlo como una tarea única antes de actualizar el servicio y sacarlo del entrypoint.

---

## Prueba 3 — CI/CD

> En construcción: la Fase 1 (CI) está implementada. El CD (staging, producción y rollback) y las instrucciones para replicar el entorno se completan en la próxima etapa.

### CI

Workflow: [`.github/workflows/prueba-3-ci.yml`](.github/workflows/prueba-3-ci.yml).

- **En cada pull request** hacia `develop` o `main`: lint del Dockerfile con hadolint, build de la imagen y smoke test. No publica nada ni usa secretos.
- **En cada push a `develop`:** lo mismo, y además publica la imagen en Docker Hub.

#### Tags de la imagen

Cada build publica dos tags:

- **El SHA completo del commit:** es inmutable y es el que usan los ambientes. Permite saber exactamente qué versión corre y volver a una anterior.
- **`latest`:** un atajo para pruebas manuales, que se pisa en cada publicación. Como se publica desde `develop`, **`latest` es lo último integrado en `develop`, no lo que está en producción**: puede contener cambios que todavía no pasaron por staging. Ningún ambiente despliega `latest`.

#### Por qué el filtro `paths: prueba-3/**`

El repositorio tiene tres pruebas, y el pipeline solo tiene que correr cuando cambia algo de esta. El filtro incluye toda la carpeta `prueba-3/` y el propio workflow, en lugar de solo el `index.html`, porque un cambio en el `Dockerfile`, en el `docker-compose.yml` o en el workflow también cambia lo que se buildea o cómo se prueba. El costo es que un cambio que no afecta la imagen (por ejemplo, el `.env.example`) también publica una imagen nueva. Para una imagen de este tamaño es preferible eso a que un cambio relevante quede sin buildear.

#### Por qué no hay caché de build ni digest fijo

- **Caché de build:** la imagen tiene dos capas propias, la copia del `index.html` y la generación de `version.txt`, y las dos cambian en cada build. Una caché (por ejemplo `cache-from: type=gha`) no ahorraría tiempo y sumaría configuración. En una imagen con dependencias, como el backend de la Prueba 2, sí convendría.
- **Digest fijo:** la base está fijada como `nginxinc/nginx-unprivileged:1.30-alpine`, que recibe los parches de seguridad de la rama 1.30 sin cambios de versión menor. Fijarla por digest (`@sha256:...`) haría el build totalmente reproducible, pero obliga a actualizar el digest a mano o con Dependabot para recibir esos parches. Para esta prueba se priorizó recibir los parches con un tag de versión menor fijada, el mismo criterio que en la Prueba 2.

---

## Uso de IA

Usé IA para generar e iterar la implementación y como revisor independiente. Las decisiones son mías: probé cada cambio, cuestioné las propuestas y registré qué acepté y qué descarté.

- **Registro de decisiones:** [docs/ai-usage.md](docs/ai-usage.md). Para cada interacción relevante: qué pedí, qué propuso la IA y qué decidí y por qué, incluyendo lo que descarté. Incluye los prompts y los conceptos aplicados.
- **Revisiones del subagente:** [docs/reviews/](docs/reviews/). La devolución completa de cada revisión y qué se hizo con cada hallazgo.

**Herramientas:**

- **Claude** (claude.ai, app de escritorio): análisis de la consigna y de mi solución de una postulación anterior, e implementación iterativa de la Prueba 2 (Dockerfiles, docker-compose, nginx, entrypoint y primera versión de la documentación). Accedía a los archivos del repositorio mediante el conector de la app de escritorio.
- **Claude Code:** aplicar las decisiones tomadas sobre la revisión, validar el stack de punta a punta y documentar.
- **Subagente propio `devops-reviewer`** ([.claude/agents/devops-reviewer.md](.claude/agents/devops-reviewer.md)): revisión independiente contra la consigna; no modifica archivos.
- **Reglas de proyecto** ([CLAUDE.md](CLAUDE.md)): convenciones que la IA tiene que respetar.

**MCPs:** el conector de archivos de la app de escritorio de Claude (para leer y escribir en el repositorio) y búsqueda web (para verificar versiones y ciclos de soporte en las fuentes oficiales).

**Conceptos aplicados:** ver [docs/ai-usage.md](docs/ai-usage.md#conceptos-aplicados).
