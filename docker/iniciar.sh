#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="$SCRIPT_DIR/docker-compose.yml"
URL="http://127.0.0.1:5000"
DB_CONTAINER="los_laureles_db"
WEB_CONTAINER="los_laureles_web"
DB_NAME="los_laureles_ce"
DB_PASS="los_laureles_dev"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_RESET='\033[0m'
  C_BOLD='\033[1m'
  C_DIM='\033[2m'
  C_BLUE='\033[38;5;39m'
  C_GREEN='\033[32m'
  C_CYAN='\033[36m'
  C_YELLOW='\033[33m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_BLUE='' C_GREEN='' C_CYAN='' C_YELLOW=''
fi

DOCKER_CMD=(docker)

usage() {
  cat <<EOF
Uso: ./iniciar.sh [opción]

Opciones:
  (sin flags) / up   Construye e inicia MariaDB + Flask, espera que estén listos,
                     muestra accesos, credenciales y estado vivo de la base de datos.
  --reset-db         Borra el volumen de MariaDB, recrea la BD desde cero y levanta todo.
  --logs | logs      Muestra los logs en tiempo real de ambos contenedores.
  --down | down      Detiene los contenedores (conservando los datos de la BD).
  --status | status  Muestra el estado actual de los contenedores.
  reset              Detiene contenedores y borra el volumen de BD sin volver a levantar.
  -h, --help         Muestra esta ayuda.
EOF
}

asegurar_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    echo "[ERROR] Docker no está instalado."
    exit 1
  fi
  if docker info >/dev/null 2>&1; then
    DOCKER_CMD=(docker)
    return 0
  fi
  echo "==> Iniciando servicio de Docker (puede pedir contraseña de sudo)..."
  sudo systemctl start docker
  if docker info >/dev/null 2>&1; then
    DOCKER_CMD=(docker)
  elif sudo docker info >/dev/null 2>&1; then
    DOCKER_CMD=(sudo docker)
  else
    echo "[ERROR] No se pudo conectar con el daemon de Docker."
    exit 1
  fi
}

esperar_contenedor() {
  local container="$1"
  local label="$2"
  local max_wait=60
  local elapsed=0

  printf "    Esperando a %s (%s)..." "$label" "$container"
  while (( elapsed < max_wait )); do
    local status
    status="$("${DOCKER_CMD[@]}" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$container" 2>/dev/null || echo "missing")"
    if [[ "$status" == "healthy" || "$status" == "running" ]]; then
      echo " OK ($status)"
      return 0
    fi
    sleep 2
    elapsed=$((elapsed + 2))
    printf "."
  done
  echo " TIMEOUT ($status)"
  return 1
}

esperar_web() {
  local max_wait=60
  local elapsed=0
  printf "    Verificando servidor Flask en %s..." "$URL"
  while (( elapsed < max_wait )); do
    if command -v curl >/dev/null 2>&1; then
      if curl -fsS -o /dev/null "$URL"; then
        echo " OK"
        return 0
      fi
    elif python3 -c "import urllib.request; urllib.request.urlopen('$URL', timeout=2)" >/dev/null 2>&1; then
      echo " OK"
      return 0
    fi
    sleep 2
    elapsed=$((elapsed + 2))
    printf "."
  done
  echo " TIMEOUT"
  return 1
}

abrir_navegador() {
  if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$URL" >/dev/null 2>&1 &
  fi
}

query_db() {
  local sql="$1"
  "${DOCKER_CMD[@]}" exec "$DB_CONTAINER" mariadb -u root -p"$DB_PASS" -N -B "$DB_NAME" -e "$sql" 2>/dev/null || echo "0"
}

