# Revisión 1 — Plan de la Prueba 3 (CI/CD con nginx)

- **Fecha:** 2026-12-05
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Objeto revisado:** el plan de la Prueba 3, antes de implementarlo (rama `develop`, sin código de la prueba todavía).
- **Alcance:** consigna base y desafío adicional (`prueba-tecnica.pdf`, página 4).

## Plan revisado

- Herramienta: GitHub Actions. Registry: Docker Hub, autenticado con un access token guardado como secreto (`DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`).
- `prueba-3/Dockerfile`: nginx con versión fijada (`nginx:1.30-alpine`) que copia el `index.html`.
- Fase 1 (CI): workflow que se dispara con push a `main` y filtro paths `prueba-3/**`. Buildea la imagen, la taggea con el SHA del commit y la pushea a Docker Hub.
- Fase 2 (CD): job de deploy que entra por SSH a una EC2 (`appleboy/ssh-action` en su última versión, credenciales en secretos) y ejecuta `docker compose pull` + `up -d` con el tag nuevo. La imagen se buildea una sola vez en el CI (build once, deploy many) y el script de deploy está versionado en el repo, con `set -e`.
- Fase 3 (desafío): staging con push a `main` y producción con tags `v*`, en contenedores independientes en distintos puertos de la misma EC2. Rollback volviendo a desplegar un tag anterior con `workflow_dispatch`.
- Flujo de trabajo: pruebas del pipeline en la rama `feat/prueba-3`, squash merge a `main` para no dejar commits de prueba en el historial.

## Qué se revisó

- La consigna, extraída del PDF con `pdftotext` (página 4: base y desafío), el `CLAUDE.md` y el estado actual del repo.
- `prueba-3/` solo tiene `.gitkeep`: no hay ningún `index.html` provisto y tampoco existe todavía `.github/`.
- El tag `nginx:1.30-alpine` existe; se confirmó con `docker manifest inspect`.

**Veredicto corto:** la estructura del plan cubre la consigna. GitHub Actions + Docker Hub + EC2 con compose, tag por SHA, build una sola vez, staging/production y rollback por `workflow_dispatch` es una elección correcta y defendible para un junior. Pero hay huecos concretos que harían fallar el pipeline la primera vez que se use, sobre todo en producción y en el rollback. Faltan además dos entregables de la consigna.

## 1. Bloqueantes

**B1. No hay `index.html` y la consigna dice "el index.html por defecto".**

- Hay que generarlo. Lo natural es extraer el de la propia imagen: `docker run --rm nginx:1.30-alpine cat /usr/share/nginx/html/index.html > prueba-3/index.html`. Así se versiona y el Dockerfile lo copia.
- Por qué importa: todo el disparador depende de que ese archivo esté en el repo. Además, el evaluador va a querer editarlo y ver el cambio desplegado.
- Para la demo conviene que la página muestre el SHA o la versión. Opciones:
  - Editarla a mano.
  - Inyectar el SHA con un `ARG` en el build.

  Es opcional, pero ayuda mucho a verificar los deploys (ver I5).

**B2. Producción con tag `v*` puede quedarse sin imagen.**

Con `paths: prueba-3/**`, un push a `main` que no toca `prueba-3/` no buildea nada. Por ejemplo, un commit de la prueba 1 o 2: en este repo van a ser la mayoría. Si después se crea `v1.0.0` sobre ese commit, `github.sha` apunta a un SHA que no tiene imagen en Docker Hub, y el deploy a producción falla.

Hay que definir explícitamente cómo se resuelve "tag v* → imagen". Opciones:

- **a) Retag del SHA del commit taggeado:** `docker buildx imagetools create -t repo:v1.0.0 repo:<sha>`, que no reconstruye nada. Es la más pura de "build once", pero exige taggear siempre un commit que haya buildeado. Hay que documentarlo y hacer que el job falle con un mensaje claro si la imagen no existe.
- **b) Resolver el último SHA que tocó `prueba-3/`** con `git log -1 --format=%H -- prueba-3/` (requiere `fetch-depth: 0`) y retaggear ese. Es más robusto y algo más complejo.
- **c) Si la imagen no existe, buildear en el job del tag.** Es simple, pero rompe el "build once, deploy many" que se va a defender.

Se recomienda a) o b), y la decisión es del autor. También hay que decidir el nombre del tag:

- Un `v*` es global a todo el repo, que tiene tres pruebas.
- Un prefijo tipo `prueba3-v*` evita que un tag pensado para otra cosa despliegue nginx a producción.
- Trade-off: el prefijo es menos estándar, pero es más honesto en un monorepo.

