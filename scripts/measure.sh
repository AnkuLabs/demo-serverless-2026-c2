#!/bin/bash

# measure.sh - Mide cold start de forma simple
# Uso: ./measure.sh <step-number> [num-requests]
#
# Ejemplos:
#   ./measure.sh 1          # Mide step 01 con 1 request (default)
#   ./measure.sh 01 3       # Mide step 01 con 3 requests paralelos
#   ./measure.sh 01 10      # Mide step 01 con 10 requests paralelos
#   ./measure.sh 4          # Mide step 04

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Detectar directorio raíz del repo
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
REPO_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"
ENDPOINTS_FILE="$REPO_ROOT/.endpoints"

# Validar argumentos
if [ "$#" -lt 1 ]; then
    echo -e "${RED}Error: Falta especificar el step${NC}"
    echo ""
    echo "Uso: $0 <step-number> [num-requests] [aws-profile]"
    echo ""
    echo "Ejemplos:"
    echo "  $0 1                       # Mide step 01 con 1 request"
    echo "  $0 01 3                    # Mide step 01 con 3 requests paralelos"
    echo "  $0 01 10                   # Mide step 01 con 10 requests paralelos"
    echo "  $0 4 5 rg-ankuacademy      # Mide step 04 con profile"
    echo ""

    # Mostrar endpoints disponibles si existen
    if [ -f "$ENDPOINTS_FILE" ]; then
        echo -e "${YELLOW}Steps desplegados:${NC}"
        while IFS='|' read -r step_num func_pattern api_url region profile; do
            echo "  Step $step_num - $region - Profile: ${profile:-default}"
        done < "$ENDPOINTS_FILE"
    else
        echo -e "${YELLOW}No hay endpoints guardados. Primero despliega con:${NC}"
        echo "  ./deploy.sh step-XX-name us-east-1 rg-ankuacademy"
    fi
    exit 1
fi

# Parsear argumentos
STEP_INPUT=$1
NUM_REQUESTS=${2:-1}  # Default: 1 request (cambiar a 3, 6, 10 para más cold starts)
AWS_PROFILE=${3:-}     # Optional: AWS profile

# Normalizar step number (agregar 0 si es necesario)
if [ ${#STEP_INPUT} -eq 1 ]; then
    STEP_NUM="0${STEP_INPUT}"
else
    STEP_NUM="${STEP_INPUT}"
fi

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Buscando información de Step ${STEP_NUM}${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Verificar que existe el archivo de endpoints
if [ ! -f "$ENDPOINTS_FILE" ]; then
    echo -e "${RED}Error: No se encontró el archivo de endpoints${NC}"
    echo -e "${YELLOW}Primero despliega un step con:${NC}"
    echo "  ./deploy.sh step-${STEP_NUM}-xxx us-east-1"
    exit 1
fi

# Buscar el endpoint para este step
ENDPOINT_LINE=$(grep "^${STEP_NUM}|" "$ENDPOINTS_FILE" | head -1)

if [ -z "$ENDPOINT_LINE" ]; then
    echo -e "${RED}Error: No se encontró endpoint para Step ${STEP_NUM}${NC}"
    echo ""
    echo -e "${YELLOW}Steps disponibles:${NC}"
    while IFS='|' read -r step_num func_pattern api_url region; do
        echo "  Step $step_num - $region"
    done < "$ENDPOINTS_FILE"
    exit 1
fi

# Parsear la línea (puede tener o no profile al final)
IFS='|' read -r step_num func_pattern api_url region saved_profile <<< "$ENDPOINT_LINE"

# Usar profile guardado si no se especificó uno
if [ -z "$AWS_PROFILE" ] && [ -n "$saved_profile" ]; then
    AWS_PROFILE="$saved_profile"
fi

# Configurar profile si está disponible
if [ -n "$AWS_PROFILE" ]; then
    export AWS_PROFILE
    PROFILE_FLAG="--profile $AWS_PROFILE"
    echo -e "${YELLOW}Usando AWS Profile: $AWS_PROFILE${NC}"
else
    PROFILE_FLAG=""
fi

# Obtener nombre de función real
FUNCTION_NAME=$(aws lambda list-functions \
    --region "$region" \
    ${PROFILE_FLAG} \
    --query "Functions[?starts_with(FunctionName, 'demo-step${STEP_NUM}')].FunctionName" \
    --output text | head -1)

if [ -z "$FUNCTION_NAME" ]; then
    echo -e "${RED}Error: No se encontró la función Lambda para Step ${STEP_NUM}${NC}"
    exit 1
fi

echo -e "${GREEN}✓ Encontrado:${NC}"
echo "  Step:     ${STEP_NUM}"
echo "  Función:  ${FUNCTION_NAME}"
echo "  API URL:  ${api_url}"
echo "  Región:   ${region}"
echo "  Requests: ${NUM_REQUESTS}"
echo ""

# Llamar al script de medición completo
exec "$SCRIPT_DIR/measure-cold-start.sh" "$FUNCTION_NAME" "$api_url" "$NUM_REQUESTS" "$region"
