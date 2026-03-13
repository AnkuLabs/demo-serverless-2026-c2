package com.example.demo;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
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
