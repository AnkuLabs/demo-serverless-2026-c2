#!/bin/bash

# measure-cold-start.sh - Mide cold starts de Lambda con dos métodos
# Uso: ./measure-cold-start.sh <function-name> <api-url> <num-requests> [region]
#
# Ejemplo:
#   ./measure-cold-start.sh demo-step01-lambda-servlet \
#     https://xxx.execute-api.us-east-1.amazonaws.com/Prod/products \
#     5 us-east-1

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Validar argumentos
if [ "$#" -lt 3 ]; then
    echo -e "${RED}Error: Faltan argumentos${NC}"
    echo "Uso: $0 <function-name> <api-url> <num-requests> [region]"
    echo ""
    echo "Ejemplo:"
    echo "  $0 demo-step01-lambda-servlet \\"
    echo "    https://xxx.execute-api.us-east-1.amazonaws.com/Prod/products \\"
    echo "    5 us-east-1"
    exit 1
fi

FUNCTION_NAME=$1
API_URL=$2
NUM_REQUESTS=$3
REGION=${4:-us-east-1}

# Configurar profile flag si AWS_PROFILE está definido
if [ -n "$AWS_PROFILE" ]; then
    PROFILE_FLAG="--profile $AWS_PROFILE"
else
    PROFILE_FLAG=""
fi

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Midiendo Cold Start de Lambda${NC}"
echo -e "${BLUE}========================================${NC}"
echo -e "Función: ${YELLOW}$FUNCTION_NAME${NC}"
echo -e "API URL: ${YELLOW}$API_URL${NC}"
echo -e "Requests: ${YELLOW}$NUM_REQUESTS${NC}"
echo -e "Región: ${YELLOW}$REGION${NC}"
if [ -n "$AWS_PROFILE" ]; then
    echo -e "Profile: ${YELLOW}$AWS_PROFILE${NC}"
fi
echo -e "${BLUE}========================================${NC}"
echo ""

# ============================================
# MÉTODO 1: Medición HTTP (instantánea)
# ============================================

echo -e "${GREEN}=== MÉTODO 1: Medición HTTP ===${NC}"
echo ""
echo -e "${YELLOW}NOTA: Para cold starts garantizados, espera 15 min sin actividad.${NC}"
echo -e "${YELLOW}Este método usa alta concurrencia para aumentar probabilidad de cold starts.${NC}"
echo ""

# Ejecutar requests EN PARALELO y medir tiempos
echo -e "${YELLOW}Ejecutando $NUM_REQUESTS requests EN PARALELO...${NC}"
echo ""

TEMP_FILE="/tmp/measure-cold-start-$$"
> "$TEMP_FILE"

# Función para ejecutar un request
execute_request() {
    local i=$1
    local temp_file=$2

    # Compatible con macOS y Linux
    if [[ "$OSTYPE" == "darwin"* ]]; then
        START_TIME=$(python3 -c 'import time; print(int(time.time() * 1000))')
    else
        START_TIME=$(date +%s%3N)
    fi

    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
        --max-time 30 \
        "$API_URL" 2>/dev/null || echo "000")

    if [[ "$OSTYPE" == "darwin"* ]]; then
        END_TIME=$(python3 -c 'import time; print(int(time.time() * 1000))')
    else
        END_TIME=$(date +%s%3N)
    fi

    DURATION=$((END_TIME - START_TIME))

    # Guardar resultado con número de request
    echo "$i|$DURATION|$HTTP_CODE" >> "$temp_file"
}

# Exportar función y variables para subshells
export -f execute_request
export API_URL
export OSTYPE

# Lanzar todos los requests en paralelo
echo -e "${BLUE}Lanzando $NUM_REQUESTS requests simultáneos...${NC}"
for i in $(seq 1 $NUM_REQUESTS); do
    execute_request $i "$TEMP_FILE" &
done

# Esperar a que todos terminen
wait

echo -e "${GREEN}✓ Todos los requests completados${NC}"
echo ""

