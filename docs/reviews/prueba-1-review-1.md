# Revisión 1 — Prueba 1 (diagrama de red en AWS + descripción + costos)

- **Fecha:** 2026-12-08
- **Revisor:** subagente `devops-reviewer` ([.claude/agents/devops-reviewer.md](../../.claude/agents/devops-reviewer.md))
- **Objeto revisado:** `prueba-1/diagrama.drawio`, `prueba-1/diagrama.drawio.png`, `prueba-1/estimacion-costos.pdf` y la sección "Prueba 1" del `README.md` (rama `develop`, archivos sin commitear).
- **Alcance:** consigna base y desafío de costos (`prueba-tecnica.pdf`, página 2).
- **Hallazgos comprobados a mano:** B1, B2, B3, I1 e I2 (abriendo el PNG) e I5 (no hay entrada de la Prueba 1 en `docs/ai-usage.md` en ninguna rama). Todos se confirman.
- **Observación adicional de Claude Code al revisar el PNG (resuelta: el endpoint ahora se conecta solo a DynamoDB y está rotulado "DynamoDB y S3"):** el VPC Gateway Endpoint queda dibujado junto a SQS y conectado con la línea de SQS, lo que sugiere que SQS usa ese endpoint. SQS no tiene Gateway Endpoint: solo DynamoDB (y S3) deberían conectarse a él. Se relaciona con I3.

## Qué se revisó

Se leyó la consigna en `prueba-tecnica.pdf` (página 2), `prueba-1/diagrama.drawio` (parseado: 40 elementos y 19 flechas), `prueba-1/diagrama.drawio.png`, `prueba-1/estimacion-costos.pdf` y las líneas 16-155 del `README.md`. No se modificó ningún archivo.

**Los tres errores de la postulación anterior están corregidos:**

- **DynamoDB:** está dentro de la Region y fuera de la VPC (elemento `c36`, x=1490; la VPC termina en x=1410), y se accede por un Gateway Endpoint (`c35`).
- **Region y AZs:** hay un contenedor Region us-east-1 (`c5`) y dos AZs (`c7`, `c8`).
- **Escalado automático:** el grupo "ECS Service Auto Scaling" (`c15`) abarca las subredes de app de las dos AZs. Como es Fargate, el término correcto es ECS Service Auto Scaling y no un ASG de EC2, así que está bien.

**Cuentas verificadas:**

- **NAT Gateway:** 2 × 730 h × 0,045 = 65,70, más 20 GB × 0,045 = 0,90, total 66,60. La cuenta es correcta.
- **Fargate:**
  - API: 0,5 vCPU / 1 GB × 2 tareas = 36,04.
  - Workers: 0,25 vCPU / 0,5 GB × 2 tareas = 18,02.
- **Bases y caché:**
  - RDS: 2 × 0,016 × 730 + 20 GB × 0,23 = 27,96.
  - ElastiCache: 2 × 0,016 × 730 = 23,36.
- **IPv4 públicas:** 4 × 0,005 × 730 = 14,60.
- **Servicios menores:**
  - CloudFront: 4,25 + 1,00 = 5,25.
  - Secrets Manager: 1,25.
  - Route 53: 0,90.
- **Total:** 157,07 + 66,60 = 223,67, que coincide con el README.
- **Trade-off del 30 %:** 223,67 − 68 = 155,67, es decir −30,4 %.

Los precios unitarios usados son de memoria y hay que verificarlos: Fargate 0,04048 por vCPU-h y 0,004445 por GB-h; t4g.micro 0,016/h; gp3 Multi-AZ 0,23 por GB-mes.

## 1. Bloqueantes

**B1. La imagen del README está rota.** `README.md:18` apunta a `prueba-1/diagrama.png`, pero el archivo real es `prueba-1/diagrama.drawio.png`. El diagrama es el entregable principal, y en GitHub el evaluador vería un ícono roto.

- **Opción a:** renombrar el archivo a `diagrama.png`. Es más limpio y coincide con lo que el autor dice haber hecho.
- **Opción b:** cambiar el link.

Además, los tres archivos de `prueba-1/` y el cambio del README todavía no están commiteados (`git status` los muestra como `??` y `M`). Sin commit, no hay entrega.

**B2. El PNG no coincide con el `.drawio`.** El `.drawio` tiene cosas que el PNG no muestra:

