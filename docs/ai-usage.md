# Registro de uso de IA

Herramientas:

- **Claude** (claude.ai, app de escritorio): análisis de la consigna y de mi solución de una postulación anterior, e implementación iterativa de las tres pruebas: Dockerfiles, docker-compose, nginx, el diagrama de la Prueba 1, los workflows de CI/CD, los scripts de deploy, los manifests de Kubernetes y la documentación. Leía y escribía los archivos del repositorio mediante el conector de la app de escritorio; los comandos de git, la consola de AWS, la configuración de GitHub y Docker Hub y las pruebas en mi máquina los hice yo, siguiendo sus indicaciones.
- **Claude Code:** aplicar las decisiones sobre cada revisión, validar con herramientas (`docker compose config`, shellcheck, actionlint, pruebas contra Docker Hub) y documentar.
- **Subagente propio `devops-reviewer`** (`.claude/agents/devops-reviewer.md`): revisión independiente contra la consigna; no modifica archivos.
- **Reglas de proyecto** (`CLAUDE.md`): convenciones que la IA tiene que respetar.

**MCPs:** el conector de archivos de la app de escritorio de Claude (un MCP de filesystem), para leer y escribir en el repositorio.

**Otras herramientas:** la búsqueda y lectura web integradas de Claude, para verificar versiones, ciclos de soporte y documentación oficial (por ejemplo, el retiro de ingress-nginx y la versión vigente de Contour), y `act`, para correr GitHub Actions localmente.

Formato de cada entrada: qué pedí → qué propuso la IA → qué decidí y por qué.

## Decisiones