imprimir_resumen() {
  local usuarios_cnt periodos_cnt secciones_cnt estudiantes_cnt inscripciones_cnt periodo_activo
  usuarios_cnt="$(query_db "SELECT COUNT(*) FROM usuarios;")"
  periodos_cnt="$(query_db "SELECT COUNT(*) FROM periodos_escolares;")"
  secciones_cnt="$(query_db "SELECT COUNT(*) FROM secciones;")"
  estudiantes_cnt="$(query_db "SELECT COUNT(*) FROM estudiantes;")"
  inscripciones_cnt="$(query_db "SELECT COUNT(*) FROM inscripciones;")"
  periodo_activo="$(query_db "SELECT nombre FROM periodos_escolares WHERE activo = TRUE LIMIT 1;")"
  [[ -z "$periodo_activo" ]] && periodo_activo="Ninguno"

  echo ""
  printf "${C_BLUE}${C_BOLD}╔══════════════════════════════════════════════════════════════════════════════╗${C_RESET}\n"
  printf "${C_BLUE}${C_BOLD}║  E. B. N. LOS LAURELES // CONTROL DE ESTUDIO LISTO                           ║${C_RESET}\n"
  printf "${C_BLUE}${C_BOLD}╚══════════════════════════════════════════════════════════════════════════════╝${C_RESET}\n"
  echo ""
  printf "${C_BOLD}[1] ACCESOS PRINCIPALES${C_RESET}\n"
  printf "  ${C_GREEN}●${C_RESET} Aplicación Web      : ${C_CYAN}%s${C_RESET}\n" "$URL"
  printf "  ${C_GREEN}●${C_RESET} Admin inicial       : ${C_BOLD}admin${C_RESET} / ${C_BOLD}admin123${C_RESET}\n"
  printf "  ${C_GREEN}●${C_RESET} Operador inicial    : ${C_BOLD}operador${C_RESET} / ${C_BOLD}operador123${C_RESET}\n"
  echo ""
  printf "${C_BOLD}[2] INFRAESTRUCTURA DOCKER${C_RESET}\n"
  printf "  %-18s %-24s %s\n" "Flask Web" "localhost:5000" "container=${WEB_CONTAINER} (Debug ON)"
  printf "  %-18s %-24s %s\n" "MariaDB 10.11" "localhost:3307" "db=${DB_NAME}  user=root  pass=${DB_PASS}"
  echo ""
  printf "${C_BOLD}[3] ESTADO VIVO DE BASE DE DATOS${C_RESET}\n"
  printf "  Período activo : %s\n" "$periodo_activo"
  printf "  Registros      : Usuarios=%s | Períodos=%s | Secciones=%s | Estudiantes=%s | Inscripciones=%s\n" \
    "$usuarios_cnt" "$periodos_cnt" "$secciones_cnt" "$estudiantes_cnt" "$inscripciones_cnt"
  echo ""
  printf "${C_BOLD}[4] COMANDOS ÚTILES${C_RESET}\n"
  printf "  ${C_DIM}./iniciar.sh --logs (logs en vivo) | --down (detener) | --reset-db (BD limpia) | --status${C_RESET}\n"
  printf "${C_BLUE}${C_BOLD}════════════════════════════════════════════════════════════════════════════════${C_RESET}\n"
}

ACCION="up"
RESET_DB=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    up|start|--up)       ACCION="up"; shift ;;
    down|stop|--down)    ACCION="down"; shift ;;
    logs|--logs)         ACCION="logs"; shift ;;
    status|ps|--status)  ACCION="status"; shift ;;
    reset)               ACCION="reset"; shift ;;
    --reset-db)          RESET_DB=true; ACCION="up"; shift ;;
    -h|--help|help)      usage; exit 0 ;;
    *) echo "Opción desconocida: $1"; usage; exit 1 ;;
  esac
done

asegurar_docker

case "$ACCION" in
  up)
    if [[ "$RESET_DB" == true ]]; then
      echo "==> Reiniciando volumen de MariaDB desde cero..."
      "${DOCKER_CMD[@]}" compose -f "$COMPOSE_FILE" down -v
    fi
    echo "==> [1/3] Construyendo e iniciando contenedores (MariaDB + Flask)..."
    "${DOCKER_CMD[@]}" compose -f "$COMPOSE_FILE" up --build -d

    echo "==> [2/3] Verificando salud de los servicios..."
    esperar_contenedor "$DB_CONTAINER" "MariaDB 10.11"
    if ! esperar_web; then
      echo "[ADVERTENCIA] Flask tardó demasiado. Revisa con: ./iniciar.sh --logs"
      exit 1
    fi

    echo "==> [3/3] Sistema operativo!"
    imprimir_resumen
    abrir_navegador
    ;;
  down)
    echo "==> Deteniendo contenedores..."
    "${DOCKER_CMD[@]}" compose -f "$COMPOSE_FILE" down
    ;;
  logs)
    "${DOCKER_CMD[@]}" compose -f "$COMPOSE_FILE" logs -f
    ;;
  reset)
    echo "==> Deteniendo contenedores y eliminando volumen de base de datos..."
    "${DOCKER_CMD[@]}" compose -f "$COMPOSE_FILE" down -v
    ;;
  status)
    "${DOCKER_CMD[@]}" compose -f "$COMPOSE_FILE" ps
    ;;
esac