# Ordenar resultados por número de request y mostrar
sort -t'|' -k1 -n "$TEMP_FILE" | while IFS='|' read -r num duration code; do
    if [ "$code" = "200" ]; then
        # Clasificar como cold o warm basado en duración (>3s = cold)
        if [ $duration -gt 3000 ]; then
            echo -e "  Request $num (cold):  ${RED}${duration}ms${NC} [HTTP $code]"
        else
            echo -e "  Request $num (warm):  ${GREEN}${duration}ms${NC} [HTTP $code]"
        fi
    else
        echo -e "  Request $num:         ${RED}ERROR${NC} [HTTP $code]"
    fi
done

echo ""

# Calcular estadísticas
# Extraer solo las duraciones de requests exitosos (HTTP 200)
SUCCESSFUL_REQUESTS=$(awk -F'|' '$3 == "200"' "$TEMP_FILE")

if [ -z "$SUCCESSFUL_REQUESTS" ]; then
    echo -e "${RED}No hubo requests exitosos. Saltando estadísticas HTTP.${NC}"
    echo ""
else
    ALL_DURATIONS=$(echo "$SUCCESSFUL_REQUESTS" | cut -d'|' -f2)

    # Separar cold (>3s) vs warm (<=3s)
    COLD_TIMES=$(echo "$ALL_DURATIONS" | awk '$1 > 3000')
    WARM_TIMES=$(echo "$ALL_DURATIONS" | awk '$1 <= 3000')

    # Contar cold starts
    if [ -n "$COLD_TIMES" ]; then
        COLD_COUNT=$(echo "$COLD_TIMES" | grep '[0-9]' | wc -l | tr -d ' ')
    else
        COLD_COUNT=0
    fi

    if [ -n "$WARM_TIMES" ]; then
        WARM_COUNT=$(echo "$WARM_TIMES" | grep '[0-9]' | wc -l | tr -d ' ')
    else
        WARM_COUNT=0
    fi

    echo -e "${BLUE}Resultados HTTP:${NC}"

    if [ "$COLD_COUNT" -gt 0 ]; then
        COLD_AVG=$(echo "$COLD_TIMES" | awk '{sum+=$1; count++} END {print int(sum/count)}')
        COLD_MIN=$(echo "$COLD_TIMES" | sort -n | head -1)
        COLD_MAX=$(echo "$COLD_TIMES" | sort -n | tail -1)
        echo -e "  Cold Starts:       ${RED}${COLD_COUNT}${NC} requests"
        echo -e "  Cold (promedio):   ${RED}${COLD_AVG}ms${NC}"
        echo -e "  Cold (min/max):    ${RED}${COLD_MIN}ms / ${COLD_MAX}ms${NC}"
    fi

    if [ "$WARM_COUNT" -gt 0 ]; then
        WARM_AVG=$(echo "$WARM_TIMES" | awk '{sum+=$1; count++} END {print int(sum/count)}')
        WARM_MIN=$(echo "$WARM_TIMES" | sort -n | head -1)
        WARM_MAX=$(echo "$WARM_TIMES" | sort -n | tail -1)
        echo -e "  Warm Starts:       ${GREEN}${WARM_COUNT}${NC} requests"
        echo -e "  Warm (promedio):   ${GREEN}${WARM_AVG}ms${NC}"
        echo -e "  Warm (min/max):    ${GREEN}${WARM_MIN}ms / ${WARM_MAX}ms${NC}"
    fi

    TOTAL_AVG=$(echo "$ALL_DURATIONS" | awk '{sum+=$1; count++} END {print int(sum/count)}')
    echo -e "  Promedio total:    ${YELLOW}${TOTAL_AVG}ms${NC}"
fi

rm -f "$TEMP_FILE"

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${YELLOW}NOTA: Los tiempos HTTP reflejan la experiencia real del usuario.${NC}"
echo -e "${YELLOW}Para garantizar cold starts en SnapStart, espera 15 min sin actividad.${NC}"
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Medición completada${NC}"
echo -e "${BLUE}========================================${NC}"