| # | Tema | Qué pedí | Qué propuso la IA | Qué decidí y por qué |
|---|------|----------|-------------------|----------------------|
| 1 | Enfoque general | Analizar mi solución de una postulación anterior contra la consigna nueva | Lista de errores y gaps por prueba | Rehacer el repo desde cero usando la solución anterior solo como base teórica, para tener un historial limpio |
| 2 | Uso de IA | Cómo usar IA de forma que se note el criterio | Agente que genere todo vs. agente revisor | Un agente revisor independiente que no escribe código. La implementación la hice iterando con Claude; mi rol fue indicar qué hacer, probar cada cambio, detectar errores y decidir qué aplicar. |
| 3 | Versión de Python (P2) | Si usar la última versión de Python disponible en Docker Hub | `python:3.10-slim`: es la más nueva que soporta Django 4.0; slim en lugar de alpine por compatibilidad de `psycopg2` con glibc | Acepté. Python 3.10 ya no tiene soporte, lo dejo documentado como deuda técnica con la recomendación de actualizar Django a una LTS vigente |
| 4 | Variables de entorno (P2) | Qué variables necesita la app y dónde ponerlas | Un único `.env` en `prueba-2/` + `.env.example` versionado, eliminando `backend/.env.postgres` | Acepté, pidiendo que la justificación quede escrita en el README. Saqué `DATABASE=postgres` porque la espera a la base pasa a resolverse con healthcheck |
| 5 | Dockerfile del backend (P2) | Dockerfile multi-stage para Django con gunicorn y usuario no root | Etapa builder con `gcc libpq-dev` y `--no-install-recommends` | El build falló (`limits.h: No such file or directory`). Lo diagnostiqué con el log: `--no-install-recommends` dejaba afuera `libc6-dev`. Lo agregué explícitamente y mantuve el flag para no inflar la imagen |
| 6 | Frontend (P2) | Cómo servir React en producción y conectarlo con el backend | Build multi-stage (node → nginx-unprivileged) y nginx como reverse proxy de `/api/`, cambiando `API_SERVER` a ruta relativa | Acepté: evita CORS, no expone el backend al host y la misma imagen sirve en cualquier dominio. Es el único cambio al código fuente de la app. Fuera del código fuente también modifiqué `requirements.txt` (agregué `gunicorn` y subí `psycopg2` a 2.9.9, justificado en el README) y `entrypoint.sh` (saqué el loop de `nc`, `makemigrations` y `flush`) |
| 7 | Alcance (P2) | Si sumaba agregar Swagger con los endpoints | No: es trabajo de desarrollo fuera de la consigna y obliga a tocar dependencias viejas. Alternativa: tabla de endpoints + smoke test | Descarté Swagger. Prefiero un smoke test que verifique el deploy automáticamente |
| 8 | Versiones de imágenes (P2) | Por qué esas versiones de Postgres, Node y nginx | Había propuesto `postgres:16`, `node:22` y `nginx 1.27`, versiones desactualizadas (nginx 1.27 ya no tenía soporte) | Le pedí verificar contra las fuentes oficiales y definí un criterio: última versión estable con soporte que sea compatible con la app. Quedó `postgres:18` (con el nuevo path de volumen de la imagen 18+), `node:24` (LTS) y `nginx 1.30` (stable). Python queda en 3.10 por compatibilidad con Django 4.0 |
| 9 | Node 24 vs lockfile (P2) | Build con `node:24` | `npm ci` falló: el npm de Node 24 exige entradas en el lockfile (`fsevents`) que el `package-lock.json` original de la app no tiene | Volví a `node:22` (LTS en mantenimiento, con soporte hasta abril 2027), con el que el lockfile es válido. No regeneré el lockfile porque cambiaría el árbol de dependencias de la app, y eso es responsabilidad del equipo de desarrollo |
| 10 | Revisión 1 (P2) | Revisar la Prueba 2 con el subagente `devops-reviewer` contra la consigna base | 2 bloqueantes, 6 importantes y 7 sugerencias ([docs/reviews/prueba-2-review-1.md](reviews/prueba-2-review-1.md)) | **Apliqué:** README único en la raíz con una sección por prueba, que suma levantar en local, desplegar en AWS y la justificación (B1); sección de uso de IA (B2); borré el `API_SERVER` muerto de `constant.js` porque apuntaba a un puerto que no expongo (I1); corregí la frase "único cambio" de la entrada 6 porque no era exacta (I2); healthcheck del backend y frontend con `service_healthy`, para no servir 502 mientras corre `migrate` (I4); `.env*` en el `.dockerignore` del frontend, porque CRA mete las variables en el bundle público (I5); saqué `--chown` para que el proceso no pueda reescribir su código (I6); mapeé `SQL_*` desde `POSTGRES_*` en el compose, porque dos valores iguales a mano no eran una sola fuente de verdad (S1, opción b); `pg_isready -h localhost` para evitar un healthy falso durante la inicialización (S2); `${VAR:?mensaje}` para fallar con un error claro (S3); saqué `backend` de `DJANGO_ALLOWED_HOSTS` porque nginx reenvía el `Host` original (S7). **Solo documenté:** `loaddata` en cada arranque (I3) y `pytest-django` en la imagen (S5), aceptables para la prueba; y dependencias del frontend sin uso, que recomiendo eliminar al equipo de desarrollo. **No apliqué:** re-resolución de DNS en nginx (S4), sobreingeniería para esta prueba. Moví las preguntas de entrevista de la revisión a mis notas personales (Después se separó en un README por prueba; ver la etapa *Documentación* de la síntesis.) |
| 11 | Plan de la Prueba 3 | Revisar mi plan de CI/CD con el `devops-reviewer` antes de implementar | 6 bloqueantes, 11 importantes y sugerencias ([docs/reviews/prueba-3-plan-review-1.md](reviews/prueba-3-plan-review-1.md)) | **Acepté:** `version.txt` generado en el build sin tocar el `index.html`; producción retaggea la imagen del último commit que tocó `prueba-3/` (build once); tags `prueba3-v*`; tres workflows (CI/staging, release, rollback); `scp-action` para llevar los archivos a la EC2; un proyecto de compose por ambiente; SSH con clave dedicada, usuario sin root y fingerprint (documentado como trade-off); GitHub Environments; Docker Hub público; `nginx-unprivileged`; Elastic IP y alarma de Budgets. **Cambié el orden:** el merge de `develop` a `main` y el CD quedan para el final. Flujo: `feat/*` → `develop` (squash, publica imágenes) → `main` (merge commit, despliega staging) |
| 12 | Prueba local del CI con `act` | Cómo probar el pipeline sin llenar el historial de commits de prueba (corrección de mi postulación anterior) | Correr el workflow localmente con `act` simulando un `pull_request` | Lo usé antes de pushear y encontró dos problemas del smoke test: un puerto fijo (8080) que chocaba con otro contenedor y un `curl` al puerto publicado que dependía de la red del runner. Lo reescribí para probar desde dentro del contenedor con `docker exec` + `wget`, sin publicar puertos, y con un `trap` que borra el contenedor siempre |
| 13 | Configuración del repo (P3) | Diagnosticar el fallo del CI en GitHub (`invalid tag "/miranda-craftech-nginx:..."`) | El tag quedaba sin usuario porque `vars.DOCKERHUB_USERNAME` llegaba vacía: la había cargado como secreto y no como variable | Lo corregí en GitHub y agregué al workflow un paso que falla temprano con un mensaje claro si falta la variable. Aprendizaje: `act` no detecta errores de configuración del repo, porque ahí las variables se pasan a mano |
| 14 | Tag `latest` (P3) | Publicar también `latest` además del SHA, como en mi postulación anterior, para no tener que copiar el SHA en pruebas manuales | Publicar SHA + `latest` cumple la consigna (latest no es el único tag), pero los ambientes deben desplegar por SHA: `latest` se pisa en cada push y no permite saber qué corre ni volver atrás | Acepté: el CI publica los dos tags; `latest` queda como atajo para pruebas manuales y staging/producción despliegan por SHA |
| 15 | Revisión del CI (P3) | Revisar la Fase 1 (CI) de la Prueba 3 con el `devops-reviewer` | Sin bloqueantes para el CI, 1 problema de diseño que rompe el CD, 6 importantes y 9 sugerencias ([docs/reviews/prueba-3-ci-review-1.md](reviews/prueba-3-ci-review-1.md)) | **Error de la IA (B-CD1):** en el diseño del flujo de ramas, la IA había afirmado que el merge commit de `develop` a `main` "conserva los SHA". No es así: el merge commit tiene un SHA propio, sin imagen publicada, y staging habría fallado en el primer deploy. Corregí la regla en `CLAUDE.md`: el deploy resuelve la imagen a partir del último commit que tocó `prueba-3/`. **Hallazgo aceptado que había quedado sin aplicar:** el login a Docker Hub antes del build (I8 de la revisión del plan, I6 de esta). **Apliqué en el CI:** `cancel-in-progress` solo en PR, para no dejar un SHA de `develop` sin imagen (I3); `.dockerignore` como lista de permitidos (I4); login antes del build, solo en push (I6); la variable de Docker Hub por `env:` y no interpolada en el script, contra inyección de comandos (S1); `timeout-minutes` en los dos jobs (S3); el smoke test falla con un mensaje claro si nginx no responde (S4) y verifica que el proceso corre como uid 101 (S5); `DEPLOY_ENV` obligatorio en el compose, para que dos ambientes no compartan proyecto (I2); "Desplegado con GitHub Actions" en el `index.html` en lugar del texto de prueba (S9). **Para el CD, cuando lo implemente:** resolver la imagen con el último commit que tocó `prueba-3/` y verificar que exista antes de desplegar (B-CD1 a); `up -d --no-build --pull always`, para que el servidor nunca buildee una imagen propia (I1 a); un directorio por ambiente en la EC2 (I2). **Documenté en el README:** que `latest` es lo último integrado en `develop`, no lo que está en producción; la justificación de `paths: prueba-3/**`; por qué no hay caché de build ni digest fijo. **No apliqué:** caché de build (I5) y digest fijo (S7), justificados en el README; el fallback para PR desde forks (S2), porque el repositorio tiene un solo autor y no recibe PR de forks; los PR nunca publican, porque el login y el push solo corren en `push`; `actionlint` en el CI (S6), porque lo corrí en la validación local y pasa sin hallazgos, y sumarlo al pipeline agrega otra imagen a mantener fijada por un beneficio marginal en un único workflow: queda como mejora si el repo crece en workflows |
| 16 | Prueba 1: arquitectura y costos | Partir de mi diagrama de la postulación anterior, aplicar las correcciones que me hicieron y cubrir los requisitos nuevos | Arquitectura en dos AZs con ECS Fargate, RDS Multi-AZ, DynamoDB fuera de la VPC con Gateway Endpoint, SQS, ElastiCache, CloudFront + S3 y WAF; diagrama generado en draw.io; parámetros para la Pricing Calculator | **Acepté** la arquitectura después de revisarla y preguntar por cada componente (WAF, CloudFront vs. nginx, por qué dos servicios de Fargate, Gateway Endpoint, SQS y Secrets Manager); las respuestas quedaron en mis notas de estudio. **Cuestioné** Fargate por la alta disponibilidad: la HA depende del despliegue multi-AZ, no del tipo de cómputo, y Fargate se mantuvo por coherencia con el deploy en contenedores. **Cargué yo la estimación** y corregí errores de carga detectados al revisarla: unidades (Fargate en minutos, DynamoDB en millones), NAT regional en lugar de zonal, capacidad reservada en DynamoDB y RDS Proxy y Database Insights que sumaban unos 40 USD. El NAT zonal se calculó aparte porque la calculadora exige uno regional. Pedí no modificar más el diagrama y justificar en texto cada línea de la estimación |
| 17 | Revisión de la Prueba 1 | Revisar el diagrama, la descripción y los costos con el subagente `devops-reviewer` | 3 bloqueantes, 7 importantes y sugerencias ([docs/reviews/prueba-1-review-1.md](reviews/prueba-1-review-1.md)) | **En el diagrama:** S3 dentro de la Region (repetía el error que tenía DynamoDB), ubicado entre CloudFront y la VPC para que se lea de izquierda a derecha; salidas por el NAT de cada AZ hacia el Internet Gateway; ALB dentro de las subredes públicas; Gateway Endpoints solo para DynamoDB y S3; ECR agregado; PNG reexportado. **En el texto:** el tráfico de 10 req/s pasa a ser el pico y no el promedio (I4), redacción exacta del NAT fuera de la calculadora (I6), separación entre descripción y detalle (I7), y correcciones de Well-Architected, WAF, ElastiCache y trade-offs. **No apliqué** anidar los elementos en draw.io (S1) ni agrupar los servicios regionales bajo un rótulo (S2). **Error de flujo:** el PR de la revisión del CI se mergeó a `main` en lugar de `develop` (GitHub propone `main` por defecto); lo detecté al ver que `develop` no tenía esos cambios y lo resolví copiando el contenido de `main` a `develop`. Desde entonces reviso la rama base de cada PR |
| 18 | CD de la Prueba 3 | Implementar staging, release y rollback sobre una EC2, con las decisiones de la revisión del plan | Script `deploy.sh` en el servidor (`up -d --no-build --pull always --wait`, verificación de `/version.txt` y rollback automático a la versión anterior), un workflow reutilizable de deploy y tres workflows que lo llaman (push a `main` → staging; tag `prueba3-vX.Y.Z` → retag sin rebuild y producción con aprobación; rollback manual con input validado) | **Acepté** el diseño. **Cambié respecto del plan:** SSH y `scp` nativos con `known_hosts` en lugar de `appleboy/ssh-action`/`scp-action`, para no darle la clave a una action de terceros; por eso el secret pasó a ser la línea de host key (`EC2_KNOWN_HOSTS`) en vez del fingerprint. **Sumé:** shellcheck en el CI, environments con reviewer obligatorio en producción y restricción de ramas/tags por environment (`main` y `prueba3-v*`). **Infraestructura:** la primera cuenta de AWS quedó inaccesible por un problema de verificación de la cuenta y tuve que rehacer la EC2 en una cuenta nueva (plan pago, con budget de 10 USD). El script de *user data* no se ejecutó en la instancia nueva (cloud-init terminó en 14 segundos, sin instalar nada); lo detecté al fallar el SSH del usuario `deploy` y corrí la configuración a mano |
| 19 | Primer deploy a staging (P3) | Diagnosticar el fallo del primer deploy: `imagen:fde4ee7… no existe en Docker Hub` | El PR de `develop` a `main` se había mergeado con squash: el commit de `main` tenía un solo padre y un SHA que nunca pasó por el CI de `develop`. La resolución con `git log -1 -- prueba-3/` dependía del historial y, por lo tanto, de la estrategia de merge | **Error de diseño (de la IA y mío al aprobarlo):** el CD dependía de que el PR a `main` se mergeara siempre con merge commit, una regla humana fácil de romper (GitHub recuerda la última opción usada). En lugar de reescribir `main` con un force push, **cambié el diseño**: `.github/scripts/resolve-prueba3-image.sh` busca en `develop` el commit cuyo árbol de `prueba-3/` es idéntico al de `main` y despliega esa imagen. Así el deploy queda atado al contenido y no a cómo se mergeó. Lo probé localmente contra `main` antes de pushear. **Además:** el squash dejó a `develop` y `main` con historiales divergentes y el siguiente PR daba conflicto; verifiqué que el contenido de ambas ramas era idéntico y lo reconcilié con `git merge -s ours origin/main`, que registra la integración sin cambiar archivos. **Segundo fallo:** el script dio `Permission denied` en el runner porque se commiteó desde Windows sin bit de ejecución (modo `100644` en git); ahora los workflows lo invocan con `bash`, igual que `deploy.sh`, para no depender de los permisos del archivo. **Aprendizaje:** una regla de proceso que, si se rompe, rompe el pipeline, conviene reemplazarla por una verificación automática |
| 20 | Demostración del CD (P3) | Probar el flujo completo de punta a punta | Orden de la demo: v1.0.0 a producción, cambio en el `index.html`, v1.1.0, rollback a v1.0.0 y vuelta a v1.1.0 | **Resultado:** staging se actualizó solo al llegar el cambio a `main` (`91dae8e`) mientras producción seguía en `8cae09c`; el release retaggeó la imagen sin rebuild y esperó mi aprobación; el rollback volvió producción a `prueba3-v1.0.0` sin tocar staging. El `deploys.log` del servidor y `docker ps` confirmaron los tres deploys y los dos ambientes *healthy* con imágenes distintas. **Validaciones que se activaron solas:** un rollback con el tag mal tipeado (`pruebav3-v1.0.0`) fue rechazado por la regex antes de tocar el servidor. **Detalle:** después del release, la página de producción mostraba el texto viejo mientras `/version.txt` ya tenía el SHA nuevo; era la caché del navegador (se resolvió con Ctrl+F5) |
| 21 | Revisión del CD (P3) | Revisar el CD implementado y probado con el subagente `devops-reviewer` | Sin bloqueantes, 6 importantes y 10 sugerencias ([docs/reviews/prueba-3-cd-review-1.md](reviews/prueba-3-cd-review-1.md)). Los dos más serios: el rollback por tag podía fallar con una imagen sana si `develop` volvía a un contenido anterior (I1), y el script podía devolver un commit de `main` sin imagen al seguir el lado de `main` en un merge (I2) | **Apliqué:** la versión esperada del rollback se lee de la propia imagen (I1); `--first-parent` (I2); reintentos en lugar de documentar "esperar al CI", por la misma lección del squash (I3); release idempotente cuando el tag apunta a la misma imagen (I4); pasos faltantes para replicar el entorno (I6); validación de argumentos en `deploy.sh` (S1); `env:` en lugar de interpolar el input (S2), porque el README afirmaba eso; concurrencia de staging (S3); `--pull missing` en el rollback automático (S4); `umask 077` (S8). **Documenté:** que el rollback es solo de imagen (I5), el corte de unos segundos, las imágenes viejas, los parches del sistema operativo y el ruleset de tags (S5, S6, S9, S10). **No apliqué:** `EC2_HOST` como variable (S7), porque la IP ya es pública. **Verificación posterior (Claude Code):** dos de los cambios aplicados no funcionaban. En I4, la comparación del contenido crudo de los manifests nunca coincidía, porque `imagetools create` envuelve el manifest en un índice OCI; se verificó contra Docker Hub y pasó a buscar el digest del manifest dentro del índice, con `pipefail`. En S1, validar en `deploy.sh` llegaba tarde, porque el shell remoto interpreta los argumentos antes de ejecutar el script; la validación pasó al runner, antes del `ssh`. También se corrigió un dato del README (el tamaño de las imágenes viejas) con la medición real. **Aprendizaje:** un cambio aplicado no es un hallazgo resuelto hasta verificarlo contra el sistema real |
| 22 | Prueba 2 en la EC2 | Desplegar la Prueba 2 en la misma EC2 de la Prueba 3. Propuse pasar las imágenes en un `.tar.gz` por SSH, o agrandar la instancia | No agrandar la instancia: solo hace falta más RAM para buildear en el servidor, y eso se evita. Publicar las imágenes en Docker Hub con el SHA como tag (mismo principio de la Prueba 3) y elegir la imagen con una variable en el mismo compose | **Acepté** el registry sobre `docker save` por trazabilidad y reproducibilidad, y propuse publicar también `latest` para no lidiar con el SHA largo; quedó el SHA para desplegar y lo copia la terminal, no se tipea. **Decisión de seguridad mía:** el puerto 3000 restringido a mi IP y no abierto a internet, porque la app tiene un usuario de prueba con credenciales públicas en el README. El `.env` de producción se genera fuera del repo con `openssl rand`. Un pipeline para estas imágenes queda como mejora |
| 23 | Kubernetes con kind (P2, desafío adicional) | Implementar el desafío de Kubernetes. No conocía Kubernetes, así que la implementación fue de la IA y mi trabajo fue entender la estructura, ejecutarla y validarla | Cluster kind de un nodo, StatefulSet para Postgres, Job para las migraciones, Deployments de backend y frontend con dos réplicas, Ingress, Secret creado desde el `.env` y un `up.sh` que levanta todo con un comando. La IA verificó antes de escribir que ingress-nginx fue retirado por el proyecto Kubernetes en marzo de 2026 y propuso Contour, mantenido por la CNCF, con versión fijada | **Acepté** el diseño después de que me explicara cada pieza. **Primer intento fallido:** el cluster no arrancaba (kubeadm terminaba con *connection refused*); la causa estaba en una advertencia del log: Docker Desktop corría con cgroup v1, que las versiones recientes de Kubernetes ya no soportan. En lugar de bajar a una versión de Kubernetes sin soporte, pasé WSL2 a cgroup v2 (`.wslconfig`) y sumamos un chequeo en `up.sh` que lo detecta antes de crear el cluster, más el requisito en el README. **Segundo intento:** levantó y el login funcionó en `localhost:8081`. **Revisión con el `devops-reviewer`** ([docs/reviews/prueba-2-k8s-review-1.md](reviews/prueba-2-k8s-review-1.md)): 1 bloqueante (los scripts sin permiso de ejecución en git, invisible en Windows), 7 importantes y 7 sugerencias, sin objeciones a las decisiones de diseño. Apliqué el bloqueante, los importantes salvo el Ingress por servicio (lo documenté: el backend se publica a través de nginx y la base no se expone) y cuatro sugerencias de seguridad y robustez |
| 24 | Demos de validaciones (P3) | Mostrar que las validaciones del pipeline realmente frenan lo que tienen que frenar (lo sugirió una revisión externa) | Romper una cosa por vez sin ensuciar el historial: tres PRs de ramas `test/*` que se cierran sin mergear (imagen base `latest`, versión fija, variable sin comillas), un tag de release mal formado que se borra después, y un rollback a `latest` lanzado a mano | **Acepté** las cinco demos y verifiqué cada run con la API de GitHub: cada una falló en el paso esperado y los pasos siguientes quedaron sin correr. Las documenté en la sección *Validaciones* del README de la Prueba 3 con el link a cada run. **Detalle:** el run del rollback fallido del 8 de diciembre no aparecía en el historial porque lo había relanzado con *Re-run*, y GitHub reemplaza el resultado; lo repetí con `latest` y lo dejé en rojo |
| 25 | Revisión integral antes de la entrega | Una última pasada sobre todo el repositorio con ojos de evaluador: consistencia entre los README, links, secretos y que lo documentado coincida con lo que pasó | Revisión con el `devops-reviewer` ([docs/reviews/integral-review-1.md](reviews/integral-review-1.md)): sin bloqueantes, 4 importantes y 13 detalles. Los importantes: el tag `prueba3-v1.2` seguía publicado aunque el README decía que se había borrado, el PDF de costos mostraba 157 USD sin aclarar que el NAT se sumaba aparte, los README del template de la Prueba 2 podían confundirse con instrucciones de esta entrega y la síntesis de prompts del README principal era muy escueta | **Apliqué** los cuatro importantes y los detalles salvo uno (la redundancia entre READMEs, que dejé porque cada README se lee por separado). Borré el tag del remoto y corregí la descripción de las validaciones: no todas fueron PRs de ramas `test/*`, una fue un tag y otra un `workflow_dispatch` |

