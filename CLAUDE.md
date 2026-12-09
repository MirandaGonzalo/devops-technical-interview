# Contexto del proyecto

Prueba técnica DevOps de Craftech (perfil junior). Un único repositorio con tres pruebas:

- `prueba-1/` — Diagrama de red en AWS + descripción + estimación de costos.
- `prueba-2/` — Deployment dockerizado de Django (backend) + React (frontend) con un único `docker-compose.yml`, y manifests de Kubernetes para kind.
- `prueba-3/` — nginx dockerizado + pipeline CI/CD en GitHub Actions con staging, production y rollback.

El autor es Gonzalo Miranda (AWS Certified Cloud Practitioner). Las decisiones de arquitectura las toma él; la IA propone, explica y revisa.

## Cómo trabajar en este repo

- **No tomar decisiones de arquitectura sin consultar.** Si hay más de una opción razonable, presentarlas con sus trade-offs y esperar la elección.
- **Explicar el concepto detrás de cada cambio** (por qué multi-stage, por qué healthcheck, etc.). El autor tiene que poder defender todo en una entrevista.
- **Cambios chicos y revisables.** Un commit por unidad lógica, mensajes en formato Conventional Commits (`feat:`, `fix:`, `docs:`, `ci:`, `chore:`).
- **Flujo de ramas.** Se trabaja en ramas `feat/*` que entran a `develop` por PR con squash merge (los commits de prueba no quedan en el historial). `develop` integra y publica imágenes en Docker Hub; `main` despliega a staging. `main` recibe `develop` por PR. El deploy no usa el SHA de `main`: busca en `develop` el commit cuyo `prueba-3/` es idéntico al de `main` (`.github/scripts/resolve-prueba3-image.sh`) y despliega esa imagen, que ya fue publicada por el CI. Así no depende de si el PR a `main` se mergeó con merge commit o con squash. Los tags `prueba3-v*` despliegan a producción.
- Documentación en español.

## Reglas técnicas

- Nunca commitear secretos ni archivos `.env` reales: solo `.env.example` con valores de ejemplo.
- Nunca usar `latest` como único tag de imagen; versionar con commit SHA o tag semántico.
- Fijar versiones de imágenes base (`python:3.9-slim`, no `python`).
- Preferir imágenes mínimas y builds multi-stage; los contenedores no corren como root cuando sea posible.
- Servidores de producción, no de desarrollo (gunicorn en lugar de `runserver`, build estático de React servido por nginx en lugar de `npm start`).
- Esperar dependencias con `healthcheck` + `depends_on: condition: service_healthy`, no con loops de `sleep`.
- No exponer puertos de servicios internos (ej. Postgres) al host salvo que haga falta.
- Toda instrucción del README tiene que poder ejecutarse en una máquina limpia sin pasos manuales ocultos.

## Uso de IA

Cada interacción relevante con IA se registra en `docs/ai-usage.md`: qué se pidió, qué propuso la IA, qué se aceptó, qué se descartó y por qué.
