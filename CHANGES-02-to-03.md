# Cambios: Step-02 → Step-03

## Objetivo
**Eliminar JPA/Hibernate** y migrar a **DynamoDB**, el patrón correcto para serverless.

## Cold Start
- **Step-02**: ~5,000ms (JPA + Spring Cloud Function)
- **Step-03**: ~1,800ms (DynamoDB + Spring Cloud Function)
- **Mejora**: ~64% (~3,200ms menos)

---

## Por Qué Este Cambio es Tan Importante

### El Problema con JPA en Lambda

JPA/Hibernate fue diseñado para servidores que corren 24/7, no para funciones efímeras:

```
Tiempo de inicialización JPA:
├─ Cargar Hibernate           ~1,500ms
├─ Procesar @Entity classes    ~800ms
├─ Crear EntityManagerFactory  ~700ms
├─ Inicializar H2 Database     ~500ms
└─ Total:                     ~3,500ms (70% del cold start!)
```

### DynamoDB: El Patrón Serverless

```
Tiempo de inicialización DynamoDB:
├─ Cargar AWS SDK v2          ~200ms
├─ Crear DynamoDbClient       ~100ms
└─ Total:                     ~300ms (10x más rápido)
```

---

## Cambios en Archivos

### 1. `pom.xml` - Dependencias

**REMOVIDO:**
```xml
<!-- JPA/Hibernate - PESADO -->
<dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-data-jpa</artifactId>
</dependency>

<!-- H2 Database -->
<dependency>
    <groupId>com.h2database</groupId>
    <artifactId>h2</artifactId>
</dependency>
```

**AGREGADO:**
```xml
<!-- AWS SDK v2 para DynamoDB - LIVIANO -->
<dependency>
    <groupId>software.amazon.awssdk</groupId>
    <artifactId>dynamodb</artifactId>
    <version>${aws.sdk.version}</version>
    <exclusions>
        <!-- Excluir Netty (pesado) -->
        <exclusion>
            <groupId>software.amazon.awssdk</groupId>
            <artifactId>netty-nio-client</artifactId>
        </exclusion>
    </exclusions>
</dependency>

<!-- CRT HTTP Client - optimizado para Lambda -->
<dependency>
    <groupId>software.amazon.awssdk</groupId>
    <artifactId>aws-crt-client</artifactId>
    <version>${aws.sdk.version}</version>
</dependency>
```

**Por qué AWS CRT Client:**
- Cliente HTTP nativo (no Netty)
- Optimizado para cargas efímeras
- ~100ms de inicio vs ~400ms de Netty

---

### 2. `template.yaml` - Recursos AWS

**AGREGADO:**
```yaml
Resources:
  # Tabla DynamoDB (una por stack para aislamiento)
  ProductsTable:
    Type: AWS::DynamoDB::Table
    Properties:
      TableName: !Sub "products-${AWS::StackName}"
      BillingMode: PAY_PER_REQUEST  # Sin capacidad reservada
      AttributeDefinitions:
        - AttributeName: id
          AttributeType: S
      KeySchema:
        - AttributeName: id
          KeyType: HASH

  ProductsApi:
    Type: AWS::Serverless::Function
    Properties:
      FunctionName: demo-step03-dynamodb
      Environment:
        Variables:
          PRODUCTS_TABLE: !Ref ProductsTable
      # Permisos para DynamoDB
      Policies:
        - DynamoDBCrudPolicy:
            TableName: !Ref ProductsTable
```

**BillingMode: PAY_PER_REQUEST:**
- Sin capacidad reservada = sin costo fijo
- Pago por operación
- Perfecto para cargas variables

---

### 3. `ProductService.java` - Reescrito Completamente

**ANTES (JPA):**
```java
@Service
public class ProductService {
    @Autowired
    private ProductRepository repository;  // JPA Repository

    public List<Product> getAllProducts() {
        return repository.findAll();  // SQL + ORM overhead
    }
}
```

