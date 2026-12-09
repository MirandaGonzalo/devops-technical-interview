# Revisión 1 — CD de la Prueba 3

- **Fecha:** 2026-12-08
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Objeto revisado:** `.github/workflows/prueba-3-deploy.yml` (reutilizable), `prueba-3-staging.yml`, `prueba-3-release.yml`, `prueba-3-rollback.yml`, `.github/scripts/resolve-prueba3-image.sh`, `prueba-3/deploy.sh`, `prueba-3/docker-compose.yml`, los cambios de shellcheck en `prueba-3-ci.yml` y la sección "Prueba 3 — CI/CD" del `README.md` (rama `docs/prueba-3-cd`).
- **Alcance:** consigna base y desafío de la Prueba 3 (`prueba-tecnica.pdf`, página 4), reglas de `CLAUDE.md` y puntos marcados "para el CD" en [prueba-3-ci-review-1.md](prueba-3-ci-review-1.md).
- **Hallazgos comprobados a mano:** I1 (el rollback por tag recalcula el SHA en `develop`, y el script devuelve el commit más nuevo con ese contenido), I2 (`git log` sin `--first-parent` en `resolve-prueba3-image.sh:11`) y S2 (`${{ inputs.environment }}` interpolado en `prueba-3-rollback.yml:57`). Los tres se confirman.

## Estado del repo y qué se corrió

**Git:** rama `docs/prueba-3-cd`, con el árbol limpio y al día con `origin/docs/prueba-3-cd`. Los últimos commits son 77c15e8 (docs del CD), 91dae8e (index v2, #12), 3a25208 (#10), ed8cb9c, 6a47eb4 (#8), fde4ee7 (#7), 8559af4, 8cae09c (#6), b10cc9a (#5) y ec8d675. Contra `origin/main`, esta rama solo cambia `README.md` y `docs/ai-usage.md`. Existen los tags `prueba3-v1.0.0` y `prueba3-v1.1.0`.

**Qué se corrió** (sin modificar ningún archivo del repo):

- **`docker compose --env-file .env.example config`** desde `prueba-3/`: exit 0, el compose es válido.
- **shellcheck y actionlint no se pudieron correr.** No están instalados y el daemon de Docker no estaba corriendo (`open //./pipe/docker_engine` falla). No se arrancó Docker Desktop para no cambiar el estado del sistema. Solo se corrió `bash -n` sobre los dos scripts: la sintaxis está bien. El CI corre shellcheck en cada PR (`prueba-3-ci.yml:40`), pero no se verificó su resultado en GitHub.
- **`resolve-prueba3-image.sh` contra el historial real:**
  - `origin/main` → 91dae8e
  - `prueba3-v1.0.0` → 8cae09c
  - `prueba3-v1.1.0` → 91dae8e

  Coincide con la demo de la entrada 20.
- **Dos simulaciones en un clon local descartable** (en el scratchpad, ya borrado). Confirman I1 e I2.
- **PDF página 4, `CLAUDE.md`, revisión anterior y entradas 18 a 20 de `ai-usage.md`:** leídos.

**Puntos de la revisión anterior marcados "para el CD":**

- **B-CD1, resuelto.** La imagen se resuelve por contenido y se verifica con `imagetools inspect` antes de desplegar: `prueba-3-staging.yml:36`, `prueba-3-release.yml:38` y `prueba-3-rollback.yml:53`.
- **I1, resuelto.** `deploy.sh:37` usa `up -d --no-build --pull always --wait`.
- **I2, resuelto.** `docker-compose.yml:1` usa `${DEPLOY_ENV:?}`, `deploy.sh:25` entra a un directorio por ambiente y `prueba-3-deploy.yml:68` copia a ese directorio.
- **`CLAUDE.md`** es coherente con el código. La entrada 19 describe con precisión lo que pasó y cómo se resolvió.

## 1. Bloqueantes

No hay. La consigna base está cubierta: el pipeline se dispara por cambios en `prueba-3/`, buildea en el CI y actualiza el servicio. Los tres puntos del desafío también: staging con push a `main` y producción con tag, tags por SHA o semver (nunca solo `latest`), y rollback automático y manual.

## 2. Importantes

**I1. El rollback manual por tag puede fallar aunque la imagen exista y esté sana** (`prueba-3-rollback.yml:48`, `resolve-prueba3-image.sh:11-16`). Es el hallazgo más relevante.

- **El problema:** para un tag, el SHA esperado se calcula hoy, buscando por contenido en `develop`. Pero la imagen `:prueba3-vX` tiene en `version.txt` el SHA que se resolvió el día del release.
- **Cuándo se separan los dos SHA:** si después `develop` vuelve al mismo contenido, el script devuelve el commit más nuevo, porque recorre de más nuevo a más viejo. Volver al contenido anterior es justamente un "revert" clásico.
- **Reproducido:** en un clon se restauró en `develop` el `prueba-3/` de 8cae09c. El tag `prueba3-v1.0.0` pasó a resolver al commit nuevo (dff9a3b…) en lugar de 8cae09c.
- **Efecto:** `deploy.sh:56` compara 8cae09c (lo que sirve la imagen) con dff9a3b (lo esperado) y falla. Hace el rollback automático a lo que corría antes y el workflow queda en rojo. El rollback falla justo en el escenario en que más se lo necesita.
- **Mismo efecto:** si se borra y recrea un tag git `prueba3-v*` sobre otro commit, el release lo rechaza en `release.yml:42` (bien), pero desde entonces el tag git y el de Docker Hub ya no coinciden.
- **Opciones:**
  - **a) Leer la versión de la propia imagen.** En el job `resolve`: `docker run --rm --entrypoint cat "$REPOSITORY:$VERSION" /usr/share/nginx/html/version.txt`. Son tres líneas y la imagen pasa a ser la fuente de verdad. Es la recomendada.
  - **b) Label OCI.** Agregar `org.opencontainers.image.revision` en el CI y leerlo con `imagetools inspect --format`. Es más "estándar", pero toca el CI y la imagen.
  - **c) Para tags, no comparar el SHA y validar solo el healthcheck.** Es más simple, pero pierde la verificación de versión, que es de lo mejor del diseño.

