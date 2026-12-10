# Prueba 1 — Diagrama de red en AWS

![Arquitectura en AWS](diagrama.png)

Fuente editable: [`diagrama.drawio`](diagrama.drawio) (draw.io).

## Descripción de la arquitectura

La aplicación corre en `us-east-1`, distribuida en **dos Availability Zones**. Cada AZ tiene tres capas de subredes: **pública** (ALB y NAT Gateway), **privada de aplicación** (contenedores) y **privada de datos** (bases y caché). Nada de la capa de datos tiene IP pública.

**Entrada.** Route 53 resuelve el dominio hacia **CloudFront**, el único punto de entrada. CloudFront sirve el frontend JavaScript desde un bucket **S3 privado** (accesible solo desde CloudFront mediante Origin Access Control) y reenvía las rutas `/api/*` al **Application Load Balancer**. **AWS WAF**, asociado a CloudFront, filtra ataques de capa 7 (inyección SQL, XSS, bots) en el edge, antes de que el tráfico llegue a la VPC.

**Aplicación.** El backend corre en **ECS Fargate** como dos servicios: la **API**, que atiende las peticiones del ALB, y los **workers**, que procesan tareas en segundo plano. Fargate ejecuta contenedores sin administrar servidores: AWS gestiona el sistema operativo y sus parches. Cada servicio tiene tareas en las dos AZs, y **ECS Service Auto Scaling** ajusta su cantidad: la API por CPU y peticiones, los workers por la cantidad de mensajes en la cola.

**Datos.** La base relacional es **RDS PostgreSQL Multi-AZ**: una instancia primaria y una standby en la otra AZ, con replicación sincrónica y failover automático. La base no relacional es **DynamoDB**, un servicio regional que vive fuera de la VPC; el backend la accede por un **VPC Gateway Endpoint**, sin salir a internet ni pasar por el NAT. Un segundo Gateway Endpoint, de **S3**, permite que Fargate descargue las capas de las imágenes de ECR sin pasar por el NAT. **ElastiCache Redis**, en Multi-AZ con failover automático, cachea las lecturas frecuentes y reduce la carga sobre RDS.

**Microservicios externos.** La API publica en **SQS** las tareas que dependen de los dos microservicios externos, y los workers las consumen y hacen las llamadas saliendo por el **NAT Gateway** de su AZ. Si un microservicio falla o responde lento, los mensajes se reintentan, y los que fallan repetidamente pasan a una **DLQ** para revisarlos, sin bloquear la API. Las llamadas cuya respuesta la API necesita para contestar al usuario se hacen directamente desde la API, con timeouts y reintentos.

**Seguridad y operación.** Los Security Groups encadenan las capas: el ALB solo acepta tráfico de CloudFront (mediante la prefix list administrada de CloudFront y un header secreto que CloudFront agrega a cada petición), la API solo del ALB, y RDS y ElastiCache solo de los servicios de ECS. Las credenciales (contraseña de RDS, API keys de los microservicios) están en **Secrets Manager** y se inyectan en las tareas al arrancar. **CloudWatch** centraliza logs, métricas y alarmas. El resto de los servicios regionales (SQS, Secrets Manager, CloudWatch y la API de ECR) se acceden por el NAT; un Interface Endpoint para cada uno sacaría ese tráfico del NAT, pero costaría alrededor de 70 USD por mes, casi un tercio del total, por lo que queda como mejora.

## Detalle de la arquitectura

Apoyo de la descripción: el rol de cada servicio, el cumplimiento de los requisitos y el marco de AWS.

### Por qué cada servicio

| Servicio | Rol | Por qué |
|---|---|---|
| CloudFront + S3 | Frontend JS | Contenido estático cacheado en edge locations de todo el mundo; S3 no requiere servidores y escala solo |
| AWS WAF | Firewall de capa 7 | Bloquea ataques web en el edge con reglas administradas |
| ALB | Balanceo de la API | Reparte entre AZs y saca de rotación las tareas que fallan los health checks |
| ECS Fargate | Cómputo | Contenedores sin administrar instancias; la imagen de la Prueba 2 corre sin cambios |
| ECR | Registro de imágenes | Repositorio privado de las imágenes que ejecuta Fargate, dentro de la misma región (sin costo de transferencia) |
| RDS PostgreSQL Multi-AZ | Base relacional | Motor administrado (backups, parches) con failover automático entre AZs |
| DynamoDB | Base no relacional | Serverless, multi-AZ por diseño, con modo on-demand para cargas variables |
| ElastiCache Redis | Caché | Reduce latencia y lecturas sobre RDS |
| SQS (+ DLQ) | Cola de mensajes | Desacopla la API de los microservicios externos y absorbe picos |
| NAT Gateway (uno por AZ) | Salida a internet | Permite a las subredes privadas llamar a los microservicios; uno por AZ evita un punto único de falla |
| VPC Gateway Endpoints | Acceso a DynamoDB y S3 | Tráfico privado y sin costo, en lugar de pasar por el NAT (en S3, las capas de las imágenes de ECR) |
| Secrets Manager | Secretos | Credenciales fuera del código y de las imágenes, con rotación y auditoría |
| CloudWatch | Observabilidad | Logs, métricas y alarmas de todos los servicios |

