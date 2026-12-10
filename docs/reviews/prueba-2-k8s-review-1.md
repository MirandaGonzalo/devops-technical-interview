# Revisión 1 — Desafío adicional de Kubernetes de la Prueba 2

- **Fecha:** 2026-12-09
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Objeto revisado:** `prueba-2/k8s/` (`kind-config.yaml`, `namespace.yaml`, `configmap.yaml`, `postgres.yaml`, `migrate-job.yaml`, `backend.yaml`, `frontend.yaml`, `ingress.yaml`, `up.sh`, `down.sh`) y la sección "Desafío adicional: Kubernetes con kind" de `prueba-2/README.md`, más lo que referencia (`.env.example`, Dockerfiles, `entrypoint.sh`, `nginx.conf`, `core/settings.py`, `docker-compose.yml`). Rama `feat/prueba-2-k8s`.
- **Alcance:** desafío adicional de la Prueba 2 (`prueba-tecnica.pdf`) y reglas de `CLAUDE.md`. Contra el cluster `kind-craftech`, que ya estaba corriendo, solo se hicieron consultas de lectura y un dry-run del lado del servidor.
- **Hallazgos comprobados a mano:** B1 (`git ls-files -s` da `100644` en `up.sh` y `down.sh`, y el README los invoca con `./prueba-2/k8s/up.sh` y `./prueba-2/k8s/down.sh`) e I5 (la línea 49 de `up.sh` es `if kind get clusters | grep -qx "$CLUSTER"; then`). Los dos se confirman.

## Estado del repo y qué se corrió

- Rama `feat/prueba-2-k8s`, árbol limpio antes y después (`git status --short` vacío). Último commit: `e6d6843`.
- `bash -n up.sh` y `bash -n down.sh`: OK.
- `shellcheck -x` (koalaman/shellcheck:stable vía docker): **1 warning**, SC2337 en `up.sh:49` (ver I5). `down.sh` limpio.
- `kubeconform -strict -summary` (ghcr.io/yannh/kubeconform): **11 recursos en 7 archivos, 11 válidos, 0 inválidos**.
- `kubectl --context kind-craftech apply --dry-run=server` sobre los 7 manifests: exit 0. Todo `unchanged`, salvo el Job (`created`, porque ya lo había borrado el TTL) y el StatefulSet (`configured`, algo habitual con `volumeClaimTemplates`; no es un problema).
- Consultas de lectura:
  - Nodo `v1.37.0` Ready, con kind v0.33.0.
  - 5 pods Running con 0 reinicios (2 backend, 2 frontend, db-0).
  - PVC `db-data-db-0` Bound, en la StorageClass `standard`.
  - IngressClass `contour` creada.
  - Envoy publica `hostPort: 80` en el nodo, que es lo que permite que funcione `extraPortMappings` 80→8081.
- `curl http://localhost:8081/` → 200, y `/api/` → 404 (responde Django, así que el proxy de nginx funciona).
- Dry-run de la etiqueta Pod Security `restricted` sobre el namespace (sin aplicarla). Advierte `unrestricted capabilities, seccompProfile` en backend y frontend, y además `runAsNonRoot`/`allowPrivilegeEscalation` en db-0 (ver S2).
- Descubrimiento lateral: `kubectl` de Docker Desktop es **v1.29** y el servidor **v1.37**, y kubectl lo advierte por skew (ver I2).
- Al terminar se borraron las dos imágenes de lint (`koalaman/shellcheck:stable`, `ghcr.io/yannh/kubeconform:latest`).
- **No verificado:** no se corrió `up.sh` ni `down.sh` ni se creó un cluster desde cero, así que el camino en una máquina limpia se razonó, no se probó. Tampoco se probó en Linux ni con cgroup v1.

## 1. Bloqueantes

