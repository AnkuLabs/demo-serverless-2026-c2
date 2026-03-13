#!/bin/bash

# deploy.sh - Despliega un step específico en una región
# Uso: ./deploy.sh <step-folder> <region>
#
# Ejemplos:
#   ./deploy.sh step-01-lambda-servlet us-east-1
#   ./deploy.sh step-02-spring-cloud-function us-west-2

set -e

# Colors para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Validar argumentos
if [ "$#" -lt 1 ]; then
    echo -e "${RED}Error: Falta especificar el step folder${NC}"
    echo "Uso: $0 <step-folder> [region] [aws-profile]"
    echo "Ejemplo: $0 step-01-lambda-servlet us-east-1 rg-ankuacademy"
    exit 1
fi

STEP_FOLDER=$1
REGION=${2:-us-east-1}  # Default: us-east-1
AWS_PROFILE=${3:-}       # Optional: AWS profile

# Configurar profile si se especificó
if [ -n "$AWS_PROFILE" ]; then
    export AWS_PROFILE
    PROFILE_FLAG="--profile $AWS_PROFILE"
    echo -e "${YELLOW}Usando AWS Profile: $AWS_PROFILE${NC}"
else
    PROFILE_FLAG=""
fi

# Detectar directorio raíz del repo
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
REPO_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

# Validar que el folder existe
if [ ! -d "$REPO_ROOT/$STEP_FOLDER" ]; then
    echo -e "${RED}Error: El folder $STEP_FOLDER no existe${NC}"
    echo -e "${RED}Buscado en: $REPO_ROOT/$STEP_FOLDER${NC}"
    exit 1
fi

# Extraer nombre del step para el stack
STACK_NAME=$(echo "$STEP_FOLDER" | sed 's/step-/demo-serverless-step-/')

echo -e "${YELLOW}========================================${NC}"
echo -e "${YELLOW}Desplegando $STEP_FOLDER${NC}"
echo -e "${YELLOW}Región: $REGION${NC}"
echo -e "${YELLOW}Stack: $STACK_NAME${NC}"
echo -e "${YELLOW}========================================${NC}"
echo ""

# Cambiar al directorio del step
cd "$REPO_ROOT/$STEP_FOLDER"

# Build with Maven
echo -e "${GREEN}1. Compilando con Maven...${NC}"

# Para step-05 (native), preservar el binario nativo
if [[ "$STEP_FOLDER" == *"graalvm-native"* ]] && [ -f "target/native-image/bootstrap" ]; then
    echo -e "${YELLOW}Preservando binario nativo...${NC}"
    mkdir -p /tmp/native-backup
    cp target/native-image/bootstrap /tmp/native-backup/
    mvn package -DskipTests
    mkdir -p target/native-image
    cp /tmp/native-backup/bootstrap target/native-image/
    rm -rf /tmp/native-backup
else
    mvn clean package -DskipTests
fi

# SAM Build
echo -e "${GREEN}2. Building con SAM...${NC}"
sam build

# SAM Deploy
echo -e "${GREEN}3. Desplegando con SAM...${NC}"
sam deploy \
    --stack-name "$STACK_NAME" \
    --region "$REGION" \
    --capabilities CAPABILITY_IAM \
    --resolve-s3 \
    --no-confirm-changeset \
    --no-fail-on-empty-changeset \
    ${PROFILE_FLAG}

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Despliegue completado exitosamente!${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

# Obtener outputs
echo -e "${YELLOW}Outputs del stack:${NC}"
aws cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --region "$REGION" \
    ${PROFILE_FLAG} \
    --query 'Stacks[0].Outputs' \
    --output table

# Obtener URL del API Gateway
API_URL=$(aws cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --region "$REGION" \
    ${PROFILE_FLAG} \
    --query 'Stacks[0].Outputs[?OutputKey==`ApiUrl`].OutputValue' \
    --output text 2>/dev/null || echo "N/A")

if [ "$API_URL" != "N/A" ]; then
    echo ""
    echo -e "${GREEN}Probar la API:${NC}"
    echo "curl $API_URL"

    # Guardar endpoint en cache para uso fácil
    ENDPOINTS_FILE="$REPO_ROOT/.endpoints"

    # Crear o actualizar el archivo de endpoints
    mkdir -p "$REPO_ROOT"

    # Extraer número de step (01, 02, etc.)
    STEP_NUM=$(echo "$STEP_FOLDER" | grep -o '[0-9]\+' | head -1)

    # Guardar en formato: STEP_NUM|FUNCTION_NAME|API_URL|REGION|PROFILE
    # Primero eliminar línea existente para este step en esta región
    if [ -f "$ENDPOINTS_FILE" ]; then
        grep -v "^${STEP_NUM}|.*|${REGION}|" "$ENDPOINTS_FILE" > "${ENDPOINTS_FILE}.tmp" 2>/dev/null || true
        mv "${ENDPOINTS_FILE}.tmp" "$ENDPOINTS_FILE"
    fi

    # Agregar nueva línea (con profile si existe)
    echo "${STEP_NUM}|demo-step${STEP_NUM}-*|${API_URL}|${REGION}|${AWS_PROFILE}" >> "$ENDPOINTS_FILE"

    echo ""
    echo -e "${YELLOW}Endpoint guardado. Para medir cold start usa:${NC}"
    echo -e "${GREEN}./scripts/measure.sh ${STEP_NUM}${NC}"
fi
