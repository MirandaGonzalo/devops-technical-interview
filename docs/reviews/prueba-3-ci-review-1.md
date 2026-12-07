# Revisión 1 — Fase 1 (CI) de la Prueba 3

- **Fecha:** 2026-12-07
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Objeto revisado:** `prueba-3/Dockerfile`, `prueba-3/docker-compose.yml`, `prueba-3/.env.example`, `prueba-3/index.html` y `.github/workflows/prueba-3-ci.yml` (rama `develop`).
- **Alcance:** consigna base y desafío de la Prueba 3 (`prueba-tecnica.pdf`, página 4), contra el plan aprobado ([prueba-3-plan-review-1.md](prueba-3-plan-review-1.md) y entradas 11 a 14 de [docs/ai-usage.md](../ai-usage.md)). El CD (staging, release, rollback y la EC2) todavía no está implementado y no se marca como faltante; sí se señala lo que del CI lo complica.
- **Hallazgos comprobados a mano:** B-CD1 (frase de `CLAUDE.md`), I1 (`build:` e `image:` en el compose) e I3 (`cancel-in-progress: true`). Los tres se confirman.

## Qué se corrió

No se modificó ningún archivo del repo.

- **`docker compose --env-file .env.example config`** desde `prueba-3/`: el compose es válido (exit 0). Se usó `--env-file .env.example` a propósito para no depender del `.env` local, que existe en `prueba-3/` y está ignorado por `.gitignore:1`.
- **hadolint y actionlint:** ninguno está instalado en el sistema. Se corrieron como contenedores:
  - `hadolint/hadolint:v2.14.0`, la misma versión que usa el CI: sin hallazgos.
  - `rhysd/actionlint`: un solo warning (SC2034, ver S4). Después se borró esa imagen.
- **Build y run local con compose:** proyecto temporal `prueba3-reviewtest`, puerto 18089 y una imagen inexistente a propósito.
  - Llegó a `healthy`.
  - `id` da `uid=101(nginx)` y el proceso master también corre como `nginx`.
  - `/` responde 200.
  - Intentar escribir en `index.html` da `Permission denied`: el proceso no puede reescribir su contenido.
  - Se limpió todo con `down --rmi local -v`; no quedan contenedores ni imágenes.
- Las líneas se citan con la numeración real de cada archivo.

## 1. Bloqueantes

No hay bloqueantes para la Fase 1. La consigna base del CI está cubierta: Dockerfile, disparo por cambios en `prueba-3/`, build y publicación. El desafío 2 (tag único por build y `latest` nunca como único tag) también se cumple.

Igual hay **un problema de diseño que va a romper el CD si no se resuelve antes**. Va primero porque contradice una frase de `CLAUDE.md`.

**B-CD1. El merge commit en `main` NO tiene el mismo SHA que `develop`, y no existe una imagen con ese SHA.**

- `CLAUDE.md` dice que el merge commit "conserva los SHA, así staging despliega la misma imagen ya buildeada". Es verdad solo a medias:
  - Los commits de `develop` quedan en el historial de `main` con su SHA original.
  - Pero "Create a merge commit" de GitHub siempre crea un commit nuevo M (es un `--no-ff`).
  - El push a `main` dispara con `github.sha = M`.
  - El CI publica imágenes solo en push a `develop` (`.github/workflows/prueba-3-ci.yml:9-10`), así que `usuario/miranda-craftech-nginx:M` no existe.