**B1. `up.sh` y `down.sh` no tienen bit de ejecución en git: en Linux/macOS el comando del README falla**
- `git ls-files -s` muestra `100644` en `prueba-2/k8s/up.sh` y `down.sh`. El repo tiene `core.fileMode=false`, por eso en Windows no se nota.
- El README dice `./prueba-2/k8s/up.sh` (`prueba-2/README.md:210` y `:218`). En un clon limpio en Linux eso da `Permission denied`.
- **Por qué importa:** la consigna pide que el cluster se levante "sin pasos manuales adicionales". Si el evaluador usa Linux o Mac, falla el primer comando.
- **Opciones:**
  - (a) `git update-index --chmod=+x prueba-2/k8s/up.sh prueba-2/k8s/down.sh` y commit. Arregla la causa y el README queda igual.
  - (b) Cambiar el README a `bash prueba-2/k8s/up.sh`. Funciona aunque se pierda el bit, pero es un parche.
  - Recomiendo (a). Se pueden hacer las dos.

## 2. Importantes

**I1. La consigna pide "Deployment, Service e Ingress" por servicio y hay un solo Ingress, hacia el frontend**
- `prueba-2/k8s/ingress.yaml:18-27`: el único backend del Ingress es `frontend:8080`.
- La decisión se puede defender: nginx ya hace de proxy de `/api/`, igual que en Compose, y Postgres no debe tener Ingress nunca. Pero el README solo dice "Única entrada al cluster, hacia el frontend" (`:235`). No explica por qué el backend no tiene regla propia.
- **Por qué importa:** un evaluador que lea la consigna al pie de la letra puede marcarlo como faltante.
- **Opciones:**
  - (a) Dejarlo como está y agregar una línea en "Decisiones": el backend se publica a través del Ingress vía nginx (`/api/` → `backend:8000`), así hay un solo origen y no hace falta CORS; la base no se expone. Es el cambio mínimo.
  - (b) Agregar una regla `path: /api`, `pathType: Prefix` → `backend:8000` en el mismo Ingress. Funciona sin tocar la app, porque nginx ya reenvía el path completo (`proxy_pass http://backend:8000` sin barra final). Así el Ingress cubre los dos servicios HTTP. Es la variante "Alternativa" que ya describís para el ALB en `README:189`. A cambio, nginx deja de recibir `/api/` en k8s y en Compose no: hay dos caminos distintos.
  - Cualquiera de las dos sirve. Lo importante es que la decisión quede escrita.

**I2. El README no alcanza en Linux y el kubectl que recomienda está fuera de la versión soportada**
- `prueba-2/README.md:202` dice "Docker Desktop corriendo (trae `kubectl`)".
- En Linux con Docker Engine no hay kubectl. `up.sh:14-19` lo detecta y manda a leer el README, pero el README no dice cómo instalarlo.
- El kubectl de Docker Desktop es 1.29 contra un servidor 1.37. Kubernetes solo soporta ±1 minor. Hoy funciona, pero no está garantizado (ver la advertencia en la salida de `kubectl version`).
- **Por qué importa:** "una máquina limpia" incluye Linux, y alguien que nunca usó kind no sabe que kubectl es una herramienta aparte.
- **Solución:** en Requisitos, poner kubectl como requisito propio con link a la instalación oficial (en Windows `winget install Kubernetes.kubectl`) y una versión cercana a la del cluster. Agregar también Linux en la línea de Docker. Si se prefiere no tocar el README, al menos aclarar "probado en Windows 10 + Docker Desktop + WSL2".

**I3. No se dice desde qué carpeta correr el comando**
- `README:204` dice `cp .env.example .env`, una ruta relativa a `prueba-2/`, y `README:210` dice `./prueba-2/k8s/up.sh`, relativa a la raíz.
- Quien viene de la sección de Compose ya está en `prueba-2/` (`README:19`), y desde ahí `./prueba-2/k8s/up.sh` no existe.
- **Por qué importa:** es exactamente el tipo de tropiezo que hace fallar "seguir el README tal cual".
- **Solución:** una línea "Desde la raíz del repositorio:" y `cp prueba-2/.env.example prueba-2/.env` (es el mensaje que ya imprime `up.sh:30`).

