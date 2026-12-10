# Prueba 3 — CI/CD

Un cambio en `prueba-3/index.html` (o en cualquier archivo de `prueba-3/`) dispara el build de la imagen y termina actualizando el servicio, primero en staging y, con un release, en producción.

| Ambiente | URL | Cuándo se despliega |
|---|---|---|
| Staging | http://54.236.97.25:8080 ([`/version.txt`](http://54.236.97.25:8080/version.txt)) | Automáticamente con cada push a `main` que toque `prueba-3/` |
| Producción | http://54.236.97.25 ([`/version.txt`](http://54.236.97.25/version.txt)) | Con un tag `prueba3-vX.Y.Z`, previa aprobación manual |

`/version.txt` devuelve el SHA del commit con el que se buildeó la imagen: es la forma de verificar qué versión corre en cada ambiente.

## Flujo completo

```
feat/* ──PR + squash──▶ develop ──PR──▶ main ──tag prueba3-vX.Y.Z──▶ producción
                          │               │                              ▲
                     CI: lint, build,   CD: deploy                 aprobación manual
                     smoke test y push  a staging                  (GitHub Environment)
                     (imagen :SHA)      (misma imagen)             (misma imagen, retag)
```

1. **`feat/*` → `develop`:** el PR corre el CI sin publicar. Al mergear, el CI vuelve a correr y publica la imagen con el SHA del commit.
2. **`develop` → `main`:** despliega staging con la imagen que ya publicó el CI. El servidor nunca buildea.
3. **Tag `prueba3-vX.Y.Z` sobre `main`:** re-etiqueta esa misma imagen con la versión (sin rebuild) y la despliega en producción después de una aprobación.
4. **Rollback:** workflow manual que vuelve cualquier ambiente a un SHA o a un tag anterior.

Es el principio de *build once, deploy many*: la imagen que corre en producción es byte a byte la que se probó en staging.

## Cómo probarlo en local

```bash
cd prueba-3
cp .env.example .env
docker compose up --build
```

Queda en http://localhost:8080 y http://localhost:8080/version.txt devuelve `dev`.

## CI

Workflow: [`.github/workflows/prueba-3-ci.yml`](../.github/workflows/prueba-3-ci.yml).

- **En cada pull request** hacia `develop` o `main`: lint del Dockerfile con hadolint, build de la imagen y smoke test. No publica nada ni usa secretos.
- **En cada push a `develop`:** lo mismo, y además publica la imagen en Docker Hub.

### Tags de la imagen

Cada build publica dos tags:

- **El SHA completo del commit:** es inmutable y es el que usan los ambientes. Permite saber exactamente qué versión corre y volver a una anterior.
- **`latest`:** un atajo para pruebas manuales, que se pisa en cada publicación. Como se publica desde `develop`, **`latest` es lo último integrado en `develop`, no lo que está en producción**: puede contener cambios que todavía no pasaron por staging. Ningún ambiente despliega `latest`.

### Por qué el filtro `paths: prueba-3/**`

El repositorio tiene tres pruebas, y el pipeline solo tiene que correr cuando cambia algo de esta. El filtro incluye toda la carpeta `prueba-3/` y el propio workflow, en lugar de solo el `index.html`, porque un cambio en el `Dockerfile`, en el `docker-compose.yml` o en el workflow también cambia lo que se buildea o cómo se prueba. El costo es que un cambio que no afecta la imagen (por ejemplo, este README o el `.env.example`) también publica una imagen nueva y redespliega staging. Para una imagen de este tamaño es preferible eso a que un cambio relevante quede sin buildear.

### Por qué no hay caché de build ni digest fijo

- **Caché de build:** la imagen tiene dos capas propias, la copia del `index.html` y la generación de `version.txt`, y las dos cambian en cada build. Una caché (por ejemplo `cache-from: type=gha`) no ahorraría tiempo y sumaría configuración. En una imagen con dependencias, como el backend de la Prueba 2, sí convendría.
- **Digest fijo:** la base está fijada como `nginxinc/nginx-unprivileged:1.30-alpine`, que recibe los parches de seguridad de la rama 1.30 sin cambios de versión menor. Fijarla por digest (`@sha256:...`) haría el build totalmente reproducible, pero obliga a actualizar el digest a mano o con Dependabot para recibir esos parches. Para esta prueba se priorizó recibir los parches con un tag de versión menor fijada, el mismo criterio que en la Prueba 2.

## CD

Workflows:

