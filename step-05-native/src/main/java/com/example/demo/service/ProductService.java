package com.example.demo.service;

import com.example.demo.model.Product;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/**
 * NATIVE: Sin JPA/Hibernate - datos en memoria
 * GraalVM Native funciona mejor con código simple sin frameworks pesados
 * Para persistencia real en Native, usar DynamoDB, S3, u otros servicios AWS
 */
@Service
public class ProductService {

    private final Map<Long, Product> products = new ConcurrentHashMap<>();
    private final AtomicLong idGenerator = new AtomicLong(1);

    public ProductService() {
        // Inicializar con datos de ejemplo
        createProduct(new Product(null, "Laptop Dell XPS 13", new BigDecimal("1299.99"), "Ultrabook potente y compacta"));
        createProduct(new Product(null, "Mouse Logitech MX Master", new BigDecimal("99.99"), "Mouse ergonómico inalámbrico"));
        createProduct(new Product(null, "Teclado Mecánico Keychron K2", new BigDecimal("79.99"), "Teclado mecánico compacto"));
        createProduct(new Product(null, "Monitor LG 27\" 4K", new BigDecimal("449.99"), "Monitor 4K IPS para productividad"));
        createProduct(new Product(null, "Webcam Logitech C920", new BigDecimal("69.99"), "Webcam Full HD para videollamadas"));
    }

    public List<Product> getAllProducts() {
        return new ArrayList<>(products.values());
    }

    public Optional<Product> getProductById(Long id) {
        return Optional.ofNullable(products.get(id));
    }

    public Product createProduct(Product product) {
        Long id = idGenerator.getAndIncrement();
        product.setId(id);
        products.put(id, product);
        return product;
    }

    public void deleteProduct(Long id) {
        products.remove(id);
    }
}