**I4. La versión de Kubernetes no está fijada: depende del kind que haya instalado**
- `kind-config.yaml` no define `image:` en el nodo, así que la versión la decide kind. Con v0.33.0 es 1.37. Con otro kind puede ser otra, con otros requisitos; el de cgroup v2 que te hizo fallar es justamente uno de esos. El README lo reconoce en Limitaciones (`:260`).
- **Por qué importa:** `CLAUDE.md` pide fijar versiones de imágenes base, y en el resto de la entrega lo cumplís (Postgres, Node, nginx, Contour). Acá es la única pieza sin fijar.
- **Opciones:**
  - (a) `image: kindest/node:v1.37.0@sha256:<digest>` en el nodo. El digest sale de las release notes de kind v0.33.0. Es reproducible, pero cada versión de kind publica qué imágenes soporta, así que también conviene indicar la versión de kind en Requisitos.
  - (b) Dejarlo y escribir en Requisitos "probado con kind v0.33.0 (Kubernetes 1.37)". Es más barato y no rompe si el evaluador tiene otro kind.
  - Para un junior alcanza (b). (a) es lo correcto en un equipo.

**I5. Hay una condición de carrera en `up.sh:49` (shellcheck SC2337)**
- `if kind get clusters | grep -qx "$CLUSTER"; then`: con `set -o pipefail`, `grep -q` puede terminar antes de que `kind` termine de escribir. `kind` recibe entonces SIGPIPE, el pipeline devuelve 141 y el `if` da falso aunque el cluster exista. El script intenta `kind create cluster` y muere con "already exists".
- Con una salida de una línea es muy improbable, pero es la advertencia que va a ver cualquiera que pase shellcheck.
- **Solución:** `if grep -qx "$CLUSTER" <<< "$(kind get clusters)"; then`, o sacar el `-q` y redirigir a `/dev/null`.

**I6. El mensaje de cgroup es engañoso si Docker no está corriendo**
- `up.sh:22`: si el daemon no responde, `docker info` devuelve vacío, `"" != "2"`, y el script dice "Docker está usando cgroup v1" con instrucciones de `.wslconfig`. En Linux esas instrucciones tampoco aplican.
- **Por qué importa:** alguien que nunca usó kind va a editar `.wslconfig` cuando en realidad solo tenía Docker apagado.
- **Solución:** primero `docker info > /dev/null 2>&1 || { echo "Docker no responde"; exit 1; }`, después el chequeo de cgroup. Opcionalmente, aclarar que el arreglo por `.wslconfig` es solo para Docker Desktop/WSL2.

**I7. "Se puede volver a correr: aplica los cambios" no vale para las credenciales**
- `README:213`. `up.sh:68-72` actualiza el Secret, pero Postgres solo lee `POSTGRES_*` al inicializar un volumen vacío.
- Si alguien cambia `POSTGRES_PASSWORD` en el `.env` y vuelve a correr `up.sh`, el Job de migraciones falla por autenticación y la base conserva la contraseña vieja.
- La sección de Compose lo advierte (`README:78`); la de k8s no.
- **Solución:** una nota: "si cambiás las credenciales después del primer arranque, corré `down.sh` (borra el volumen) y de nuevo `up.sh`".

## 3. Sugerencias

**S1. El tag `:local` es mutable, por eso hace falta el `rollout restart` (`up.sh:62-64`, `:89-90`)**
- Es el equivalente local de `latest`. Kubernetes compara el spec del pod: si el tag no cambia, no detecta imagen nueva. Por eso `up.sh` reinicia los Deployments siempre, aunque no haya cambios. Eso además deja dos ReplicaSets en la primera corrida (se ven con `kubectl get rs`).
- Alternativa: taggear con `git rev-parse --short HEAD` y usar `kubectl set image`. Kubernetes hace el rollout solo cuando cambia y `kubectl rollout undo` tiene sentido real.
- Trade-off: con cambios sin commitear el SHA no cambia, así que igual hace falta un fallback.
- Para un cluster local es defendible como está, y es coherente con `craftech-backend:local` de Compose. Suma si te preguntan por versionado; no es necesario aplicarlo.

