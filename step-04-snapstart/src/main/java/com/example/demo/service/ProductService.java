package com.example.demo.service;

import com.example.demo.model.Product;
import jakarta.annotation.PostConstruct;
import org.springframework.stereotype.Service;
import software.amazon.awssdk.http.crt.AwsCrtHttpClient;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.dynamodb.DynamoDbClient;
import software.amazon.awssdk.services.dynamodb.model.*;

import java.math.BigDecimal;
import java.util.*;

/**
 * ProductService usando AWS SDK v2 para DynamoDB
 * Este es el patron correcto para serverless - sin JPA/Hibernate
 */
@Service
public class ProductService {

    private final DynamoDbClient dynamoDbClient;
    private final String tableName;

    public ProductService() {
        // Obtener region del ambiente Lambda
        String region = System.getenv("AWS_REGION");
        if (region == null) {
            region = "us-east-1";
        }

        // Obtener nombre de tabla del ambiente
        this.tableName = System.getenv("PRODUCTS_TABLE");
        if (this.tableName == null) {
            throw new IllegalStateException("PRODUCTS_TABLE environment variable not set");
        }

        // Crear cliente DynamoDB con CRT HTTP client (mas ligero)
        this.dynamoDbClient = DynamoDbClient.builder()
                .region(Region.of(region))
                .httpClient(AwsCrtHttpClient.builder().build())
                .build();
    }

    @PostConstruct
    public void initializeData() {
        // Verificar si la tabla ya tiene datos
        ScanResponse scanResponse = dynamoDbClient.scan(ScanRequest.builder()
                .tableName(tableName)
                .limit(1)
                .build());

        if (scanResponse.items().isEmpty()) {
            // Insertar datos iniciales
            createProduct(new Product(null, "Laptop Dell XPS 13", new BigDecimal("1299.99"), "Ultrabook potente y compacta"));
            createProduct(new Product(null, "Mouse Logitech MX Master", new BigDecimal("99.99"), "Mouse ergonomico inalambrico"));
            createProduct(new Product(null, "Teclado Mecanico Keychron K2", new BigDecimal("79.99"), "Teclado mecanico compacto"));
            createProduct(new Product(null, "Monitor LG 27\" 4K", new BigDecimal("449.99"), "Monitor 4K IPS para productividad"));
            createProduct(new Product(null, "Webcam Logitech C920", new BigDecimal("69.99"), "Webcam Full HD para videollamadas"));
            System.out.println("Datos iniciales insertados en DynamoDB");
        }
    }

    public List<Product> getAllProducts() {
        ScanResponse response = dynamoDbClient.scan(ScanRequest.builder()
                .tableName(tableName)
                .build());

        List<Product> products = new ArrayList<>();
        for (Map<String, AttributeValue> item : response.items()) {
            products.add(mapToProduct(item));
        }
        return products;
    }

    public Optional<Product> getProductById(String id) {
        GetItemResponse response = dynamoDbClient.getItem(GetItemRequest.builder()
                .tableName(tableName)
                .key(Map.of("id", AttributeValue.builder().s(id).build()))
                .build());

        if (response.hasItem() && !response.item().isEmpty()) {
            return Optional.of(mapToProduct(response.item()));
        }
        return Optional.empty();
    }

    public Product createProduct(Product product) {
        // Generar ID si no existe
        if (product.getId() == null || product.getId().isEmpty()) {
            product.setId(UUID.randomUUID().toString());
        }

        Map<String, AttributeValue> item = new HashMap<>();
        item.put("id", AttributeValue.builder().s(product.getId()).build());
        item.put("name", AttributeValue.builder().s(product.getName()).build());
        item.put("price", AttributeValue.builder().n(product.getPrice().toString()).build());
        if (product.getDescription() != null) {
            item.put("description", AttributeValue.builder().s(product.getDescription()).build());
        }

        dynamoDbClient.putItem(PutItemRequest.builder()
                .tableName(tableName)
                .item(item)
                .build());

        return product;
    }

    public void deleteProduct(String id) {
        dynamoDbClient.deleteItem(DeleteItemRequest.builder()
                .tableName(tableName)
                .key(Map.of("id", AttributeValue.builder().s(id).build()))
                .build());
    }

    private Product mapToProduct(Map<String, AttributeValue> item) {
        Product product = new Product();
        product.setId(item.get("id").s());
        product.setName(item.get("name").s());
        product.setPrice(new BigDecimal(item.get("price").n()));
        if (item.containsKey("description")) {
            product.setDescription(item.get("description").s());
        }
        return product;
    }
}
