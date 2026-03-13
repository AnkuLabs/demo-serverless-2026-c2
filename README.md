# Masterclass: Optimizacion de Spring Boot en AWS Lambda

Demo progresiva que muestra como optimizar el cold start de aplicaciones Spring Boot en AWS Lambda, desde ~8.7 segundos hasta ~1 segundo.

## Objetivo

Demostrar de forma practica y progresiva las diferentes tecnicas de optimizacion para reducir el tiempo de arranque (cold start) de aplicaciones Spring Boot ejecutandose como AWS Lambda.

## Estructura del Repositorio

```
demo-serverless/
├── step-00-spring-boot-api/        # API REST tradicional (baseline local)
├── step-01-baseline/               # Lambda con JPA + Servlet Container
├── step-02-spring-cloud-function/  # Spring Cloud Function (sin Tomcat)
├── step-03-dynamodb/               # DynamoDB (sin JPA) - el cambio clave
├── step-04-snapstart/              # AWS SnapStart habilitado
├── step-05-native/                 # GraalVM Native Image
├── scripts/                        # Scripts de despliegue y medicion
└── README.md                       # Este archivo
```

## Resumen de Steps

| Step | Descripcion | Cold Start | Mejora | Aprendizaje Clave |
|------|-------------|------------|--------|-------------------|
| **Step 00** | API Spring Boot local | ~2-3s | - | Baseline local |
| **Step 01** | JPA + Servlet Container | ~8,700ms | baseline | El problema: JPA es pesado |
| **Step 02** | Spring Cloud Function | ~8,400ms | 4% | Quitar Tomcat NO resuelve el problema |
| **Step 03** | DynamoDB (sin JPA) | ~6,300ms | **28%** | Quitar JPA SI resuelve el problema |
| **Step 04** | SnapStart | ~2,000ms | **77%** | AWS SnapStart es game-changer |
| **Step 05** | GraalVM Native | ~1,100ms | **88%** | Native = estado del arte |

**Total: ~8,700ms → ~1,100ms = 87% de reduccion**

## Requisitos Previos

### Software necesario

- **Java 21** (Amazon Corretto recomendado)
- **Maven 3.8+**
- **AWS CLI** configurado con credenciales
- **SAM CLI** para deployment
- **Docker** (para GraalVM Native build)

### Configuracion AWS

```bash
# Configurar AWS CLI
aws configure

# Verificar configuracion
aws sts get-caller-identity

# Verificar SAM
sam --version
```

## Guia Rapida

### 1. Ejecutar API Local (Step 0)

```bash
cd step-00-spring-boot-api
mvn spring-boot:run

# En otra terminal
curl http://localhost:8080/products
```

### 2. Desplegar un Step en Lambda

```bash
# Desplegar Step 1 en us-east-1
./scripts/deploy.sh step-01-baseline us-east-1

# Desplegar Step 4 (SnapStart) en us-east-1
./scripts/deploy.sh step-04-snapstart us-east-1
```

### 3. Medir Cold Start

```bash
./scripts/measure.sh 01  # Mide step-01-baseline
./scripts/measure.sh 04  # Mide step-04-snapstart
```

### 4. Limpiar Recursos

```bash
# Eliminar todos los stacks de una region
./scripts/cleanup.sh us-east-1
```

## Detalles de Cada Step

### Step 0: API Spring Boot Tradicional

**Proposito**: Baseline local para comparacion

- Spring Boot 3.2.2 con Java 21
- CRUD de productos con H2 en memoria
- Tiempo de arranque: ~2-3 segundos

**Ejecutar**:
```bash
cd step-00-spring-boot-api
mvn spring-boot:run
```

---

### Step 1: Baseline - JPA + Servlet Container

**Proposito**: Mostrar el "peor caso" - JPA + servidor completo en Lambda

- Usa `aws-serverless-java-container-springboot3`
- JPA + Hibernate + H2 Database
- Cold Start: ~8,700ms

