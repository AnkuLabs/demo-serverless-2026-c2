#!/bin/bash
set -e

echo "====================================="
echo "Building GraalVM Native Image"
echo "====================================="

# Verificar que Docker esté corriendo
if ! docker info > /dev/null 2>&1; then
    echo "ERROR: Docker no está corriendo. Por favor inicia Docker Desktop."
    exit 1
fi

echo ""
echo "Paso 1: Compilar imagen nativa con Spring Boot Buildpacks"
echo "-------------------------------------"
echo "NOTA: Este proceso tomará 5-10 minutos..."
echo ""

# Compilar imagen nativa usando buildpacks (incluye GraalVM)
mvn -Pnative spring-boot:build-image -DskipTests

IMAGE_NAME="demo-graalvm-native:1.0.0"

echo ""
echo "Paso 2: Extraer binario nativo de la imagen Docker"
echo "-------------------------------------"

# Crear contenedor temporal
CONTAINER_ID=$(docker create "$IMAGE_NAME")

# Extraer el binario nativo (buildpacks lo pone en /cnb/lifecycle/launcher)
# El binario de la app está en /workspace/com.example.demo.DemoApplication
docker cp "$CONTAINER_ID:/workspace/com.example.demo.DemoApplication" target/demo-graalvm-native || \
docker cp "$CONTAINER_ID:/cnb/lifecycle/launcher" target/demo-graalvm-native || \
docker cp "$CONTAINER_ID:/workspace/" target/workspace

# Limpiar contenedor temporal
docker rm "$CONTAINER_ID"

# Buscar el binario generado
if [ -f "target/demo-graalvm-native" ]; then
    mv target/demo-graalvm-native target/bootstrap
elif [ -d "target/workspace" ]; then
    # Buscar ejecutables en workspace
    NATIVE_BIN=$(find target/workspace -type f -executable | head -1)
    if [ -n "$NATIVE_BIN" ]; then
        cp "$NATIVE_BIN" target/bootstrap
    fi
fi

echo ""
echo "Paso 3: Verificar el binario nativo"
echo "-------------------------------------"

if [ -f "target/bootstrap" ]; then
    echo "✓ Binario nativo extraído exitosamente: target/bootstrap"
    ls -lh target/bootstrap
    file target/bootstrap

    # Crear directorio para SAM
    mkdir -p target/native-image

    # Renombrar el binario nativo
    mv target/bootstrap target/native-image/demo-graalvm-native
    chmod +x target/native-image/demo-graalvm-native

    # Crear script bootstrap que ejecuta el binario nativo
    cat > target/native-image/bootstrap <<'EOF'
#!/bin/sh
set -euo pipefail
exec /var/task/demo-graalvm-native
EOF
    chmod +x target/native-image/bootstrap

    # Crear Makefile para SAM (copia el binario y el script al directorio de artifacts)
    cat > target/native-image/Makefile <<'EOF'
build-ProductsApi:
	@echo "Native binary already compiled with GraalVM - copying to artifacts directory"
	@echo "bootstrap binary size: $$(du -h demo-graalvm-native | cut -f1)"
	cp demo-graalvm-native $(ARTIFACTS_DIR)/
	cp bootstrap $(ARTIFACTS_DIR)/
	chmod +x $(ARTIFACTS_DIR)/demo-graalvm-native
	chmod +x $(ARTIFACTS_DIR)/bootstrap
EOF

    echo ""
    echo "====================================="
    echo "✓ Build nativo completado"
    echo "====================================="
    echo ""
    echo "Siguiente paso:"
    echo "  cd ../"
    echo "  ./scripts/deploy.sh step-05-graalvm-native us-east-1 rg-ankuacademy"
else
    echo "✗ ERROR: No se pudo extraer el binario nativo"
    echo ""
    echo "Intentando método alternativo con docker run..."

    # Método alternativo: ejecutar la imagen y copiar desde volumen
    docker run --rm -v "$(pwd)/target:/output" "$IMAGE_NAME" sh -c "cp /workspace/* /output/ 2>/dev/null || cp /cnb/lifecycle/launcher /output/bootstrap"

    if [ -f "target/bootstrap" ]; then
        echo "✓ Binario extraído con método alternativo"
        mkdir -p target/native-image
        mv target/bootstrap target/native-image/demo-graalvm-native
        chmod +x target/native-image/demo-graalvm-native

        # Crear script bootstrap
        cat > target/native-image/bootstrap <<'EOF'
#!/bin/sh
set -euo pipefail
exec /var/task/demo-graalvm-native
EOF
        chmod +x target/native-image/bootstrap

        # Crear Makefile para SAM
        cat > target/native-image/Makefile <<'EOF'
build-ProductsApi:
	@echo "Native binary already compiled with GraalVM - copying to artifacts directory"
	@echo "bootstrap binary size: $$(du -h demo-graalvm-native | cut -f1)"
	cp demo-graalvm-native $(ARTIFACTS_DIR)/
	cp bootstrap $(ARTIFACTS_DIR)/
	chmod +x $(ARTIFACTS_DIR)/demo-graalvm-native
	chmod +x $(ARTIFACTS_DIR)/bootstrap
EOF
    else
        echo "✗ ERROR: No se pudo extraer el binario"
        exit 1
    fi
fi
