# Step 2: Lambda con Spring Cloud Function

Este paso migra de AWS Serverless Java Container a **Spring Cloud Function**. Esta aproximación es más eficiente ya que **no arranca un servidor HTTP** - solo inicializa el contexto de Spring y expone funciones directamente.

## Diferencias clave con Step 1

### Step 1 (Servlet Container):
- Arranca servidor HTTP completo (Spring MVC)
- Usa `SpringBootLambdaContainerHandler` para adaptar requests
- Mayor overhead de inicialización
- Cold start: ~6-10 segundos

### Step 2 (Spring Cloud Function):
- **NO** arranca servidor HTTP
- Usa modelo funcional (`Function<Input, Output>`)
- Menor footprint de memoria
- Cold start: ~4-6 segundos

## Cambios respecto a Step 1

1. **Dependencias cambiadas**:
   - **Removido**: `aws-serverless-java-container-springboot3`
   - **Removido**: `spring-boot-starter-web` (no necesitamos MVC)
   - **Agregado**: `spring-cloud-function-context`
   - **Agregado**: `spring-cloud-function-adapter-aws` (versión 4.1.0)

2. **Handler**: `ProductFunctionHandler.java`
   - Define un `@Bean` de tipo `Function<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent>`
   - Maneja el routing manualmente (sin Spring MVC)
   - Lambda invoca directamente la función

3. **Lambda Handler**: `FunctionInvoker`
   - Handler proporcionado por Spring Cloud Function
   - Detecta automáticamente las funciones beans
   - Variable de entorno `SPRING_CLOUD_FUNCTION_DEFINITION=handleRequest` indica qué función usar

4. **Build**: Spring Boot Maven Plugin + Shade Plugin
   - Genera JAR con clasificador `-aws`
   - Contiene todas las dependencias necesarias

## Compilar

```bash
mvn clean package
```

Esto genera: `target/demo-spring-cloud-function-1.0.0-aws.jar` (~35MB - más pequeño que Step 1)

## Desplegar con SAM

```bash
# Build
sam build

# Deploy (primera vez con --guided)
sam deploy --guided

# Deploy subsecuente
sam deploy
```

## Probar la API

Después del despliegue, SAM mostrará la URL del API Gateway:

```bash
# Obtener URL del stack
aws cloudformation describe-stacks \
  --stack-name demo-step02-spring-cloud-function \
  --query 'Stacks[0].Outputs[?OutputKey==`ApiUrl`].OutputValue' \
  --output text

# Listar productos
curl https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products

# Crear producto
curl -X POST https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products \
  -H "Content-Type: application/json" \
  -d '{"name":"Test","price":99.99,"description":"Test product"}'

# Obtener producto por ID
curl https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products/1

# Eliminar producto
curl -X DELETE https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products/1
```

## Métricas Esperadas

- **Cold Start**: ~4-6 segundos (mejora de ~40% vs Step 1)
- **Warm invocation**: ~40-100ms
- **Tamaño del JAR**: ~35MB (vs ~45MB en Step 1)
- **Memoria usada**: ~250-350MB (vs ~300-400MB en Step 1)

## Observaciones

Revisa los logs de CloudWatch para ver el tiempo de procesamiento:

```bash
sam logs --stack-name demo-step02-spring-cloud-function --tail
```

Verás líneas como:
```
Request processed in: XXms
```

Además, Lambda reportará `Init Duration` en los logs de REPORT.

## ¿Por qué es mejor que Step 1?

1. **No arranca servidor HTTP**: Spring Cloud Function no necesita un servidor web embebido
2. **Menor footprint**: Menos clases cargadas, menos memoria usada
3. **Modelo funcional**: Más natural para Lambda (función → función)
4. **Más ligero**: El JAR es más pequeño

## Trade-offs

**Ventajas**:
- Más rápido que servlet container
- Menor consumo de memoria
- Código más simple y funcional

**Desventajas**:
- Routing manual (sin `@RequestMapping` de Spring MVC)
- No aprovecha toda la infraestructura de Spring Web
- Requiere adaptar el código existente

## Eliminar

```bash
sam delete --stack-name demo-step02-spring-cloud-function
```

## Siguiente paso

En Step 3, eliminaremos **JPA/Hibernate** y migraremos a **DynamoDB** - el patron correcto para serverless. Este es el cambio mas importante porque JPA representa ~70% del tiempo de cold start.

Esto reducira el cold start a ~6,300ms (mejora de 28%).