**Por que es lento**:
- Inicializa Hibernate (~3,500ms)
- Inicializa servidor embebido
- Carga todas las autoconfiguraciones

**Desplegar**:
```bash
./scripts/deploy.sh step-01-baseline us-east-1
```

---

### Step 2: Spring Cloud Function

**Proposito**: Eliminar el servidor Tomcat embebido

- Reemplaza servlet container por Spring Cloud Function
- No arranca servidor HTTP
- Cold Start: ~8,400ms (mejora minima: 4%)

**Aprendizaje clave**: Quitar Tomcat NO resuelve el problema. JPA/Hibernate sigue siendo el cuello de botella (~3,500ms).

**Desplegar**:
```bash
./scripts/deploy.sh step-02-spring-cloud-function us-east-1
```

---

### Step 3: DynamoDB - El Cambio Clave

**Proposito**: Eliminar JPA y usar el patron serverless correcto

**El problema con JPA en Lambda**:
- Hibernate fue disenado para servidores 24/7
- Inicializacion pesada: ~3,500ms (70% del cold start)
- No escala bien con funciones efimeras

**La solucion: DynamoDB**:
- AWS SDK v2 con CRT HTTP Client
- Sin pool de conexiones persistentes
- Cold Start: ~6,300ms (**mejora 28%**)

**Desplegar**:
```bash
./scripts/deploy.sh step-03-dynamodb us-east-1
```

Ver [CHANGES-02-to-03.md](CHANGES-02-to-03.md) para detalles.

---

### Step 4: AWS SnapStart

**Proposito**: El "wow moment" de la demo

**Que es SnapStart?**
- AWS toma snapshot de JVM despues de inicializar
- Cold starts restauran desde el snapshot
- No requiere cambios de codigo

**Configuracion** (template.yaml):
```yaml
SnapStart:
  ApplyOn: PublishedVersions
AutoPublishAlias: live
MemorySize: 1024  # Mas memoria = restore mas rapido
```

**Cold Start**: ~2,000ms (**mejora 77%** desde baseline)

**Consideraciones**:
- Solo Java 11, 17, 21
- Cuidado con UUIDs y conexiones de red en init

**Desplegar**:
```bash
./scripts/deploy.sh step-04-snapstart us-east-1
```

Ver [CHANGES-03-to-04.md](CHANGES-03-to-04.md) para detalles.

---

### Step 5: GraalVM Native Image

**Proposito**: Maxima optimizacion con compilacion nativa

**Que es GraalVM Native Image?**
- Compila la aplicacion a binario nativo
- No usa JVM en runtime
- Arranque instantaneo

**Build**:
```bash
cd step-05-native
./build-native.sh  # Usa Docker, tarda ~6-10 minutos
```

**Cold Start**: ~1,100ms (**mejora 88%** desde baseline)

**Trade-offs**:
- Tiempo de compilacion largo (6-10 min)
- JPA/Hibernate no funciona bien
- Datos en memoria para esta demo

**Desplegar**:
```bash
./scripts/deploy.sh step-05-native us-east-1
```

Ver [CHANGES-04-to-05.md](CHANGES-04-to-05.md) para detalles.

---

## Scripts Incluidos

### deploy.sh

Despliega un step especifico en una region.

```bash
./scripts/deploy.sh <step-folder> [region] [profile]
./scripts/deploy.sh step-01-baseline us-east-1 my-profile
```

### measure.sh

Mide cold starts y muestra tiempos HTTP.

```bash
./scripts/measure.sh <step-number> [requests]
./scripts/measure.sh 03 10  # Mide step-03-dynamodb con 10 requests
```

### cleanup.sh

Elimina todos los stacks de una region.

```bash
./scripts/cleanup.sh <region>
./scripts/cleanup.sh us-east-1
```

---

## Flujo de la Masterclass

### Preparacion (antes de la demo)

1. **Desplegar todos los steps**:
   ```bash
   for step in step-01-baseline step-02-spring-cloud-function step-03-dynamodb step-04-snapstart step-05-native; do
     ./scripts/deploy.sh $step us-east-1
   done
   ```