**S2. Endurecer el `securityContext` de backend, frontend y Job (`backend.yaml:81-82`, `frontend.yaml:56-57`, `migrate-job.yaml`)**
- Agregar `capabilities: { drop: ["ALL"] }` en el contenedor y `seccompProfile: { type: RuntimeDefault }` en el pod. Con eso pasan el perfil `restricted` de Pod Security, que es lo que señaló el dry-run.
- Son 4 líneas por manifest y no rompen nada: gunicorn en 8000 y nginx-unprivileged en 8080 no necesitan capabilities.
- `readOnlyRootFilesystem` sí sería sobreingeniería: nginx necesita escribir en `/tmp` y habría que montar `emptyDir`.
- Postgres corriendo como root al inicio es normal en la imagen oficial: arranca como root, ajusta permisos del volumen y baja a `postgres`. Se puede mencionar como limitación conocida.

**S3. El Secret queda duplicado en la anotación `last-applied-configuration`**
- `up.sh:68-72` usa `create --dry-run | kubectl apply`. `apply` client-side guarda todo el objeto, con los valores en base64, en la anotación `kubectl.kubernetes.io/last-applied-configuration`. Lo comprobé en el cluster.
- En local no importa. En un ambiente real es un buen ejemplo de por qué el Secret no lo crea kubectl desde una laptop sino un operador (External Secrets), que es justo lo que ya proponés en `README:253`.
- Opcional: `kubectl apply --server-side` evita la anotación.
- Detalle menor: `--from-literal` deja los valores visibles en la lista de procesos mientras corre el comando.

**S4. `kubectl wait --for=condition=complete` (`up.sh:81`) espera el timeout completo si el Job falla**
- Si se agota `backoffLimit`, el Job queda `Failed` y el `wait` sigue esperando hasta los 300 s antes de mostrar los logs.
- Con kubectl ≥ 1.31 se puede esperar `complete` o `failed`. Mejora menor; no la aplicaría con el kubectl 1.29 de Docker Desktop.

**S5. `kubectl config use-context` (`up.sh:54`) cambia el contexto global del usuario**
- Es inofensivo, porque `kind create cluster` ya lo hace. Si el evaluador trabaja con otros clusters, igual le queda apuntando a `kind-craftech`.
- Alternativa: pasar `--context "kind-$CLUSTER"` en cada comando. Es más prolijo pero más ruidoso; para esta prueba no hace falta.

**S6. `POSTGRES_DB`, `DEBUG` y `DJANGO_ALLOWED_HOSTS` del `.env` se ignoran en k8s (`configmap.yaml:9-14`)**
- El README lo dice (`:204`, solo usuario, contraseña y `SECRET_KEY` salen del `.env`), así que no es un error. Pero `POSTGRES_DB` queda en dos lugares, el `.env` y el ConfigMap.
- Si te preguntan, la respuesta es que la configuración no sensible es parte de los manifests versionados y cambiaría con un overlay por ambiente.
- Sobreingeniería para resolverlo ahora.

**S7. Bloques `env` duplicados entre `backend.yaml:45-65` y `migrate-job.yaml:27-47`**
- Si se agrega una variable, hay que acordarse de ponerla en los dos.
- Kustomize o Helm lo resolverían, pero la consigna dice explícitamente que no hace falta Helm. Lo dejaría así y lo mencionaría solo si preguntan.

### Lo que está bien