- el elemento `ecr1` "ECR (imágenes)";
- el título "Prueba 1 — Arquitectura web en AWS (us-east-1)" (el PNG dice solo "Prueba 1");
- los rótulos "filtra" y "salida a internet".

El PNG, en cambio, no tiene ECR, aunque el README lo justifica (`README.md:44`) y lo cobra (`README.md:96`). Por qué importa: la consigna pide "cada componente con su costo", y se cobra un servicio que no aparece en la imagen. Además, la fuente editable y la imagen cuentan dos versiones distintas, y eso es lo primero que nota quien abre las dos. Hay que reexportar el PNG desde el `.drawio` actual.

**B3. S3 se ve como un cuadrado verde vacío y está fuera de la Region.**

- **Ícono:** el elemento `c22` usa `resIcon=mxgraph.aws4.simple_storage_service`. Ese nombre no parece existir en la librería aws4 de draw.io; el nombre correcto sería `mxgraph.aws4.s3` (a verificar). En el PNG no se reconoce qué servicio es.
- **Ubicación:** `c22` está en x=370, y la Region empieza en x=480. S3 es un servicio **regional**, no global como CloudFront, Route 53 o WAF-para-CloudFront. Es el mismo tipo de error que tenía DynamoDB en la postulación anterior, así que conviene no repetirlo. Hay que moverlo dentro de la Region y fuera de la VPC, como DynamoDB.

## 2. Importantes

**I1. Las flechas de salida a internet no coinciden con la descripción.**

- La única salida dibujada es Fargate workers **B** → NAT **B** → microservicios (`c56`, `c57`, `c58`).
- NAT Gateway A (`c25`) no tiene ninguna conexión, y los workers de A no tienen salida.
- `README.md:32` dice que **la API también llama directo** a los microservicios. Sin embargo, ninguna API tiene flecha al NAT.

Por qué importa: el argumento de "un NAT por AZ evita un punto único de falla" (`README.md:49`) no se ve en el dibujo. Visualmente parece que toda la salida depende de la AZ B.

Mínimo a corregir:

- conectar app A → NAT A y app B → NAT B;
- dibujar NAT → IGW → internet (hoy el NAT sale directo, sin pasar por el IGW).

Simplificación aceptable: dibujar los flujos completos solo en la AZ A y poner una nota "la AZ B replica los mismos flujos". Hoy los flujos están repartidos al azar: RDS y ElastiCache solo desde la API de A, SQS solo hacia los workers de B.

**I2. El ALB no está dentro de ninguna subred.** El elemento `c24` (y 548-600) queda sobre el borde de la AZ A y fuera de las subredes públicas (la pública A termina en y=540). En cambio, `README.md:24` dice que la subred pública aloja el ALB. Un ALB se crea **en subredes**, al menos dos en AZs distintas, y su presencia en cada AZ es lo que da HA.

- **Opción a:** dibujar un ALB que abarque las dos subredes públicas.
- **Opción b:** poner el ícono en una y dejar una nota "nodos en pública A y B".

**I3. El acceso a servicios regionales desde las subredes privadas está incompleto.** Solo DynamoDB tiene endpoint. SQS, Secrets Manager, CloudWatch Logs y ECR **no tienen Gateway Endpoint**; solo existen para S3 y DynamoDB. En este diseño, todo ese tráfico sale por el NAT.

- `c54` (API → SQS) cruza la VPC directo, como si no necesitara nada.
- Pulls de imágenes: los layers de ECR se descargan de S3, así que cada arranque de tarea, cada deploy y cada scale-out pasa por el NAT. Los 20 GB del supuesto (`README.md:113`) no los contemplan; solo mencionan los microservicios y "dependencias".

Opciones:

- **a) Dejar todo por NAT y documentarlo.** Es lo más simple y barato con poco tráfico. Alcanza con una línea en el README y ajustar los GB.
- **b) Sumar un Gateway Endpoint de S3.** Es gratis, saca del NAT los layers de ECR y el patrón ya está en el diagrama. **Es la que se recomienda para un junior.**
- **c) Interface Endpoints para `ecr.api`, `ecr.dkr`, `logs`, `secretsmanager` y `sqs`.** Cuestan unos 0,01 USD por hora, por endpoint y por AZ (a verificar): alrededor de 73 USD/mes por 5 endpoints × 2 AZ, una tercera parte del total. Es sobreingeniería para este tráfico, pero sirve como respuesta de entrevista: "pasaría a endpoints si el volumen por NAT superara su costo fijo o si hubiera requisitos de que nada salga a internet".