### Cómo se cumple cada requisito

| Requisito | Cómo se cumple |
|---|---|
| Cargas variables | Auto Scaling de ECS (API por CPU y peticiones, workers por largo de cola), DynamoDB on-demand, CloudFront absorbe el tráfico del frontend y SQS amortigua los picos |
| Alta disponibilidad | Todo en dos AZs: ALB multi-AZ, tareas repartidas, RDS Multi-AZ con failover automático, ElastiCache Multi-AZ con failover automático y un NAT por AZ. S3, DynamoDB y SQS son multi-AZ por diseño |
| Frontend en JavaScript | Build estático en S3 servido por CloudFront |
| Base relacional y no relacional | RDS PostgreSQL y DynamoDB |
| El backend consume 2 microservicios externos | Desde los workers vía SQS y NAT Gateway, con reintentos y DLQ |
| Soluciones distribuidas | Despliegue multi-AZ, red global de CloudFront, y servicios distribuidos por diseño: SQS, DynamoDB y ElastiCache |

### AWS Well-Architected y responsabilidad compartida

- **Excelencia operacional:** servicios administrados y observabilidad centralizada en CloudWatch. Definir esta infraestructura como código (por ejemplo, con Terraform) queda fuera del alcance de esta prueba y es el siguiente paso natural.
- **Seguridad:** WAF en el edge, HTTPS con certificados de ACM, cifrado en reposo con KMS (RDS, DynamoDB y S3), tres capas de subredes, Security Groups encadenados, secretos en Secrets Manager y S3 privado.
- **Confiabilidad:** dos AZs en todas las capas, RDS Multi-AZ, reintentos y DLQ en SQS, backups automáticos de RDS y recuperación a un punto en el tiempo (PITR) en DynamoDB.
- **Eficiencia de rendimiento:** caché en el edge (CloudFront) y en la aplicación (ElastiCache), y autoscaling por demanda.
- **Optimización de costos:** Fargate y DynamoDB on-demand escalan a lo que se usa; lo estático se sirve desde S3 y CloudFront; una alarma de AWS Budgets avisa si el gasto supera lo previsto.
- **Sostenibilidad:** los recursos se ajustan a la demanda en lugar de dimensionarse para el pico.

Según el **modelo de responsabilidad compartida**, con Fargate, RDS y DynamoDB AWS se ocupa del hardware, el sistema operativo y los parches del motor. Queda del lado del equipo el código y las imágenes, los datos, los permisos de IAM, los Security Groups y la configuración de cada servicio: por ejemplo, activar el cifrado y los backups es responsabilidad del cliente, aunque AWS provea el mecanismo.

## Estimación de costos