- Si el workflow de staging usa `${{ github.sha }}`, el pull va a fallar en el primer deploy.
- Opciones:
  - **a) Resolver la imagen con `git log -1 --format=%H -- prueba-3/`** (requiere `fetch-depth: 0`). Es la misma regla que ya se decidió para producción (entrada 11), así que staging y release comparten la lógica.
    - Con la simplificación de historial por defecto, el merge M es "TREESAME" a su padre de `develop`, así que git lo saltea y devuelve el commit squash de `develop`, que sí tiene imagen.
    - Excepción: si alguien commitea en `prueba-3/` directo en `main` (un hotfix), el merge deja de ser TREESAME y devuelve M, que no tiene imagen. El job tiene que fallar con un mensaje claro (`docker buildx imagetools inspect` antes de desplegar).
  - **b) `git rev-parse HEAD^2`:** el segundo padre del merge es la punta de `develop`.
    - Es simple, pero falla si la punta de `develop` no tocó `prueba-3/` (por ejemplo, un commit de la prueba 1 o 2): ese SHA nunca se buildeó.
    - En este monorepo eso va a pasar seguido. Por eso a) es mejor.
  - **c) Fast-forward de `main` a `develop`** (`git merge --ff-only` y push, sin el botón de PR). Así `main` apunta exactamente al mismo SHA.
    - Pierde el PR como registro de la promoción y sigue teniendo el mismo problema que b) si la punta no tocó `prueba-3/`.
- Se recomienda a), por coherencia con la decisión de release; la decisión es del autor. **En cualquier caso hay que corregir la frase de `CLAUDE.md`**, porque un evaluador que sepa git la va a cuestionar.

## 2. Importantes

**I1. El compose tiene `build:` e `image:` juntos: en la EC2, `up -d` construye en silencio si la imagen no existe** (`prueba-3/docker-compose.yml:5-10`).

- **Verificado** con Compose v2.27 y un tag inexistente:
  - `docker compose pull` falla con exit 18. Bien: con `set -e`, el script corta.
  - Pero `docker compose up -d` (con `pull_policy` por defecto) **buildeó la imagen localmente, la taggeó con el tag pedido y la levantó con exit 0**.
- Por qué importa para el CD:
  - Si el script de deploy o de rollback llama a `up -d` sin un pull previo exitoso, o si una versión de Compose trata el fallo de pull de un servicio buildeable como warning (el mensaje "must be built from source" ya aparece), la EC2 construye una imagen con los archivos copiados por scp.
  - Esa imagen se llama `:<sha>` pero no es la del CI. Rompe el "build once, deploy many" y la garantía del rollback ("si el tag no existe, el contenedor viejo sigue sirviendo"). El comentario de la línea 6 lo reconoce, pero no lo impide.
- Opciones:
  - **a) En el servidor, `docker compose up -d --no-build --pull always`** (o `pull_policy: always` por variable). Es el cambio más chico y la regla queda en el script.
  - **b) Sacar `build:` a un `docker-compose.build.yml` u override** que solo se use en local (`docker compose -f docker-compose.yml -f docker-compose.build.yml up --build`) y no copiarlo a la EC2. Es más explícito, a cambio de un archivo más.
  - **c) Mantenerlo así y documentarlo.** No se recomienda: es justo el tipo de falla silenciosa que el evaluador busca en un rollback.

**I2. `DEPLOY_ENV` tiene default `local`: si el `.env` de un ambiente lo omite, staging y producción colisionan** (`docker-compose.yml:1`, `.env.example:4`).

- La idea de `name: prueba3-${DEPLOY_ENV}` para tener un proyecto por ambiente es correcta y coherente con B5 del plan.
- Pero con el default, un `.env` incompleto hace que los dos ambientes compartan el proyecto `prueba3-local`, y el `up -d` de uno recrea el contenedor del otro. Es justo lo que el desafío pide evitar ("cada ambiente corre su propio contenedor").
- Usar `${DEPLOY_ENV:?...}`, igual que `IMAGE_NAME`, lo convierte en un error ruidoso.
- Relacionado, para el CD:
  - Si los dos ambientes viven en el mismo directorio, Compose lee el mismo `.env`. Hace falta `--env-file .env.staging` o un directorio por ambiente (`/opt/prueba3/staging`, `/opt/prueba3/production`).
  - Conviene decidirlo antes de escribir el `deploy.sh`.
  - Con `HOST_PORT` el default es menos grave: si se repite, el segundo ambiente falla al hacer bind y el error se ve.

