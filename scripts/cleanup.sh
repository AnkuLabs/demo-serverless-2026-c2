#!/bin/bash

# cleanup.sh - Elimina TODOS los stacks de demo-serverless de una región
# Uso: ./cleanup.sh <region>
#
# Ejemplo:
#   ./cleanup.sh us-west-2

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Validar argumentos
if [ "$#" -lt 1 ]; then
    echo -e "${RED}Error: Falta especificar la región${NC}"
    echo "Uso: $0 <region>"
    echo "Ejemplo: $0 us-west-2"
    exit 1
fi

REGION=$1

# Detectar directorio raíz del repo
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
REPO_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

echo -e "${YELLOW}========================================${NC}"
echo -e "${YELLOW}Buscando stacks en región: $REGION${NC}"
echo -e "${YELLOW}========================================${NC}"
echo ""

# Buscar todos los stacks con prefijo demo-serverless
STACKS=$(aws cloudformation list-stacks \
    --region "$REGION" \
    --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE \
    --query "StackSummaries[?starts_with(StackName, 'demo-serverless-')].StackName" \
    --output text)

if [ -z "$STACKS" ]; then
    echo -e "${GREEN}No se encontraron stacks de demo-serverless en $REGION${NC}"
    exit 0
fi

echo -e "${YELLOW}Stacks encontrados:${NC}"
echo "$STACKS" | tr '\t' '\n'
echo ""

# Pedir confirmación
read -p "¿Eliminar todos estos stacks? (y/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo -e "${YELLOW}Operación cancelada${NC}"
    exit 0
fi

echo ""
echo -e "${RED}Eliminando stacks...${NC}"
echo ""

# Eliminar cada stack
for STACK in $STACKS; do
    echo -e "${YELLOW}Eliminando: $STACK${NC}"

    # Intentar con sam delete primero
    STEP_DIR="$REPO_ROOT/$(echo $STACK | sed 's/demo-serverless-//')"
    if [ -d "$STEP_DIR" ]; then
        cd "$STEP_DIR"
        sam delete --stack-name "$STACK" --region "$REGION" --no-prompts || true
        cd - > /dev/null
    else
        # Fallback a cloudformation delete
        aws cloudformation delete-stack \
            --stack-name "$STACK" \
            --region "$REGION"
    fi

    echo -e "${GREEN}✓ $STACK marcado para eliminación${NC}"
done

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Todos los stacks marcados para eliminación${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo -e "${YELLOW}Nota: La eliminación puede tardar varios minutos.${NC}"
echo -e "${YELLOW}Puedes verificar el progreso con:${NC}"
echo "aws cloudformation list-stacks --region $REGION --stack-status-filter DELETE_IN_PROGRESS"
echo ""
echo -e "${YELLOW}Para verificar que se eliminaron completamente:${NC}"
echo "aws cloudformation list-stacks --region $REGION --query \"StackSummaries[?starts_with(StackName, 'demo-serverless-')]\""
