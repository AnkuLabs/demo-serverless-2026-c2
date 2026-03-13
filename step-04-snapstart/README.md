# Step 4: Lambda con SnapStart

Este paso habilita **AWS Lambda SnapStart** - la optimización más impactante de AWS para funciones Java. Reduce el cold start de ~2-4 segundos a ~200-500ms tomando un snapshot de la JVM después de la inicialización.

## ¿Qué es SnapStart?

SnapStart es una característica de AWS Lambda que:

1. **Inicializa tu función** normalmente (carga código, arranca JVM, inicializa Spring)
2. **Toma un snapshot** del estado de memoria de la JVM
3. **Guarda el snapshot** encriptado y optimizado
4. **Restaura desde el snapshot** en lugar de inicializar desde cero en cada cold start

**Resultado**: Cold starts que son ~90% más rápidos que sin SnapStart.

## Cómo funciona

### Sin SnapStart:
```
Cold Start → Cargar código → Iniciar JVM → Iniciar Spring → Procesar request
             [~2-4 segundos total]
```

### Con SnapStart:
```
Cold Start → Restaurar snapshot → Procesar request
             [~200-500ms total]
```

El snapshot se crea **una vez** cuando publicas una nueva versión de la función. Todas las invocaciones posteriores restauran desde ese snapshot.

## Cambios respecto a Step 3 (DynamoDB)

### template.yaml

Solo necesitamos agregar 3 líneas:

```yaml
SnapStart:
  ApplyOn: PublishedVersions  # SnapStart se aplica a versiones publicadas
AutoPublishAlias: live        # Auto-publica y crea alias "live"
```

**Eso es todo**. No necesitas cambiar código Java.

### ¿Por qué AutoPublishAlias?

SnapStart requiere versiones publicadas de Lambda. `AutoPublishAlias` hace que:
- Cada deploy publique automáticamente una nueva versión
- Se cree/actualice un alias "live" apuntando a la última versión
- El snapshot se tome después de la inicialización

**API Gateway debe invocar el alias "live", no $LATEST**.

## Compilar

```bash
mvn clean package
```

Genera: `target/demo-snapstart-1.0.0-aws.jar` (mismo tamaño ~35MB)

## Desplegar con SAM

```bash
# Build
sam build

# Deploy (primera vez con --guided)
sam deploy --guided

# Deploy subsecuente
sam deploy
```

**IMPORTANTE**: Después del deploy, AWS:
1. Crea la función Lambda
2. Publica la versión 1
3. Inicializa la función (Init phase)
4. Toma el snapshot
5. Crea el alias "live" → versión 1

Este proceso toma ~30-60 segundos adicionales en el primer deploy.

## Probar la API

```bash
# Obtener URL del stack
aws cloudformation describe-stacks \
  --stack-name demo-step04-snapstart \
  --query 'Stacks[0].Outputs[?OutputKey==`ApiUrl`].OutputValue' \
  --output text

# Forzar cold start y medir
# (Actualizar variable de entorno fuerza nuevo cold start)
aws lambda update-function-configuration \
  --function-name demo-step04-snapstart:live \
  --environment "Variables={JAVA_TOOL_OPTIONS=-XX:+TieredCompilation -XX:TieredStopAtLevel=1 -XX:+UseSerialGC -Xms512m -Xmx512m,SPRING_CLOUD_FUNCTION_DEFINITION=handleRequest,FORCE_COLD_START=$(date +%s)}"

# Esperar a que se aplique el cambio
sleep 5

# Hacer request (será cold start)
curl https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products
```

## Metricas Esperadas

- **Cold Start**: ~2,000ms (mejora de ~68% vs Step 3)
- **Warm invocation**: ~40-100ms (sin cambios)
- **Tamano del JAR**: ~30MB (sin cambios)
- **Memoria usada**: ~200-300MB (sin cambios)
- **Snapshot size**: ~50-80MB (almacenado por AWS)

## Comparativa

| Metrica | Step 3 (DynamoDB) | Step 4 (SnapStart) | Mejora |
|---------|-------------------|-------------------|--------|
| Cold Start | ~6,300ms | ~2,000ms | 68% |
| Warm | ~40-100ms | ~40-100ms | - |
| Deploy Time | ~10s | ~40-60s | +30-50s |
| Costo Extra | - | Minimo | Snapshot storage |

## Observar SnapStart en acción

### Ver el proceso de snapshot

```bash
# Logs de CloudWatch durante el deploy
aws logs tail /aws/lambda/demo-step04-snapstart --follow
```

Verás líneas como:
```
INIT_START Runtime Version: java:21
RESTORE_START Runtime Version: java:21  ← Restaurando desde snapshot
RESTORE_REPORT Restore Duration: 245.67 ms  ← Tiempo de restauración
```

### Comparar Init vs Restore

**Sin SnapStart** (Step 3):
```
REPORT Init Duration: 3254.23 ms
```

**Con SnapStart** (Step 4):
```
REPORT Restore Duration: 245.67 ms
```

## Limitaciones y consideraciones

### 1. Requiere versiones publicadas
- No funciona con `$LATEST`
- Debes usar versiones o aliases

### 2. Estado del snapshot
- El snapshot captura el estado de memoria
- **Problema**: Timestamps, conexiones, randoms serán los mismos
- **Solución**: Usar hooks CRaC (opcional, no implementado en este step)

### 3. Conexiones de DB
Si tu aplicación abre conexiones durante la inicialización:
- Las conexiones estarán "congeladas" en el snapshot
- Al restaurar, pueden estar cerradas o expiradas
- **Solución**: Lazy initialization (ya habilitado) o hooks CRaC

### 4. Costo adicional
- Storage del snapshot: ~$0.00001 GB/mes
- Costo insignificante (centavos al mes)

## ¿Por qué es tan efectivo con Spring Boot?

Spring Boot tiene un startup pesado:
- Escaneo de componentes
- Inicialización de beans
- Configuración de JPA/Hibernate
- Conexión a datasource

SnapStart captura todo esto **ya hecho** y lo restaura en milisegundos.

## Trade-offs

**Ventajas**:
- Mejora dramática en cold start (~85% más rápido)
- Sin cambios de código
- Costo adicional negligible
- Funciona con cualquier framework Java

**Desventajas**:
- Deploy más lento (snapshot toma tiempo)
- Complejidad con estado mutable
- Solo disponible para Java (por ahora)
- No elimina el cold start completamente

## Eliminar

```bash
sam delete --stack-name demo-step04-snapstart
```

## Siguiente paso

En Step 5, exploraremos **GraalVM Native Image** - compilación nativa que elimina la JVM por completo y logra cold starts de ~100-300ms con menor consumo de memoria. Es más complejo pero aún más rápido.