**I3. `cancel-in-progress: true` también aplica a los pushes a `develop`** (`prueba-3-ci.yml:18-20`).

- En los PR está perfecto. En `develop` (la rama que publica), un push cancelado puede dejar un SHA sin imagen.
- Caso concreto: push A toca `index.html`, y push B, que solo toca el workflow, lo cancela. `git log -- prueba-3/` (B-CD1 a) devuelve A, y A nunca se publicó. La cancelación también puede cortar entre el push del SHA y el de `latest`.
- Opción simple: `cancel-in-progress: ${{ github.event_name == 'pull_request' }}`. Cancela en PR y encola en `develop`.

**I4. Falta `.dockerignore`** (en `prueba-3/` no hay ninguno).

- El riesgo real hoy es bajo: el Dockerfile solo copia `index.html` (`Dockerfile:5`), así que nada más llega a la imagen.
- Pero el contexto de build incluye el `.env` local, y en el CD van a sumarse el README y el `deploy.sh`. El checklist lo pide y un evaluador lo va a buscar.
- Lo más defendible es una allowlist (`*` y después `!index.html`). Documenta la intención: "a la imagen solo entra el HTML". Es una línea.

**I5. Sin caché de build** (`prueba-3-ci.yml:51-60`).

- No hay `cache-from` ni `cache-to` (`type=gha`).
- Con este Dockerfile (una capa de COPY y un RUN que cambia en cada build) la ganancia es casi nula. Por eso no se agregaría.
- Pero conviene poder decirlo en la entrevista: "lo evalué y no aporta con una imagen de dos capas; en un build con dependencias usaría `type=gha`". Si el evaluador pregunta por la caché, esa es la respuesta.

**I6. El login a Docker Hub va recién antes del push** (`prueba-3-ci.yml:79-84`).

- El pull de `nginx-unprivileged` en el build es anónimo y consume el límite por IP del runner. I8 de la revisión del plan sugería loguearse antes del build.
- Mover el login antes del build, con el mismo `if: github.event_name == 'push'`, no expone nada en los PR.
- Es menor, pero era un hallazgo aceptado y no quedó aplicado.

### Lo que está bien

- **`permissions: contents: read`** a nivel de workflow: es el mínimo correcto (`:15-16`).
- **PR sin push ni secretos:** login y push van con `if: github.event_name == 'push'` (`:80`, `:87`). Se usa `pull_request` y no `pull_request_target`, así que un PR desde un fork nunca ve `DOCKERHUB_TOKEN`. El evento `push` solo ocurre en el repo base.
- **Actions con tag mayor** (`actions/*`, `docker/*`): coherente con lo decidido en I4 del plan, porque todas son oficiales. hadolint está fijado a `v2.14.0`.
- **Imagen del CI:** tag con el SHA completo y `load: true` + smoke test antes del push. Así se publica exactamente lo que se probó.
- **Smoke test:** verifica que `version.txt` sea igual al SHA. Es un test real de "esta imagen es este commit", y el `trap` limpia el contenedor siempre.
- **Dockerfile:** base mínima y fijada, `USER 101` al final, `EXPOSE 8080` coherente con el puerto del compose y del healthcheck. El `USER root` temporal es necesario porque `html/` es de root, y vuelve a 101 enseguida (hadolint no lo marca).
- **Healthcheck** contra `/version.txt` con `wget`, que está en alpine: pasa (verificado).
- **`restart: unless-stopped`** y `${VAR:?}` en las variables obligatorias.
- **Disparadores:** no hay `tags` en este workflow, así que los `prueba3-v*` no rebuildean nada. Es coherente con "release retaggea".
- **Tag `latest` (entrada 14):** de acuerdo en general. Cumple la consigna, porque nunca es el único tag, y los ambientes van a desplegar por SHA. Un matiz para la entrevista: `latest` se publica desde `develop`, así que significa "lo último integrado", no "lo que está en producción". Alguien que haga `docker pull …:latest` puede recibir algo que todavía no pasó por staging. Opciones:
  - **a) Dejarlo así y aclararlo en el README.** Es lo más simple.
  - **b) Renombrarlo a `develop`** (o `edge`). Es más honesto sobre lo que representa y sigue siendo cómodo para las pruebas manuales.

  Cualquiera de las dos es defendible.