**B3. Disparadores: tags y `paths` en el mismo `on.push`.**

- Si se define `on.push.branches: [main]` y no se define `tags`, un push de tag no dispara el workflow. Hay que declarar `tags: ['v*']` explícitamente.
- Los filtros `paths` no se evalúan en pushes de tags. Juega a favor: el tag siempre dispara. Pero hay que saberlo para explicarlo, y por eso mismo existe B2.
- Otra opción: dos workflows separados, `ci-staging.yml` (branches + paths) y `release.yml` (tags). Son más fáciles de leer y de explicar, a cambio de algo de duplicación. Se puede evitar con un workflow reutilizable (`workflow_call`), aunque para un junior la duplicación chica es aceptable.

**B4. El plan no define cómo llegan `docker-compose.yml` y `deploy.sh` a la EC2.**

Que estén versionados en el repo no los pone en la EC2. Opciones:

- **a) Copiarlos en cada deploy** con `appleboy/scp-action` y después `ssh-action` ejecuta el script. Lo que corre es exactamente lo versionado en ese commit, y es lo más fácil de defender.
- **b) `git clone`/`git pull` en la EC2.** Requiere una deploy key en el servidor, el host queda con estado propio (drift) y, si el repo es privado, suma otra credencial.
- **c) Script inline en el `script:` de `ssh-action`.** Es simple, pero deja de estar "versionado como script". Contradice el propio plan.

Se recomienda a), y la decisión es del autor.

**B5. Dos ambientes en la misma EC2: aislamiento de compose.**

Si staging y producción usan el mismo directorio o el mismo nombre de proyecto de compose, `docker compose up -d` de uno recrea o pisa el contenedor del otro. La consigna pide explícitamente "cada ambiente corre su propio contenedor de forma independiente". Para eso:

- Un nombre de proyecto por ambiente (`docker compose -p nginx-staging` / `-p nginx-production`) o un directorio por ambiente (`/opt/nginx/staging`, `/opt/nginx/production`).
- Un `.env` por ambiente con `IMAGE_TAG` y `HOST_PORT`. El compose usa `image: usuario/nginx:${IMAGE_TAG}` y `ports: "${HOST_PORT}:80"`.
- Ese `.env` además deja registrada la versión desplegada en cada ambiente, lo que sirve para el rollback.

**B6. Faltan entregables en el plan.**

- **Sección en el README:**
  - explicación del pipeline;
  - **instrucciones para replicar el entorno**: crear la EC2, el security group, instalar Docker y el plugin de compose, el usuario de deploy, el token de Docker Hub y los secretos de GitHub;
  - justificación de las herramientas.
- **Registro de uso de IA:** la consigna lo exige en el README.

Por qué importa: "replicar el entorno" es un entregable explícito, y `CLAUDE.md` exige que sea ejecutable en una máquina limpia. Hoy el aprovisionamiento de la EC2 es un paso manual oculto. Basta con documentarlo como pasos numerados o con un script `user-data` versionado; ver Sugerencias sobre por qué no hace falta Terraform.

## 2. Importantes

**I1. Probar el pipeline desde `feat/prueba-3` cuando el disparador es push a `main`.**

En la rama no va a correr nada. Opciones:

- **a) Un trigger `pull_request` hacia `main` (con paths) que solo buildee, sin push ni deploy.** Prueba el Dockerfile y el workflow antes del merge y es buena práctica: CI en el PR, CD en main. El deploy real se prueba después del merge, en staging, que justamente para eso existe.
- **b) Agregar temporalmente `feat/**` a `branches`.** Funciona, pero hay que acordarse de sacarlo y mientras tanto despliega desde una rama no revisada.
- **c) Probar localmente con `act`.** Sirve para la sintaxis, pero no reproduce bien los secretos, el SSH ni Docker Hub.

Se recomienda a).

Ojo: un workflow con `workflow_dispatch` (el del rollback) solo aparece en la UI y en `gh workflow run` cuando el archivo ya existe en la rama por defecto. Hasta el primer merge no se va a poder disparar.

Hay además una inconsistencia de flujo: hoy se trabaja en `develop`, pero `CLAUDE.md` y el plan hablan de `feat/*` → `main`. Hay que definir cuál es el flujo real y documentarlo. Si existe `develop`, el evaluador va a preguntar por qué staging no sale de ahí.

**I2. Rollback con un tag inexistente o erróneo.**