**I2. El script puede devolver un commit de `main` que nunca tuvo imagen** (`resolve-prueba3-image.sh:11`).

- **Por qué pasa:** `git log origin/develop -- prueba-3/` aplica la simplificación de historial por defecto. En un merge que trae a `develop` cambios hechos en `main`, git sigue el padre con el mismo contenido (TREESAME), que puede ser el commit de `main`.
- **Reproducido:** se hizo un hotfix H en `main` y se mergeó a `develop` como M. El CI de `develop` buildea M, pero el script devolvió H, que no tiene imagen. Staging falla con "no existe en Docker Hub" aunque haya una imagen idéntica publicada como M.
- **Pasa ya en este repo:** con el historial real, el script lista commits que nunca pasaron por este CI (66185a4 y 966f7dd, del repo base). Hoy no molesta porque son árboles viejos. Los merges de `main` a `develop` ya ocurrieron dos veces (8559af4 y ed8cb9c).
- **Opción recomendada:** `git log --first-parent ...`. Recorre solo los commits que efectivamente se pushearon a `develop`, que son los que buildeó el CI. Con esa opción, la simulación devolvió M. El trade-off es que asume que `develop` avanza solo por PR o push, que es justamente el flujo de `CLAUDE.md`. Es un cambio de una palabra.

**I3. Si se mergea `develop` → `main` antes de que termine el CI de `develop`, staging falla** (`prueba-3-staging.yml:36`).

- La imagen se publica unos minutos después del merge a `develop`. Si el PR a `main` se mergea antes, el `inspect` falla y hay que relanzar a mano. El error es claro, pero es el caso típico en una demo en vivo.
- **Opciones:**
  - **a) Documentarlo** en el README ("esperar el CI verde de `develop`"). Es lo mínimo.
  - **b) Reintentar el `inspect`**, por ejemplo 10 veces cada 30 s. Suma poco código.
  - **c) Disparar con `workflow_run`.** Es sobreingeniería acá.

**I4. El release no es idempotente y retaggea antes de la aprobación** (`prueba-3-release.yml:42-56`).

- El job `promote` crea `:prueba3-vX` en Docker Hub antes del gate de aprobación de producción.
- Si la aprobación se rechaza o el deploy falla y alguien usa *Re-run all jobs*, `promote` falla en la línea 43 ("ya existe"). *Re-run failed jobs* o el workflow de rollback con ese tag sí funcionan, pero nadie lo sabe si no está escrito.
- **Opciones:**
  - **a) Aceptar el tag existente si apunta al mismo digest** que `:SHA` (comparando con `imagetools inspect --format '{{.Manifest.Digest}}'`): el release queda idempotente.
  - **b) Documentar cómo reintentar** un release fallido.

  Cualquiera de las dos es defendible. Que el tag de versión exista sin haber llegado a producción conviene saber explicarlo.