## 3. Sugerencias

- **S1. Pasar `vars.DOCKERHUB_USERNAME` por `env:`** en lugar de interpolar `${{ }}` dentro de `run:` (`prueba-3-ci.yml:43`). Suma y no cuesta nada.
  - Hoy el riesgo es bajo, porque la variable solo la controla un admin.
  - Pero es el patrón que GitHub recomienda contra la inyección en scripts, y en el CD se van a interpolar inputs de `workflow_dispatch` (I2 del plan). Mejor llegar con el hábito.
- **S2. Paso "Verificar configuración" en los PR** (`:41-46`).
  - En un PR la variable solo se usa para nombrar una imagen que no se pushea. Si las variables de configuración no llegan a los PR desde forks (no se pudo confirmar, verificarlo en la documentación de GitHub), esos PR fallarían sin necesidad.
  - Opción: un nombre de fallback en PR, o correr el chequeo solo en push. Suma poco; es opcional.
- **S3. `timeout-minutes`** en los jobs (por ejemplo, 10). Evita que un `docker run` colgado consuma 6 h de runner. Suma y cuesta una línea.
- **S4. Warning de actionlint SC2034** (`:66-69`): la variable `i` del loop no se usa. Cambiarla por `_` lo silencia.
  - Además, si nginx nunca responde, el loop termina sin error y la falla aparece recién en el `wget` de la línea 70, con un mensaje menos claro.
  - Opcional: un `exit 1` explícito con un mensaje.
- **S5. Verificar el usuario no root en el smoke test:** `test "$(docker exec smoke id -u)" = 101`. Convierte una regla de `CLAUDE.md` en algo probado automáticamente. Suma y es barato.
- **S6. `actionlint` en el job de lint:** ya lo sugería el plan y hoy solo corre hadolint. Suma.
- **S7. Base `1.30-alpine`:** es un tag móvil de patch (recibe 1.30.x). Fijarla por digest es más reproducible, pero hay que mantenerla con Dependabot. Para un junior el tag de minor es aceptable y es coherente con la Prueba 2: basta con saber explicarlo.
- **S8. Filtro `paths: prueba-3/**`** (`:6-7`, `:11-12`): también publica imágenes cuando cambia el README o el `.env.example`. Es defendible (lo dejó abierto I11 del plan), pero conviene escribir la justificación en el README.
- **S9. `index.html:15` ("Testing CI"):** es un resto de la prueba. Antes de entregar, decidir si queda como demo de "cambio → deploy" (y mencionarlo) o si vuelve al texto original. La consigna dice "index.html por defecto".
- **Sobreingeniería, no agregar:** caché `type=gha` para esta imagen, escaneo con Trivy, firma con cosign o SBOM, builds multi-arch, workflow reutilizable para un solo job.

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## Estado de los hallazgos

Decisiones del autor registradas en [docs/ai-usage.md](../ai-usage.md), entrada 15.

- **Aplicados en el CI:** I2, I3, I4, I6, S1, S3, S4, S5 y S9. La corrección del smoke test se verificó localmente: pasa con el SHA correcto, falla con uno distinto y reporta el uid 101 del proceso. actionlint y hadolint pasan sin hallazgos.
- **B-CD1:** corregida la regla del flujo de ramas en `CLAUDE.md`.
- **Decididos para el CD (se aplican al implementarlo):** B-CD1 opción a), con verificación de que la imagen exista; I1 opción a) (`up -d --no-build --pull always`); I2 con un directorio por ambiente en la EC2.
- **Documentados en el README:** el significado de `latest` (opción a), la justificación de `paths: prueba-3/**` (S8), y por qué no hay caché de build (I5) ni digest fijo (S7).
- **No aplicados:** I5, S2, S6 y S7.
