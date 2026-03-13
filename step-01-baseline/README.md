# Step 1: Lambda con AWS Serverless Java Container

Este paso convierte la API tradicional a Lambda usando **AWS Serverless Java Container**. Esta es la aproximación más directa pero **menos eficiente** ya que arranca todo el servidor Spring MVC dentro de Lambda.

## ¿Por qué es el "peor caso"?

- Arranca el contenedor completo de Spring Web MVC
- Carga todas las autoconfiguraciones de Spring Boot
- Inicializa el servidor embebido (aunque no se use)
- Mayor footprint de memoria y tiempo de inicialización

## Cambios respecto a Step 0

1. **Dependencias agregadas**:
   - `aws-serverless-java-container-springboot3` - Adapta Spring MVC a Lambda
   - `aws-lambda-java-core` - Runtime de Lambda
   - `aws-lambda-java-events` - Eventos de API Gateway

2. **Handler de Lambda**: `StreamLambdaHandler.java`
   - Punto de entrada de Lambda
   - Inicializa el contenedor de Spring en el bloque `static`
   - Proxy las peticiones de API Gateway a Spring MVC

3. **Build**: Maven Shade Plugin
   - Crea un uber-JAR con todas las dependencias
   - Necesario para Lambda

4. **SAM Template**: `template.yaml`
   - Define la función Lambda
   - Configura API Gateway
   - Exporta outputs

## Compilar

```bash
mvn clean package
```

Esto genera: `target/demo-lambda-servlet-1.0.0.jar` (~45MB)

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
  --stack-name demo-step01-lambda-servlet \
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

- **Cold Start**: ~6-10 segundos
- **Warm invocation**: ~50-150ms
- **Tamaño del JAR**: ~45MB
- **Memoria usada**: ~300-400MB

## Observaciones

Revisa los logs de CloudWatch para ver el tiempo de inicialización:

```bash
sam logs --stack-name demo-step01-lambda-servlet --tail
```

Verás líneas como:
```
Contexto de Spring inicializado en: XXXXms
```

Además, Lambda reportará `Init Duration` en los logs de REPORT.

## Eliminar

```bash
sam delete --stack-name demo-step01-lambda-servlet
```

## ¿Por qué usamos esto?

A pesar de ser ineficiente, este enfoque es útil para:
- Migrar aplicaciones Spring MVC existentes con cambios mínimos
- Mantener compatibilidad completa con Spring MVC
- Entender el costo de arrancar un servidor completo en Lambda

En los próximos steps, veremos cómo mejorar esto significativamente.
