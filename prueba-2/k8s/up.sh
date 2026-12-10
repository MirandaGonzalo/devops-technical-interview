#!/usr/bin/env bash
# Levanta la Prueba 2 en un cluster local de kind, de punta a punta.
# Requisitos: Docker corriendo, kind y kubectl. Uso: ./up.sh (desde cualquier carpeta).
set -euo pipefail

CLUSTER=craftech
NAMESPACE=craftech
CONTOUR_VERSION=v1.33.8
HOST_PORT=8081

cd "$(dirname "$0")"
ENV_FILE=../.env

for tool in docker kind kubectl; do
  if ! command -v "$tool" > /dev/null; then
    echo "Falta '$tool' en el PATH. Ver los requisitos en prueba-2/README.md." >&2
    exit 1
  fi
done

if ! docker info > /dev/null 2>&1; then
  echo "Docker no responde: abrí Docker Desktop (o iniciá el servicio) y volvé a correr el script." >&2
  exit 1
fi

# Las versiones recientes de Kubernetes no arrancan sobre cgroup v1: el apiserver nunca levanta.
if [ "$(docker info --format '{{.CgroupVersion}}')" != "2" ]; then
  echo "Docker está usando cgroup v1 y Kubernetes necesita cgroup v2." >&2
  echo "En Docker Desktop con WSL2: agregar 'kernelCommandLine = cgroup_no_v1=all' en la" >&2
  echo "sección [wsl2] de %UserProfile%\.wslconfig, correr 'wsl --shutdown' y reabrir Docker." >&2
  exit 1
fi

if [ ! -f "$ENV_FILE" ]; then
  echo "No existe prueba-2/.env. Crealo con: cp prueba-2/.env.example prueba-2/.env" >&2
  exit 1
fi

# Lee una variable del .env sin ejecutarlo (DJANGO_ALLOWED_HOSTS tiene espacios)
env_value() {
  local value
  value=$(sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1 | tr -d '\r')
  if [ -z "$value" ]; then
    echo "Falta $1 en prueba-2/.env" >&2
    exit 1
  fi
  printf '%s' "$value"
}
POSTGRES_USER=$(env_value POSTGRES_USER)
POSTGRES_PASSWORD=$(env_value POSTGRES_PASSWORD)
SECRET_KEY=$(env_value SECRET_KEY)

echo "==> 1/7 Cluster kind '$CLUSTER'"
if grep -qx "$CLUSTER" <<< "$(kind get clusters 2> /dev/null)"; then
  echo "    Ya existe, se reutiliza"
else
  kind create cluster --config kind-config.yaml
fi
kubectl config use-context "kind-$CLUSTER" > /dev/null

echo "==> 2/7 Ingress controller: Contour $CONTOUR_VERSION"
kubectl apply -f "https://raw.githubusercontent.com/projectcontour/contour/$CONTOUR_VERSION/examples/render/contour.yaml" > /dev/null
kubectl -n projectcontour rollout status deployment/contour --timeout=300s
kubectl -n projectcontour rollout status daemonset/envoy --timeout=300s

echo "==> 3/7 Build de las imágenes y carga en el cluster"
docker build -t craftech-backend:local ../backend
docker build -t craftech-frontend:local ../frontend
kind load docker-image craftech-backend:local craftech-frontend:local --name "$CLUSTER"

echo "==> 4/7 Namespace, configuración y secretos"
kubectl apply -f namespace.yaml -f configmap.yaml
kubectl -n "$NAMESPACE" create secret generic app-secrets \
  --from-literal=POSTGRES_USER="$POSTGRES_USER" \
  --from-literal=POSTGRES_PASSWORD="$POSTGRES_PASSWORD" \
  --from-literal=SECRET_KEY="$SECRET_KEY" \
  --dry-run=client -o yaml | kubectl apply --server-side -f -

echo "==> 5/7 Postgres"
kubectl apply -f postgres.yaml
kubectl -n "$NAMESPACE" rollout status statefulset/db --timeout=300s

echo "==> 6/7 Migraciones (Job)"
kubectl -n "$NAMESPACE" delete job migrate --ignore-not-found
kubectl apply -f migrate-job.yaml
# Espera a que el Job termine bien o falle, sin esperar el timeout completo si falla
JOB_STATUS=""
for _ in $(seq 1 60); do
  if [ "$(kubectl -n "$NAMESPACE" get job migrate -o jsonpath='{.status.succeeded}')" = "1" ]; then
    JOB_STATUS=ok
    break
  fi
  if [ "$(kubectl -n "$NAMESPACE" get job migrate -o jsonpath='{.status.conditions[?(@.type=="Failed")].status}')" = "True" ]; then
    JOB_STATUS=failed
    break
  fi
  sleep 5
done
if [ "$JOB_STATUS" != ok ]; then
  echo "Las migraciones fallaron o no terminaron en 5 minutos. Logs del Job:" >&2
  kubectl -n "$NAMESPACE" logs job/migrate --tail=50 >&2 || true
  exit 1
fi

echo "==> 7/7 Backend, frontend e Ingress"
kubectl apply -f backend.yaml -f frontend.yaml -f ingress.yaml
# Si las imágenes cambiaron, recrea los pods para que tomen la versión recién cargada
kubectl -n "$NAMESPACE" rollout restart deployment/backend deployment/frontend > /dev/null
kubectl -n "$NAMESPACE" rollout status deployment/backend --timeout=300s
kubectl -n "$NAMESPACE" rollout status deployment/frontend --timeout=300s

echo
kubectl -n "$NAMESPACE" get pods,svc,ingress
echo
echo "Listo: http://localhost:$HOST_PORT (usuario test@admin.com / 12345678)"