| Workflow | Disparador | Qué hace |
|---|---|---|
| [`prueba-3-staging.yml`](../.github/workflows/prueba-3-staging.yml) | Push a `main` (o manual desde `main`) | Resuelve la imagen y despliega staging |
| [`prueba-3-release.yml`](../.github/workflows/prueba-3-release.yml) | Tag `prueba3-vX.Y.Z` | Valida el tag, re-etiqueta la imagen y despliega producción con aprobación |
| [`prueba-3-rollback.yml`](../.github/workflows/prueba-3-rollback.yml) | Manual (`workflow_dispatch`) | Despliega en el ambiente elegido un SHA o un tag anterior |
| [`prueba-3-deploy.yml`](../.github/workflows/prueba-3-deploy.yml) | Reutilizable (`workflow_call`) | El deploy en sí: lo usan los tres anteriores |

### Cómo se resuelve la imagen a desplegar

El CI publica imágenes solo desde `develop`, etiquetadas con el SHA de cada commit. El commit de `main` tiene otro SHA, así que el deploy no lo puede usar directamente. El script [`.github/scripts/resolve-prueba3-image.sh`](../.github/scripts/resolve-prueba3-image.sh) busca en `develop` el commit cuyo `prueba-3/` es **idéntico en contenido** al de la ref a desplegar y devuelve su SHA. Antes de desplegar se verifica que esa imagen exista en Docker Hub. Si se mergeó a `main` antes de que terminara el CI de `develop`, staging espera hasta 5 minutos a que la imagen se publique en lugar de fallar.

Se resuelve por contenido y no por historial para que el deploy no dependa de cómo se mergeó el PR a `main` (merge commit, squash o rebase). La primera versión usaba `git log -1 -- prueba-3/` y falló justamente cuando un PR a `main` entró con squash (ver la entrada 19 de [`docs/ai-usage.md`](../docs/ai-usage.md)).

### Qué hace un deploy

El workflow reutilizable se conecta por SSH a la EC2 con el usuario `deploy`, copia `docker-compose.yml` y [`deploy.sh`](deploy.sh) a la carpeta del ambiente (`/opt/prueba3/staging` o `/opt/prueba3/production`) y ejecuta el script, que:

1. Escribe el `.env` del ambiente (imagen, tag, puerto y nombre del proyecto de compose).
2. Ejecuta `docker compose up -d --no-build --pull always --wait`: baja la imagen, nunca buildea en el servidor y espera a que el healthcheck dé `healthy`.
3. Verifica que `/version.txt` devuelva el SHA esperado.
4. **Si algo falla, vuelve automáticamente a la versión anterior** y termina con error, así el workflow queda en rojo.
5. Registra cada intento en `deploys.log` (`ok`, `failed` o `restored`).

Después, el workflow hace un smoke test **desde afuera** contra la IP pública, que además comprueba el grupo de seguridad y el mapeo de puertos.

Cada ambiente es un proyecto de compose distinto (`prueba3-staging` y `prueba3-production`), con su carpeta, su `.env` y su puerto, así que pueden correr versiones diferentes en el mismo servidor. Los deploys de un mismo ambiente no corren en paralelo (`concurrency` por ambiente) y uno en curso nunca se cancela.

### Release a producción

```bash
git checkout main
git pull
git tag -a prueba3-v1.0.0 -m "Prueba 3 v1.0.0"
git push origin prueba3-v1.0.0
```

El workflow valida que el tag tenga el formato `prueba3-vX.Y.Z` y que apunte a un commit de `main`. Si la versión ya existe en Docker Hub, solo la acepta cuando apunta a la misma imagen: los tags de versión no se sobrescriben, pero un release rechazado en la aprobación o fallido se puede reintentar con *Re-run all jobs*. Después crea el tag de versión sobre la imagen existente con `docker buildx imagetools create`, sin rebuild, y el deploy queda esperando aprobación en *Actions → Review deployments*.

### Rollback

*Actions → Prueba 3 - Rollback → Run workflow* (desde `main`), eligiendo el ambiente y la versión: un SHA completo de 40 caracteres o un tag `prueba3-vX.Y.Z`. La versión se valida con una expresión regular y se pasa al script por variable de entorno, no interpolada, para evitar inyección de comandos. En producción también requiere aprobación.

El SHA esperado se lee del `version.txt` de la propia imagen, que es la fuente de verdad: no depende de cómo esté hoy el historial de `develop`.

Hay dos niveles de rollback: el **automático**, dentro de `deploy.sh`, cuando un deploy nuevo no levanta, y el **manual**, para volver atrás una versión que levantó bien pero tiene un problema funcional. El rollback automático usa la imagen anterior que ya está en el servidor (`--pull missing`), así funciona aunque Docker Hub no responda.