**DESPUÉS (DynamoDB):**
```java
@Service
public class ProductService {
    private final DynamoDbClient dynamoDbClient;
    private final String tableName;

    public ProductService() {
        String region = System.getenv("AWS_REGION");
        this.tableName = System.getenv("PRODUCTS_TABLE");

        // Cliente optimizado para Lambda
        this.dynamoDbClient = DynamoDbClient.builder()
                .region(Region.of(region))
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

    private Product mapToProduct(Map<String, AttributeValue> item) {
        return new Product(
            item.get("id").s(),
            item.get("name").s(),
            new BigDecimal(item.get("price").n()),
            item.get("description").s()
        );
    }
}
```

---

### 4. `Product.java` - Simplificado

**ANTES (JPA Entity):**
```java
@Entity
@Table(name = "products")
@Data
public class Product {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    private String name;
    private BigDecimal price;
    private String description;
}
```

**DESPUÉS (POJO Simple):**
```java
@Data
@NoArgsConstructor
@AllArgsConstructor
public class Product {
    private String id;  // String para DynamoDB
    private String name;
    private BigDecimal price;
    private String description;
}
```

**Cambios clave:**
- Sin anotaciones JPA (@Entity, @Table, @Id)
- `id` cambia de `Long` a `String` (DynamoDB usa String como partition key)
- Lombok maneja boilerplate

---

### 5. Archivos Eliminados

- `repository/ProductRepository.java` - Ya no hay JPA
- `resources/data.sql` - Ya no hay H2
- Configuración JPA en `application.yml`

---

## Conceptos Clave

### ¿Por Qué DynamoDB en Lugar de RDS?

| Aspecto | RDS (SQL) | DynamoDB |
|---------|-----------|----------|
| **Conexión** | Pool de conexiones | Sin conexiones persistentes |
| **Cold Start** | +500ms (conexión) | ~50ms |
| **Escalado** | Manual/lento | Automático/instantáneo |
| **Costo base** | $15-30/mes mínimo | $0 (pay per request) |
| **VPC requerido** | Sí (más cold start) | No |

### Patrón Serverless

```
Tradicional (Monolito):
┌─────────────────────────────────────┐
│ Application Server (24/7)           │
│ ├─ Connection Pool (siempre listo)  │
│ └─ Database (siempre conectado)     │
└─────────────────────────────────────┘

Serverless (Lambda):
┌─────────────────────────────────────┐
│ Lambda (efímero)                    │
│ ├─ Sin conexiones persistentes      │
│ └─ API calls a DynamoDB             │
└─────────────────────────────────────┘
```

---

## Comparación de Performance

```
Step-02 (JPA + H2):
├─ JVM Init:       ~1,000ms
├─ Spring Init:    ~1,000ms
├─ JPA/Hibernate:  ~3,000ms  ← CUELLO DE BOTELLA
├─ First Request:    ~200ms
└─ Total:          ~5,200ms

Step-03 (DynamoDB):
├─ JVM Init:       ~1,000ms
├─ Spring Init:      ~500ms
├─ DynamoDB SDK:     ~300ms  ← 10x MÁS RÁPIDO
├─ First Request:    ~100ms
└─ Total:          ~1,900ms

Mejora: ~3,300ms (63%)
```

---

## Comandos para Probar

```bash
# Build
cd step-03-dynamodb
mvn clean package

# Deploy (crea tabla DynamoDB automáticamente)
sam build
sam deploy --guided

# Verificar tabla creada
aws dynamodb list-tables --region us-east-1

# Test endpoint
curl https://[API-GATEWAY-URL]/products

# Ver logs con Init Duration
aws logs filter-log-events \
  --log-group-name "/aws/lambda/demo-step03-dynamodb" \
  --filter-pattern "Init Duration" \
  --limit 3
```

---

## Siguiente Step

**Step-04** habilita **AWS SnapStart**, que toma un snapshot de la JVM inicializada y reduce cold start a ~2,000ms (mejora de 68%).