Estimación con la [AWS Pricing Calculator](https://calculator.aws/#/estimate?id=b89fbee469da51be8b9f49d195c340957a52ef13): **≈ 224 USD por mes** (≈ 2.684 USD por año), en `us-east-1`, con precios On-Demand y sin descuentos de capa gratuita.

| Servicio | Configuración | USD/mes |
|---|---|---|
| NAT Gateway (×2) | 2 gateways zonales × 730 h + 20 GB procesados | 66,60 |
| ECS Fargate: API | 2 tareas × 0,5 vCPU / 1 GB, 730 h | 36,04 |
| RDS PostgreSQL | `db.t4g.micro` Multi-AZ, 20 GB gp3 | 27,96 |
| ElastiCache | 2 nodos `cache.t4g.micro` (primario + réplica) | 23,36 |
| ECS Fargate: workers | 2 tareas × 0,25 vCPU / 0,5 GB, 730 h | 18,02 |
| Application Load Balancer | 1 ALB, tráfico bajo | 16,66 |
| IPv4 públicas | 4 direcciones (2 de los NAT, 2 del ALB) | 14,60 |
| AWS WAF | 1 Web ACL con 2 reglas (una es el grupo administrado), 1 M de peticiones | 7,60 |
| CloudFront | 50 GB de transferencia, 1 M de peticiones HTTPS | 5,25 |
| CloudWatch | 5 GB de logs, 10 alarmas | 3,52 |
| Secrets Manager | 3 secretos | 1,25 |
| DynamoDB | On-demand: 1 M de escrituras, 5 M de lecturas, 1 GB | 0,94 |
| Route 53 | 1 zona, 1 M de consultas | 0,90 |
| SQS | 2 M de peticiones | 0,80 |
| ECR | 1 GB de imágenes | 0,10 |
| S3 | 1 GB del frontend | 0,07 |
| **Total** | | **≈ 223,67** |

La exportación completa de la calculadora está en [`estimacion-costos.pdf`](estimacion-costos.pdf). **El total de la calculadora es 157,07 USD; sumando los 66,60 USD del NAT, da 223,67 USD.** El NAT Gateway se calculó con el [precio oficial](https://aws.amazon.com/vpc/pricing/) (0,045 USD por hora y por GB procesado) y no en la calculadora, porque esta exige cargar al menos un NAT regional al activar NAT Gateway, y el diseño usa dos zonales.

**Justificación de cada línea de la estimación**

| Servicio | Parámetros (según la exportación) | Por qué esos valores |
|---|---|---|
| ECS Fargate: API | Linux, x86, 2 tareas, 730 h, 0,5 vCPU, 1 GB, 20 GB efímeros | Dos tareas son el mínimo para tener una en cada AZ. 730 h = todo el mes, porque la API atiende tráfico permanente. 0,5 vCPU y 1 GB alcanzan para gunicorn con 3 workers. x86 porque las imágenes se buildean para `amd64`. Los 20 GB efímeros son los que incluye Fargate sin costo |
| ECS Fargate: workers | Linux, x86, 2 tareas, 730 h, 0,25 vCPU, 0,5 GB | Mismo criterio de una tarea por AZ, con la mitad de recursos: los workers pasan la mayor parte del tiempo esperando respuestas de los microservicios externos, no procesando |
| ECR | 1 GB almacenado | Espacio para varias versiones de las imágenes de la API y los workers. La transferencia hacia Fargate dentro de la región no se cobra |
| RDS PostgreSQL | `db.t4g.micro`, 1 nodo, Multi-AZ, 100 % de uso, On-Demand, 20 GB gp3 | Multi-AZ suma la standby en la otra AZ con failover automático. `t4g` es Graviton, más barato que x86. gp3 incluye 3.000 IOPS sin costo extra y es más barato que gp2. Sin RDS Proxy ni Database Insights avanzado: con pocas tareas de larga duración no hacen falta conexiones en pool, y las métricas estándar de CloudWatch alcanzan para empezar |
| ElastiCache | Redis OSS, basado en nodos, `cache.t4g.micro`, 2 nodos, On-Demand | Primario + réplica en distintas AZs. Basado en nodos en lugar de Serverless porque con carga baja y estable es más barato y predecible. Valkey sería una alternativa compatible y algo más barata |
| DynamoDB | Clase estándar, on-demand, ítems de 1 KB, 1 M de escrituras y 5 M de lecturas eventualmente consistentes por mes | On-demand se paga por petición y no requiere dimensionar capacidad: encaja con cargas variables. Lecturas eventualmente consistentes porque cuestan la mitad y alcanzan para datos que no necesitan la última escritura al instante |
| VPC | 4 IPv4 públicas | AWS cobra cada IPv4 pública: 2 son de los NAT Gateways y 2 del ALB (una por AZ). El VPC Gateway Endpoint de DynamoDB no figura porque es gratis |
| NAT Gateway (fuera de la calculadora) | 2 zonales × 730 h, 10 GB procesados cada uno | Uno por AZ para que la caída de una AZ no deje sin salida a internet a la otra. Los 10 GB cubren las llamadas a los microservicios externos y las descargas de dependencias |
| Elastic Load Balancing | 1 ALB, 10 GB procesados, 10 peticiones por segundo | Un solo ALB alcanza para las dos AZs. Las 10 peticiones por segundo son el pico esperado; el promedio, con 1 M de peticiones por mes, es menor a 1 por segundo |
| CloudFront | 50 GB a internet, 1 M de peticiones HTTPS | Unas 100.000 visitas de ~500 KB cada una (el build del frontend), más las llamadas a la API que pasan por CloudFront |
| S3 | 1 GB Standard, 1.000 PUT, 100.000 GET | El build del frontend pesa pocos MB. Hay pocos GET porque CloudFront cachea y solo consulta a S3 cuando expira el caché o cambia un archivo |
| AWS WAF | 1 Web ACL, 2 reglas, 1 M de peticiones | Una Web ACL asociada a CloudFront con dos reglas: el grupo administrado contra el OWASP Top 10 y un límite de peticiones por IP |
| SQS | 2 M de peticiones estándar | Cada mensaje genera varias peticiones (enviar, recibir y borrar). Cola estándar porque el orden estricto de FIFO no es necesario para estas tareas |
| Route 53 | 1 zona alojada, 1 M de consultas | El dominio de la aplicación |
| Secrets Manager | 3 secretos, 30 días, 10.000 llamadas | La contraseña de RDS y las API keys de los dos microservicios externos |
| CloudWatch | 5 GB de logs estándar, 10 alarmas | Logs de la API, los workers y RDS (los access logs del ALB van a S3). Alarmas para CPU, errores 5xx, tareas en estado no saludable, largo de la cola y DLQ con mensajes |

**Notas sobre la estimación**

- Los precios no incluyen los descuentos de la capa gratuita ni los impuestos.
- En la exportación, ElastiCache muestra una instancia `cache.r6gd.12xlarge` con 0 nodos y CloudWatch muestra eventos de OTEL. Son valores por defecto de secciones que la calculadora no permite vaciar; no suman costo, como se ve en el total de cada servicio.
- El costo real depende del tráfico: la estimación es un punto de partida para dimensionar, no un presupuesto cerrado.

**Parámetros elegidos**

- **Región `us-east-1`:** es de las más baratas y tiene todos los servicios. `sa-east-1` (São Paulo) daría menos latencia a usuarios de Argentina, pero cuesta más; para el frontend, CloudFront ya reduce esa latencia desde las edge locations.
- **Tráfico supuesto:** una aplicación chica en producción, del orden de 100.000 visitas por mes con unas 10 peticiones cada una (frontend y API): 1 M de peticiones y 50 GB servidos por CloudFront. Las 10 peticiones por segundo del ALB son el **pico** con el que se dimensiona, no el promedio (1 M por mes equivale a menos de 1 por segundo).
- **Tamaños:** el mínimo que mantiene la alta disponibilidad: 2 tareas por servicio (una por AZ) y las instancias más chicas de RDS y ElastiCache. Se usan instancias Graviton (`t4g`), más baratas que sus equivalentes x86. Fargate queda en x86 porque las imágenes se buildean para `amd64`; pasar a ARM con un build multi-arquitectura ahorraría cerca de un 20 % más.
- **Lo que domina el costo:** los componentes fijos de la alta disponibilidad (NAT por AZ, réplica de ElastiCache, standby de RDS, ALB e IPs públicas) pesan más que el uso.

**Trade-off 1: con un 30 % menos de presupuesto (objetivo ≈ 157 USD/mes)**

| Cambio | Ahorro aprox. | Qué se resigna |
|---|---|---|
| Un solo NAT Gateway en lugar de dos (y una IPv4 menos) | ≈ 37 USD | Si cae la AZ del NAT, la otra AZ pierde la salida a internet (las llamadas a los microservicios externos); suma tráfico entre AZs |
| Fargate Spot para los workers | ≈ 12 USD | Las tareas pueden interrumpirse; es tolerable porque SQS conserva los mensajes y se reintentan |
| ElastiCache sin réplica | ≈ 12 USD | Si cae el nodo, se pierde la caché (no los datos) y aumenta la carga sobre RDS hasta que se recupera |
| Compute Savings Plan de 1 año para la API | ≈ 7 USD | Compromiso de uso por un año |
| **Total** | **≈ 68 USD (−30 %)** | |

Se mantiene lo que protege los datos y la disponibilidad del servicio principal: RDS Multi-AZ, el ALB y las tareas de la API en dos AZs.

**Trade-off 2: si el tráfico se duplica**

La mayor parte escala sola y el costo no se duplica, porque buena parte del total es fijo:

- **Escalan solos con costo proporcional:** CloudFront (≈ +5 USD), DynamoDB on-demand, SQS, logs de CloudWatch y datos procesados por el NAT (≈ +5 USD entre todos).
- **Autoscaling:** la API sumaría tareas en los picos; si el doble de tráfico es sostenido, pasaría de 2 a 4 tareas (≈ +36 USD). Los workers escalan por largo de cola.
- **Lo que hay que revisar a mano:** RDS y ElastiCache no escalan solos. Con el doble de tráfico conviene subir a `db.t4g.small` (≈ +24 USD) o sumar una read replica, y apoyarse más en ElastiCache para descargar lecturas.
- **Estimación:** ≈ 294 USD por mes (+31 %), contra el +100 % del tráfico.

---

[← Volver al README principal](../README.md)