**I5. El rollback, automático o manual, restaura el tag de la imagen pero no el `docker-compose.yml`** (`prueba-3-deploy.yml:68`, `deploy.sh:67-75`).

- El scp pisa el compose antes de desplegar. Si lo que rompió el deploy fue un cambio en el compose (un healthcheck mal escrito, un puerto), el rollback automático levanta la imagen vieja con el compose nuevo y también falla.
- El rollback manual siempre usa el compose de `main`, no el de la versión a la que se vuelve.
- **Opciones:**
  - **a) Documentar la restricción:** "el compose tiene que ser compatible hacia atrás; el rollback es de imagen". Es lo recomendado para un junior.
  - **b) Que `deploy.sh` guarde una copia `docker-compose.yml.prev`** y la restaure en el camino de rollback. Suma pocas líneas.

**I6. El README no alcanza para replicar en una máquina limpia** (README:438-483).

- **Primera imagen (paso oculto):** quien replique con su propio Docker Hub no tiene imágenes de los SHA existentes. El primer deploy a staging falla hasta que haya un commit nuevo en `prueba-3/` sobre `develop`, y el CI no tiene `workflow_dispatch` para forzarlo. Hay que escribir ese paso.
- **Grupo de seguridad:** no dice los CIDR de origen. Dice "entrada en 22, 80, 8080", pero no aclara que es `0.0.0.0/0` ni por qué.
- **Instancia:** no menciona el key pair de administración, cómo llegar a root ("Como root:" desde el usuario `ubuntu` con `sudo -i`) ni la asociación de la Elastic IP a la instancia.
- **Dato que falta:** que `EC2_KNOWN_HOSTS` tiene que llevar la Elastic IP, no la IP efímera. Si la IP cambia, la verificación de host key falla.

## 3. Sugerencias

- **S1. Validar los argumentos en `deploy.sh`, que corre en el servidor** (suma y es barato). El remoto de `prueba-3-deploy.yml:71` es seguro hoy porque todos los llamadores validan los inputs. Pero `ssh` concatena los argumentos y el shell remoto los vuelve a interpretar: el `"..."` local no protege nada del lado remoto. Ni el workflow reutilizable ni `deploy.sh` validan por su cuenta. Un `[[ "$IMAGE_TAG" =~ ^([0-9a-f]{40}|prueba3-v[0-9]+\.[0-9]+\.[0-9]+)$ ]]` y otro para `EXPECTED_VERSION` en `deploy.sh` dan defensa en profundidad.
- **S2. `prueba-3-rollback.yml:57` interpola `${{ inputs.environment }}` dentro de `run:`.** El riesgo es bajo, porque es un `choice` y GitHub valida el valor. Pero contradice el README:436 ("inputs no interpolados") y un evaluador lo va a ver. Pasarlo por `env:` cuesta una línea.
- **S3. Concurrencia de staging.** El grupo está a nivel de job del deploy (`deploy.yml:28-30`). Si llegan dos pushes seguidos a `main`, los `resolve` corren en paralelo y el deploy del más viejo puede quedar último, dejando staging en la versión anterior. Además GitHub deja un solo run pendiente por grupo: si llega un tercero, el pendiente se cancela. Un `concurrency` a nivel de workflow en `staging.yml` lo ordena. Es poco probable en la prueba, pero conviene poder explicarlo.
- **S4. Rollback automático con `--pull always`** (`deploy.sh:70`). Si el deploy falló porque Docker Hub no respondía, el pull del rollback también falla e imprime "también falló". Pero el contenedor viejo nunca se tocó y sigue sirviendo: el mensaje engaña. `--pull missing` en el camino de rollback lo corrige.
- **S5. `docker image prune -f` solo borra imágenes dangling** (`deploy.sh:58`). Las imágenes viejas taggeadas por SHA quedan, lo que en realidad ayuda al rollback. Está bien, pero hay que saber que no limpia versiones viejas.
- **S6. Cada deploy tiene unos segundos de corte,** porque compose recrea el contenedor sobre el mismo puerto. Conviene una línea en "Decisiones y trade-offs". Blue/green sería sobreingeniería acá.
- **S7. `EC2_HOST` como secret** enmascara la IP en los logs (`***`), aunque el README la publica. Como variable de environment los logs del smoke test se leerían mejor. Es opcional.
- **S8. Clave en el runner.** Bien la ubicación: `install -m 700` y `chmod 600`. Hay una ventana mínima con `umask` 022 entre escribir la clave y el `chmod`; un `umask 077` antes la elimina. El runner hospedado es efímero, así que no hace falta limpiar. Si algún día fuera self-hosted, habría que agregar un paso de limpieza con `if: always()`.
- **S9. Ruleset de tags `prueba3-v*`** para limitar quién puede crear releases. Suma poco con un solo autor; sirve como respuesta de entrevista.
- **S10. Parches del sistema operativo** (`unattended-upgrades`). En el modelo de responsabilidad compartida el SO de la EC2 es responsabilidad del cliente. Una línea en el README alcanza.
- **No agregar (sobreingeniería):** blue/green, SSM o un runner self-hosted (ya están documentados como alternativas), Trivy o cosign, ni ECS para esta prueba.

