# Prueba 2 — Deployment Django + React.js

Backend Django servido con gunicorn, frontend React compilado y servido por nginx, y Postgres. Todo se levanta con un único [`docker-compose.yml`](docker-compose.yml).

```
navegador ──► frontend (nginx :8080, publicado en :3000)
                 ├── /        → build estático de React
                 └── /api/    → backend (gunicorn :8000) ──► db (Postgres :5432)
```

Solo el frontend publica un puerto en el host. El backend y Postgres quedan accesibles únicamente dentro de la red de Docker.

## Cómo levantarlo en local

Requisitos: Docker con el plugin Compose v2 (`docker compose`) y Git.

```bash
git clone https://github.com/MirandaGonzalo/devops-technical-interview.git
cd devops-technical-interview/prueba-2
cp .env.example .env
docker compose up --build -d
```

El primer build tarda unos minutos porque compila el frontend y las dependencias de Python. Los valores de `.env.example` sirven para probar en local; en cualquier otro ambiente hay que cambiar al menos `POSTGRES_PASSWORD` y `SECRET_KEY`.

### Cómo verificarlo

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

### Cómo bajarlo

```bash
docker compose down      # detiene y borra los contenedores; los datos quedan en el volumen
docker compose down -v   # además borra el volumen de Postgres
```

## Variables de entorno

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

### Por qué un solo `.env` y no se usa `backend/.env.postgres`

El template original traía `backend/.env.postgres` con las credenciales de Postgres. Se reemplazó por un `.env` único en `prueba-2/` por tres motivos:

