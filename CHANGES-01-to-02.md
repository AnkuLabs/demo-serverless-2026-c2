# Cambios: Step-01 → Step-02

## Objetivo
Migrar de AWS Serverless Java Container a **Spring Cloud Function**, eliminando el servidor HTTP.

## Cold Start
- **Step-01**: ~6-8 segundos (Servlet Container)
- **Step-02**: ~4-6 segundos (mejora de ~2 segundos)

---

## Cambios en Archivos

### 1. `pom.xml`
**Dependencias REMOVIDAS:**
```xml
<!-- ❌ REMOVIDO -->
<dependency>
    <groupId>com.amazonaws.serverless</groupId>
    <artifactId>aws-serverless-java-container-springboot3</artifactId>
</dependency>
```

**Dependencias AGREGADAS:**
```xml
<!-- ✅ NUEVO -->
<dependency>
    <groupId>org.springframework.cloud</groupId>
    <artifactId>spring-cloud-function-adapter-aws</artifactId>
    <version>4.1.0</version>
</dependency>
```

---

### 2. Handler: `StreamLambdaHandler.java` → `ProductFunctionHandler.java`

**ANTES (Step-01):**
```java
// StreamLambdaHandler - inicia servidor HTTP
public class StreamLambdaHandler implements RequestStreamHandler {
    private static SpringBootLambdaContainerHandler<...> handler;

    static {
        handler = SpringBootLambdaContainerHandler.getAwsProxyHandler(DemoApplication.class);
    }

    public void handleRequest(InputStream in, OutputStream out, Context ctx) {
        handler.proxyStream(in, out, ctx);
    }
}
```

**DESPUÉS (Step-02):**
```java
// ProductFunctionHandler - funciones puras
@Configuration
public class ProductFunctionHandler {

    @Autowired
    private ProductService productService;

    @Bean
    public Function<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> handleRequest() {
        return request -> {
            String method = request.getHttpMethod();
            String path = request.getPath();

            // Routing manual por método y path
            if ("GET".equals(method) && "/products".equals(path)) {
                return getAllProducts();
            }
            // ... más routes
        };
    }

    private APIGatewayProxyResponseEvent getAllProducts() {
        List<Product> products = productService.getAllProducts();
        return new APIGatewayProxyResponseEvent()
            .withStatusCode(200)
            .withBody(toJson(products));
    }
}
```

**Diferencias clave:**
- ❌ No hay servidor HTTP (no Tomcat/Jetty)
- ✅ Funciones Java puras (`Function<Input, Output>`)
- ✅ Spring solo inicializa contexto y beans
- ⚠️ Routing manual (no @GetMapping automático)

---

### 3. `template.yaml`
**Cambio en Handler:**
```yaml
# ANTES
Handler: com.example.demo.StreamLambdaHandler::handleRequest

# DESPUÉS
Handler: org.springframework.cloud.function.adapter.aws.FunctionInvoker::handleRequest
```

**Variables de entorno CRÍTICAS:**
```yaml
Environment:
  Variables:
    # ⚠️ REQUERIDO: indica la clase principal
    MAIN_CLASS: com.example.demo.DemoApplication

    # ⚠️ REQUERIDO: nombre del bean Function<>
    SPRING_CLOUD_FUNCTION_DEFINITION: handleRequest
```

**¿Por qué son necesarias?**
- Spring Cloud Function no usa `META-INF/MANIFEST.MF` automáticamente
- Sin `MAIN_CLASS`: Error "Failed to discover main class"
- Sin `SPRING_CLOUD_FUNCTION_DEFINITION`: No encuentra qué función ejecutar

---

### 4. `ProductController.java`
**MANTIENE @RestController** (aunque no se usa en Lambda):
```java
@RestController
@RequestMapping("/products")
public class ProductController {
    // Código sin cambios
    // Se mantiene para testing local o standalone
}
```

**Nota**: En Lambda, el routing lo hace `ProductFunctionHandler`, no Spring MVC.

---

## Conceptos Clave

### ¿Por qué es más rápido?
1. **No arranca servidor HTTP**: Ahorra ~1-2 segundos de inicialización de Tomcat
2. **Menos overhead**: Solo contexto de Spring (no MVC completo)
3. **Menos componentes**: No filtros HTTP, no servlet listeners

### Ventajas sobre Step-01
- ✅ **Cold start ~2s más rápido**
- ✅ **Menos memoria**: No hay servidor HTTP
- ✅ **Más "lambda-native"**: Funciones puras

### Desventajas
- ❌ **Routing manual**: No usás @GetMapping/@PostMapping
- ❌ **Menos familiar**: Sintaxis diferente a Spring MVC tradicional
- ⚠️ **Requiere env vars**: Fácil olvidar MAIN_CLASS

### Trade-offs
| Aspecto | Step-01 (Servlet) | Step-02 (Function) |
|---------|-------------------|---------------------|
| Cold Start | ~6-8s | ~4-6s |
| Código | @RestController (familiar) | Function beans (manual) |
| Testing | Fácil (Spring MVC Test) | Más complejo |
| Migración | Lift & shift | Requiere refactoring |

---

## Errores Comunes

### Error: "Failed to discover main class"
```
❌ Lambda logs: Failed to discover main class. An attempt was made to discover...
```
**Solución**: Agregar `MAIN_CLASS` en template.yaml

### Error: "No function found with name 'handleRequest'"
```
❌ Lambda logs: No function bean found with name 'handleRequest'
```
**Solución**: Verificar `SPRING_CLOUD_FUNCTION_DEFINITION` y nombre del @Bean

### Error: 502 Bad Gateway
```
❌ API Gateway: {"message": "Internal server error"}
```
**Causa común**: Exception en la función (revisar CloudWatch Logs)

---

## Comandos para Probar

```bash
# Build
cd step-02-spring-cloud-function
mvn clean package

# Deploy
sam build
sam deploy --guided

# Test
curl https://[API-GATEWAY-URL]/products

# Ver logs
sam logs -n ProductsApi --tail
```

---

## Siguiente Step
**Step-03** elimina JPA/Hibernate y migra a **DynamoDB**, logrando una mejora significativa en cold start (~6,300ms).