## Prompts

### Prompts textuales

Además de los prompts de cada pedido, dos archivos del repositorio funcionan como prompts de sistema: [`CLAUDE.md`](../CLAUDE.md), que Claude Code carga en cada sesión con las reglas del proyecto, y [`.claude/agents/devops-reviewer.md`](../.claude/agents/devops-reviewer.md), que define el rol, las reglas, el checklist y el formato de respuesta del subagente revisor.

#### Invocación del devops-reviewer (revisión 1 de la Prueba 2)

```text
Usá el subagente devops-reviewer para revisar mi solución de la Prueba 2 (carpeta prueba-2/).

Contexto:
- La consigna está en prueba-tecnica.pdf, sección "Prueba 2 — Deployment Django + React.js".
- Me postulo para junior: revisá contra los requisitos base. El desafío adicional de Kubernetes todavía no está hecho, no lo marques como faltante.
- Mis decisiones están registradas y justificadas en prueba-2/README.md y docs/ai-usage.md. Si no estás de acuerdo con alguna, decilo y explicá por qué.

Validá especialmente:
- Los Dockerfiles del backend y del frontend.
- El docker-compose.yml (corré `docker compose config` desde prueba-2/ para validarlo).
- El nginx.conf y el entrypoint.sh.

Respondé con tu formato de revisión.
```

