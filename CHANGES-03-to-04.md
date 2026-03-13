# Cambios: Step-03 → Step-04

## Objetivo
Habilitar **AWS SnapStart** para pre-inicializar la JVM y Spring, reduciendo cold start dramaticamente.

## Cold Start
- **Step-03**: ~6,300ms (DynamoDB + Spring Cloud Function)
- **Step-04**: ~2,000ms (SnapStart)
- **Mejora**: ~68% (~4,300ms menos)

---

## Que es AWS SnapStart?

### Proceso Normal (Sin SnapStart)

```
Cada Cold Start:
┌─────────────────────────────────────┐
│ 1. Descargar codigo (JAR)   ~200ms  │
│ 2. Iniciar JVM              ~400ms  │
│ 3. Cargar clases            ~200ms  │
│ 4. Inicializar Spring       ~300ms  │
│ 5. Crear beans              ~200ms  │
│ 6. Ejecutar funcion          ~50ms  │
└─────────────────────────────────────┘
Total: ~1,350ms (cada vez)
```

### Con SnapStart

```
Primera vez (snapshot):
┌─────────────────────────────────────┐
│ 1. AWS arranca funcion              │
│ 2. JVM se inicia                    │
│ 3. Spring se inicializa             │
│ 4. Beans se crean                   │
│ 5. AWS toma SNAPSHOT de memoria     │
│ 6. Snapshot se guarda en cache      │
└─────────────────────────────────────┘

Cold Starts posteriores:
┌─────────────────────────────────────┐
│ 1. Restaurar snapshot       ~350ms  │
│ 2. Ejecutar funcion          ~50ms  │
└─────────────────────────────────────┘
Total: ~400ms (mucho mas rapido!)
```

---

## Cambios en Archivos

### 1. `template.yaml` - Configuracion SnapStart

**AGREGADO:**
```yaml
Globals:
  Function:
    Runtime: java21
    MemorySize: 1024  # Aumentado para restore mas rapido

Resources:
  ProductsApi:
    Type: AWS::Serverless::Function
    Properties:
      FunctionName: demo-step04-snapstart

      # SnapStart habilitado
      SnapStart:
        ApplyOn: PublishedVersions

      # Requerido para SnapStart
      AutoPublishAlias: live
```

### MemorySize: 1024

**Por que aumentar memoria?**
- Mas memoria = mas CPU en Lambda
- Restore del snapshot es mas rapido con mas CPU
- 512MB → 1024MB reduce restore time ~30%

```
SnapStart con 512MB:
└─ Restore Duration: ~500-600ms

SnapStart con 1024MB:
└─ Restore Duration: ~300-400ms
```

---

## Conceptos Clave

### ApplyOn: PublishedVersions

```yaml
SnapStart:
  ApplyOn: PublishedVersions
```

**Significado:**
- SnapStart solo aplica a versiones publicadas
- `$LATEST` NO usa SnapStart
- Cada deploy crea nueva version y nuevo snapshot

**Flujo:**
```
sam deploy
    ↓
Lambda version 123 creada
    ↓
AWS ejecuta init phase
    ↓
Snapshot creado y cacheado
    ↓
Invocaciones restauran desde snapshot
    ↓
Nuevo deploy → version 124 → nuevo snapshot
```

---

### AutoPublishAlias: live

```yaml
AutoPublishAlias: live
```

**Que hace?**
- Publica version automaticamente en cada deploy
- Crea alias `live` apuntando a ultima version
- API Gateway invoca `function:live` (usa SnapStart)

**Sin AutoPublishAlias:**
```bash
# Tendriamos que publicar manualmente
aws lambda publish-version --function-name demo-step04
aws lambda update-alias --function-name demo-step04 --name live --function-version 123
```

---

### Init vs Restore Duration

**En CloudWatch Logs:**

```
Sin SnapStart:
REPORT Duration: 50ms  Init Duration: 6200ms  Memory: 512MB

Con SnapStart:
REPORT Duration: 50ms  Restore Duration: 350ms  Memory: 1024MB
                       ↑ RESTORE, no INIT
```

**Clave:** Buscar "Restore Duration" en lugar de "Init Duration"

---