**Limitación:** el rollback cambia la imagen, no el `docker-compose.yml`. Cada deploy copia el compose actual del repositorio, así que un cambio en el compose tiene que ser compatible con las versiones anteriores de la imagen. Si un compose roto hace fallar un deploy, el rollback automático también falla y hay que corregirlo con un nuevo commit.

### Seguridad del pipeline

- **SSH nativo** (`ssh`/`scp`) en lugar de actions de terceros como `appleboy/ssh-action`: la clave privada no pasa por código que no controlo.
- **Host key verificada** (`StrictHostKeyChecking yes` con `known_hosts` cargado desde un secret): si alguien se hace pasar por el servidor, la conexión falla.
- **Usuario `deploy` dedicado**, sin contraseña ni `sudo`, con una clave que solo existe en los secrets de GitHub. La clave de administración es otra.
- **GitHub Environments:** los secrets del servidor están por ambiente; producción exige aprobación manual y solo acepta deploys desde `main` o tags `prueba3-v*`.
- **Inputs no interpolados** en los scripts (`env:`), y `permissions: contents: read` en todos los workflows.
- **Argumentos validados en el runner** antes de mandarlos por SSH: el shell remoto interpreta la línea de comando antes de ejecutar `deploy.sh`, así que la validación tiene que estar del lado que envía.

### Cómo replicar el entorno

**1. Servidor (EC2 `t3.micro`, Ubuntu 24.04 x86_64, región `us-east-1`).**

- Al lanzarla, crear un par de claves de administración (ED25519) para el usuario `ubuntu`. Es distinto de la clave de deploy.
- Grupo de seguridad con entrada desde `0.0.0.0/0` en 22 (SSH, porque los runners de GitHub no tienen IP fija; ver trade-offs), 80 (producción) y 8080 (staging).
- Asignar una Elastic IP y asociarla a la instancia **antes** de cargar los secrets: la IP pública por defecto cambia si la instancia se detiene.

Conectarse con `ssh -i <clave-admin>.pem ubuntu@<elastic-ip>`, pasar a root con `sudo -i` y ejecutar:

```bash
# Swap de 2 GiB: la instancia tiene 1 GiB de RAM
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# Docker desde el repositorio oficial
apt-get update && apt-get install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list
apt-get update && apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Usuario de deploy y carpetas de los ambientes
adduser --disabled-password --gecos "" deploy
usermod -aG docker deploy
mkdir -p /home/deploy/.ssh /opt/prueba3/staging /opt/prueba3/production
echo 'ssh-ed25519 AAAA... github-actions-prueba3' > /home/deploy/.ssh/authorized_keys
chmod 700 /home/deploy/.ssh && chmod 600 /home/deploy/.ssh/authorized_keys
chown -R deploy:deploy /home/deploy/.ssh /opt/prueba3

# SSH solo con clave y sin root
printf 'PasswordAuthentication no\nPermitRootLogin no\n' > /etc/ssh/sshd_config.d/99-hardening.conf
sshd -t && systemctl reload ssh
```

La clave de deploy se genera aparte, sin passphrase porque la usa GitHub Actions: `ssh-keygen -t ed25519 -f craftech-prueba3-deploy -C github-actions-prueba3`.

**2. Docker Hub.** Un repositorio público `miranda-craftech-nginx` (el servidor baja la imagen sin login) y un access token con permiso de escritura. En un fork, el CI tiene que publicar al menos una imagen en ese repositorio (un push a `develop` que toque `prueba-3/`) antes del primer deploy a staging.

**3. GitHub.**

- *Settings → Secrets and variables → Actions*: variable `DOCKERHUB_USERNAME` y secret `DOCKERHUB_TOKEN`.
- *Settings → Environments*: `staging` y `production`, cada uno con estos secrets:

| Secret | Valor |
|---|---|
| `EC2_HOST` | Elastic IP del servidor |
| `EC2_USER` | `deploy` |
| `EC2_SSH_KEY` | Clave privada de deploy completa |
| `EC2_KNOWN_HOSTS` | `<elastic-ip> ssh-ed25519 AAAA...`, la host key del servidor, con la Elastic IP adelante (es la dirección contra la que se verifica). Se obtiene **desde el propio servidor** con `cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub`, no con `ssh-keyscan`, que confiaría en lo que responda la red |

