package com.example.demo;

import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;
import com.example.demo.model.Product;
import com.example.demo.service.ProductService;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.context.annotation.Bean;
import org.springframework.stereotype.Component;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

/**
 * Handler para AWS Lambda usando Spring Cloud Function.
 * No arranca un servidor HTTP - solo inicializa el contexto de Spring y expone funciones.
 */
@Component
@RequiredArgsConstructor
public class ProductFunctionHandler {

    private final ProductService productService;
    private final ObjectMapper objectMapper = new ObjectMapper();

    @Bean
    public Function<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> handleRequest() {
        return request -> {
            long startTime = System.currentTimeMillis();

            try {
                String httpMethod = request.getHttpMethod();
                String path = request.getPath();
                Map<String, String> pathParameters = request.getPathParameters();

                APIGatewayProxyResponseEvent response = new APIGatewayProxyResponseEvent();
                response.setHeaders(getHeaders());

                // GET /products - Listar todos
                if ("GET".equals(httpMethod) && "/products".equals(path)) {
                    List<Product> products = productService.getAllProducts();
                    return buildResponse(200, products);
                }

                // GET /products/{id} - Obtener por ID
                if ("GET".equals(httpMethod) && path.startsWith("/products/") && pathParameters != null) {
                    Long id = Long.parseLong(pathParameters.get("id"));
                    return productService.getProductById(id)
                            .map(product -> buildResponse(200, product))
                            .orElse(buildResponse(404, Map.of("message", "Product not found")));
                }

                // POST /products - Crear producto
                if ("POST".equals(httpMethod) && "/products".equals(path)) {
                    Product product = objectMapper.readValue(request.getBody(), Product.class);
                    Product created = productService.createProduct(product);
                    return buildResponse(201, created);
                }

                // DELETE /products/{id} - Eliminar producto
                if ("DELETE".equals(httpMethod) && path.startsWith("/products/") && pathParameters != null) {
                    Long id = Long.parseLong(pathParameters.get("id"));
                    productService.deleteProduct(id);
                    return buildResponse(204, null);
                }

                // Ruta no encontrada
                return buildResponse(404, Map.of("message", "Route not found"));

            } catch (Exception e) {
                e.printStackTrace();
                return buildResponse(500, Map.of("message", "Internal server error", "error", e.getMessage()));
            } finally {
                long duration = System.currentTimeMillis() - startTime;
                System.out.println("Request processed in: " + duration + "ms");
            }
        };
    }

    private APIGatewayProxyResponseEvent buildResponse(int statusCode, Object body) {
        APIGatewayProxyResponseEvent response = new APIGatewayProxyResponseEvent();
        response.setStatusCode(statusCode);
        response.setHeaders(getHeaders());

        if (body != null) {
            try {
                response.setBody(objectMapper.writeValueAsString(body));
            } catch (Exception e) {
                e.printStackTrace();
                response.setStatusCode(500);
                response.setBody("{\"message\":\"Error serializing response\"}");
            }
        }

        return response;
    }

    private Map<String, String> getHeaders() {
        Map<String, String> headers = new HashMap<>();
        headers.put("Content-Type", "application/json");
        headers.put("Access-Control-Allow-Origin", "*");
        headers.put("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS");
        headers.put("Access-Control-Allow-Headers", "Content-Type");
        return headers;
    }
}
