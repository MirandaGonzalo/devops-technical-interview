# DevOps Interview — Prueba Técnica

> **Importante:** la prueba técnica completa debe ser entregada en un único repositorio.
>
> El enunciado original de cada prueba se encuentra en [`prueba-tecnica.pdf`](prueba-tecnica.pdf).

## Índice

- [Prueba 1 — Diagrama de red en AWS](#prueba-1--diagrama-de-red-en-aws)
- [Prueba 2 — Deployment Django + React.js](#prueba-2--deployment-django--reactjs)
- [Prueba 3 — CI/CD](#prueba-3--cicd)
- [Uso de IA](#uso-de-ia)

---

## Prueba 1 — Diagrama de red en AWS

![Arquitectura en AWS](prueba-1/diagrama.png)

Fuente editable: [`prueba-1/diagrama.drawio`](prueba-1/diagrama.drawio) (draw.io).

### Descripción de la arquitectura

La aplicación corre en `us-east-1`, distribuida en **dos Availability Zones**. Cada AZ tiene tres capas de subredes: **pública** (ALB y NAT Gateway), **privada de aplicación** (contenedores) y **privada de datos** (bases y caché). Nada de la capa de datos tiene IP pública.

**Entrada.** Route 53 resuelve el dominio hacia **CloudFront**, el único punto de entrada. CloudFront sirve el frontend JavaScript desde un bucket **S3 privado** (accesible solo desde CloudFront mediante Origin Access Control) y reenvía las rutas `/api/*` al **Application Load Balancer**. **AWS WAF**, asociado a CloudFront, filtra ataques de capa 7 (inyección SQL, XSS, bots) en el edge, antes de que el tráfico llegue a la VPC.

**Aplicación.** El backend corre en **ECS Fargate** como dos servicios: la **API**, que atiende las peticiones del ALB, y los **workers**, que procesan tareas en segundo plano. Fargate ejecuta contenedores sin administrar servidores: AWS gestiona el sistema operativo y sus parches. Cada servicio tiene tareas en las dos AZs, y **ECS Service Auto Scaling** ajusta su cantidad: la API por CPU y peticiones, los workers por la cantidad de mensajes en la cola.

**Datos.** La base relacional es **RDS PostgreSQL Multi-AZ**: una instancia primaria y una standby en la otra AZ, con replicación sincrónica y failover automático. La base no relacional es **DynamoDB**, un servicio regional que vive fuera de la VPC; el backend la accede por un **VPC Gateway Endpoint**, sin salir a internet ni pasar por el NAT. Un segundo Gateway Endpoint, de **S3**, permite que Fargate descargue las capas de las imágenes de ECR sin pasar por el NAT. **ElastiCache Redis**, en Multi-AZ con failover automático, cachea las lecturas frecuentes y reduce la carga sobre RDS.

**Microservicios externos.** La API publica en **SQS** las tareas que dependen de los dos microservicios externos, y los workers las consumen y hacen las llamadas saliendo por el **NAT Gateway** de su AZ. Si un microservicio falla o responde lento, los mensajes se reintentan, y los que fallan repetidamente pasan a una **DLQ** para revisarlos, sin bloquear la API. Las llamadas cuya respuesta la API necesita para contestar al usuario se hacen directamente desde la API, con timeouts y reintentos.

**Seguridad y operación.** Los Security Groups encadenan las capas: el ALB solo acepta tráfico de CloudFront (mediante la prefix list administrada de CloudFront y un header secreto que CloudFront agrega a cada petición), la API solo del ALB, y RDS y ElastiCache solo de los servicios de ECS. Las credenciales (contraseña de RDS, API keys de los microservicios) están en **Secrets Manager** y se inyectan en las tareas al arrancar. **CloudWatch** centraliza logs, métricas y alarmas. El resto de los servicios regionales (SQS, Secrets Manager, CloudWatch y la API de ECR) se acceden por el NAT; un Interface Endpoint para cada uno sacaría ese tráfico del NAT, pero costaría alrededor de 70 USD por mes, casi un tercio del total, por lo que queda como mejora.

### Detalle de la arquitectura

Apoyo de la descripción: el rol de cada servicio, el cumplimiento de los requisitos y el marco de AWS.

#### Por qué cada servicio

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

#### Cómo se cumple cada requisito

| Requisito | Cómo se cumple |
|---|---|
| Cargas variables | Auto Scaling de ECS (API por CPU y peticiones, workers por largo de cola), DynamoDB on-demand, CloudFront absorbe el tráfico del frontend y SQS amortigua los picos |
| Alta disponibilidad | Todo en dos AZs: ALB multi-AZ, tareas repartidas, RDS Multi-AZ con failover automático, ElastiCache Multi-AZ con failover automático y un NAT por AZ. S3, DynamoDB y SQS son multi-AZ por diseño |
| Frontend en JavaScript | Build estático en S3 servido por CloudFront |
| Base relacional y no relacional | RDS PostgreSQL y DynamoDB |
| El backend consume 2 microservicios externos | Desde los workers vía SQS y NAT Gateway, con reintentos y DLQ |
| Soluciones distribuidas | Despliegue multi-AZ, red global de CloudFront, y servicios distribuidos por diseño: SQS, DynamoDB y ElastiCache |

#### AWS Well-Architected y responsabilidad compartida

- **Excelencia operacional:** servicios administrados y observabilidad centralizada en CloudWatch. Definir esta infraestructura como código (por ejemplo, con Terraform) queda fuera del alcance de esta prueba y es el siguiente paso natural.
- **Seguridad:** WAF en el edge, HTTPS con certificados de ACM, cifrado en reposo con KMS (RDS, DynamoDB y S3), tres capas de subredes, Security Groups encadenados, secretos en Secrets Manager y S3 privado.
- **Confiabilidad:** dos AZs en todas las capas, RDS Multi-AZ, reintentos y DLQ en SQS, backups automáticos de RDS y recuperación a un punto en el tiempo (PITR) en DynamoDB.
- **Eficiencia de rendimiento:** caché en el edge (CloudFront) y en la aplicación (ElastiCache), y autoscaling por demanda.
- **Optimización de costos:** Fargate y DynamoDB on-demand escalan a lo que se usa; lo estático se sirve desde S3 y CloudFront; una alarma de AWS Budgets avisa si el gasto supera lo previsto.
- **Sostenibilidad:** los recursos se ajustan a la demanda en lugar de dimensionarse para el pico.

Según el **modelo de responsabilidad compartida**, con Fargate, RDS y DynamoDB AWS se ocupa del hardware, el sistema operativo y los parches del motor. Queda del lado del equipo el código y las imágenes, los datos, los permisos de IAM, los Security Groups y la configuración de cada servicio: por ejemplo, activar el cifrado y los backups es responsabilidad del cliente, aunque AWS provea el mecanismo.

### Estimación de costos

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

La exportación completa de la calculadora está en [`prueba-1/estimacion-costos.pdf`](prueba-1/estimacion-costos.pdf). El NAT Gateway se calculó aparte con el [precio oficial](https://aws.amazon.com/vpc/pricing/) (0,045 USD por hora y por GB procesado), porque la calculadora exige cargar al menos un NAT regional al activar NAT Gateway; como el diseño usa dos zonales, se calcularon aparte.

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

## Prueba 2 — Deployment Django + React.js

Backend Django servido con gunicorn, frontend React compilado y servido por nginx, y Postgres. Todo se levanta con un único [`prueba-2/docker-compose.yml`](prueba-2/docker-compose.yml).

```
navegador ──► frontend (nginx :8080, publicado en :3000)
                 ├── /        → build estático de React
                 └── /api/    → backend (gunicorn :8000) ──► db (Postgres :5432)
```

Solo el frontend publica un puerto en el host. El backend y Postgres quedan accesibles únicamente dentro de la red de Docker.

### Cómo levantarlo en local

Requisitos: Docker con el plugin Compose v2 (`docker compose`) y Git.

```bash
git clone <url-del-repositorio>
cd <repositorio>/prueba-2
cp .env.example .env
docker compose up --build -d
```

El primer build tarda unos minutos porque compila el frontend y las dependencias de Python. Los valores de `.env.example` sirven para probar en local; en cualquier otro ambiente hay que cambiar al menos `POSTGRES_PASSWORD` y `SECRET_KEY`.

#### Cómo verificarlo

1. Los tres servicios tienen que figurar como `healthy` (db y backend) o `running` (frontend):

   ```bash
   docker compose ps
   ```

2. Abrir <http://localhost:3000> e iniciar sesión con el usuario de prueba que carga el fixture:

   - **Email:** `test@admin.com`
   - **Contraseña:** `12345678`

3. Probar la API a través de nginx (la respuesta incluye un token JWT):

   ```bash
   curl -X POST http://localhost:3000/api/users/login \
     -H "Content-Type: application/json" \
     -d '{"email": "test@admin.com", "password": "12345678"}'
   ```

4. Si algo falla, revisar los logs:

   ```bash
   docker compose logs -f backend
   ```

#### Cómo bajarlo

```bash
docker compose down      # detiene y borra los contenedores; los datos quedan en el volumen
docker compose down -v   # además borra el volumen de Postgres
```

### Variables de entorno

Toda la configuración vive en un único archivo `prueba-2/.env`, generado a partir de `prueba-2/.env.example`. El `.env` real está en `.gitignore`; solo se versiona el ejemplo.

| Variable | La usa | Descripción |
|---|---|---|
| `POSTGRES_DB` | Postgres y Django | Nombre de la base. El compose se la pasa a Django como `SQL_DATABASE` |
| `POSTGRES_USER` | Postgres y Django | Usuario de la base. El compose se lo pasa a Django como `SQL_USER` |
| `POSTGRES_PASSWORD` | Postgres y Django | Contraseña de ese usuario. El compose se la pasa a Django como `SQL_PASSWORD` |
| `SQL_ENGINE` | Django | Motor de base de datos |
| `SQL_HOST` | Django | Host de la base: `db`, el nombre del servicio en docker-compose (DNS interno de la red de Docker) |
| `SQL_PORT` | Django | Puerto de Postgres |
| `SECRET_KEY` | Django | Clave criptográfica de Django; en un ambiente real, un valor largo y aleatorio |
| `DEBUG` | Django | `0` desactiva el modo debug (no expone trazas de error) |
| `DJANGO_ALLOWED_HOSTS` | Django | Hosts aceptados, separados por espacio. Al desplegar en un servidor hay que agregar su IP o dominio |

Las tres variables `POSTGRES_*` son obligatorias: si falta alguna, `docker compose` se detiene con un mensaje que indica cuál definir (sintaxis `${VAR:?mensaje}`), en lugar de levantar un Postgres que no arranca por una contraseña vacía.

> **Nota:** la imagen de Postgres lee `POSTGRES_*` solo al inicializar un volumen vacío. Si se modifican después del primer arranque, hay que recrear el volumen con `docker compose down -v` (esto borra los datos).

#### Por qué un solo `.env` y no se usa `backend/.env.postgres`

El template original traía `backend/.env.postgres` con las credenciales de Postgres. Se reemplazó por un `.env` único en `prueba-2/` por tres motivos:

1. **Una sola fuente de verdad.** Postgres y Django necesitan las mismas credenciales, pero las leen con nombres distintos: la imagen oficial de Postgres usa `POSTGRES_USER`, `POSTGRES_PASSWORD` y `POSTGRES_DB` para crear la base, y Django (`core/settings.py`) usa `SQL_USER`, `SQL_PASSWORD` y `SQL_DATABASE` para conectarse. Cada credencial se define una sola vez, como `POSTGRES_*`, y el `docker-compose.yml` la mapea al nombre que espera Django en el `environment` del backend. Así no hay dos valores que mantener iguales a mano.
2. **Secretos fuera del repositorio.** `.env.postgres` estaba versionado con credenciales (`user`/`password`). Ahora solo se versiona `.env.example`, con valores de ejemplo. En un ambiente real estos valores vendrían de un gestor de secretos (ver [despliegue en AWS](#cómo-desplegarlo-en-aws)) y no de un archivo.
3. **Variables que no correspondían.** `.env.postgres` incluía `DATABASE=postgres`, que la imagen de Postgres ignora: solo la leía el `entrypoint.sh` de Django para esperar a la base con un loop de `nc`. Esa espera se reemplazó por un `healthcheck`, así que la variable dejó de ser necesaria.

`docker compose` lee automáticamente el `.env` ubicado junto al `docker-compose.yml`. El servicio `db` recibe solo las tres variables `POSTGRES_*`, y el backend recibe el archivo completo con `env_file`, más el mapeo a `SQL_*`.

### Versiones

Criterio: la última versión estable con soporte que sea compatible con la aplicación.

| Componente | Versión | Justificación |
|---|---|---|
| Postgres | `postgres:18-alpine` | Última major estable. Desde la imagen 18 el volumen se monta en `/var/lib/postgresql` (antes `/var/lib/postgresql/data`). |
| Node (solo build) | `node:22-alpine` | LTS en mantenimiento, con soporte hasta abril de 2027. Se probó primero `node:24` (Active LTS), pero `npm ci` falla: el npm de Node 24 exige en el lockfile una entrada de `fsevents` que el `package-lock.json` original no tiene. Se eligió Node 22, con el que el lockfile es válido, en lugar de regenerar el lockfile, porque eso cambiaría el árbol de dependencias de la aplicación. |
| nginx | `nginxinc/nginx-unprivileged:1.30-alpine` | Rama stable vigente. Variante sin root. |
| Python | `python:3.10-slim` | Limitada por la aplicación: Django 4.0 soporta hasta Python 3.10, que ya no tiene soporte. Queda como deuda técnica: se recomienda actualizar Django a una versión LTS vigente para poder subir Python. |
| psycopg2 | `2.9.9` (la app traía `2.9.0`) | Actualización de parche dentro de la misma rama 2.9: no cambia la API, solo suma correcciones. Entre ellas, un arreglo de compilación cuando `pg_config` devuelve vacío (2.9.7) y los códigos de error de PostgreSQL 15 (2.9.4). No era obligatoria: se comprobó que 2.9.0 también compila en `python:3.10-slim`. Se subió porque el driver se compila contra un libpq actual y se conecta a Postgres 18, y la 2.9.0 es anterior a esas versiones. |
| gunicorn | `23.0.0` | Agregado: servidor WSGI de producción. La app no traía ninguno. |

### Justificación del deployment

**Un proceso por contenedor, sin supervisor.** La consigna menciona supervisor como opción. Se descartó en favor de un contenedor por proceso (nginx, gunicorn, Postgres):

- cada servicio escala por separado (por ejemplo, más réplicas del backend sin duplicar el frontend);
- los logs de cada proceso salen por stdout del contenedor y se ven con `docker compose logs <servicio>`;
- las señales de apagado (`SIGTERM`) llegan directo al proceso, sin un intermediario;
- reinicios y healthchecks los maneja el orquestador (Docker Compose acá, ECS o Kubernetes en la nube), que es justamente el rol que cumpliría supervisor dentro de un contenedor.

**gunicorn en lugar de `runserver`.** `manage.py runserver` es el servidor de desarrollo de Django: un solo proceso, sin control de workers y no pensado para tráfico real. gunicorn es un servidor WSGI de producción que corre varios workers (3 en este caso). El `entrypoint.sh` termina con `exec "$@"`, así gunicorn reemplaza al shell como PID 1 y recibe las señales de apagado.

**nginx como servidor estático y reverse proxy.** React se compila (`npm run build`) en una etapa del Dockerfile, y la imagen final solo contiene nginx con los archivos estáticos: ni Node ni `node_modules` llegan a producción. nginx además reenvía `/api/` al backend:

- el navegador habla con un único origen, así que no hace falta configurar CORS;
- el backend no expone puertos al host;
- el frontend usa la ruta relativa `/api/`, por lo que la misma imagen sirve en cualquier dominio sin recompilar.

**Healthchecks en lugar del loop de `nc`.** El `entrypoint.sh` original esperaba a Postgres con un loop de `nc` y `sleep`. Eso solo comprueba que el puerto esté abierto y mezcla la orquestación con el código de la app. Ahora cada dependencia declara cuándo está lista y Compose ordena el arranque con `depends_on: condition: service_healthy`:

- **db:** `pg_isready -h localhost`. El `-h localhost` fuerza la conexión por TCP: durante la primera inicialización, Postgres levanta un servidor temporal que solo escucha por socket unix, y sin `-h` el healthcheck podía dar `healthy` antes del arranque real.
- **backend:** un one-liner de Python que abre un socket a `localhost:8000`, porque la imagen slim no trae `curl`. Como gunicorn arranca recién después de `migrate` y `loaddata`, que el puerto acepte conexiones significa que el backend está listo. Así el frontend no devuelve 502 mientras corren las migraciones.

**Por qué se sacaron `makemigrations` y `flush` del entrypoint.**

- `makemigrations` genera archivos de migración nuevos a partir de los modelos. Es una tarea de desarrollo: las migraciones se generan, se revisan y se versionan junto con el código. Correrlo en cada arranque podría crear migraciones distintas en cada contenedor, que no están en el repositorio. En el arranque solo se aplica `migrate`.
- `flush --no-input` **borraba todos los datos de la base en cada arranque**. Con `restart: unless-stopped`, cualquier reinicio del contenedor perdía la información.

### Limitaciones conocidas y deuda técnica

- **`loaddata` corre en cada arranque.** El fixture `initial_data.json` crea el usuario de prueba con `pk=1`, así que cada reinicio del backend vuelve a dejar ese usuario con los valores del fixture (por ejemplo, restaura la contraseña si alguien la cambió). Es aceptable para esta prueba porque garantiza el usuario de demo, pero no para un ambiente real: ahí la carga inicial se haría una sola vez, como tarea aparte.
- **`pytest-django` queda en la imagen de producción.** Es una dependencia de tests que está en `requirements.txt` junto con las de ejecución. Lo correcto sería separarla en un `requirements-dev.txt`; no se cambió para no tocar las dependencias de la aplicación.
- **Dependencias del frontend sin uso.** `package.json` declara paquetes que el código de `src/` no importa:
  - `eslintrc`: tiene un nombre parecido al paquete oficial `@eslint/eslintrc`, pero no es ese, y arrastra ESLint 4 como dependencia;
  - `jquery`;
  - `react-nvd3`;
  - `styled-components`.

  El build multi-stage evita que lleguen a la imagen final, porque solo se copia el resultado de `npm run build`. Igual se recomienda al equipo de desarrollo eliminarlos: suman superficie de ataque y tiempo de instalación en cada build.
- **Python 3.10 sin soporte.** Ver [Versiones](#versiones).

### Cómo desplegarlo en AWS

Propuesta con servicios administrados, para no operar servidores ni la base de datos:

1. **Imágenes en Amazon ECR.** Se crea un repositorio por imagen (backend y frontend) y se suben taggeadas con el SHA del commit (nunca solo `latest`), para saber exactamente qué versión corre y poder volver atrás.
2. **Contenedores en Amazon ECS con Fargate.** Un servicio ECS por componente, con su task definition, corriendo en subnets privadas de al menos dos zonas de disponibilidad. Fargate elimina la gestión de instancias EC2. El backend se escala por separado del frontend.
3. **Base de datos en Amazon RDS for PostgreSQL** (Multi-AZ) en lugar del contenedor de Postgres. RDS resuelve backups automáticos, parches y failover. El security group de RDS solo acepta conexiones desde el security group del backend.
4. **Secretos en AWS Secrets Manager.** `POSTGRES_PASSWORD` y `SECRET_KEY` se guardan como secretos y la task definition los inyecta como variables de entorno al arrancar el contenedor. El rol de ejecución de la tarea tiene permiso para leer solo esos secretos. El resto de la configuración (`SQL_HOST` con el endpoint de RDS, `DJANGO_ALLOWED_HOSTS` con el dominio) va como variables de entorno normales.
5. **Application Load Balancer** en subnets públicas, como único punto de entrada, con HTTPS mediante un certificado de AWS Certificate Manager. Hay dos formas de rutear:
   - **Simple:** el ALB envía todo al servicio del frontend y nginx sigue haciendo de proxy de `/api/` hacia el backend (con Service Connect o Cloud Map, para que el nombre `backend` se resuelva igual que en Compose).
   - **Alternativa:** una regla del ALB envía `/api/*` directo al servicio del backend y el resto al frontend. Así nginx deja de hacer de proxy.

**Migraciones:** con varias réplicas del backend, correr `migrate` en el entrypoint de cada una puede generar una carrera. En ECS conviene correrlo como una tarea única antes de actualizar el servicio y sacarlo del entrypoint.

---

## Prueba 3 — CI/CD

Un cambio en `prueba-3/index.html` (o en cualquier archivo de `prueba-3/`) dispara el build de la imagen y termina actualizando el servicio, primero en staging y, con un release, en producción.

| Ambiente | URL | Cuándo se despliega |
|---|---|---|
| Staging | http://54.236.97.25:8080 ([`/version.txt`](http://54.236.97.25:8080/version.txt)) | Automáticamente con cada push a `main` |
| Producción | http://54.236.97.25 ([`/version.txt`](http://54.236.97.25/version.txt)) | Con un tag `prueba3-vX.Y.Z`, previa aprobación manual |

`/version.txt` devuelve el SHA del commit con el que se buildeó la imagen: es la forma de verificar qué versión corre en cada ambiente.

### Flujo completo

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

### Cómo probarlo en local

```bash
cd prueba-3
cp .env.example .env
docker compose up --build
```

Queda en http://localhost:8080 y http://localhost:8080/version.txt devuelve `dev`.

### CI

Workflow: [`.github/workflows/prueba-3-ci.yml`](.github/workflows/prueba-3-ci.yml).

- **En cada pull request** hacia `develop` o `main`: lint del Dockerfile con hadolint, build de la imagen y smoke test. No publica nada ni usa secretos.
- **En cada push a `develop`:** lo mismo, y además publica la imagen en Docker Hub.

#### Tags de la imagen

Cada build publica dos tags:

- **El SHA completo del commit:** es inmutable y es el que usan los ambientes. Permite saber exactamente qué versión corre y volver a una anterior.
- **`latest`:** un atajo para pruebas manuales, que se pisa en cada publicación. Como se publica desde `develop`, **`latest` es lo último integrado en `develop`, no lo que está en producción**: puede contener cambios que todavía no pasaron por staging. Ningún ambiente despliega `latest`.

#### Por qué el filtro `paths: prueba-3/**`

El repositorio tiene tres pruebas, y el pipeline solo tiene que correr cuando cambia algo de esta. El filtro incluye toda la carpeta `prueba-3/` y el propio workflow, en lugar de solo el `index.html`, porque un cambio en el `Dockerfile`, en el `docker-compose.yml` o en el workflow también cambia lo que se buildea o cómo se prueba. El costo es que un cambio que no afecta la imagen (por ejemplo, el `.env.example`) también publica una imagen nueva. Para una imagen de este tamaño es preferible eso a que un cambio relevante quede sin buildear.

#### Por qué no hay caché de build ni digest fijo

- **Caché de build:** la imagen tiene dos capas propias, la copia del `index.html` y la generación de `version.txt`, y las dos cambian en cada build. Una caché (por ejemplo `cache-from: type=gha`) no ahorraría tiempo y sumaría configuración. En una imagen con dependencias, como el backend de la Prueba 2, sí convendría.
- **Digest fijo:** la base está fijada como `nginxinc/nginx-unprivileged:1.30-alpine`, que recibe los parches de seguridad de la rama 1.30 sin cambios de versión menor. Fijarla por digest (`@sha256:...`) haría el build totalmente reproducible, pero obliga a actualizar el digest a mano o con Dependabot para recibir esos parches. Para esta prueba se priorizó recibir los parches con un tag de versión menor fijada, el mismo criterio que en la Prueba 2.

### CD

Workflows:

| Workflow | Disparador | Qué hace |
|---|---|---|
| [`prueba-3-staging.yml`](.github/workflows/prueba-3-staging.yml) | Push a `main` (o manual desde `main`) | Resuelve la imagen y despliega staging |
| [`prueba-3-release.yml`](.github/workflows/prueba-3-release.yml) | Tag `prueba3-vX.Y.Z` | Valida el tag, re-etiqueta la imagen y despliega producción con aprobación |
| [`prueba-3-rollback.yml`](.github/workflows/prueba-3-rollback.yml) | Manual (`workflow_dispatch`) | Despliega en el ambiente elegido un SHA o un tag anterior |
| [`prueba-3-deploy.yml`](.github/workflows/prueba-3-deploy.yml) | Reutilizable (`workflow_call`) | El deploy en sí: lo usan los tres anteriores |

#### Cómo se resuelve la imagen a desplegar

El CI publica imágenes solo desde `develop`, etiquetadas con el SHA de cada commit. El commit de `main` tiene otro SHA, así que el deploy no lo puede usar directamente. El script [`.github/scripts/resolve-prueba3-image.sh`](.github/scripts/resolve-prueba3-image.sh) busca en `develop` el commit cuyo `prueba-3/` es **idéntico en contenido** al de la ref a desplegar y devuelve su SHA. Antes de desplegar se verifica que esa imagen exista en Docker Hub. Si se mergeó a `main` antes de que terminara el CI de `develop`, staging espera hasta 5 minutos a que la imagen se publique en lugar de fallar.

Se resuelve por contenido y no por historial para que el deploy no dependa de cómo se mergeó el PR a `main` (merge commit, squash o rebase). La primera versión usaba `git log -1 -- prueba-3/` y falló justamente cuando un PR a `main` entró con squash (ver la entrada 19 de [`docs/ai-usage.md`](docs/ai-usage.md)).

#### Qué hace un deploy

El workflow reutilizable se conecta por SSH a la EC2 con el usuario `deploy`, copia `docker-compose.yml` y [`deploy.sh`](prueba-3/deploy.sh) a la carpeta del ambiente (`/opt/prueba3/staging` o `/opt/prueba3/production`) y ejecuta el script, que:

1. Escribe el `.env` del ambiente (imagen, tag, puerto y nombre del proyecto de compose).
2. Ejecuta `docker compose up -d --no-build --pull always --wait`: baja la imagen, nunca buildea en el servidor y espera a que el healthcheck dé `healthy`.
3. Verifica que `/version.txt` devuelva el SHA esperado.
4. **Si algo falla, vuelve automáticamente a la versión anterior** y termina con error, así el workflow queda en rojo.
5. Registra cada intento en `deploys.log` (`ok`, `failed` o `restored`).

Después, el workflow hace un smoke test **desde afuera** contra la IP pública, que además comprueba el grupo de seguridad y el mapeo de puertos.

Cada ambiente es un proyecto de compose distinto (`prueba3-staging` y `prueba3-production`), con su carpeta, su `.env` y su puerto, así que pueden correr versiones diferentes en el mismo servidor. Los deploys de un mismo ambiente no corren en paralelo (`concurrency` por ambiente) y uno en curso nunca se cancela.

#### Release a producción

```bash
git checkout main
git pull
git tag -a prueba3-v1.0.0 -m "Prueba 3 v1.0.0"
git push origin prueba3-v1.0.0
```

El workflow valida que el tag tenga el formato `prueba3-vX.Y.Z` y que apunte a un commit de `main`. Si la versión ya existe en Docker Hub, solo la acepta cuando apunta a la misma imagen: los tags de versión no se sobrescriben, pero un release rechazado en la aprobación o fallido se puede reintentar con *Re-run all jobs*. Después crea el tag de versión sobre la imagen existente con `docker buildx imagetools create`, sin rebuild, y el deploy queda esperando aprobación en *Actions → Review deployments*.

#### Rollback

*Actions → Prueba 3 - Rollback → Run workflow* (desde `main`), eligiendo el ambiente y la versión: un SHA completo de 40 caracteres o un tag `prueba3-vX.Y.Z`. La versión se valida con una expresión regular y se pasa al script por variable de entorno, no interpolada, para evitar inyección de comandos. En producción también requiere aprobación.

El SHA esperado se lee del `version.txt` de la propia imagen, que es la fuente de verdad: no depende de cómo esté hoy el historial de `develop`.

Hay dos niveles de rollback: el **automático**, dentro de `deploy.sh`, cuando un deploy nuevo no levanta, y el **manual**, para volver atrás una versión que levantó bien pero tiene un problema funcional. El rollback automático usa la imagen anterior que ya está en el servidor (`--pull missing`), así funciona aunque Docker Hub no responda.

**Limitación:** el rollback cambia la imagen, no el `docker-compose.yml`. Cada deploy copia el compose actual del repositorio, así que un cambio en el compose tiene que ser compatible con las versiones anteriores de la imagen. Si un compose roto hace fallar un deploy, el rollback automático también falla y hay que corregirlo con un nuevo commit.

#### Seguridad del pipeline

- **SSH nativo** (`ssh`/`scp`) en lugar de actions de terceros como `appleboy/ssh-action`: la clave privada no pasa por código que no controlo.
- **Host key verificada** (`StrictHostKeyChecking yes` con `known_hosts` cargado desde un secret): si alguien se hace pasar por el servidor, la conexión falla.
- **Usuario `deploy` dedicado**, sin contraseña ni `sudo`, con una clave que solo existe en los secrets de GitHub. La clave de administración es otra.
- **GitHub Environments:** los secrets del servidor están por ambiente; producción exige aprobación manual y solo acepta deploys desde `main` o tags `prueba3-v*`.
- **Inputs no interpolados** en los scripts (`env:`), y `permissions: contents: read` en todos los workflows.
- **Argumentos validados en el runner** antes de mandarlos por SSH: el shell remoto interpreta la línea de comando antes de ejecutar `deploy.sh`, así que la validación tiene que estar del lado que envía.

#### Cómo replicar el entorno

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

#### Decisiones y trade-offs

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

---

## Uso de IA

Usé IA para generar e iterar la implementación y como revisor independiente. Las decisiones son mías: probé cada cambio, cuestioné las propuestas y registré qué acepté y qué descarté.

- **Registro de decisiones:** [docs/ai-usage.md](docs/ai-usage.md). Para cada interacción relevante: qué pedí, qué propuso la IA y qué decidí y por qué, incluyendo lo que descarté. Incluye los prompts y los conceptos aplicados.
- **Revisiones del subagente:** [docs/reviews/](docs/reviews/). La devolución completa de cada revisión y qué se hizo con cada hallazgo.

**Herramientas:**

- **Claude** (claude.ai, app de escritorio): análisis de la consigna y de mi solución de una postulación anterior, e implementación iterativa de la Prueba 2 (Dockerfiles, docker-compose, nginx, entrypoint y primera versión de la documentación). Accedía a los archivos del repositorio mediante el conector de la app de escritorio.
- **Claude Code:** aplicar las decisiones tomadas sobre la revisión, validar el stack de punta a punta y documentar.
- **Subagente propio `devops-reviewer`** ([.claude/agents/devops-reviewer.md](.claude/agents/devops-reviewer.md)): revisión independiente contra la consigna; no modifica archivos.
- **Reglas de proyecto** ([CLAUDE.md](CLAUDE.md)): convenciones que la IA tiene que respetar.

**MCPs:** el conector de archivos de la app de escritorio de Claude (para leer y escribir en el repositorio) y búsqueda web (para verificar versiones y ciclos de soporte en las fuentes oficiales).

**Conceptos aplicados:** ver [docs/ai-usage.md](docs/ai-usage.md#conceptos-aplicados).