2. **Compilar GraalVM Native** (tarda ~10 min):
   ```bash
   cd step-05-native
   ./build-native.sh
   ```

### Durante la Demo

| Tiempo | Actividad | Comando |
|--------|-----------|---------|
| 0-5min | Introduccion + Estructura | `tree -L 1` |
| 5-10min | Step 0: Ejecutar local | `mvn spring-boot:run` |
| 10-15min | Step 1: Baseline, medir | `./scripts/measure.sh 01` |
| 15-20min | Step 2: Quitar Tomcat (no ayuda) | `./scripts/measure.sh 02` |
| 20-30min | **Step 3: DynamoDB (mejora real)** | `./scripts/measure.sh 03` |
| 30-40min | **Step 4: SnapStart (WOW)** | `./scripts/measure.sh 04` |
| 40-50min | Step 5: GraalVM Native | `./scripts/measure.sh 05` |
| 50-60min | Tabla comparativa + Q&A | |

### Despues de la Demo

```bash
# Limpiar recursos
./scripts/cleanup.sh us-east-1
```

---

## Tabla Comparativa Final

| Step | Enfoque | Cold Start | Warm | Mejora |
|------|---------|------------|------|--------|
| 01 | JPA + Servlet | ~8,700ms | ~1,100ms | baseline |
| 02 | Spring Cloud Function | ~8,400ms | ~1,100ms | 4% |
| **03** | **DynamoDB** | **~6,300ms** | ~1,200ms | **28%** |
| **04** | **SnapStart** | **~2,000ms** | ~1,100ms | **77%** |
| **05** | **Native** | **~1,100ms** | ~1,100ms | **88%** |

---

## Provisioned Concurrency (Bonus)

Para eliminar cold starts completamente:

```bash
# Habilitar 2 instancias pre-calentadas
aws lambda put-provisioned-concurrency-config \
  --function-name demo-step04-snapstart \
  --qualifier live \
  --provisioned-concurrent-executions 2 \
  --region us-east-1

# Deshabilitar
aws lambda delete-provisioned-concurrency-config \
  --function-name demo-step04-snapstart \
  --qualifier live \
  --region us-east-1
```

**Costo**: ~$0.08/hora por instancia

---

## Documentacion Adicional

- **[CHANGES-00-to-01.md](CHANGES-00-to-01.md)**: Local a Lambda
- **[CHANGES-01-to-02.md](CHANGES-01-to-02.md)**: Servlet a Spring Cloud Function
- **[CHANGES-02-to-03.md](CHANGES-02-to-03.md)**: JPA a DynamoDB (cambio clave)
- **[CHANGES-03-to-04.md](CHANGES-03-to-04.md)**: SnapStart
- **[CHANGES-04-to-05.md](CHANGES-04-to-05.md)**: GraalVM Native

---

## Troubleshooting

### Error: "User is not authorized"

```bash
aws sts get-caller-identity
aws iam get-user
```

### SAM deploy falla

```bash
sam --version
aws configure list
```

### Cold start mas alto de lo esperado

- Primera invocacion despues del deployment es siempre lenta
- Esperar 15+ minutos para cold start real
- Aumentar memoria si es necesario

### GraalVM build falla

```bash
# Verificar memoria de Docker (necesita 8GB+)
docker info | grep "Total Memory"
```

---

## Recursos Adicionales

- [AWS Lambda SnapStart](https://docs.aws.amazon.com/lambda/latest/dg/snapstart.html)
- [Spring Cloud Function](https://spring.io/projects/spring-cloud-function)
- [GraalVM Native Image](https://www.graalvm.org/latest/reference-manual/native-image/)
- [AWS Serverless Java Container](https://github.com/awslabs/aws-serverless-java-container)
- [DynamoDB Best Practices](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/best-practices.html)

---

## Autor

Masterclass creada para Ankua Academy

## Licencia

MIT