**I4. Los supuestos de tráfico se contradicen.**

- `README.md:132` dice "unas 10 peticiones por segundo a la API". Sostenidas, son alrededor de 26 M de peticiones por mes.
- `README.md:26` dice que todo `/api/*` pasa por CloudFront y WAF, pero CloudFront y WAF están cotizados con **1 M** de peticiones (`README.md:89-90`).
- Además, 100.000 visitas por mes promedian 0,04 visitas por segundo, así que 10 req/s promedio implicarían unas 260 llamadas a la API por visita.

Por qué importa: el desafío evalúa justamente "razonar sobre costo y arquitectura al mismo tiempo", y un evaluador puede hacer esta división en la cabeza.

- **Opción a:** aclarar que 10 req/s es el **pico** y estimar las peticiones mensuales reales a la API. Por ejemplo, 100 k visitas × ~20 llamadas = 2 M, y con eso se ajustan CloudFront y WAF.
- **Opción b:** mantener 10 req/s promedio y recalcular. Serían +26 USD en CloudFront (0,01 por 10 k HTTPS) y +15 USD en WAF (0,60 por M), a verificar.

La opción a es más realista. Aparte, el export no muestra los parámetros del ALB (solo dice "1 ALB"), así que "10 GB, 10 req/s" (`README.md:114`) no se puede verificar contra el PDF.

**I5. No hay entrada de la Prueba 1 en `docs/ai-usage.md`.** Se buscó "Prueba 1", "diagrama" y "DynamoDB" y no aparece. La tabla de decisiones termina en la #14 (Prueba 3). El brief dice que las decisiones del autor están ahí, pero no están. La consigna obliga a detallar el uso de IA, y `CLAUDE.md` exige registrar cada interacción relevante. Falta una entrada que diga qué se corrigió de la postulación anterior (DynamoDB, Region/AZ, ASG), qué propuso la IA y qué decidió el autor (Fargate en lugar de EC2, NAT por AZ, NAT fuera de la calculadora).

**I6. La justificación del NAT fuera de la calculadora hay que verificarla.** `README.md:100` dice que "la calculadora no permite estimar NAT zonales sin sumar un NAT regional". El revisor no puede verificar la UI actual de la calculadora, así que queda **a verificar**.

El dato de fondo sí es real: desde fines de 2025 AWS ofrece **NAT Gateway en modo regional**, que se reparte entre AZs automáticamente. Eso abre una alternativa de diseño:

- **Zonal × 2 (actual):** es explícito y el modelo clásico, fácil de defender. Necesita una route table por AZ.
- **Regional × 1:** es un solo recurso con HA administrada por AWS y una sola tabla de rutas. Es más nuevo, y el evaluador puede no conocerlo. La facturación es por AZ activa y habría que verificarla.

Cualquiera de las dos es válida. Lo que importa es que la frase del README sea exacta, por ejemplo: "La calculadora agrega por defecto un NAT regional; como el diseño usa dos zonales, lo calculé aparte con el precio oficial". Si no, un evaluador que abra la calculadora puede encontrar que sí se puede. La cuenta en sí (66,60) es correcta, y está bien que las IPs de los NAT se cobren aparte en la línea de VPC.

**I7. La longitud de la descripción excede lo pedido.** Conteo aproximado:

- Prosa de "Descripción de la arquitectura" (`README.md:24-34`): **unas 390 palabras**. Cumple "entre media y una página" (unas 250-500 palabras).
- Toda la sección hasta Well-Architected (`README.md:22-74`): **unas 980 palabras**, cerca de 2 páginas.
- Los costos (`README.md:76-155`) suman **unas 1.600 palabras** más.

La consigna pone un límite explícito. Sin recortar contenido, se puede rotular la prosa como "la descripción" y las tablas como anexos, por ejemplo con encabezados "Detalle" o con `<details>`. El contenido de las tablas es bueno, y lo que falta es dejar claro que la descripción es la prosa.

## 3. Sugerencias