### Lo que está bien

- `permissions: contents: read` en todos los workflows. Ningún workflow de CD se dispara por `pull_request`, así que los secrets no llegan a PRs.
- SSH nativo con `StrictHostKeyChecking yes` y `known_hosts` obtenido desde el propio servidor.
- Secrets por environment, aprobación en producción y restricción de ramas y tags por environment.
- Regex del tag y de la versión, con la versión pasada por `env:`.
- `fetch-depth: 0` en todos los jobs que corren el script, así que `origin/develop` y `origin/main` existen en los checkouts de tag y de `main`. Si faltaran, `set -e` haría fallar el job de forma visible.
- `deploy.sh`:
  - El primer deploy funciona sin `.env` previo.
  - Un redeploy del mismo tag no entra en un loop de rollback (`:67`).
  - `set -e` se desactiva correctamente dentro del `if` (`:56`).
- Staging y producción pueden desplegar en paralelo sin pisarse: tienen directorio, proyecto y puerto propios.
- El smoke test externo comprueba también el SG y el mapeo de puertos.
- **Otros casos borde del script:**
  - Si ningún commit coincide, falla con un mensaje claro.
  - Si el commit encontrado tiene el CI fallido o cancelado, el `inspect` corta. No busca otro commit más viejo con el mismo contenido; es aceptable.
  - Los cambios en `README` o `.env.example` dentro de `prueba-3/` generan un árbol nuevo y una imagen nueva, así que no hay falsos negativos.

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## Estado de los hallazgos

| Hallazgo | Estado | Detalle |
|---|---|---|
| I1 | Aplicado (opción a) | El rollback lee el SHA esperado del `version.txt` de la propia imagen; ya no recalcula nada a partir del historial |
| I2 | Aplicado | `--first-parent` en `resolve-prueba3-image.sh` |
| I3 | Aplicado | Staging reintenta la verificación de la imagen hasta 5 minutos en lugar de documentar "esperar al CI" |
| I4 | Aplicado (opción a), corregido en la verificación | Si el tag de versión ya existe y su índice contiene el digest del manifest del SHA, se reutiliza; si no, falla. La primera versión comparaba el contenido crudo de los dos manifests y nunca coincidía, porque `imagetools create` envuelve el manifest en un índice OCI; se detectó al verificar contra Docker Hub. Se agregó `set -o pipefail` para que un `inspect` fallido no se compare como cadena vacía |
| I5 | Documentado (opción a) | Limitación en la sección de rollback del README: el compose tiene que ser compatible hacia atrás |
| I6 | Aplicado | Key pair de administración, acceso a root, Elastic IP antes de los secrets, `0.0.0.0/0` justificado, primera imagen en un fork y Elastic IP en `EC2_KNOWN_HOSTS` |
| S1 | Aplicado, corregido en la verificación | La validación real está en el workflow reutilizable, en el runner, antes del `ssh`: el shell remoto interpreta los argumentos antes de ejecutar `deploy.sh`, así que validar dentro del script llegaba tarde (la sugerencia original tenía ese error). `deploy.sh` mantiene la validación para proteger el `.env` |
| S2 | Aplicado | `inputs.environment` pasa por `env:` |
| S3 | Aplicado | `concurrency` a nivel de workflow en staging |
| S4 | Aplicado | El rollback automático usa `--pull missing` |
| S5, S6, S10 | Documentados | Trade-offs del README. El tamaño de las imágenes viejas se corrigió con la medición real: comparten las capas base y cada versión suma menos de 1 KB |
| S7 | No aplicado | La IP ya es pública en el README; mostrarla en los logs no aporta |
| S8 | Aplicado | `umask 077` antes de escribir la clave |
| S9 | Documentado | Con un solo autor no cambia nada; queda como mejora para un equipo |