1. **Una sola fuente de verdad.** Postgres y Django necesitan las mismas credenciales, pero las leen con nombres distintos: la imagen oficial de Postgres usa `POSTGRES_USER`, `POSTGRES_PASSWORD` y `POSTGRES_DB` para crear la base, y Django (`core/settings.py`) usa `SQL_USER`, `SQL_PASSWORD` y `SQL_DATABASE` para conectarse. Cada credencial se define una sola vez, como `POSTGRES_*`, y el `docker-compose.yml` la mapea al nombre que espera Django en el `environment` del backend. Así no hay dos valores que mantener iguales a mano.
2. **Secretos fuera del repositorio.** `.env.postgres` estaba versionado con credenciales (`user`/`password`). Ahora solo se versiona `.env.example`, con valores de ejemplo. En un ambiente real estos valores vendrían de un gestor de secretos (ver [despliegue en AWS](#cómo-desplegarlo-en-aws)) y no de un archivo.
3. **Variables que no correspondían.** `.env.postgres` incluía `DATABASE=postgres`, que la imagen de Postgres ignora: solo la leía el `entrypoint.sh` de Django para esperar a la base con un loop de `nc`. Esa espera se reemplazó por un `healthcheck`, así que la variable dejó de ser necesaria.

`docker compose` lee automáticamente el `.env` ubicado junto al `docker-compose.yml`. El servicio `db` recibe solo las tres variables `POSTGRES_*`, y el backend recibe el archivo completo con `env_file`, más el mapeo a `SQL_*`.

## Versiones

Criterio: la última versión estable con soporte que sea compatible con la aplicación.

| Componente | Versión | Justificación |
|---|---|---|
| Postgres | `postgres:18-alpine` | Última major estable. Desde la imagen 18 el volumen se monta en `/var/lib/postgresql` (antes `/var/lib/postgresql/data`). |
| Node (solo build) | `node:22-alpine` | LTS en mantenimiento, con soporte hasta abril de 2027. Se probó primero `node:24` (Active LTS), pero `npm ci` falla: el npm de Node 24 exige en el lockfile una entrada de `fsevents` que el `package-lock.json` original no tiene. Se eligió Node 22, con el que el lockfile es válido, en lugar de regenerar el lockfile, porque eso cambiaría el árbol de dependencias de la aplicación. |
| nginx | `nginxinc/nginx-unprivileged:1.30-alpine` | Rama stable vigente. Variante sin root. |
| Python | `python:3.10-slim` | Limitada por la aplicación: Django 4.0 soporta hasta Python 3.10, que ya no tiene soporte. Queda como deuda técnica: se recomienda actualizar Django a una versión LTS vigente para poder subir Python. |
| psycopg2 | `2.9.9` (la app traía `2.9.0`) | Actualización de parche dentro de la misma rama 2.9: no cambia la API, solo suma correcciones. Entre ellas, un arreglo de compilación cuando `pg_config` devuelve vacío (2.9.7) y los códigos de error de PostgreSQL 15 (2.9.4). No era obligatoria: se comprobó que 2.9.0 también compila en `python:3.10-slim`. Se subió porque el driver se compila contra un libpq actual y se conecta a Postgres 18, y la 2.9.0 es anterior a esas versiones. |
| gunicorn | `23.0.0` | Agregado: servidor WSGI de producción. La app no traía ninguno. |

## Justificación del deployment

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

## Limitaciones conocidas y deuda técnica

- **`loaddata` corre en cada arranque.** El fixture `initial_data.json` crea el usuario de prueba con `pk=1`, así que cada reinicio del backend vuelve a dejar ese usuario con los valores del fixture (por ejemplo, restaura la contraseña si alguien la cambió). Es aceptable para esta prueba porque garantiza el usuario de demo, pero no para un ambiente real: ahí la carga inicial se haría una sola vez, como tarea aparte.
- **`pytest-django` queda en la imagen de producción.** Es una dependencia de tests que está en `requirements.txt` junto con las de ejecución. Lo correcto sería separarla en un `requirements-dev.txt`; no se cambió para no tocar las dependencias de la aplicación.
- **Dependencias del frontend sin uso.** `package.json` declara paquetes que el código de `src/` no importa:
  - `eslintrc`: tiene un nombre parecido al paquete oficial `@eslint/eslintrc`, pero no es ese, y arrastra ESLint 4 como dependencia;
  - `jquery`;
  - `react-nvd3`;
  - `styled-components`.

  El build multi-stage evita que lleguen a la imagen final, porque solo se copia el resultado de `npm run build`. Igual se recomienda al equipo de desarrollo eliminarlos: suman superficie de ataque y tiempo de instalación en cada build.
- **Python 3.10 sin soporte.** Ver [Versiones](#versiones).

## Desplegado en una EC2 (demo)

La aplicación corre en la misma EC2 de la Prueba 3 (`t3.micro`, `us-east-1`), en http://54.236.97.25:3000. El puerto está restringido a mi IP en el security group: la app usa un usuario de prueba con credenciales públicas (`test@admin.com` / `12345678`), así que abrirlo a todo internet dejaría la app y sus datos a disposición de cualquiera. Si hace falta mostrarla, se habilita la IP de quien la revisa.

**Cómo se desplegó.** El servidor nunca buildea, igual que en la Prueba 3: tiene 1 GiB de RAM y el build de React no entra. Las imágenes se buildean en local y se publican en Docker Hub con el SHA del commit como tag, y la EC2 solo las baja.

1. El compose elige la imagen con una variable que en local cae en el nombre de siempre, así sigue siendo un único `docker-compose.yml`:

   ```yaml
   image: ${BACKEND_IMAGE:-craftech-backend:local}
   ```

2. Build y push desde la raíz de `prueba-2/`:

   ```bash
   docker login -u <usuario>
   TAG=$(git rev-parse HEAD)
   export BACKEND_IMAGE=<usuario>/miranda-craftech-backend:$TAG
   export FRONTEND_IMAGE=<usuario>/miranda-craftech-frontend:$TAG
   docker compose build
   docker compose push backend frontend
   ```

   La instancia es x86_64: si se buildea en una máquina ARM (por ejemplo, una Mac con Apple Silicon), hay que agregar `DOCKER_DEFAULT_PLATFORM=linux/amd64` antes del build.

3. Un `.env` de producción armado fuera del repositorio, con una contraseña y una `SECRET_KEY` generadas en el momento (`openssl rand`), la IP pública en `DJANGO_ALLOWED_HOSTS` y las dos variables de imagen.
4. En el servidor, una carpeta `/opt/prueba2` del usuario `deploy`, con el compose y el `.env` (permisos `600`), copiados por SSH:

   ```bash
   scp docker-compose.yml deploy@<ip>:/opt/prueba2/
   scp <ruta-del-env-de-produccion> deploy@<ip>:/opt/prueba2/.env
   ```

   Y en el servidor:

   ```bash
   docker compose pull
   docker compose up -d --no-build --wait
   ```

**Por qué un registry y no `docker save`.** Se evaluó exportar las imágenes con `docker save`, comprimirlas y copiarlas por SSH. Funciona, pero el registry deja cada versión identificada por su tag, el servidor la baja con un comando y cualquiera puede repetir el proceso sin un archivo que solo existe en mi máquina.

**Por qué no un pipeline como en la Prueba 3.** El objetivo de esta prueba es el deployment dockerizado; el CI/CD se demuestra en la Prueba 3. Un workflow que buildee y publique estas dos imágenes queda como mejora.

**Recursos.** Con la app corriendo, la instancia usa unos 600 MiB de los 909 disponibles, más los dos nginx de la Prueba 3; el swap de 2 GiB queda como margen. En un entorno real la base iría en RDS y cada servicio en ECS, como se describe en la sección siguiente.

## Cómo desplegarlo en AWS

Propuesta con servicios administrados, para no operar servidores ni la base de datos:

1. **Imágenes en Amazon ECR.** Se crea un repositorio por imagen (backend y frontend) y se suben taggeadas con el SHA del commit (nunca solo `latest`), para saber exactamente qué versión corre y poder volver atrás.
2. **Contenedores en Amazon ECS con Fargate.** Un servicio ECS por componente, con su task definition, corriendo en subnets privadas de al menos dos zonas de disponibilidad. Fargate elimina la gestión de instancias EC2. El backend se escala por separado del frontend.
3. **Base de datos en Amazon RDS for PostgreSQL** (Multi-AZ) en lugar del contenedor de Postgres. RDS resuelve backups automáticos, parches y failover. El security group de RDS solo acepta conexiones desde el security group del backend.
4. **Secretos en AWS Secrets Manager.** `POSTGRES_PASSWORD` y `SECRET_KEY` se guardan como secretos y la task definition los inyecta como variables de entorno al arrancar el contenedor. El rol de ejecución de la tarea tiene permiso para leer solo esos secretos. El resto de la configuración (`SQL_HOST` con el endpoint de RDS, `DJANGO_ALLOWED_HOSTS` con el dominio) va como variables de entorno normales.
5. **Application Load Balancer** en subnets públicas, como único punto de entrada, con HTTPS mediante un certificado de AWS Certificate Manager. Hay dos formas de rutear:
   - **Simple:** el ALB envía todo al servicio del frontend y nginx sigue haciendo de proxy de `/api/` hacia el backend (con Service Connect o Cloud Map, para que el nombre `backend` se resuelva igual que en Compose).
   - **Alternativa:** una regla del ALB envía `/api/*` directo al servicio del backend y el resto al frontend. Así nginx deja de hacer de proxy.

**Migraciones en un deploy real.** Hoy el entrypoint corre `migrate` antes de levantar gunicorn. Con una sola réplica, como en este compose, es seguro. En ECS, con dos o más tareas que arrancan a la vez, cada una correría `migrate` en paralelo: Django no toma un lock global, así que dos tareas pueden intentar aplicar la misma migración y una falla (por ejemplo, con *relation already exists*) y queda reiniciándose. Por eso en ECS se saca `migrate` del entrypoint y se corre una sola vez como tarea previa (`aws ecs run-task` con la misma task definition y el comando `migrate`); recién si termina bien se actualiza el servicio.

## Desafío adicional: Kubernetes con kind

La misma aplicación corre en un cluster de Kubernetes local con **kind** (*Kubernetes in Docker*), y se levanta con un solo comando. Los manifests están en [`k8s/`](k8s/).

> Esta parte la implementó la IA de punta a punta. Mi trabajo fue entender la estructura, ejecutarla, validar que funcione y poder justificar cada decisión (ver [`docs/ai-usage.md`](../docs/ai-usage.md)).

### Requisitos

- Docker corriendo, con **cgroup v2**: las versiones recientes de Kubernetes no arrancan sobre cgroup v1. Se verifica con `docker info --format '{{.CgroupVersion}}'`, que tiene que devolver `2`. En Docker Desktop con WSL2, si devuelve `1`: agregar `kernelCommandLine = cgroup_no_v1=all` en la sección `[wsl2]` de `%UserProfile%\.wslconfig`, correr `wsl --shutdown` y volver a abrir Docker. `up.sh` lo verifica antes de crear el cluster.
- [kind](https://kind.sigs.k8s.io/docs/user/quick-start/#installation). En Windows: `winget install Kubernetes.kind`.
- [kubectl](https://kubernetes.io/docs/tasks/tools/), en una versión cercana a la del cluster (como máximo una versión menor de diferencia). En Windows: `winget install Kubernetes.kubectl`. El que trae Docker Desktop puede estar desactualizado: `kubectl version --client` muestra cuál se está usando.
- El `.env` de la Prueba 2 (`cp prueba-2/.env.example prueba-2/.env` desde la raíz): de ahí se toman el usuario y la contraseña de la base y la `SECRET_KEY`.
- Probado con kind v0.33.0, que crea un cluster de Kubernetes 1.37. Con otra versión de kind cambia la versión de Kubernetes del nodo.
- El puerto 8081 libre.

### Cómo levantarlo

Desde la raíz del repositorio (en Windows, con Git Bash):

```bash
./prueba-2/k8s/up.sh
```

El script crea el cluster, instala el ingress controller, buildea las dos imágenes y las carga en el cluster, crea el Secret a partir del `.env`, levanta Postgres, corre las migraciones, levanta el backend y el frontend y espera a que todo esté listo. Al final queda en **http://localhost:8081** (usuario `test@admin.com` / `12345678`). Se puede volver a correr: reutiliza el cluster y aplica los cambios. La excepción son las credenciales de la base: Postgres solo las lee al crear el volumen, así que si cambiás la contraseña en el `.env` hay que correr `down.sh` y después `up.sh`.

Para borrar todo, incluido el volumen de la base:

```bash
./prueba-2/k8s/down.sh
```

Para revisar el estado: `kubectl -n craftech get pods,svc,ingress` y `kubectl -n craftech logs deployment/backend`.

### Estructura de los manifests

| Archivo | Recursos | Por qué |
|---|---|---|
| `kind-config.yaml` | Cluster de un nodo | Publica el puerto 80 del nodo en el 8081 de la máquina, donde escucha el ingress controller |
| `namespace.yaml` | Namespace `craftech` | Aísla los recursos de la aplicación del resto del cluster |
| `configmap.yaml` | ConfigMap `app-config` | La configuración no sensible (`DEBUG`, `SQL_HOST`, `DJANGO_ALLOWED_HOSTS`) |
| *(creado por `up.sh`)* | Secret `app-secrets` | Usuario y contraseña de la base y `SECRET_KEY`, tomados del `.env`: los secretos no se versionan |
| `postgres.yaml` | StatefulSet `db` + Service headless + volumen | Una base necesita un disco propio que sobreviva al pod; el StatefulSet le da identidad y volumen estables (`db-data-db-0`) |
| `migrate-job.yaml` | Job `migrate` | Corre `migrate` y `loaddata` una sola vez, antes del backend |
| `backend.yaml` | Deployment (2 réplicas) + Service | gunicorn, sin pasar por `entrypoint.sh` |
| `frontend.yaml` | Deployment (2 réplicas) + Service | nginx con el build de React y el proxy de `/api/` |
| `ingress.yaml` | IngressClass + Ingress | Única entrada al cluster, hacia el frontend (ver *Un solo Ingress*) |

Un archivo por componente, con su Service al lado, para que cada pieza se lea y se cambie por separado. Los nombres de los Services (`db`, `backend`) son los mismos hosts que en Compose, así que ni la app ni el `nginx.conf` cambian.

### Decisiones

- **Migraciones en un Job y no en el entrypoint.** Con dos réplicas del backend, el `entrypoint.sh` correría `migrate` dos veces en paralelo (ver *Migraciones en un deploy real*). El Job corre una sola vez; recién cuando termina bien se levanta el backend, que reemplaza el `ENTRYPOINT` de la imagen con `command: ["gunicorn"]`. La imagen es la misma que en Compose.
- **Un solo Ingress, hacia el frontend.** La consigna habla de un Ingress por servicio, pero acá no todos los servicios tienen que ser accesibles desde afuera. El backend se publica a través de nginx, que reenvía `/api/` al Service `backend`, igual que en Compose y que en la arquitectura de AWS de la Prueba 1; y la base nunca se expone. Una regla `/api` en el Ingress duplicaría ese ruteo en dos lugares.
- **Dos réplicas del backend y del frontend.** Muestran que el diseño funciona con más de una copia: el Service reparte entre ellas y, si una se cae, la otra sigue atendiendo. Postgres queda en una sola réplica, porque replicar una base no es cuestión de subir el número.
- **Probes en lugar de healthchecks.** La *readiness* decide si un pod recibe tráfico (el Service no le manda pedidos hasta que pasa); la *liveness* reinicia el contenedor si deja de responder. Son el equivalente de `healthcheck` + `depends_on` de Compose, separados en dos preguntas.
- **Usuario no root forzado por el cluster.** `runAsNonRoot` con el uid de cada imagen (1000 el backend, 101 nginx): si alguien cambiara la imagen para correr como root, Kubernetes no la levanta. Además, los contenedores pierden todas las capabilities de Linux (`drop: ALL`) y usan el perfil seccomp por defecto del runtime, que bloquea llamadas al sistema que la app no necesita.
- **Requests y limits.** Cada contenedor declara lo que necesita (para que el scheduler sepa dónde ubicarlo) y un techo de memoria (para que un pod no se coma el nodo).
- **Imágenes cargadas con `kind load` y no desde un registry.** El cluster es local: `up.sh` buildea y carga las imágenes en el nodo, sin publicarlas. En un cluster real se bajarían de ECR o Docker Hub por SHA, como en la Prueba 3.
- **Contour como ingress controller, no ingress-nginx.** ingress-nginx, el controller más usado en tutoriales, fue retirado por el proyecto Kubernetes en marzo de 2026 y ya no recibe parches de seguridad. Contour es un proyecto de la CNCF mantenido, funciona con el recurso `Ingress` estándar y se instala con un manifest de versión fijada. El paso siguiente sería migrar a Gateway API, el reemplazo moderno de `Ingress`, que Contour también soporta.

### Variables de entorno y secretos en un ambiente real

Acá el Secret se crea desde el `.env` local para que el cluster se levante sin pasos manuales. Un Secret de Kubernetes solo está codificado en base64, no cifrado: cualquiera con permiso de lectura en el namespace lo ve. En un ambiente real:

- Los secretos vivirían en **AWS Secrets Manager** y llegarían al cluster con **External Secrets Operator** (que los sincroniza como Secrets) o con el **Secrets Store CSI Driver** (que los monta como archivos), sin pasar nunca por el repositorio.
- El acceso a los Secrets se limitaría con **RBAC** y se activaría el **cifrado en reposo** de etcd (en EKS, con una clave de KMS).
- La configuración no sensible seguiría en ConfigMaps, con un overlay por ambiente (por ejemplo con Kustomize) para cambiar valores como `DJANGO_ALLOWED_HOSTS` sin duplicar los manifests.

### Limitaciones

- Postgres corre dentro del cluster con un volumen local: sirve para desarrollo. En producción la base iría en RDS y el cluster solo tendría la aplicación.
- La imagen del nodo de kind la fija la versión de kind instalada.
- Las imágenes usan el tag fijo `:local`, así que Kubernetes no detecta que cambiaron: por eso `up.sh` reinicia los Deployments en cada corrida. En un cluster real cada build tendría su propio tag (el SHA) y el cambio de tag dispararía el rolling update.
- `POSTGRES_DB` está definido en el ConfigMap y también en el `.env` que usa Compose; si se cambia, hay que cambiarlo en los dos.
- El cluster ocupa unos 2 GB de disco (la imagen del nodo, Contour y las imágenes de la app). `down.sh` borra el cluster; la imagen del nodo queda en Docker hasta borrarla con `docker image rm`.

---

[← Volver al README principal](../README.md)
