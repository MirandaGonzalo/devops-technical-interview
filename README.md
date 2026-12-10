# DevOps Interview — Prueba Técnica

> **Importante:** la prueba técnica completa debe ser entregada en un único repositorio.
>
> El enunciado original de cada prueba se encuentra en [`prueba-tecnica.pdf`](prueba-tecnica.pdf).

Cada prueba tiene su propio README con las instrucciones, la justificación de las decisiones y los trade-offs.

| Prueba | Qué contiene | Documentación |
|---|---|---|
| **1 — Diagrama de red en AWS** | Arquitectura en dos zonas de disponibilidad (CloudFront, WAF, ALB, ECS Fargate, RDS Multi-AZ, ElastiCache, DynamoDB, SQS), descripción y estimación de costos con trade-offs | [`prueba-1/README.md`](prueba-1/README.md) |
| **2 — Deployment Django + React.js** | Backend y frontend dockerizados con un único `docker-compose.yml`, instrucciones para levantarlo en local y desplegarlo en AWS, y el desafío adicional en Kubernetes local con kind (`prueba-2/k8s/`) | [`prueba-2/README.md`](prueba-2/README.md) |
| **3 — CI/CD con nginx** | Imagen de nginx y pipeline en GitHub Actions: CI, staging automático, producción por tag con aprobación y rollback | [`prueba-3/README.md`](prueba-3/README.md) |

**Prueba 3 desplegada:** staging en http://54.236.97.25:8080 y producción en http://54.236.97.25 (cada uno con `/version.txt`, que muestra el SHA de la imagen que corre).

**Prueba 2 desplegada:** http://54.236.97.25:3000, restringida a mi IP por usar un usuario de prueba con credenciales públicas (ver el [README de la Prueba 2](prueba-2/README.md#desplegado-en-una-ec2-demo)).

## Estructura del repositorio

```
.
├── prueba-1/             # Diagrama (draw.io y PNG), estimación de costos (PDF) y README
├── prueba-2/             # Backend, frontend, docker-compose.yml, manifests de Kubernetes (k8s/) y README
├── prueba-3/             # Dockerfile de nginx, index.html, compose, deploy.sh y README
├── .github/
│   ├── workflows/        # CI y CD de la Prueba 3
│   └── scripts/          # Script de resolución de la imagen a desplegar
├── docs/
│   ├── ai-usage.md       # Registro de uso de IA
│   └── reviews/          # Revisiones del subagente devops-reviewer
├── .claude/agents/       # Definición del subagente revisor
└── CLAUDE.md             # Reglas del proyecto para la IA
```

## Flujo de trabajo

Cada cambio se hizo en una rama `feat/*` o `fix/*` que entra a `develop` por pull request con *squash merge*, así los commits de prueba no quedan en el historial. `develop` integra y publica las imágenes; `main` recibe `develop` con *merge commit* y despliega staging. Los mensajes siguen Conventional Commits.

---

## Uso de IA

Usé IA para generar e iterar la implementación y como revisor independiente. Las decisiones son mías: probé cada cambio, cuestioné las propuestas y registré qué acepté y qué descarté.

- **Registro de decisiones:** [docs/ai-usage.md](docs/ai-usage.md). Para cada interacción relevante: qué pedí, qué propuso la IA y qué decidí y por qué, incluyendo lo que descarté. Incluye los prompts y los conceptos aplicados.
- **Revisiones del subagente:** [docs/reviews/](docs/reviews/). La devolución completa de cada revisión y qué se hizo con cada hallazgo.

**Herramientas:**

- **Claude** (claude.ai, app de escritorio): análisis de la consigna y de mi solución de una postulación anterior, e implementación iterativa de las tres pruebas (Dockerfiles, docker-compose, nginx, workflows de CI/CD, scripts de deploy, manifests de Kubernetes, diagrama de arquitectura y documentación). Accedía a los archivos del repositorio mediante el conector de la app de escritorio; la configuración de AWS y de GitHub la hice yo siguiendo sus indicaciones.
- **Claude Code:** aplicar las decisiones sobre cada revisión, validar con herramientas (shellcheck, actionlint, pruebas contra Docker Hub) y documentar.
- **Subagente propio `devops-reviewer`** ([.claude/agents/devops-reviewer.md](.claude/agents/devops-reviewer.md)): revisión independiente contra la consigna; no modifica archivos.
- **Reglas de proyecto** ([CLAUDE.md](CLAUDE.md)): convenciones que la IA tiene que respetar.

**MCPs y herramientas externas:** el conector de archivos de la app de escritorio de Claude (para leer y escribir en el repositorio), búsqueda y lectura web (para verificar versiones, ciclos de soporte y documentación oficial) y `act` (para correr GitHub Actions localmente).

**Dónde intervino la IA y dónde yo:** la IA propuso e implementó; yo probé cada cambio en mi máquina, en GitHub y en AWS, diagnostiqué los fallos con los logs y decidí qué aplicar. Kubernetes es la excepción: no tenía experiencia práctica, así que la implementación fue de la IA y mi trabajo fue entenderla, ejecutarla y validarla. Los errores que cometió la IA y cómo se detectaron están registrados en `docs/ai-usage.md` (por ejemplo, las entradas 8, 15, 19 y 21).

**Conceptos aplicados:** ver [docs/ai-usage.md](docs/ai-usage.md#conceptos-aplicados).
