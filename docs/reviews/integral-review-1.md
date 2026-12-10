# Revisión integral 1 — Completitud y consistencia de la entrega

- **Fecha:** 2026-12-10
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Objeto revisado:** el repositorio completo en la rama `develop`, commit `0b21d20` ("docs(prueba-3): document pipeline validation demos (#29)"), con el árbol limpio. `origin/main` (`df9c912`, merge de #30) tiene el mismo contenido: `git diff origin/main origin/develop` da vacío. Remoto: `https://github.com/MirandaGonzalo/devops-technical-interview.git`.
- **Alcance:** no es una revisión de diseño (cada prueba tiene la suya en `docs/reviews/`). Revisa completitud y consistencia desde los ojos del evaluador: cumplimiento de la consigna (`prueba-tecnica.pdf`), consistencia entre documentos, links, instrucciones ejecutables, secretos en el historial, prolijidad y primera impresión.
- **Hallazgos comprobados a mano:** I1 (`git ls-remote --tags origin` muestra `refs/tags/prueba3-v1.2`, y `prueba-3/README.md:192` dice que el tag se borró), I2 (`prueba-1/README.md:87` da ≈ 223,67 y `:125` usa ≈ 157 como objetivo del trade-off), I3 (`prueba-2/backend/README.md` indica `docker-compose up --build`) y D1 (`prueba-1/.gitkeep` está versionado). Los cuatro se confirman.

**En una línea:** no hay bloqueantes. Antes de entregar conviene corregir 4 puntos importantes, sobre todo el texto que dice que el tag `prueba3-v1.2` se borró cuando sigue publicado en GitHub, y la diferencia de total entre el PDF de costos y el README.

## Estado del repo y qué se corrió

No se modificaron archivos ni se hizo checkout o commit. El único archivo creado es un script fuera del repo (`links.py`, en el scratchpad de la sesión).

| Comando | Resultado |
|---|---|
| `git rev-parse --abbrev-ref HEAD`, `git log -1`, `git status --short` | `develop`, `0b21d20`, árbol limpio |
| `git remote -v` | `MirandaGonzalo/devops-technical-interview`. La carpeta local se llama `devops-interview-ultimate`, pero ningún documento cita ninguno de los dos nombres, así que no hay inconsistencia |
| `git diff --stat origin/main origin/develop`, `git rev-list --count origin/main..origin/develop` | Vacío y `0`: `main` está al día |
| `git ls-remote --tags origin` | `prueba3-v1.0.0`, `prueba3-v1.1.0` y **`prueba3-v1.2`** (este último sigue en el remoto; ver I1) |
| `git ls-files -s` | `up.sh`, `down.sh`, `entrypoint.sh` y `manage.py` tienen `100755`. `deploy.sh` y `resolve-prueba3-image.sh` tienen `100644`, pero los workflows los invocan con `bash`, así que está bien |
| `bash -n` sobre los 5 `.sh` | Todos OK |
| `docker compose --env-file .env.example config -q` en `prueba-2/` y `prueba-3/` | exit 0 en los dos |
| `docker compose --env-file /dev/null config -q` en `prueba-2/` | Falla con `definir POSTGRES_USER en .env (ver .env.example)`: el `:?` funciona como dice el README |
| Script de links (Python, slug estilo GitHub, ignora bloques de código) sobre los 4 READMEs, `docs/ai-usage.md`, `docs/reviews/*.md`, `CLAUDE.md` y el agente | 65 links relativos. 0 rotos en READMEs, `ai-usage.md` y `CLAUDE.md`. Los 13 "rotos" son todos de `docs/reviews/prueba-2-review-1.md` y son anclas de línea de GitHub (`#L3`, `#L1-L10`): los archivos existen, pero los números de línea quedaron desfasados (D7) |
| Nombres de archivo citados entre backticks en los docs, contra `git ls-files` | Solo faltan `version.txt` (se genera en el build) y `requirements-dev.txt` (es una propuesta). Correcto |
| `git log --all --diff-filter=A --name-only` buscando `.env`, `.pem`, `.key`, `id_rsa`, `credentials`, `tfstate`, `kubeconfig` | Solo aparecen los `.env.example` y `backend/.env.postgres` del template original (`user`/`password`, agregado por el autor del template en `cd798ed`; borrado en `ddcb64f`/`27f1277`) |
| `git log --all -p` buscando `PRIVATE KEY`, `AKIA…`, `dckr_pat_`, `ghp_`, `github_pat_`, `BEGIN OPENSSH`, `ssh-ed25519 AAAA` con más de 20 caracteres, y `password=`/`SECRET_KEY=` con valores que no son de ejemplo | Sin coincidencias reales. Lo único es `POSTGRES_PASSWORD=password` (del template) y el `SECRET_KEY` por defecto `django-insecure-97s)…` de `core/settings.py:24`, que también es público del template y queda pisado por el `.env` |
| `git status --ignored` | Se ignoran correctamente `act.log`, `prueba-2/.env`, `prueba-2/backend/.env` y `prueba-3/.env`. Ninguno aparece en el historial |
| `curl` a `/version.txt` de staging y producción | Staging devuelve `0b21d20…` (el HEAD) y producción `91dae8e…` (v1.1.0). Coincide con lo que documentan los READMEs |
| Comparación de `estimacion-costos.pdf` con `prueba-1/README.md` | El PDF dice **157,07 USD/mes**; el README dice 223,67 (ver I2). La suma de la tabla del README da exactamente 223,67, y los trade-offs (−68 y +70) también cierran |
| Comparación de versiones citadas en los docs con los Dockerfiles, compose, manifests y workflows | Todas coinciden: `postgres:18-alpine`, `node:22-alpine`, `nginx-unprivileged:1.30-alpine`, `python:3.10-slim`, psycopg2 2.9.9, gunicorn 23.0.0, hadolint v2.14.0 y kind v0.33.0 (el instalado localmente es v0.33.0) |

**Lo que no se pudo verificar:**
- **shellcheck, actionlint y hadolint:** el daemon de Docker estaba apagado (`open //./pipe/docker_engine: El sistema no puede encontrar el archivo`) y no están instalados localmente. No se arrancó Docker Desktop. Para correrlos: con Docker abierto, `MSYS_NO_PATHCONV=1 docker run --rm -v "$(pwd -W)":/repo -w /repo rhysd/actionlint:latest` y `koalaman/shellcheck:stable prueba-3/deploy.sh .github/scripts/*.sh prueba-2/k8s/*.sh`. Igual, el CI ya corre shellcheck y hadolint en cada PR.
- **`kubectl --dry-run`:** necesita un cluster para descubrir la API. Se revisó a mano la coherencia de labels, selectores y puertos (`app: backend/frontend/db`, puertos 8000/8080/5432, Ingress → `frontend:8080`): están bien.
- **Runs de GitHub Actions:** `gh` no está instalado y no se consultó la API, así que no se verificó el evento ni la rama de los 5 runs citados en la sección Validaciones.
- **Descargas:** no se bajó ninguna imagen, así que no hay nada que borrar.

## Cumplimiento de la consigna

| Consigna | Ubicación | Estado |
|---|---|---|
| Entrega en un único repositorio | Raíz | Cumple |
| **Uso de IA en el README:** prompts o síntesis | `README.md:46` remite a `docs/ai-usage.md#prompts` (prompts textuales y síntesis) | Cumple vía link; el README en sí no tiene prompts (ver I4) |
| Uso de IA: herramientas y skills | `README.md:49-54` | Cumple |
| Uso de IA: MCPs | `README.md:56` | Cumple, pero mezcla MCP con herramientas que no son MCP (D5) |
| Uso de IA: conceptos subyacentes | `README.md:60` → `docs/ai-usage.md#conceptos-aplicados` | Cumple vía link (I4) |
| Uso de IA: qué delegás, qué revisás, qué decidís | `README.md:58`, tabla de `ai-usage.md` y `docs/reviews/` | Cumple con creces |
| **P1:** diagrama de red | `prueba-1/diagrama.png` y `.drawio` | Cumple |
| P1: descripción de media a una página | `prueba-1/README.md:7-19` | Cumple |
| P1: decisiones, por qué cada servicio, cómo se cumple cada requisito | `prueba-1/README.md:21-63` | Cumple |
| P1: cargas variables, HA, frontend JS, base relacional + no relacional, 2 microservicios, soluciones distribuidas | Tabla en `prueba-1/README.md:45-52` | Cumple |
| P1 desafío: desglose de costos por servicio | `prueba-1/README.md:69-89` y el PDF | Cumple; inconsistencia de total con el PDF (I2) |
| P1 desafío: justificación de parámetros | `prueba-1/README.md:91-123` | Cumple |
| P1 desafío: trade-off −30 % y tráfico ×2 | `prueba-1/README.md:125-144` | Cumple |
| **P2:** Dockerfile del backend | `prueba-2/backend/Dockerfile` | Cumple |
| P2: Dockerfile del frontend | `prueba-2/frontend/Dockerfile` | Cumple |
| P2: `docker-compose.yml` en la raíz de `prueba-2/` | `prueba-2/docker-compose.yml` | Cumple (`config` OK) |
| P2 README: instrucciones en local | `prueba-2/README.md:13-58` | Cumple |
| P2 README: despliegue en la nube | `prueba-2/README.md:143-191` (demo en EC2 y propuesta en ECS) | Cumple |
| P2 README: justificación (supervisor, scripts, etc.) | `prueba-2/README.md:103-128` | Cumple |
| **P2 desafío:** Deployment, Service e Ingress por servicio | `prueba-2/k8s/` | Parcial y justificado: un solo Ingress, hacia el frontend (`README:246`, review k8s I1 "Documentado"). Está bien defendido |
| P2 desafío: se levanta sin pasos manuales | `./prueba-2/k8s/up.sh` | Cumple (requisitos en `README:200-207`) |
| P2 desafío: estructura y manejo de env/secretos en un ambiente real | `prueba-2/README.md:227-260` | Cumple |
| **P3:** Dockerfile de nginx con su `index.html` | `prueba-3/Dockerfile`, `prueba-3/index.html` | Cumple |
| P3: pipeline que se dispara por cambios en `index.html`, buildea y actualiza | `prueba-3-ci.yml` (`paths: prueba-3/**`) + `prueba-3-staging.yml` | Cumple |
| P3 README: explicación, cómo replicar, justificación | `prueba-3/README.md:12-187` | Cumple |
| **P3 desafío:** staging con push a `main`, production con tag | `prueba-3-staging.yml`, `prueba-3-release.yml` | Cumple |
| P3 desafío: contenedor independiente por ambiente | Proyectos de compose `prueba3-staging` y `prueba3-production` | Cumple (verificado en vivo: distintos SHA) |
| P3 desafío: tag único y nunca solo `latest` | SHA + `prueba3-vX.Y.Z` | Cumple |
| P3 desafío: rollback | `prueba-3-rollback.yml` + rollback automático en `deploy.sh` | Cumple |

## 1. Bloqueantes

No hay. Todos los entregables y los tres desafíos están, los links resuelven, los composes validan y no hay secretos en el historial.

## 2. Importantes

**I1. El tag `prueba3-v1.2` sigue publicado, pero el README dice que se borró, y la descripción de las demos no coincide con lo que se hizo.**
- **Dónde:** `prueba-3/README.md:192` y `docs/ai-usage.md:41` (entrada 24).
- **Problema:** `git ls-remote --tags origin` muestra `refs/tags/prueba3-v1.2` → `2c3f821`, y el tag también existe localmente. El texto dice "Las cuatro primeras se hicieron en pull requests de ramas `test/*` … y el tag se borró después". Hay tres errores:
  - Solo hay 3 ramas `test/*`.
  - La cuarta demo fue un push de tag, no un PR.
  - El tag no se borró.

  La entrada 24 de `ai-usage.md` dice además que las cinco demos fueron "en ramas `test/*` con PRs", pero la quinta (el rollback) fue un `workflow_dispatch`.
- **Por qué importa:** el evaluador abre *Tags* en GitHub y ve `prueba3-v1.0.0`, `prueba3-v1.1.0` y `prueba3-v1.2`. Parece un release posterior y mal formado, y contradice una afirmación explícita del README. Es la sección que justamente busca mostrar rigor.
- **Corrección:**
  - Borrar el tag: `git push origin --delete prueba3-v1.2 && git tag -d prueba3-v1.2`.
  - Reescribir la frase: "Las tres primeras se hicieron en PRs de ramas `test/*` que se cerraron sin mergear; la cuarta, con un tag `prueba3-v1.2` que se borró después; la quinta, lanzando el rollback a mano. Los runs quedan en el historial de Actions, pero nada de eso llegó a `develop`, a `main` ni a Docker Hub."
  - Ajustar la entrada 24 en el mismo sentido.

**I2. El total del PDF de costos (157,07 USD) no coincide con el del README (≈224 USD), y no se dice en ningún lado cómo se concilian.**
- **Dónde:** `prueba-1/README.md:67` y `:89`, y `prueba-1/estimacion-costos.pdf` (página 1).
- **Problema:** el que abre el PDF o el link de la calculadora ve 157,07 USD/mes. La diferencia (66,60) es el NAT calculado aparte, pero el README no da la cuenta. Además, 157 USD es exactamente el "objetivo" del trade-off de −30 % (`README:125`), lo que puede llevar a pensar que el PDF es el escenario recortado.
- **Por qué importa:** es la primera cifra que el evaluador va a contrastar en el desafío de costos.
- **Corrección:** una frase en `:67` o `:89`: "El total de la calculadora es 157,07 USD; sumando los 66,60 USD del NAT calculado aparte, da 223,67 USD." De paso, sacar el "aparte" repetido en `:89` ("…se calcularon aparte" aparece dos veces).

**I3. Los README del template en `prueba-2/backend/` y `prueba-2/frontend/` dan instrucciones que ya no funcionan.**
- **Dónde:** `prueba-2/backend/README.md:8-16` y `prueba-2/frontend/README.md:1-27`.
- **Problema:** indican `docker-compose up --build` desde una carpeta sin compose (el `backend/docker-compose.yml` se borró en `ddcb64f`). El del frontend dice que la UI "expects an API server on port 8000" y muestra como "magic line" un `API_SERVER: 'http://localhost:8000/api/'` que ya se eliminó de `constant.js`. Además están en inglés, tienen los typos "projectL" y "$ docker-compose" (v1), y enlazan a repos de `sleakops`.
- **Por qué importa:** GitHub muestra ese README al entrar a cada carpeta. Contradice la arquitectura (nginx con `/api/` relativo) y la regla de CLAUDE.md de que toda instrucción del repo se pueda ejecutar.
- **Corrección (la mínima):** agregar arriba de cada uno: "> README original del template. Para levantar la aplicación ver [`../README.md`](../README.md)." No hace falta reescribirlos; también se pueden borrar, ya que no son entregables.

**I4. La consigna pide detallar el uso de IA "en el README", y el README raíz no tiene ningún prompt ni concepto, solo links.**
- **Dónde:** `README.md:42-60`.
- **Problema:** herramientas, MCPs y criterio están en el README; los prompts y los conceptos se delegan a `docs/ai-usage.md`.
- **Por qué importa:** un evaluador que lea la consigna al pie de la letra busca los prompts en el README. El costo de cubrirlo es bajo.
- **Corrección:** sumar en el README 3-4 viñetas con la síntesis de los prompts. Por ejemplo:
  - "implementá X siguiendo CLAUDE.md";
  - "revisá con el devops-reviewer contra la consigna, sin modificar archivos";
  - "aplicá estas decisiones sobre la revisión";
  - "verificá que cada corrección funcione contra el sistema real".

  Y una línea con los conceptos principales por prueba (multi-stage, healthchecks, multi-AZ, build once deploy many, Job de migraciones, etc.), manteniendo el link para el detalle.

## 3. Detalles

**D1. Archivo sobrante: `prueba-1/.gitkeep`.**
- **Dónde:** `prueba-1/.gitkeep` (versionado, vacío).
- **Problema:** la carpeta ya tiene contenido. El de `prueba-2` sí se borró.
- **Corrección:** `git rm prueba-1/.gitkeep`.

**D2. Ramas viejas visibles en GitHub.**
- **Dónde:** remoto.
- **Problema:** hay 20 ramas en el remoto (`feat/*`, `fix/*`, `docs/*`, `test/ci-fail-*`, `feat/prueba-3-latest-tag`). Para el evaluador es ruido en el selector de ramas.
- **Corrección:** borrar las ya mergeadas y las `test/*`. Los runs de Actions siguen visibles aunque se borre la rama.

**D3. Los formatos de `docs/ai-usage.md`.**
- **Dónde:** `docs/ai-usage.md:40` y `:164-179`.
- **Problema:** en `:40` falta un punto antes de "**Revisión con el `devops-reviewer`**" ("…en `localhost:8081` **Revisión…"). En `:164-179` el primer bloque de conceptos no tiene rótulo, mientras que los demás sí ("**Prueba 1 (AWS):**", etc.).
- **Corrección:** agregar el punto, y "**Prueba 2 (Docker):**" antes de `:166`.

**D4. La entrada 10 describe una estructura de documentación que ya no existe.**
- **Dónde:** `docs/ai-usage.md:27` (entrada 10) y `:77` (prompt).
- **Problema:** describen "README único en la raíz con una sección por prueba" y "borrá `prueba-2/README.md`", que se revirtió después con un README por prueba (#18). Solo lo explica una fila de la síntesis (`:159`).
- **Corrección:** agregar al final de la entrada 10: "(después se separó en un README por prueba; ver la fila Documentación de la síntesis)".

**D5. Conviene separar qué es MCP y qué no.**
- **Dónde:** `README.md:56` y `docs/ai-usage.md:10`.
- **Problema:** bajo "MCPs y herramientas externas" se mezclan el conector de archivos (que es un MCP de filesystem de Claude Desktop) con la búsqueda web y `act` (que no son MCPs).
- **Corrección:** "**MCPs:** Filesystem (conector de archivos de Claude Desktop). **Otras herramientas:** búsqueda web integrada de Claude y `act`." Así queda una respuesta directa al punto de la consigna.

**D6. Ejemplos del filtro de paths desactualizados.**
- **Dónde:** `prueba-3/README.md:55` y `:7`.
- **Problema:** el ejemplo de "un cambio que no afecta la imagen" es el `.env.example`, pero el caso más frecuente es el propio `prueba-3/README.md`: el commit #29, que solo tocó docs, publicó imagen y redesplegó staging (staging hoy sirve `0b21d20`). En `:7`, "Automáticamente con cada push a `main`" omite el filtro de paths.
- **Corrección:** "(por ejemplo, este README o el `.env.example`)" y "con cada push a `main` que toque `prueba-3/`". Excluir `!prueba-3/README.md` en `paths` es opcional; tal como está, es coherente con lo que se documenta.

**D7. Anclas de línea desfasadas en la revisión de la Prueba 2.**
- **Dónde:** `docs/reviews/prueba-2-review-1.md:21-63`.
- **Problema:** las 13 anclas de línea (`#L…`) apuntan a líneas que cambiaron. Por ejemplo, `.env.example#L14`, cuando hoy el archivo tiene 11 líneas. En `.md`, `#L3` no salta a la línea en GitHub.
- **Corrección:** son una foto histórica, así que no hace falta tocarlas. Opcionalmente, agregar arriba "Los números de línea corresponden al commit `<sha>` revisado".

**D8. Pasos implícitos en el deploy a EC2 de la Prueba 2.**
- **Dónde:** `prueba-2/README.md:155-171`.
- **Problema:** faltan `docker login` antes del `push` y cómo llega el compose al servidor (`scp`). Si se buildea en una Mac ARM, la imagen no corre en el `t3.micro` (x86).
- **Corrección:** agregar `docker login -u <usuario>`, una línea `scp docker-compose.yml .env deploy@<ip>:/opt/prueba2/` y una nota sobre `--platform linux/amd64` (o `DOCKER_DEFAULT_PLATFORM`).

**D9. URL de clonado con placeholders.**
- **Dónde:** `prueba-2/README.md:18-19`.
- **Problema:** `git clone <url-del-repositorio>` y `cd <repositorio>` son placeholders; el README raíz tampoco dice cómo clonar.
- **Corrección:** poner la URL real (`https://github.com/MirandaGonzalo/devops-technical-interview.git`) y `cd devops-technical-interview/prueba-2`.

**D10. Detalles de formato en markdown.**
- **Dónde:** `prueba-2/README.md:192-193`, `:268-269` y `prueba-3/README.md:188-189`.
- **Problema:** hay dos líneas en blanco seguidas, y en `prueba-2/README.md:268-269` falta la línea en blanco antes de `---`. Hoy GitHub lo renderiza bien, pero es frágil.
- **Corrección:** normalizar a una línea en blanco.

**D11. El README raíz no dice cómo se mergean las ramas ni que los desafíos están hechos.**
- **Dónde:** `README.md:38` y `README.md:9-13`.
- **Problema:** en `:38` dice "ramas `feat/*` o `fix/*`" y "`main` recibe `develop` con merge commit", pero hubo ramas `docs/*` y `test/*`, y un PR a `main` entró con squash (entrada 19). No se contradice con CLAUDE.md, pero queda más preciso así: "…por PR; el deploy no depende de la estrategia de merge (ver Prueba 3)". En la tabla de `:9-13` falta indicar que los tres desafíos adicionales están completos, que es lo primero que busca un evaluador.
- **Corrección:** ajustar la frase de `:38` y sumar en la tabla una columna "Desafío adicional" con link a cada sección.

**D12. Dos commits en `main` sin formato Conventional Commits.**
- **Dónde:** historial de `main`.
- **Problema:** `27f1277 Fix/prueba 3 ci review (#4)` y `8ce9a6a Feat/prueba 3 latest tag (#3)` (títulos por defecto de GitHub).
- **Corrección:** no se corrige sin reescribir `main`; no vale la pena. Tenerlo presente si preguntan.

**D13. Los links de las demos dependen de la EC2.**
- **Dónde:** `README.md:15-17`.
- **Problema:** los links a las demos en vivo dependen de que la EC2 siga encendida; hoy responden.
- **Corrección:** opcional, agregar "disponible durante el proceso de evaluación" para que una IP caída más adelante no se lea como un error.

### Lo que está bien

- Consigna completa, incluidos los tres desafíos opcionales, con cada decisión justificada y sus trade-offs.
- Los links relativos y anclas de READMEs, `ai-usage.md` y `CLAUDE.md` resuelven todos (65 revisados).
- Las versiones citadas en los docs coinciden con las de los Dockerfiles, compose, manifests y workflows.
- No hay secretos en el historial. `.gitignore` cubre `.env` y `act.log`, los `.env.example` solo tienen valores de ejemplo, y los placeholders de claves en el README (`ssh-ed25519 AAAA...`) son inocuos.
- Los bits de ejecución son correctos donde se invoca con `./` (`up.sh`, `down.sh`), y los scripts con `100644` se llaman con `bash`.
- `.gitattributes` fuerza LF, así que los scripts funcionan al clonar en Windows.
- `main` y `develop` tienen el mismo contenido, y lo desplegado en vivo coincide con lo documentado.
- Las cifras de la Prueba 1 cierran: suma de la tabla, NAT, anual y los dos trade-offs.
- Primera impresión buena: README raíz corto, tabla con una fila por prueba y links directos. Se encuentra cada prueba en segundos.

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## Estado de los hallazgos

| Hallazgo | Decisión |
|---|---|
| I1 — tag `prueba3-v1.2` publicado | Aplicado: tag borrado del remoto y descripción de las validaciones corregida en `prueba-3/README.md` y en `docs/ai-usage.md` |
| I2 — PDF de 157 USD contra ≈224 USD | Aplicado: el README de la Prueba 1 explica que 157,07 + 66,60 del NAT = 223,67 USD |
| I3 — README del template | Aplicado: aviso al principio de los README de backend y frontend |
| I4 — síntesis de prompts | Aplicado: patrones de prompts y conceptos por prueba en el README principal |
| D1 — `prueba-1/.gitkeep` | Aplicado: borrado |
| D2 — ramas viejas | Aplicado: solo quedan `main` y `develop` |
| D3 — puntuación y rótulo en `ai-usage.md` | Aplicado |
| D4 — entrada 10 desactualizada | Aplicado: nota sobre la separación en un README por prueba |
| D5 — MCPs mezclados con otras herramientas | Aplicado: separados en el README y en `ai-usage.md` |
| D6 — disparador de staging | Aplicado: aclarado que solo corre si el push toca `prueba-3/`, y que un cambio de README también redespliega |
| D7 — números de línea de la revisión de la Prueba 2 | Aplicado: nota de que corresponden al commit revisado |
| D8 — pasos del deploy a EC2 | Aplicado: `docker login`, `scp` y nota sobre `linux/amd64` |
| D9 — placeholder del `git clone` | Aplicado: URL real del repositorio |
| D10 — líneas en blanco dobles | Aplicado |
| D11 — flujo de ramas y tabla | Aplicado: ramas `docs/*`, PR de `develop` a `main` y columna de desafíos adicionales |
| D12 — redundancia entre README | No se aplica: cada README se lee por separado |
| D13 — disponibilidad de las demos | Aplicado: aclarado que están disponibles durante la evaluación |