Claude Code le reenvió este pedido al subagente con tres agregados: verificar que las variables del compose coincidan con las que leen Django y el frontend, avisar si `hadolint` u otra herramienta no estaba instalada en lugar de saltear el chequeo, y citar archivo:línea en cada observación.

#### Aplicación de las decisiones sobre la revisión 1

```text
Aplicá estas decisiones sobre la revisión del devops-reviewer de la Prueba 2.

0. Guardá la revisión completa en docs/reviews/prueba-2-review-1.md, tal cual, salvo la sección "Preguntas de entrevista", que reemplazás por la nota: "Sección movida a mis notas personales de estudio."

Aplicar:
- B1: el README va en la raíz, común a las 3 pruebas, con una sección por prueba. Mové a la sección "Prueba 2" el contenido de prueba-2/README.md (variables y versiones) y después borrá ese archivo. Completá la sección con: cómo levantarlo en local (cp .env.example .env, docker compose up --build, cómo verificar y el usuario test@admin.com / 12345678), cómo desplegarlo en AWS (ECR, ECS Fargate, RDS, Secrets Manager, ALB) y la justificación: un proceso por contenedor en vez de supervisor, gunicorn, nginx como reverse proxy, healthchecks en vez del loop de nc, y por qué se sacaron flush y makemigrations.
- B2: sección "Uso de IA" en el README raíz que linkee docs/ai-usage.md y docs/reviews/, y declare las herramientas y MCPs usados.
- I1: borrar el API_SERVER duplicado dentro de CONFIG en constant.js.
- I2: corregir en ai-usage.md lo de "único cambio a la app": es el único cambio al código fuente; además se modificaron requirements.txt (gunicorn, psycopg2 2.9.9) y entrypoint.sh. Justificar psycopg2 en el README.
- I4: healthcheck del backend con un one-liner de Python que abra un socket a localhost:8000 (la imagen no tiene curl), y el frontend con depends_on service_healthy.
- I5: agregar .env* al .dockerignore del frontend.
- I6: sacar --chown=app:app del COPY del backend.
- S1 (b): en el compose, mapear SQL_DATABASE, SQL_USER y SQL_PASSWORD desde POSTGRES_* y sacarlos del .env.example. Corregir en el README la justificación de "una sola fuente de verdad".
- S2: pg_isready con -h localhost.
- S3: ${VAR:?mensaje} en las variables obligatorias del compose.
- S7: sacar "backend" de DJANGO_ALLOWED_HOSTS.

Solo documentar en el README:
- I3: loaddata corre en cada arranque. Aceptable para la prueba, no para un ambiente real.
- S5: pytest-django queda en la imagen de producción. Deuda técnica.
- Dependencias del frontend sin uso: eslintrc (nombre parecido al oficial @eslint/eslintrc, arrastra ESLint 4), jquery, react-nvd3 y styled-components. El multi-stage evita que lleguen a la imagen final. Recomendar su eliminación al equipo de desarrollo.

No aplicar:
- S4: re-resolución de DNS en nginx. Es sobreingeniería para esta prueba.

Agregá una entrada a docs/ai-usage.md con estas decisiones y su porqué. No hagas commit: lo reviso yo antes.
```

