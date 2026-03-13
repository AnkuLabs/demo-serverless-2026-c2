# Cambios: Step-00 → Step-01

## Objetivo
Migrar una API Spring Boot tradicional a AWS Lambda usando **AWS Serverless Java Container**.

## Cold Start
- **Step-00**: ~2-3 segundos (local startup)
- **Step-01**: ~6-8 segundos (Lambda cold start)

---

## Cambios en Archivos

### 1. `pom.xml`
**Dependencias agregadas:**
```xml
<!-- AWS Lambda Core -->
<dependency>
    <groupId>com.amazonaws</groupId>
    <artifactId>aws-lambda-java-core</artifactId>
    <version>1.2.3</version>
</dependency>

<!-- AWS Lambda Events -->
<dependency>
    <groupId>com.amazonaws</groupId>
    <artifactId>aws-lambda-java-events</artifactId>
    <version>3.11.4</version>
</dependency>

<!-- AWS Serverless Java Container -->
<dependency>
    <groupId>com.amazonaws.serverless</groupId>
    <artifactId>aws-serverless-java-container-springboot3</artifactId>
    <version>2.0.2</version>
</dependency>
```

**Maven Plugin actualizado:**
```xml
<plugin>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-maven-plugin</artifactId>
    <dependencies>
        <dependency>
            <groupId>org.springframework.boot</groupId>
            <artifactId>spring-boot-jarmode-layertools</artifactId>
        </dependency>
    </dependencies>
</plugin>

<plugin>
    <groupId>org.apache.maven.plugins</groupId>
    <artifactId>maven-shade-plugin</artifactId>
    <version>3.5.1</version>
    <!-- Crea un JAR único con todas las dependencias -->
</plugin>
```

---

### 2. `StreamLambdaHandler.java` (NUEVO)
**Handler para Lambda:**
```java
public class StreamLambdaHandler implements RequestStreamHandler {
    private static SpringBootLambdaContainerHandler<AwsProxyRequest, AwsProxyResponse> handler;

    static {
        try {
            handler = SpringBootLambdaContainerHandler.getAwsProxyHandler(DemoApplication.class);
        } catch (ContainerInitializationException e) {
            throw new RuntimeException("Error inicializando Spring Boot", e);
        }
    }

    @Override
    public void handleRequest(InputStream input, OutputStream output, Context context) {
        handler.proxyStream(input, output, context);
    }
}
```

**¿Qué hace?**
- Arranca el servidor Spring Boot completo dentro de Lambda
- Convierte eventos de API Gateway en HTTP requests
- Mantiene el servidor activo entre invocaciones (warm starts)

---

### 3. `template.yaml` (NUEVO)
**SAM template para despliegue:**
```yaml
AWSTemplateFormatVersion: '2010-09-09'
Transform: AWS::Serverless-2016-10-31

Globals:
  Function:
    Timeout: 30
    MemorySize: 512
    Runtime: java21

Resources:
  ProductsApi:
    Type: AWS::Serverless::Function
    Properties:
      Handler: com.example.demo.StreamLambdaHandler::handleRequest
      CodeUri: .
      Events:
        GetProducts:
          Type: Api
          Properties:
            Path: /products
            Method: get
        # ... más endpoints
```

---

## Conceptos Clave

### ¿Por qué es lento?
1. **Arranca servidor HTTP completo**: Tomcat/Jetty se inicializa dentro de Lambda
2. **Inicializa todo Spring**: Component scan, autowiring, JPA, etc.
3. **Conecta a base de datos**: H2 en memoria se crea y popula con data.sql

### Ventajas
- ✅ **Lift & shift**: Código casi sin cambios
- ✅ **Compatible**: Funciona con cualquier app Spring Boot
- ✅ **Familiar**: Usa @RestController, @Service, etc.

### Desventajas
- ❌ **Cold start alto**: 6-8 segundos
- ❌ **Memoria**: Consume más memoria (servidor + app)
- ❌ **No optimal**: Lambda no está diseñado para correr servidores

---

## Comandos para Probar

```bash
# Build
cd step-01-lambda-servlet
mvn clean package

# Deploy
sam build
sam deploy --guided

# Test
curl https://[API-GATEWAY-URL]/products
```

---

## Siguiente Step
**Step-02** reemplaza AWS Serverless Java Container con **Spring Cloud Function**, eliminando el servidor HTTP y mejorando el cold start a ~4-6 segundos.
