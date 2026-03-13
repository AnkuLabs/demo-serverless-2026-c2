# Step 0: API REST Spring Boot Tradicional

Este es el punto de partida - una aplicación Spring Boot tradicional que nos servirá como baseline para comparar.

## Características

- Spring Boot 3.2.2 con Java 21
- API REST con CRUD de productos
- Base de datos H2 en memoria
- JPA/Hibernate para persistencia

## Endpoints

- `GET /products` - Lista todos los productos
- `GET /products/{id}` - Obtiene un producto por ID
- `POST /products` - Crea un nuevo producto
- `DELETE /products/{id}` - Elimina un producto

## Cómo ejecutar

```bash
# Compilar
mvn clean package

# Ejecutar
mvn spring-boot:run

# O ejecutar el JAR
java -jar target/demo-spring-boot-api-1.0.0.jar
```

## Probar la API

```bash
# Listar todos los productos
curl http://localhost:8080/products

# Obtener producto por ID
curl http://localhost:8080/products/1

# Crear un nuevo producto
curl -X POST http://localhost:8080/products \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Nuevo Producto",
    "price": 99.99,
    "description": "Descripción del producto"
  }'

# Eliminar un producto
curl -X DELETE http://localhost:8080/products/1
```

## Observaciones

Al ejecutar la aplicación, observa el tiempo de arranque impreso en la consola:

```
Aplicación iniciada en: XXXXms
```

Esto nos servirá como baseline para comparar con las versiones optimizadas en Lambda.

**Tiempo esperado de arranque**: 2-4 segundos (dependiendo de tu máquina)