#### Revisión del CD de la Prueba 3

```text
Usá el subagente devops-reviewer para revisar el CD de la Prueba 3, que ya está implementado, desplegado y probado de punta a punta.

Alcance: los workflows prueba-3-deploy.yml (reutilizable), prueba-3-staging.yml, prueba-3-release.yml y prueba-3-rollback.yml; .github/scripts/resolve-prueba3-image.sh; prueba-3/deploy.sh y prueba-3/docker-compose.yml; los cambios en prueba-3-ci.yml; y la sección de la Prueba 3 del README.

Revisalo contra la consigna (pipeline disparado por cambios en el index.html que buildee y actualice el servicio; staging, producción por tag, tags únicos y rollback), contra CLAUDE.md y contra la revisión anterior del CI, para verificar que los puntos marcados "para el CD" quedaron resueltos.

Decisiones ya tomadas (cuestionalas solo si ves un problema concreto): resolución de la imagen por contenido, SSH nativo en lugar de appleboy/ssh-action, una sola EC2 con el puerto 22 abierto y el usuario deploy en el grupo docker, documentados como trade-offs.

Prioridades: bugs que rompan un deploy o un rollback, seguridad, casos borde de deploy.sh y del script de resolución, y si el README alcanza para replicar el entorno en una máquina limpia.

No modifiques archivos. Guardá la revisión en docs/reviews/prueba-3-cd-review-1.md.
```