- **S1. Elementos sin anidar en el `.drawio`.** Todos tienen `parent="1"`: el "adentro" es solo visual, y si se mueve la VPC no se mueve nada. No afecta al evaluador, pero si se arreglan B3 o I2, anidar evita que se desarme. Es opcional.
- **S2. Servicios sueltos.** Secrets Manager, CloudWatch y ECR no tienen flechas. Para un diagrama de red es aceptable si se agrupan bajo un rótulo tipo "servicios regionales (vía NAT)", lo que de paso documenta I3. Suma claridad y no es sobreingeniería.
- **S3. Cómo se restringe el ALB a CloudFront.** `README.md:34` dice que el ALB solo acepta tráfico de CloudFront, pero no dice cómo. Lo habitual es la managed prefix list `com.amazonaws.global.cloudfront.origin-facing` en el SG, más un header secreto. La alternativa es **CloudFront VPC Origins** con un ALB interno en subred privada: saca el ALB de internet y ahorra sus 2 IPv4 (unos 7,30 USD). Mencionar la primera suma; migrar a la segunda es opcional.
- **S4. Well-Architected a nivel junior.** Faltan cuatro cosas baratas de nombrar, una línea cada una:
  - **Confiabilidad:** backups automáticos de RDS y PITR de DynamoDB.
  - **Seguridad:** HTTPS con ACM (el certificado de CloudFront va en us-east-1) y cifrado en reposo con KMS.
  - **Costos:** AWS Budgets con alarma, que ya usa la Prueba 3.
  - **Excelencia operacional:** IaC, Terraform o CloudFormation, aunque sea "fuera de alcance".

  En responsabilidad compartida (`README.md:74`), activar el cifrado y los backups es configuración del cliente, y es un buen ejemplo para sumar. Agregarlo suma; implementarlo sería sobreingeniería.
- **S5. ElastiCache Multi-AZ.** `README.md:59` dice "ElastiCache con réplica". Para que sea HA real, la réplica tiene que tener **Multi-AZ con failover automático** habilitado. Si no, al caer el primario la réplica no se promueve sola. Alcanza con una palabra en el README.
- **S6. Precisión en CloudWatch.** `README.md:121` pone "logs del ALB" en CloudWatch, pero los access logs del ALB se entregan a **S3**; CloudWatch recibe sus métricas. Es un detalle chico, pero es el tipo de pregunta de entrevista que se puede anticipar.
- **S7. WAF.** `README.md:89/117` dice "2 reglas + 1 grupo administrado", pero el export muestra 2 reglas y el campo de grupos vacío. El total 7,60 (5 + 2 × 1 + 0,60, a verificar) solo cierra si el grupo administrado es una de las 2 reglas. Conviene redactarlo así para que coincida con el PDF.
- **S8. Ajustes menores en los trade-offs.**
  - En el 30 %, Valkey en lugar de Redis ahorra alrededor de un 20 % de ElastiCache (unos 4-5 USD, a verificar). Es una opción más que ya se menciona en `README.md:110` y no se usa.
  - En "tráfico × 2", la suma da unos 294, no 290.
  - "RDS es el único que no escala solo" (`README.md:154`) no es exacto: ElastiCache basado en nodos tampoco escala solo.

### Lo que está bien

- La ubicación de los servicios globales (Route 53, CloudFront, WAF) y regionales (DynamoDB, SQS, Secrets Manager, CloudWatch, ECR en el `.drawio`).
- Las tres capas de subredes por AZ.
- RDS Multi-AZ con standby dibujado y rotulado como sincrónico.
- SQS con DLQ para desacoplar los microservicios externos.
- El trade-off del 30 %, que es honesto sobre qué se resigna.
- Las notas sobre los valores basura del export de ElastiCache y CloudWatch (`README.md:126`).
- Las cuentas cierran.

## 4. Preguntas de entrevista

Sección movida a mis notas personales de estudio.

## Estado de los hallazgos

- **Corregidos en el diagrama:** B1, B2, B3, I1, I2 e I3. B1 se resolvió renombrando el PNG a `diagrama.png`, así que el link de la línea 18 del README queda bien.
- **Observación sobre el Gateway Endpoint conectado a SQS:** resuelta. El endpoint ahora se conecta solo a DynamoDB y está rotulado "DynamoDB y S3".
- **Aplicados en el README (cambios de texto):** I4, I6, I7 y S3 a S8.
- **I5:** resuelto con las entradas 16 y 17 de [`docs/ai-usage.md`](../ai-usage.md).
- **S1 (anidar los elementos en draw.io):** no aplicado. El diagrama ya está terminado y anidar no cambia lo que se ve en la imagen entregada.
- **S2 (agrupar los servicios regionales bajo un rótulo):** no aplicado. Ya están todos juntos en una misma columna de la Region, y otro rótulo sumaría ruido visual.