- Estructura de un archivo por componente con su Service al lado, bien explicada en el README.
- Labels y selectors coherentes en los tres Services. `port`/`targetPort`/`containerPort` coinciden (8000, 8080, 5432).
- Los nombres de los Services (`db`, `backend`) son los mismos hosts que en Compose, así que ni `nginx.conf` ni `settings.py` cambian. Bien pensado.
- El Job de migraciones con borrado previo: el `template` de un Job es inmutable, así que `delete` + `apply` es lo correcto. `backoffLimit` y `ttlSecondsAfterFinished` están puestos.
- StatefulSet + Service headless + `volumeClaimTemplates`, con el `mountPath` correcto para Postgres 18.
- Readiness con `pg_isready -h localhost`. Es la misma lección del healthcheck de Compose.
- `runAsNonRoot` + `runAsUser` explícito (ver concepto 10) y `allowPrivilegeEscalation: false`.
- Requests en todos los contenedores, límite de memoria y ningún límite de CPU. Eso último es una práctica recomendada (evita throttling), no un olvido.
- El Secret no está versionado y sale del `.env`, que está en `.gitignore`.
- La sección de "ambiente real" es concreta: Secrets Manager + ESO/CSI, RBAC, cifrado de etcd con KMS, overlays con Kustomize.
- `listenAddress: 127.0.0.1` en kind: el puerto no queda expuesto a la red local.
- Contour con versión fijada y la justificación del retiro de ingress-nginx. El chequeo de cgroup v2 nace de un fallo real y está documentado en `docs/ai-usage.md`.
- `env_value` lee el `.env` sin hacer `source`, quita el `\r` de Windows y falla si falta la variable. Funciona con `set -e` porque una asignación toma el código de salida de la sustitución de comando.
- `.gitattributes` fuerza LF en los `.sh`, así que no hay `bad interpreter` por CRLF.
- Transparencia en el README sobre que la IA lo implementó: cumple la consigna de uso de IA.

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## 5. Conceptos que deberías poder explicar

1. **kind y nodo como contenedor** (`kind-config.yaml`): cada nodo de Kubernetes es un contenedor Docker con kubelet y containerd adentro. Por eso hace falta `extraPortMappings` para llegar desde la máquina y `kind load` para las imágenes.
2. **extraPortMappings** (`kind-config.yaml:8-12`): publica el puerto 80 del contenedor-nodo en el 127.0.0.1:8081 del host. Es el equivalente de `ports:` en Compose, pero a nivel nodo.
3. **cgroup v2** (`up.sh:21-27`): cgroups es el mecanismo del kernel para limitar recursos. Kubernetes reciente (1.35+) ya no soporta cgroup v1, por eso kubelet no arrancaba.
4. **Namespace** (`namespace.yaml`): agrupa recursos y es la unidad de RBAC, quotas y Pod Security. No aísla la red por sí solo; para eso hacen falta NetworkPolicies.
5. **ConfigMap vs Secret** (`configmap.yaml`, `up.sh:68-72`): los dos inyectan variables con `envFrom`, `configMapKeyRef` y `secretKeyRef`. El Secret se separa para poder restringirlo con RBAC y cifrarlo en reposo, no porque base64 proteja algo.
6. **Deployment → ReplicaSet → Pod** (`backend.yaml`, `frontend.yaml`): el Deployment mantiene N réplicas y hace rolling updates creando un ReplicaSet nuevo por cada cambio del template. Eso explica los ReplicaSets en 0 que ves.
7. **Service ClusterIP y DNS interno** (`backend.yaml:1-12`): IP virtual estable con nombre `backend` (`backend.craftech.svc.cluster.local`) que reparte entre los pods cuyo label coincide con `selector`. Como la IP no cambia, nginx puede resolverla una sola vez al arrancar.
8. **Service headless + StatefulSet** (`postgres.yaml`): `clusterIP: None` hace que el DNS devuelva la IP del pod directamente. El StatefulSet da nombre estable (`db-0`) y un PVC propio vía `volumeClaimTemplates` (`db-data-db-0`), que sobrevive al pod.
9. **PVC y StorageClass** (`postgres.yaml:69-76`): el PVC pide 1Gi `ReadWriteOnce`. La StorageClass `standard` de kind (local-path) crea el volumen dentro del contenedor-nodo, por eso `down.sh` lo borra.
10. **securityContext, runAsNonRoot y runAsUser** (`backend.yaml:29-31`): `runAsNonRoot` hace que el kubelet se niegue a arrancar un contenedor que correría como uid 0. El Dockerfile usa `USER app` (un nombre, no un número), y el kubelet no puede verificar un nombre. Por eso hace falta `runAsUser: 1000` explícito.
11. **command/args vs ENTRYPOINT/CMD** (`backend.yaml:37-38`, `migrate-job.yaml:23`): `command` reemplaza el ENTRYPOINT de la imagen y `args` reemplaza el CMD. Así el backend saltea `entrypoint.sh` sin otra imagen.
12. **Job** (`migrate-job.yaml`): corre pods hasta completar con éxito. `restartPolicy: Never` + `backoffLimit: 4` = hasta 4 reintentos con pods nuevos. `ttlSecondsAfterFinished` lo borra solo; por eso ya no aparece en el cluster. El template es inmutable, de ahí el `delete` previo.
13. **Readiness vs liveness** (`backend.yaml:66-74`, `frontend.yaml:39-49`, `postgres.yaml:55-59`): readiness saca o mete el pod de los endpoints del Service; liveness reinicia el contenedor. A Postgres no se le pone liveness agresiva porque reiniciar una base en medio de una recuperación empeora las cosas.
14. **Requests y limits, QoS** (`resources` en cada manifest): requests sirve para que el scheduler ubique el pod; un límite de memoria superado termina en OOMKill. Con requests ≠ limits los pods quedan QoS `Burstable` (lo verifiqué en el cluster).
15. **imagePullPolicy y kind load** (`backend.yaml:35`, `up.sh:64`): `kind load` copia la imagen al containerd del nodo. `IfNotPresent` evita ir a un registry. Con el tag `:latest` el default sería `Always` y fallaría al buscarla en Docker Hub.
16. **Ingress, IngressClass e ingress controller** (`ingress.yaml`): el Ingress es solo una regla declarativa; sin controller no hace nada. Contour vigila los Ingress de clase `contour` y configura Envoy, que es el proxy real. Envoy corre como DaemonSet con `hostPort: 80` (verificado), y por eso el mapping de kind llega a él. Gateway API es el sucesor de Ingress.
17. **rollout status / rollout restart / rollout undo** (`up.sh:58-59`, `:90-92`): `status` bloquea hasta que el rollout termina. `restart` fuerza pods nuevos cambiando una anotación del template. `undo` vuelve al ReplicaSet anterior; solo sirve como rollback real si la imagen anterior tenía otro tag (S1).
18. **kubectl apply declarativo y `--dry-run=client -o yaml | apply`** (`up.sh:68-72`): genera el manifest sin enviarlo y lo aplica. Así el comando es idempotente: crea o actualiza, en lugar de fallar con "already exists" en la segunda corrida.