#### Verificación de las correcciones (Claude Code)

```text
Ya decidí y apliqué los hallazgos de la revisión del CD. Los cambios están sin commitear. Necesito que:
1. Revises el diff contra cada hallazgo y me confirmes que cada uno quedó resuelto como dice la tabla de estado, o me marques lo que no.
2. Corras shellcheck sobre los scripts y actionlint sobre los workflows.
3. Me digas si alguno de los cambios introduce un problema nuevo: en particular el bucle de reintento de staging, la comparación de manifests en el release y la validación de argumentos en deploy.sh.
No modifiques archivos ni commitees: solo reportá.
```

Esta verificación encontró que dos de las correcciones aplicadas no funcionaban (entrada 21).

#### Revisión de Kubernetes

```text
Usá el subagente devops-reviewer para revisar el desafío adicional de Kubernetes de la Prueba 2.

Contexto: no tengo experiencia práctica con Kubernetes. Lo implementé con Claude para cumplir la parte opcional de la consigna; mi trabajo fue entender la estructura, ejecutarlo y validarlo. Ya lo levanté localmente y el login funciona. Quiero una revisión aunque no apliquemos todo: me sirve para entender qué está bien, qué está mal y qué me pueden preguntar en la entrevista.

Revisalo contra la consigna (manifests de Deployment, Service e Ingress; que se levante siguiendo el README sin pasos manuales; explicación de la estructura y del manejo de secretos en un ambiente real) y contra CLAUDE.md. Prioridades: errores que impidan levantarlo en una máquina limpia, seguridad, malas prácticas y si el README alcanza para alguien que nunca usó kind. Incluí una lista de conceptos que debería poder explicar.

No modifiques archivos. Guardá la revisión en docs/reviews/prueba-2-k8s-review-1.md.
```

