#!/bin/bash

# get-endpoints.sh - Lista todos los endpoints de API Gateway desplegados
# Uso: ./get-endpoints.sh [region]
#
# Ejemplo:
#   ./get-endpoints.sh us-east-1

set -e

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

REGION=${1:-us-east-1}

# Detectar directorio raíz del repo
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
REPO_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"
ENDPOINTS_FILE="$REPO_ROOT/.endpoints"

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Endpoints de API Gateway${NC}"
echo -e "${BLUE}Región: $REGION${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Si existe el archivo de cache, mostrar desde ahí primero
if [ -f "$ENDPOINTS_FILE" ]; then
    echo -e "${GREEN}=== Desde Cache (últimos desplegados) ===${NC}"
    printf "%-10s | %-70s | %-15s\n" "STEP" "API GATEWAY URL" "REGIÓN"
    printf "%-10s-+-%-70s-+-%-15s\n" "----------" "----------------------------------------------------------------------" "---------------"

    while IFS='|' read -r step_num func_pattern api_url region_cached profile; do
        if [ "$region_cached" = "$REGION" ] || [ "$1" = "all" ]; then
            PROFILE_DISPLAY="${profile:-default}"
            printf "%-10s | %-70s | %-15s\n" "step-$step_num" "$api_url" "$region_cached (${PROFILE_DISPLAY})"
        fi
    done < "$ENDPOINTS_FILE"

    echo ""
    echo -e "${YELLOW}Para medir cold start: ${GREEN}./scripts/measure.sh <step-number>${NC}"
    echo ""
fi

echo -e "${BLUE}=== Consultando CloudFormation en $REGION ===${NC}"

# Buscar todos los stacks
STACKS=$(aws cloudformation list-stacks \
    --region "$REGION" \
    --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE \
    --query "StackSummaries[?starts_with(StackName, 'demo-serverless-')].StackName" \
    --output text)

if [ -z "$STACKS" ]; then
    echo -e "${YELLOW}No se encontraron stacks desplegados en $REGION${NC}"
    exit 0
fi

# Header de la tabla
printf "%-35s | %-70s\n" "STEP" "API GATEWAY URL"
printf "%-35s-+-%-70s\n" "-----------------------------------" "----------------------------------------------------------------------"

# Para cada stack, obtener el API URL
for STACK in $STACKS; do
    API_URL=$(aws cloudformation describe-stacks \
        --stack-name "$STACK" \
        --region "$REGION" \
        --query 'Stacks[0].Outputs[?OutputKey==`ApiUrl`].OutputValue' \
        --output text 2>/dev/null || echo "N/A")

    # Extraer step name
    STEP_NAME=$(echo "$STACK" | sed 's/demo-serverless-//')

    printf "%-35s | %-70s\n" "$STEP_NAME" "$API_URL"
done

echo ""
echo -e "${GREEN}Para probar un endpoint:${NC}"
echo "curl <API-URL>"
echo ""
echo -e "${GREEN}Para medir cold start:${NC}"
echo "./measure-cold-start.sh <function-name> <API-URL> 5 $REGION"
echo ""
echo -e "${YELLOW}Nota: Los endpoints pueden tardar unos segundos en estar disponibles después del despliegue${NC}"
