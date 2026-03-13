# Step 3: Lambda con DynamoDB

Este paso elimina **JPA/Hibernate** y migra a **DynamoDB** - el patron correcto para aplicaciones serverless. Esta es la mejora mas significativa porque ataca el problema real: JPA es demasiado pesado para Lambda.

## Por que este cambio es tan importante?

### El problema con JPA en Lambda

JPA/Hibernate fue disenado para servidores que corren 24/7:
- Inicializacion pesada (~3,500ms)
- Pool de conexiones persistentes
- Caching de segundo nivel
- Lazy loading y proxies

En Lambda, donde cada cold start paga el costo de inicializacion, **JPA representa ~70% del tiempo de arranque**.

### DynamoDB: El patron serverless

DynamoDB es ideal para Lambda:
- Sin conexiones persistentes (cada request es independiente)
- SDK liviano (~300ms de inicializacion)
- Pay-per-request (sin costo base)
- Escalado automatico

## Cambios respecto a Step 2

### 1. Dependencias - pom.xml

**REMOVIDO:**
```xml
<!-- JPA - PESADO -->
<dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-data-jpa</artifactId>
</dependency>
<dependency>
    <groupId>com.h2database</groupId>
    <artifactId>h2</artifactId>
</dependency>
```

**AGREGADO:**
```xml
<!-- AWS SDK v2 - DynamoDB -->
<dependency>
    <groupId>software.amazon.awssdk</groupId>
    <artifactId>dynamodb</artifactId>
</dependency>

<!-- HTTP Client optimizado para Lambda -->
<dependency>
    <groupId>software.amazon.awssdk</groupId>
    <artifactId>aws-crt-client</artifactId>
</dependency>
```

### 2. ProductService.java - Reescrito completamente

De JPA Repository a llamadas directas a DynamoDB:

```java
@Service
public class ProductService {
    private final DynamoDbClient dynamoDbClient;
    private final String tableName;

    public ProductService() {
        this.tableName = System.getenv("PRODUCTS_TABLE");
        this.dynamoDbClient = DynamoDbClient.builder()
            .httpClient(AwsCrtHttpClient.builder().build())
            .build();
    }

    public List<Product> getAllProducts() {
        ScanResponse response = dynamoDbClient.scan(
            ScanRequest.builder()
                .tableName(tableName)
                .build()
        );
        return response.items().stream()
            .map(this::mapToProduct)
            .collect(Collectors.toList());
    }
}
```

### 3. template.yaml - Tabla DynamoDB

```yaml
Resources:
  ProductsTable:
    Type: AWS::DynamoDB::Table
    Properties:
      TableName: !Sub "products-${AWS::StackName}"
      BillingMode: PAY_PER_REQUEST
      AttributeDefinitions:
        - AttributeName: id
          AttributeType: S
      KeySchema:
        - AttributeName: id
          KeyType: HASH

  ProductsApi:
    Type: AWS::Serverless::Function
    Properties:
      Environment:
        Variables:
          PRODUCTS_TABLE: !Ref ProductsTable
      Policies:
        - DynamoDBCrudPolicy:
            TableName: !Ref ProductsTable
```

### 4. Product.java - Simplificado

```java
// Sin anotaciones JPA
@Data
@NoArgsConstructor
@AllArgsConstructor
public class Product {
    private String id;  // String para DynamoDB (antes era Long)
    private String name;
    private BigDecimal price;
    private String description;
}
```

## Compilar

```bash
mvn clean package
```

Genera: `target/demo-dynamodb-1.0.0-aws.jar` (~30MB - mas pequeno sin JPA)

## Desplegar con SAM

```bash
# Build
sam build

# Deploy (primera vez)
sam deploy --guided

# Deploy subsecuente
sam deploy
```

**NOTA:** SAM crea automaticamente la tabla DynamoDB.

## Probar la API

```bash
# Obtener URL del stack
aws cloudformation describe-stacks \
  --stack-name demo-step03-dynamodb \
  --query 'Stacks[0].Outputs[?OutputKey==`ApiUrl`].OutputValue' \
  --output text

# Listar productos
curl https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products

# Crear producto
curl -X POST https://xxxxxx.execute-api.us-east-1.amazonaws.com/Prod/products \
  -H "Content-Type: application/json" \
  -d '{"name":"Test","price":99.99,"description":"Test product"}'
```

## Metricas Esperadas

- **Cold Start**: ~6,300ms (mejora de ~28% vs Step 2)
- **Warm invocation**: ~40-100ms
- **Tamano del JAR**: ~30MB (vs ~35MB con JPA)
- **Memoria usada**: ~200-300MB

## Comparativa

| Metrica | Step 2 (JPA) | Step 3 (DynamoDB) | Mejora |
|---------|--------------|-------------------|--------|
| Cold Start | ~8,400ms | ~6,300ms | 28% |
| JAR Size | ~35MB | ~30MB | 15% |
| Init JPA/SDK | ~3,500ms | ~300ms | 90% |

## Por que sigue siendo lento?

Aunque removimos JPA, Spring Boot todavia tiene overhead de inicializacion:
- Context de Spring
- Component scanning
- Bean creation

**El siguiente paso (SnapStart) resuelve esto tomando un snapshot de la JVM ya inicializada.**

## Eliminar

```bash
sam delete --stack-name demo-step03-dynamodb

# Esto tambien elimina la tabla DynamoDB
```

## Siguiente paso

En Step 4, habilitaremos **AWS SnapStart** que toma un snapshot de la JVM despues de inicializar. Esto reduce el cold start a ~2,000ms (mejora de 68%).