### Síntesis de la conversación iterativa con Claude (claude.ai)

| Etapa | Qué pedí (síntesis) | Qué hice con la respuesta |
|---|---|---|
| Análisis inicial | Comparar mi solución de la postulación anterior con la consigna nueva y marcar errores y faltantes | Decidí rehacer el repo desde cero, usando la solución anterior como base teórica |
| Flujo de trabajo con IA | Cómo usar IA para que se note el criterio | Definí un subagente revisor que no escribe código y reglas de proyecto en CLAUDE.md |
| Variables de entorno | Qué variables lee la app y cómo organizarlas | Unifiqué en un .env con .env.example versionado y eliminé .env.postgres |
| Dockerfile del backend | Dockerfile multi-stage con gunicorn y usuario no root | Lo probé; el build falló por libc6-dev y lo diagnostiqué con el log |
| Frontend | Cómo servir React en producción y conectarlo con el backend | Acepté nginx como servidor estático y reverse proxy; verifiqué el login desde la interfaz |
| Alcance | Si sumaba agregar Swagger | Lo descarté por estar fuera de la consigna |
| Versiones | Por qué esas versiones de Postgres, Node y nginx, verificadas en las fuentes oficiales | Detecté que las propuestas estaban desactualizadas y definí un criterio de versiones |
| Node 24 | Probar Node 24 (Active LTS) | Falló npm ci por el lockfile; volví a Node 22 sin regenerar el lockfile |
| Dependencias | Revisar una dependencia del frontend que recordaba como sospechosa | Encontré eslintrc y otras tres sin uso; decidí documentarlas en lugar de tocar el lockfile |
| Revisión | Cómo invocar al revisor y qué hacer con su devolución | Analicé cada hallazgo y decidí cuáles aplicar, documentar o descartar |
| Plan de la Prueba 3 | Cómo encarar el CI/CD antes de escribir código, tomando como referencia el pipeline de un proyecto propio | Lo pasé por el revisor antes de implementar y decidí dejar el CD y el merge a `main` para el final |
| CI de la Prueba 3 | Workflow con lint, build, smoke test y push a Docker Hub, probado con `act` | `act` encontró dos problemas del smoke test antes de pushear; en GitHub diagnostiqué la variable de Docker Hub cargada como secreto |
| Prueba 1 | Arquitectura en AWS partiendo de mi diagrama anterior y sus correcciones, y parámetros para la Pricing Calculator | Pregunté por cada componente, cargué yo la estimación y corregí errores de carga; pedí justificar cada línea en texto |
| Servidor del CD | Paso a paso para crear la EC2 (seguridad, claves, Docker, usuario de deploy) | La cuenta de AWS quedó bloqueada por verificación; diagnosticamos la causa con los mails de AWS y rehice el servidor en una cuenta nueva con budget |
| CD de la Prueba 3 | Workflows de staging, release y rollback, y script de deploy | Probé la demo completa (v1.0.0, cambio en el `index.html`, v1.1.0 y rollback); diagnosticamos el fallo del primer deploy y cambiamos el diseño a resolución por contenido |
| Documentación | Un README por prueba y la corrección de la explicación de las migraciones | Lo pidió una revisión externa; reorganicé sin cambiar el contenido de fondo |
| Prueba 2 en la nube | Desplegar la Prueba 2 en la EC2 | Propuse pasar las imágenes en un `.tar.gz`; elegimos Docker Hub y restringí el puerto a mi IP por las credenciales públicas del usuario de prueba |
| Kubernetes | Implementar el desafío adicional sin experiencia previa, y entender cada pieza | Lo ejecuté, diagnostiqué el fallo por cgroup v1 en mi Docker Desktop y lo pasé por el revisor |
| Preparación | Un documento de estudio con las justificaciones, preguntas probables y el guion de la defensa | Notas personales, fuera del repositorio |

