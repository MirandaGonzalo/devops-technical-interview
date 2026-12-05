# Registro de uso de IA

Herramientas: Claude (claude.ai y Claude Code) con un subagente propio (`.claude/agents/devops-reviewer.md`) y reglas de proyecto (`CLAUDE.md`).

Formato de cada entrada: qué pedí → qué propuso la IA → qué decidí y por qué.

## Decisiones

| # | Tema | Qué pedí | Qué propuso la IA | Qué decidí y por qué |
|---|------|----------|-------------------|----------------------|
| 1 | Enfoque general | Analizar mi solución de una postulación anterior contra la consigna nueva | Lista de errores y gaps por prueba | Rehacer el repo desde cero usando la solución anterior solo como base teórica, para tener un historial limpio |
| 2 | Uso de IA | Cómo usar IA de forma que se note el criterio | Agente que genere todo vs. agente revisor | Agente **revisor** que no escribe código: yo implemento y decido, la IA cuestiona y explica |
| 3 | Versión de Python (P2) | Si usar la última versión de Python disponible en Docker Hub | `python:3.10-slim`: es la más nueva que soporta Django 4.0; slim en lugar de alpine por compatibilidad de `psycopg2` con glibc | Acepté. Python 3.10 ya no tiene soporte, lo dejo documentado como deuda técnica con la recomendación de actualizar Django a una LTS vigente |
| 4 | Variables de entorno (P2) | Qué variables necesita la app y dónde ponerlas | Un único `.env` en `prueba-2/` + `.env.example` versionado, eliminando `backend/.env.postgres` | Acepté, pidiendo que la justificación quede escrita en el README. Saqué `DATABASE=postgres` porque la espera a la base pasa a resolverse con healthcheck |
| 5 | Dockerfile del backend (P2) | Dockerfile multi-stage para Django con gunicorn y usuario no root | Etapa builder con `gcc libpq-dev` y `--no-install-recommends` | El build falló (`limits.h: No such file or directory`). Lo diagnostiqué con el log: `--no-install-recommends` dejaba afuera `libc6-dev`. Lo agregué explícitamente y mantuve el flag para no inflar la imagen |
| 6 | Frontend (P2) | Cómo servir React en producción y conectarlo con el backend | Build multi-stage (node → nginx-unprivileged) y nginx como reverse proxy de `/api/`, cambiando `API_SERVER` a ruta relativa | Acepté: evita CORS, no expone el backend al host y la misma imagen sirve en cualquier dominio. Es el único cambio que hice al código de la app |
| 7 | Alcance (P2) | Si sumaba agregar Swagger con los endpoints | No: es trabajo de desarrollo fuera de la consigna y obliga a tocar dependencias viejas. Alternativa: tabla de endpoints + smoke test | Descarté Swagger. Prefiero un smoke test que verifique el deploy automáticamente |
| 8 | Versiones de imágenes (P2) | Por qué esas versiones de Postgres, Node y nginx | Había propuesto `postgres:16`, `node:22` y `nginx 1.27`, versiones desactualizadas (nginx 1.27 ya no tenía soporte) | Le pedí verificar contra las fuentes oficiales y definí un criterio: última versión estable con soporte que sea compatible con la app. Quedó `postgres:18` (con el nuevo path de volumen de la imagen 18+), `node:24` (LTS) y `nginx 1.30` (stable). Python queda en 3.10 por compatibilidad con Django 4.0 |
| 9 | Node 24 vs lockfile (P2) | Build con `node:24` | `npm ci` falló: el npm de Node 24 exige entradas en el lockfile (`fsevents`) que el `package-lock.json` original de la app no tiene | Volví a `node:22` (LTS en mantenimiento, con soporte hasta abril 2027), con el que el lockfile es válido. No regeneré el lockfile porque cambiaría el árbol de dependencias de la app, y eso es responsabilidad del equipo de desarrollo |
