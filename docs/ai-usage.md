# Registro de uso de IA

Herramientas: Claude (claude.ai y Claude Code) con un subagente propio (`.claude/agents/devops-reviewer.md`) y reglas de proyecto (`CLAUDE.md`).

Formato de cada entrada: qué pedí → qué propuso la IA → qué decidí y por qué.

## Decisiones

| # | Tema | Qué pedí | Qué propuso la IA | Qué decidí y por qué |
|---|------|----------|-------------------|----------------------|
| 1 | Enfoque general | Analizar mi solución de una postulación anterior contra la consigna nueva | Lista de errores y gaps por prueba | Rehacer el repo desde cero usando la solución anterior solo como base teórica, para tener un historial limpio |
| 2 | Uso de IA | Cómo usar IA de forma que se note el criterio | Agente que genere todo vs. agente revisor | Agente **revisor** que no escribe código: yo implemento y decido, la IA cuestiona y explica |