## Conceptos aplicados

**Prueba 2 (Docker):**

- **Builds multi-stage:** las herramientas de compilación (gcc, Node) quedan en la etapa de build y no llegan a la imagen final.
- **Caché de capas de Docker:** las dependencias se copian e instalan antes que el código, así un cambio de código no reinstala todo.
- **Contenedores sin root:** el backend corre como `app` y el frontend con `nginx-unprivileged`.
- **Un proceso por contenedor:** escalado, logs y reinicios independientes, en lugar de supervisor.
- **Servidor WSGI de producción:** gunicorn con varios workers en lugar de `runserver`.
- **`exec` y PID 1:** el entrypoint termina con `exec "$@"` para que gunicorn reciba las señales de apagado.
- **Healthchecks y orden de arranque:** `depends_on` con `condition: service_healthy` en lugar de loops de `sleep`.
- **Red interna de Docker y DNS por nombre de servicio:** el backend llega a la base como `db` y nginx al backend como `backend`.
- **Exposición mínima de puertos:** solo el frontend publica un puerto en el host.
- **Reverse proxy y mismo origen:** nginx reenvía `/api/` al backend, así el navegador no necesita CORS.
- **Builds reproducibles:** `npm ci` con lockfile e imágenes y dependencias con versiones fijadas.
- **Mínimo privilegio en variables y archivos:** Postgres recibe solo sus tres variables (no todo el `.env`) y el código queda de root, solo lectura para la app.
- **Secretos fuera del repositorio:** solo se versiona `.env.example`; en la nube, Secrets Manager.
- **Normalización de finales de línea:** `.gitattributes` fuerza LF para que `entrypoint.sh` funcione al clonar en Windows.

**Prueba 1 (AWS):**

- **Alta disponibilidad multi-AZ:** cada capa repartida en dos Availability Zones (ALB, tareas de ECS, RDS Multi-AZ, ElastiCache con réplica y un NAT por zona).
- **Segmentación de red:** subredes públicas, privadas de aplicación y privadas de datos, con Security Groups encadenados.
- **Servicios regionales fuera de la VPC:** DynamoDB y S3 se acceden por VPC Gateway Endpoints, sin pasar por el NAT.
- **Desacople con colas:** SQS con DLQ entre la API y los microservicios externos.
- **Defensa en el borde:** CloudFront como único punto de entrada, WAF y S3 privado con Origin Access Control.
- **Well-Architected y responsabilidad compartida** como marco para justificar las decisiones.
- **Costos y trade-offs:** dimensionar por el pico, identificar los costos fijos de la alta disponibilidad y decidir qué redundancia recortar.

**Prueba 3 (CI/CD):**

- **Build once, deploy many:** se buildea una vez en el CI; staging y producción despliegan la misma imagen, re-etiquetada sin rebuild.
- **Tags inmutables:** cada imagen se identifica por el SHA del commit o por una versión SemVer; `latest` nunca se despliega.
- **Trazabilidad de versiones:** `/version.txt` dentro de la imagen permite saber qué corre en cada ambiente.
- **Pipeline como verificación:** lint (hadolint, shellcheck), smoke test y verificación desde afuera después de cada deploy.
- **Rollback en dos niveles:** automático cuando un deploy no levanta, y manual para volver a una versión anterior.
- **Promoción con aprobación:** GitHub Environments con revisores obligatorios y restricción de ramas y tags.
- **Seguridad del pipeline:** mínimo privilegio en permisos y usuarios, host key verificada, sin actions de terceros con acceso a secretos e inputs sin interpolar para evitar inyección de comandos.
- **Diseño robusto ante el proceso:** reemplazar reglas humanas (cómo mergear, esperar al CI) por verificaciones automáticas.

**Kubernetes:**

- **Estado deseado y reconciliación:** los manifests declaran cómo tiene que estar el cluster y los controladores lo mantienen.
- **Separación de responsabilidades:** migraciones en un Job, base de datos en un StatefulSet y aplicación en Deployments.
- **Probes, requests y limits:** el cluster sabe cuándo un pod está listo, cuándo reiniciarlo y cuántos recursos reservarle.
- **Configuración y secretos como recursos:** ConfigMap y Secret, y su manejo en producción con un gestor de secretos externo.
