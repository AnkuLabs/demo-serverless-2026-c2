# Step 5: Lambda con GraalVM Native Image

Este paso compila la aplicación Java a **código nativo** usando GraalVM. Esto elimina completamente la JVM y logra cold starts de ~100-300ms con menor consumo de memoria.

## ¿Qué es GraalVM Native Image?

GraalVM Native Image es un compilador Ahead-of-Time (AOT) que:

1. **Analiza tu aplicación** en build time (no en runtime)
2. **Compila a código máquina nativo** específico para la arquitectura (x86_64, ARM64)
3. **Elimina la JVM** - no necesitas Java Runtime
4. **Inicia instantáneamente** - no hay startup de JVM ni warmup

**Resultado**: Un binario ejecutable standalone que arranca en milisegundos.

## Cómo funciona

### Lambda con JVM (Steps 1-4):
```
Cold Start → Descargar JAR → Iniciar JVM → Cargar clases → Inicializar Spring → Request
             [Segundos]
```

### Lambda con Native Image (Step 5):
```
Cold Start → Ejecutar binario nativo → Request
             [~100-300ms]
```

No hay JVM que iniciar, no hay clases que cargar, no hay bytecode que interpretar.

## Cambios respecto a Step 4

### 1. pom.xml - Agregar Native Maven Plugin

```xml
<profiles>
    <profile>
        <id>native</id>
        <build>
            <plugins>
                <plugin>
                    <groupId>org.graalvm.buildtools</groupId>
                    <artifactId>native-maven-plugin</artifactId>
                    <version>0.10.1</version>
                    <configuration>
                        <imageName>bootstrap</imageName>
                        <mainClass>com.example.demo.DemoApplication</mainClass>
                    </configuration>
                </plugin>
            </plugins>
        </build>
    </profile>
</profiles>
```

### 2. template.yaml - Custom Runtime

```yaml
Runtime: provided.al2023  # Custom runtime para binarios nativos
Handler: bootstrap        # El nombre del binario
CodeUri: target/native-image/  # Directorio con el binario
```

### 3. build-native.sh - Script de compilación

Automatiza el proceso de build nativo usando Docker (no requiere GraalVM instalado localmente).

## Requisitos

- **Docker**: Para compilar con GraalVM sin instalarlo localmente
- **Memoria**: El build nativo consume ~8GB RAM
- **Tiempo**: El build toma 5-10 minutos

**NO necesitas instalar GraalVM** - todo se hace en Docker.

## Compilar imagen nativa

### Opción 1: Script automático (recomendado)

```bash
./build-native.sh
```

Este script:
1. Verifica que Docker esté corriendo
2. Compila con Maven (JVM)
3. Compila a binario nativo con GraalVM
4. Copia el binario a `target/native-image/`

### Opción 2: Manual

```bash
# Compilar JAR normal
mvn clean package

# Compilar a binario nativo
mvn -Pnative native:compile -DskipTests

# Copiar binario
mkdir -p target/native-image
cp target/bootstrap target/native-image/
```

## Verificar el binario

```bash
# Ver el archivo
ls -lh target/bootstrap

# Información del binario
file target/bootstrap
# Output: target/bootstrap: ELF 64-bit LSB executable, x86-64...

# Ejecutar localmente (opcional)
./target/bootstrap
```

## Desplegar con SAM

```bash
# Build (copia el binario al directorio de build)
sam build

# Deploy
sam deploy --guided

# Deploy subsecuente
sam deploy
```

**NOTA**: SAM simplemente empaqueta el binario ya compilado. El trabajo pesado se hizo en el build nativo.

## Probar la API

```bash
# Obtener URL del stack
aws cloudformation describe-stacks \
  --stack-name demo-step05-graalvm-native \
  --query 'Stacks[0].Outputs[?OutputKey==`ApiUrl`].OutputValue' \
  --output text

# Listar productos
curl https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products

# Crear producto
curl -X POST https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products \
  -H "Content-Type: application/json" \
  -d '{"name":"Test","price":99.99,"description":"Test product"}'
```

## Métricas Esperadas

