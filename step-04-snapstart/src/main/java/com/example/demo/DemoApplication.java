package com.example.demo;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.ComponentScan;

/**
 * OPTIMIZACIÓN: ComponentScan específico reduce el escaneo de clases
 * Solo escanea el paquete com.example.demo en lugar de todo el classpath
 */
@SpringBootApplication
@ComponentScan(basePackages = "com.example.demo")
public class DemoApplication {

    public static void main(String[] args) {
        long startTime = System.currentTimeMillis();
        SpringApplication.run(DemoApplication.class, args);
        long duration = System.currentTimeMillis() - startTime;
        System.out.println("========================================");
        System.out.println("Aplicación iniciada en: " + duration + "ms");
        System.out.println("========================================");
    }
}
