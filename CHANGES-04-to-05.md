# Cambios: Step-04 → Step-05

## Objetivo
Usar **GraalVM Native Image** para compilar a binario nativo, eliminando la JVM y logrando el cold start mas rapido posible.

## Cold Start
- **Step-04**: ~2,000ms (SnapStart)
- **Step-05**: ~1,100ms (Native)
- **Mejora**: ~45% (~900ms menos)

---

## Que es GraalVM Native Image?

### Compilacion JIT (Normal)

```
Codigo Java → Bytecode (.class) → JVM interpreta → JIT compila en runtime

Runtime:
┌─────────────────────────────────────┐
│ JVM                                 │
│ ├─ Classloader         ~200ms       │
│ ├─ Bytecode verifier   ~100ms       │
│ ├─ JIT Compiler        continuo     │
│ └─ Garbage Collector   continuo     │
└─────────────────────────────────────┘
```

### Compilacion AOT (Native)

```
Codigo Java → Analisis estatico → Binario nativo ejecutable

Runtime:
┌─────────────────────────────────────┐
│ Binario nativo                      │
│ └─ Ejecucion directa    ~50ms       │
└─────────────────────────────────────┘
```

**No hay JVM.** El binario se ejecuta directamente como cualquier programa C/C++.

---

## Cambios en Archivos

### 1. `pom.xml` - Sin JPA, Con Native Support

**IMPORTANTE:** Este step usa datos en memoria porque JPA/Hibernate no funciona bien con GraalVM Native.

```xml
<!-- Sin JPA - datos en memoria -->
<!-- Sin spring-boot-starter-data-jpa -->
<!-- Sin h2 database -->

<!-- Serializacion para API Gateway -->
<dependency>
    <groupId>com.amazonaws</groupId>
    <artifactId>aws-lambda-java-serialization</artifactId>
    <version>1.1.5</version>
</dependency>
```

**Spring Boot Buildpacks configurado:**
```xml
<plugin>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-maven-plugin</artifactId>
    <configuration>
        <image>
            <builder>paketobuildpacks/builder-jammy-tiny:latest</builder>
            <env>
                <BP_NATIVE_IMAGE>true</BP_NATIVE_IMAGE>
            </env>
        </image>
    </configuration>
</plugin>
```

---

### 2. `template.yaml` - Custom Runtime

```yaml
Globals:
  Function:
    # Custom runtime (no JVM)
    Runtime: provided.al2023
    MemorySize: 512

Resources:
  ProductsApi:
    Type: AWS::Serverless::Function
    Metadata:
      BuildMethod: makefile  # Usa Makefile para build
    Properties:
      FunctionName: demo-step05-native
      # El binario bootstrap es el handler
      Handler: bootstrap
      # Apunta al directorio con el binario
      CodeUri: target/native-image/
```

**provided.al2023:**
- Runtime personalizado basado en Amazon Linux 2023
- Lambda ejecuta el archivo `bootstrap` directamente
- No incluye JVM

---

### 3. `ProductService.java` - Datos en Memoria

```java
@Service
public class ProductService {
    private final Map<String, Product> products = new ConcurrentHashMap<>();
    private final AtomicLong idGenerator = new AtomicLong(1);

    @PostConstruct
    public void initData() {
        // Datos de ejemplo (reemplaza data.sql)
        createProduct("Laptop", new BigDecimal("999.99"), "High performance laptop");
        createProduct("Mouse", new BigDecimal("29.99"), "Wireless mouse");
        createProduct("Keyboard", new BigDecimal("79.99"), "Mechanical keyboard");
    }

    public List<Product> getAllProducts() {
        return new ArrayList<>(products.values());
    }

    // ... otros metodos CRUD
}
```

**Por que datos en memoria?**
- JPA/Hibernate usa reflection pesada
- GraalVM Native requiere configuracion compleja para JPA
- Para demo, datos en memoria muestra el mejor caso

**En produccion:** Usar DynamoDB (como en steps 03-04) o Spring Data JDBC.

---

### 4. Reflection Configuration

**Archivo:** `src/main/resources/META-INF/native-image/reflect-config.json`

```json
[
  {
    "name": "com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent",
    "allDeclaredConstructors": true,
    "allPublicMethods": true,
    "allDeclaredFields": true
  },
  {
    "name": "com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent",
    "allDeclaredConstructors": true,
    "allPublicMethods": true,
    "allDeclaredFields": true
  },
  {
    "name": "com.example.demo.model.Product",
    "allDeclaredConstructors": true,
    "allPublicMethods": true,
    "allDeclaredFields": true
  }
]
```

**Por que es necesario?**
- GraalVM compila ahead-of-time (AOT)
- No puede descubrir clases por reflection en runtime
- Jackson necesita reflection para serializar/deserializar JSON
- Debemos declarar explicitamente que clases usan reflection

---

### 5. `bootstrap` Script