- **Cold Start**: ~100-300ms (mejora de ~50% vs SnapStart)
- **Warm invocation**: ~20-80ms (más rápido que JVM)
- **Tamaño del artefacto**: ~50-80MB (binario nativo)
- **Memoria usada**: ~100-150MB (vs ~200-300MB con JVM)
- **Build time**: ~5-10 minutos

## Comparativa completa

| Métrica | Step 4 (SnapStart) | Step 5 (Native) |
|---------|-------------------|-----------------|
| Cold Start | ~200-500ms | ~100-300ms |
| Warm | ~40-100ms | ~20-80ms |
| Memoria | ~200-300MB | ~100-150MB |
| Tamaño | ~35MB JAR | ~60MB binario |
| Build Time | ~10s | ~5-10 min |
| Deploy Time | ~40-60s | ~20-30s |
| Compatibilidad | 100% Java | ~95% Java |

## Limitaciones de Native Image

### 1. Reflection limitado
GraalVM no soporta reflection dinámico sin configuración. Spring Boot genera automáticamente hints para la mayoría de los casos, pero puede fallar con:
- CGLIB proxies complejos
- Reflection dinámico personalizado
- Algunas librerías antiguas

**Solución**: Spring Boot 3+ tiene excelente soporte AOT que maneja esto automáticamente.

### 2. Class loading dinámico
No puedes cargar clases en runtime. Todo debe estar disponible en build time.

### 3. Incompatibilidades
Algunas características de Java no funcionan:
- InvokeDynamic complejo
- JNI sin configuración
- Algunas librerías de serialización

### 4. Build time largo
5-10 minutos vs segundos con JVM. Pero solo se hace una vez por deploy.

## ¿Cuándo usar Native Image?

### Úsalo cuando:
- Cold starts son críticos (APIs públicas, webhooks)
- Quieres minimizar costos de Lambda (menor memoria y tiempo)
- Tienes CI/CD que puede manejar builds largos
- Tu stack es Spring Boot 3+

### No lo uses cuando:
- Usas librerías con reflection pesado
- Necesitas deploy instantáneos (SnapStart es mejor)
- Debuggear en producción es crítico
- Tu aplicación usa Java agents o bytecode manipulation

## Debugging

Si el build nativo falla:

```bash
# Build con más información
mvn -Pnative native:compile -DskipTests \
    -Dverbose \
    -H:+ReportExceptionStackTraces
```

Errores comunes:
- **OutOfMemoryError**: Aumentar memoria de Docker a 8GB+
- **Missing metadata**: Agregar hints de reflection en `@RegisterReflectionForBinding`
- **ClassNotFoundException**: La clase no fue incluida en el análisis estático

## ¿Por qué es tan rápido?

1. **No hay JVM**: El binario es código máquina directo
2. **Sin warmup**: No hay JIT compilation en runtime
3. **Menor footprint**: Solo el código necesario está incluido
4. **Startup instantáneo**: No hay inicialización de subsistemas de Java

## Trade-offs

**Ventajas**:
- Cold starts más rápidos (~100-300ms)
- Menor consumo de memoria (~50% reducción)
- Menor costo de Lambda
- Binario standalone (no requiere JRE)

**Desventajas**:
- Build time muy largo (5-10 min)
- Compatibilidad no es 100%
- Debugging más difícil
- Binario más grande que JAR
- No compatible con SnapStart

## Eliminar

```bash
sam delete --stack-name demo-step05-graalvm-native
```

## Resumen de toda la masterclass

| Step | Tecnica | Cold Start | Complejidad | Uso recomendado |
|------|---------|------------|-------------|------------------|
| 1 | Servlet + JPA | ~8,700ms | Baja | Migracion rapida |
| 2 | Spring Cloud Function + JPA | ~8,400ms | Baja | No mejora mucho |
| 3 | DynamoDB | ~6,300ms | Media | Patron serverless |
| 4 | SnapStart | ~2,000ms | Baja | Mejor opcion JVM |
| 5 | Native | ~1,100ms | Alta | Maxima performance |

**Recomendacion general**:
- Para la mayoria de casos: **Step 4 (SnapStart)** - mejor balance performance/simplicidad
- Para APIs criticas: **Step 5 (Native)** - maxima performance si puedes asumir la complejidad