- En `production`: *Required reviewers* y *Deployment branches and tags* limitado a `main` y al patrón de tag `prueba3-v*`. En `staging`: solo `main`.

### Decisiones y trade-offs

- **Una sola EC2 para los dos ambientes:** por costo, para la prueba. En un entorno real staging y producción estarían separados (otra instancia o, mejor, otra cuenta), para que un problema en staging no afecte a producción.
- **Puerto 22 abierto a internet:** los runners de GitHub no tienen IP fija. Se compensa con autenticación solo por clave, root deshabilitado y host key verificada. Las alternativas sin puerto abierto son SSM Session Manager, un runner self-hosted o EC2 Instance Connect.
- **El usuario `deploy` está en el grupo `docker`,** que en la práctica equivale a root en el host. Se acepta porque no tiene contraseña ni `sudo` y su clave solo vive en GitHub. La alternativa más estricta es Docker rootless.
- **Deploy por SSH en lugar de ECS:** el pipeline queda visible y explicable, y entra en una instancia chica. En la arquitectura de la Prueba 1, el mismo flujo actualizaría la *task definition* del servicio de ECS en lugar de conectarse por SSH.
- **Sin HTTPS:** no hay dominio. En producción iría detrás de un ALB o CloudFront con un certificado de ACM.
- **Unos segundos de corte por deploy:** compose recrea el contenedor sobre el mismo puerto. Un esquema blue/green lo evitaría, pero es sobreingeniería para un servidor único.
- **Las imágenes viejas quedan en el servidor:** `docker image prune -f` solo borra las que no tienen tag. Ocupan casi nada, porque comparten las capas base y cada versión suma menos de 1 KB propio, y aceleran un rollback.
- **Parches del sistema operativo:** en el modelo de responsabilidad compartida le tocan al cliente. Ubuntu trae `unattended-upgrades` activado para las actualizaciones de seguridad; en un entorno real se sumaría un proceso de parches y reinicios programados.
- **Quién puede crear releases:** cualquiera con permiso de escritura puede pushear un tag `prueba3-v*`. Con un solo autor no hace falta más; en un equipo se agregaría un ruleset de tags, además de la aprobación de producción que ya existe.
- **CD pull-based (por ejemplo, Watchtower) descartado:** sigue un tag móvil (`latest`), lo que choca con desplegar cada ambiente por un SHA conocido y con la aprobación manual de producción.

## Validaciones: el pipeline en rojo

Un pipeline que nunca falla no demuestra nada. Para comprobar que cada validación frena lo que tiene que frenar, se rompió a propósito una cosa por vez. Las tres primeras se hicieron en pull requests de ramas `test/*` que se cerraron sin mergear; la cuarta, pusheando un tag `prueba3-v1.2` que se borró después; y la quinta, lanzando el rollback a mano (`workflow_dispatch`). Los runs quedan en el historial de Actions, pero nada de eso llegó a `develop`, a `main` ni a Docker Hub.

| Qué se rompió | Qué lo detectó | Resultado | Run |
|---|---|---|---|
| Imagen base con tag `latest` en el Dockerfile | hadolint (regla DL3007) | Falla el lint; el build no llega a correr | [48656329583](https://github.com/MirandaGonzalo/devops-technical-interview/actions/runs/48656329583) |
| `version.txt` con un valor fijo en lugar del SHA | Smoke test | El lint y el build pasan, pero la imagen no hace lo que debe y no se publica | [48656941973](https://github.com/MirandaGonzalo/devops-technical-interview/actions/runs/48656941973) |
| Una variable sin comillas en `deploy.sh` | shellcheck (regla SC2086) | Falla el lint; el script que corre en el servidor también se revisa | [48657350189](https://github.com/MirandaGonzalo/devops-technical-interview/actions/runs/48657350189) |
| Tag de release `prueba3-v1.2`, sin el número de parche | Validación del formato del tag | Falla antes del retag; producción no se toca ni se pide aprobación | [48657556348](https://github.com/MirandaGonzalo/devops-technical-interview/actions/runs/48657556348) |
| Rollback a `latest` | Validación del input del rollback | Falla antes de tocar el servidor: `latest` nunca se despliega | [48657792432](https://github.com/MirandaGonzalo/devops-technical-interview/actions/runs/48657792432) |

El caso más interesante es el del smoke test: el Dockerfile es válido y la imagen buildea, pero no sirve la versión correcta, y el pipeline lo detecta antes de publicarla. Sin ese paso, una imagen rota habría llegado a Docker Hub y de ahí a staging.

---

[← Volver al README principal](../README.md)