**Archivo:** Generado en `target/native-image/bootstrap`

```bash
#!/bin/sh
set -euo pipefail
exec /var/task/demo-native
```

Lambda ejecuta este script, que inicia el binario nativo.

---

## Proceso de Compilacion

```bash
# 1. Build con Maven + Spring Boot Buildpacks
mvn -Pnative spring-boot:build-image

# 2. Extrae binario del contenedor Docker
docker create --platform linux/amd64 demo-native:1.0.0
docker cp <container-id>:/workspace/demo-native target/native-image/

# 3. Tiempo: ~6-10 minutos
# 4. Memoria requerida: ~8-16GB RAM
# 5. Resultado: binario de ~70MB
```

---

## Comparacion de Performance

```
Step-04 (SnapStart):
├─ Restore snapshot:   ~350ms
├─ Reconnect:           ~50ms
├─ First Request:       ~50ms
└─ Total:              ~450ms

Step-05 (Native):
├─ Binario inicia:      ~50ms   (sin JVM!)
├─ Spring Cloud Func:   ~50ms
├─ First Request:       ~30ms
└─ Total:              ~130ms

Mejora: ~320ms (71% en tiempo de inicio)
```

---

## Ventajas vs Desventajas

### Ventajas

| Aspecto | Valor |
|---------|-------|
| **Cold Start** | ~100-200ms (el mas rapido) |
| **Memoria** | ~100MB (vs ~300MB con JVM) |
| **Costo** | Menor (menos memoria, menos tiempo) |
| **Consistencia** | Siempre rapido (no depende de cache de SnapStart) |

### Desventajas

| Aspecto | Impacto |
|---------|---------|
| **Build time** | 6-10 minutos (vs 10 segundos normal) |
| **JPA/Hibernate** | No funciona bien (requiere mucha config) |
| **Debugging** | Mas dificil (no puedes attachear debugger) |
| **Warm performance** | Fija (JIT no puede optimizar en runtime) |
| **Tamano artefacto** | ~70MB (vs ~20MB JAR) |

---

## SnapStart vs Native

| Aspecto | SnapStart | Native |
|---------|-----------|--------|
| **Cold Start** | ~2,000ms | ~1,100ms |
| **Build Time** | ~10 segundos | ~6 minutos |
| **JPA** | Funciona | No funciona bien |
| **Debugging** | Normal | Dificil |
| **Esfuerzo** | Config en YAML | Refactoring posible |
| **Warm Performance** | Mejor (JIT optimiza) | Fija |

**Recomendacion:**
- **SnapStart:** Para la mayoria de casos. JPA funciona, build rapido.
- **Native:** Cuando cada ms cuenta y puedes evitar JPA.

---

## Errores Comunes

### Error: NoClassDefFoundError

```
java.lang.NoClassDefFoundError: com/example/SomeClass
```

**Causa:** Clase no declarada en reflect-config.json

**Solucion:** Agregar clase a la configuracion de reflection

### Error: Binary "not found"

```
/var/task/bootstrap: line 3: /var/task/demo-native: not found
```

**Causa:** Binario compilado para arquitectura incorrecta

**Solucion:** Compilar para linux/amd64:
```bash
docker build --platform linux/amd64 ...
```

### Error: Build OOM

```
Error: Image build request failed with exit status 137
```

**Causa:** GraalVM Native requiere mucha RAM (~8-16GB)

**Solucion:** Aumentar memoria de Docker Desktop o usar CI con mas RAM

---

## Comandos para Probar

```bash
# Build Native (requiere Docker, ~6 min)
cd step-05-native
./build-native.sh

# Verificar binario
ls -lh target/native-image/demo-native
file target/native-image/demo-native

# Deploy
sam build
sam deploy --guided

# Test
curl https://[API-GATEWAY-URL]/products

# Ver Init Duration (no "Restore" porque no es SnapStart)
aws logs filter-log-events \
  --log-group-name "/aws/lambda/demo-step05-native" \
  --filter-pattern "Init Duration" \
  --limit 5
```

---

## Resumen del Workshop

| Step | Tecnica | Cold Start | Mejora |
|------|---------|------------|--------|
| 01 | Baseline (JPA + Servlet) | ~8,700ms | - |
| 02 | Spring Cloud Function | ~8,400ms | 4% |
| 03 | DynamoDB | ~6,300ms | 28% |
| 04 | SnapStart | ~2,000ms | 77% |
| **05** | **Native Image** | **~1,100ms** | **88%** |

**Total reduccion: 8,700ms → 1,100ms = 87%**

---

## Proximos Pasos

Para **0ms de cold start**, considera **Provisioned Concurrency**:

```bash
aws lambda put-provisioned-concurrency-config \
  --function-name demo-step05-native \
  --qualifier live \
  --provisioned-concurrent-executions 2
```

Costo: ~$0.08/hora por instancia pre-calentada.