## Limitaciones de SnapStart

### 1. Uniqueness (UUIDs, Random, Timestamps)

**Problema:**
```java
@Service
public class MyService {
    // Mismo UUID en todos los cold starts!
    private final String uuid = UUID.randomUUID().toString();

    @PostConstruct
    public void init() {
        // Timestamp del snapshot, no actual
        this.timestamp = Instant.now();
    }
}
```

**Solucion:**
```java
@Service
public class MyService {
    // Genera en cada invocacion
    public String generateRequestId() {
        return UUID.randomUUID().toString();
    }
}
```

### 2. Network Connections

**Problema:**
```java
@PostConstruct
public void init() {
    // Conexion del snapshot (estara cerrada)
    this.connection = createConnection();
}
```

**Solucion:** Reconectar en primera invocacion o usar CRaC hooks:
```java
@Override
public void afterRestore(Context<? extends Resource> context) {
    // Reconectar despues de restore
    this.connection = createConnection();
}
```

### 3. DynamoDB Client (Nuestro caso)

**Buenas noticias:** AWS SDK v2 maneja esto automaticamente:
- El cliente reconecta si la conexion esta stale
- No necesitamos CRaC hooks para DynamoDB

---

## Comparacion de Performance

```
Step-03 (sin SnapStart):
├─ JVM Init:         ~2,000ms
├─ Spring Init:      ~2,500ms
├─ DynamoDB SDK:       ~500ms
├─ First Request:      ~200ms
└─ Total Init:       ~6,300ms

Step-04 (con SnapStart):
├─ Restore:            ~350ms  (JVM + Spring ya inicializados)
├─ Reconnect SDK:       ~50ms
├─ First Request:       ~50ms
└─ Total:              ~450ms

Mejora: ~5,850ms (93% en Init Duration)
```

---

## Errores Comunes

### Error: SnapStart no se aplica

```bash
# Verificar configuracion
aws lambda get-function \
  --function-name demo-step04-snapstart \
  --query 'Configuration.SnapStart'

# Output esperado:
{
  "ApplyOn": "PublishedVersions",
  "OptimizationStatus": "On"
}
```

**Si OptimizationStatus es "Off":**
- Verificar que AutoPublishAlias este configurado
- Verificar que sea Java 11, 17, o 21

### Error: Invocando $LATEST

```bash
# MAL (no usa SnapStart)
aws lambda invoke --function-name demo-step04-snapstart out.json

# BIEN (usa SnapStart)
aws lambda invoke --function-name demo-step04-snapstart:live out.json
```

### Error: Init Duration en lugar de Restore

Si ves "Init Duration" en CloudWatch:
1. Verifica que invocas el alias `:live`
2. Verifica que SnapStart esta habilitado
3. Primera invocacion despues de deploy siempre es "Init" (crea snapshot)

---

## Comandos para Probar

```bash
# Build
cd step-04-snapstart
mvn clean package

# Deploy
sam build
sam deploy --guided

# Verificar SnapStart habilitado
aws lambda get-function \
  --function-name demo-step04-snapstart \
  --query 'Configuration.SnapStart'

# Test endpoint
curl https://[API-GATEWAY-URL]/products

# Ver Restore Duration en CloudWatch
aws logs filter-log-events \
  --log-group-name "/aws/lambda/demo-step04-snapstart" \
  --filter-pattern "Restore Duration" \
  --limit 5

# Comparar con step-03 (Init Duration)
aws logs filter-log-events \
  --log-group-name "/aws/lambda/demo-step03-dynamodb" \
  --filter-pattern "Init Duration" \
  --limit 5
```

---

## Cuando Usar SnapStart?

**Usar siempre que:**
- Runtime sea Java 11, 17, o 21
- No tengas problemas de uniqueness criticos
- Cold start de 300-500ms sea aceptable

**Considerar alternativas si:**
- Necesitas cold start <200ms → GraalVM Native
- Necesitas 0ms cold start → Provisioned Concurrency
- Tu codigo tiene muchas conexiones de red en init

---

## Siguiente Step

**Step-05** usa **GraalVM Native Image** para compilar a binario nativo, eliminando la JVM por completo y reduciendo cold start a ~1,100ms.
