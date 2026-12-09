#!/usr/bin/env bash
# Despliega una imagen ya publicada en Docker Hub. Corre en el servidor.
# Uso: deploy.sh <staging|production> <imagen> <tag> <versión esperada>
set -euo pipefail

if [ "$#" -ne 4 ]; then
  echo "Uso: $0 <staging|production> <imagen> <tag> <versión esperada>"
  exit 1
fi

ENVIRONMENT="$1"
IMAGE_NAME="$2"
IMAGE_TAG="$3"
EXPECTED_VERSION="$4"

# Los argumentos ya se validan en el runner antes del ssh (prueba-3-deploy.yml). Acá se
# repite para que nada inesperado termine escrito en el .env, por ejemplo un salto de línea.
if [[ ! "$IMAGE_NAME" =~ ^[a-z0-9._-]+/[a-z0-9._-]+$ ]]; then
  echo "Imagen inválida: $IMAGE_NAME"
  exit 1
fi
if [[ ! "$IMAGE_TAG" =~ ^([0-9a-f]{40}|prueba3-v[0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
  echo "Tag inválido: $IMAGE_TAG"
  exit 1
fi
if [[ ! "$EXPECTED_VERSION" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Versión esperada inválida: $EXPECTED_VERSION"
  exit 1
fi

case "$ENVIRONMENT" in
  staging) HOST_PORT=8080 ;;
  production) HOST_PORT=80 ;;
  *)
    echo "Ambiente inválido: $ENVIRONMENT"
    exit 1
    ;;
esac

cd "/opt/prueba3/$ENVIRONMENT"

write_env() {
  cat > .env <<ENV
IMAGE_NAME=$IMAGE_NAME
IMAGE_TAG=$1
HOST_PORT=$HOST_PORT
DEPLOY_ENV=$ENVIRONMENT
ENV
}

# $1: política de pull. El deploy siempre baja la imagen; el rollback usa la que ya
# está en el servidor, así funciona aunque Docker Hub no responda.
start() {
  docker compose up -d --no-build --pull "$1" --wait --wait-timeout 60
}

served_version() {
  curl -fsS --max-time 5 "http://127.0.0.1:$HOST_PORT/version.txt" || true
}

log() {
  echo "$(date -u +%FT%TZ) $1" >> deploys.log
}

PREVIOUS_TAG=""
if [ -f .env ]; then
  PREVIOUS_TAG=$(sed -n 's/^IMAGE_TAG=//p' .env)
fi

echo "Desplegando $IMAGE_NAME:$IMAGE_TAG en $ENVIRONMENT (anterior: ${PREVIOUS_TAG:-ninguna})"
write_env "$IMAGE_TAG"

if start always && [ "$(served_version)" = "$EXPECTED_VERSION" ]; then
  log "$IMAGE_TAG ok"
  docker image prune -f > /dev/null
  echo "Deploy OK: $ENVIRONMENT sirve la versión $EXPECTED_VERSION"
  exit 0
fi

echo "::error::El deploy de $IMAGE_TAG en $ENVIRONMENT falló"
docker compose logs --tail 50 || true
log "$IMAGE_TAG failed"

if [ -n "$PREVIOUS_TAG" ] && [ "$PREVIOUS_TAG" != "$IMAGE_TAG" ]; then
  echo "Rollback automático a $PREVIOUS_TAG"
  write_env "$PREVIOUS_TAG"
  if start missing; then
    log "$PREVIOUS_TAG restored"
  else
    echo "::error::El rollback automático a $PREVIOUS_TAG también falló"
  fi
fi
exit 1