- **Orden del script:** primero `docker compose pull` y después `up -d`, con `set -e` (o `set -euo pipefail`). Si el tag no existe, el pull falla, el script corta y el contenedor viejo sigue sirviendo. Ese orden es la garantía; hay que explicitarlo.
- **Validar el input del `workflow_dispatch`:**
  - `environment` como `type: choice` (staging/production);
  - `version` validada con una regex antes de usarla.

  El input termina dentro de un comando remoto por SSH: sin validar, es una inyección de comandos.
- **Verificar en el runner** con `docker manifest inspect` (o `imagetools inspect`) que el tag exista, antes de entrar por SSH. Es opcional, pero da un error claro y temprano.
- **"Volver a la versión anterior"** requiere saber cuál era. Fuentes posibles:
  - el `.env` del ambiente en la EC2 antes de pisarlo (se puede guardar como `.env.previous`);
  - el historial de Deployments de GitHub si se usan Environments;
  - la lista de tags de Docker Hub.

  Hay que elegir una y documentarla. El desafío evalúa el criterio, no la automatización.

**I3. Seguridad del acceso SSH.**

El security group con el puerto 22 abierto a `0.0.0.0/0` (los runners hosteados cambian de IP) es el punto más débil del diseño. Opciones:

- **a) Aceptarlo y mitigar:**
  - solo clave (sin password);
  - sin login de root;
  - usuario `deploy` dedicado;
  - clave ed25519 exclusiva para CI.

  Es simple, pero hay que dejarlo escrito como trade-off consciente.
- **b) Abrir el 22 solo a la IP del runner durante el job** (con `aws ec2 authorize-security-group-ingress` / `revoke`). Requiere credenciales de AWS en el CI (idealmente OIDC) y limpiar con `if: always()`.
- **c) AWS SSM Run Command con OIDC:** sin puerto 22 abierto ni claves SSH. Es lo más correcto en AWS, pero bastante más setup (rol IAM, agente SSM, trust policy de OIDC).
- **d) Runner self-hosted en la EC2:** sin inbound, pero un runner en el host de producción con un repo público es un riesgo propio.

Para un junior: a), bien documentada, o c) si se puede defender de punta a punta.

Dos detalles más:

- **Fingerprint del host:** `appleboy/ssh-action` acepta el input `fingerprint`. Sin eso no se verifica la identidad del host y un MITM es posible. Guardarlo como secreto o variable.
- **Grupo `docker`:** si el usuario `deploy` está en ese grupo, en la práctica tiene acceso equivalente a root. Mencionarlo si preguntan por mínimo privilegio.

**I4. "Última versión" de las actions no es una versión fijada.**

Es la misma regla que se aplica con `nginx:1.30-alpine`: reproducibilidad y cadena de suministro. Opciones:

- **Tag mayor** (`@v4`): cómodo, pero un tag es mutable.
- **SHA completo con comentario de versión** (`appleboy/ssh-action@<sha> # v1.x.y`): inmutable, es la recomendación de GitHub para actions de terceros.

Un criterio razonable:

- SHA para terceros (appleboy);
- tag mayor para las oficiales (`actions/*`, `docker/*`).

Ejemplo concreto para defenderlo: el compromiso de `tj-actions/changed-files` en 2025 movió tags existentes a código malicioso.

**I5. Verificar que el deploy funcionó.**

`up -d` termina bien aunque nginx no levante o sirva otra cosa, y el pipeline queda en verde con el servicio roto. Mínimo:

- `HEALTHCHECK` (o `healthcheck` en compose) con `wget`, que está en alpine;
- smoke test al final del job: `curl -fsS --retry 5 http://HOST:PUERTO/`, idealmente comprobando que la respuesta contiene el SHA o la versión (ver B1).

Esto convierte "deploy ejecutado" en "deploy verificado", y es el disparador natural de un rollback.

**I6. Concurrencia.**

Dos pushes seguidos a `main`, o un rollback mientras corre un deploy, pueden terminar fuera de orden y dejar desplegada la versión vieja. Se resuelve con `concurrency: { group: deploy-<ambiente>, cancel-in-progress: false }` por ambiente. Es una línea y un evaluador la va a buscar.

**I7. GitHub Environments.**

Conviene usarlos para:

- tener `staging` y `production` visibles en la UI con historial de deployments (útil para el rollback);
- poner **required reviewers en production**, que es una aprobación manual simple y defendible.

En repos privados del plan gratuito los required reviewers no están disponibles; en repos públicos sí. Hay que verificar la visibilidad del repo: el revisor lo dio por público, pero no se pudo confirmar.