## Estado de los hallazgos

| Hallazgo | Estado | Detalle |
|---|---|---|
| B1 | Aplicado (opción a) | `git update-index --chmod=+x` sobre `up.sh` y `down.sh` |
| I1 | Documentado (opción a) | El README explica por qué hay un solo Ingress: el backend se publica a través de nginx y la base nunca se expone |
| I2 | Aplicado | kubectl como requisito propio, con cómo instalarlo y la advertencia sobre el de Docker Desktop |
| I3 | Aplicado | "Desde la raíz del repositorio" y la ruta completa del `.env.example` |
| I4 | Aplicado (opción b) | "Probado con kind v0.33.0 (Kubernetes 1.37)" |
| I5 | Aplicado | `grep -qx ... <<< "$(kind get clusters)"` |
| I6 | Aplicado | `up.sh` verifica que Docker responda antes del chequeo de cgroup |
| I7 | Aplicado | Nota en el README: cambiar la contraseña exige `down.sh` y `up.sh` |
| S1 | Documentado | Limitación del tag `:local` en el README |
| S2 | Aplicado | `capabilities.drop: ["ALL"]` y `seccompProfile: RuntimeDefault` |
| S3 | Aplicado | El Secret se aplica con `kubectl apply --server-side`, que no guarda la anotación last-applied |
| S4 | Aplicado | `up.sh` espera a que el Job termine bien o falle, sin esperar el timeout completo |
| S5 | No aplicado | Cambiar el contexto de kubectl al crear el cluster es el comportamiento esperado de kind |
| S6 | Documentado | Limitación en el README |
| S7 | No aplicado | Deduplicar los `env` requiere Kustomize; agrega complejidad sin aportar a la consigna |