Separar secretos por environment tiene poco sentido acá: es la misma EC2 y la misma clave, así que duplicarlos no aporta seguridad. Mencionarlo como "en un caso real con hosts separados, cada environment tendría sus credenciales".

**I8. Docker Hub.**

- **Token:** con scope mínimo (Read & Write), nunca la contraseña de la cuenta.
- **Repo público o privado:**
  - si es público, la EC2 hace pull sin credenciales;
  - si es privado, la EC2 necesita `docker login`, y eso deja una credencial guardada en el host.

  Es una decisión del autor que conviene documentar.
- **Límites de pull anónimo:** hacer `docker/login-action` antes del build para que el pull de la imagen base no use los límites anónimos.
- **Tag:** usar el SHA completo (`github.sha`). El corto es más legible, pero puede colisionar. Opcionalmente, agregar un tag móvil `staging`/`production` como complemento, nunca como único.

**I9. Usuario no root (regla de `CLAUDE.md`).**

En `nginx:alpine` el proceso master corre como root. Opciones:

- **a) `nginxinc/nginx-unprivileged:1.30-alpine`:** escucha en el 8080, así que el mapeo del compose cambia.
- **b) Imagen oficial y justificar:** los workers ya corren como `nginx` y el master necesita root para el puerto 80.

Las dos son defendibles, pero `CLAUDE.md` dice "no root cuando sea posible": hay que elegir y justificar. Si se usa a), verificar que el tag 1.30 exista en esa imagen.

**I10. Costo y free tier de la EC2.**

- **Free tier:** desde julio de 2025 las cuentas nuevas reciben créditos por un tiempo limitado en lugar de 750 h/mes durante 12 meses. Las cuentas anteriores siguen con el esquema viejo. Verificar cuál aplica.
- **IPv4 pública:** se cobra por hora desde 2024.
- **Elastic IP:** sin ella, la IP cambia al parar y arrancar la instancia y el secreto `EC2_HOST` queda inválido.
- **Alarma de presupuesto** (AWS Budgets): ponerla.
- **Después de la evaluación:** decidir si la instancia queda viva para que el evaluador la vea y cuándo se termina.

**I11. Ubicación del workflow y alcance de `paths`.**

- El workflow va en `.github/workflows/` en la **raíz** del repo, no dentro de `prueba-3/`. El build context es `./prueba-3`.
- La consigna dice "ante cambios en el index.html". `prueba-3/**` también despliega cuando cambia el README. Opciones:
  - `paths: [prueba-3/index.html, prueba-3/Dockerfile, prueba-3/nginx.conf, .github/workflows/<este>.yml]`: más preciso;
  - `prueba-3/**`: más simple, pero con deploys de ruido.

  Cualquiera es defendible si se justifica.

### Lo que está bien

GitHub Actions + Docker Hub + compose en EC2 es un stack simple y adecuado. Tag por SHA, build una sola vez, script versionado con `set -e`, secretos en el gestor del CI y squash merge son decisiones correctas.

## 3. Sugerencias

**Suman (bajo costo):**

- `hadolint` sobre el Dockerfile y `actionlint` en el job de PR.
- `restart: unless-stopped` en el compose, para que los contenedores vuelvan solos después de un reinicio de la EC2.
- Dependabot para `github-actions`: mantiene actualizadas las actions fijadas por SHA, así que complementa I4.
- Guardar `.env.previous` en cada deploy, lo que da un rollback de un solo paso.
- Un diagrama chico del flujo (PR → main/staging → tag/production → rollback) en el README. La consigna acepta diagramas para el desafío.

**Sobreingeniería para un junior (mencionarlo como "en un caso real haría X" alcanza):**

- Terraform para la EC2; un `user-data` o pasos documentados alcanzan.
- Rollback automático ante un healthcheck fallido, blue/green o canary. Con un rollback manual por `workflow_dispatch` y verificación (I5) sobra.
- Una EC2 por ambiente, Swarm o Kubernetes para esta prueba.
- Escaneo con Trivy, firma con cosign, SBOM, builds multi-arch.
- semantic-release o changelogs automáticos.
- Secretos duplicados por environment con el mismo host.
- SSM + OIDC (I3 c): es lo correcto en AWS, pero si no se puede explicar de punta a punta, es mejor a) bien documentada.

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## Estado de los hallazgos

Decisiones del autor registradas en [docs/ai-usage.md](../ai-usage.md), entrada 11. La Fase 1 (CI) está implementada; el CD (staging, release y rollback) queda para el final.
