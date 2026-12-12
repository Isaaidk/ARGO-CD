#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="${ROLLOUTS_NAMESPACE:-radar-demo}"
PORT_FORWARD_PIDS=()
DASHBOARD_PID=""

cleanup() {
  for pid in "${PORT_FORWARD_PIDS[@]}" "$DASHBOARD_PID"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
    fi
  done
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    printf 'Falta el comando requerido: %s\n' "$1" >&2
    exit 1
  fi
}

pause_for_enter() {
  printf '\n%s\n' "$1"
  if ! read -r -p 'Pulsa Enter para continuar (Ctrl+C para cancelar): ' _; then
    printf '\nNo se recibió confirmación; se cancela la demo.\n' >&2
    exit 1
  fi
}

run_step() {
  local description="$1"
  shift
  pause_for_enter "$description"
  if [[ "$1" == "minikube" ]]; then
    printf '+'
    printf ' %q' "$@"
    printf '\n'
  fi
  "$@"
}

install_rollouts() {
  printf '+ kubectl create namespace argo-rollouts --dry-run=client -o yaml | kubectl apply -f -\n'
  printf '+ kubectl apply --server-side --force-conflicts -n argo-rollouts -f <install.yaml>\n'
  printf '+ kubectl wait for CRD rollouts.argoproj.io and deployment/argo-rollouts\n'
  kubectl create namespace argo-rollouts --dry-run=client -o yaml | kubectl apply -f -
  kubectl apply --server-side --force-conflicts -n argo-rollouts \
    -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
  kubectl wait --for=condition=Established --timeout=180s crd/rollouts.argoproj.io
  kubectl rollout status deployment/argo-rollouts -n argo-rollouts --timeout=300s
}

install_plugin() {
  if kubectl argo rollouts version >/dev/null 2>&1; then
    printf 'El complemento kubectl-argo-rollouts ya está instalado.\n'
    return
  fi

  local os arch suffix destination
  os="$(uname -s)"
  arch="$(uname -m)"
  case "$os/$arch" in
    Linux/x86_64) suffix="linux-amd64" ;;
    Linux/aarch64|Linux/arm64) suffix="linux-arm64" ;;
    Darwin/x86_64) suffix="darwin-amd64" ;;
    Darwin/arm64) suffix="darwin-arm64" ;;
    *)
      printf 'Plataforma no soportada para descargar el complemento: %s/%s\n' "$os" "$arch" >&2
      return 1
      ;;
  esac

  destination="$HOME/.local/bin"
  mkdir -p "$destination"
  printf '+ curl -fL <kubectl-argo-rollouts-%s> -o %s/kubectl-argo-rollouts\n' "$suffix" "$destination"
  curl -fL "https://github.com/argoproj/argo-rollouts/releases/latest/download/kubectl-argo-rollouts-$suffix" \
    -o "$destination/kubectl-argo-rollouts"
  chmod +x "$destination/kubectl-argo-rollouts"
  export PATH="$destination:$PATH"
  printf '+ kubectl argo rollouts version\n'
  kubectl argo rollouts version
}

build_demo_images() {
  printf '+ minikube image build -t docker.io/isaaid/radar-replicas:v1 app/\n'
  printf '+ minikube image build -t docker.io/isaaid/radar-replicas:v2 app/\n'
  minikube image build -t docker.io/isaaid/radar-replicas:v1 "$ROOT/app"
  minikube image build -t docker.io/isaaid/radar-replicas:v2 "$ROOT/app"
}

apply_demo_manifests() {
  printf '+ kubectl create namespace %s --dry-run=client -o yaml | kubectl apply -f -\n' "$NAMESPACE"
  printf '+ kubectl kustomize --load-restrictor=LoadRestrictionsNone %s/k8s/demo | kubectl apply -n %s -f -\n' "$ROOT" "$NAMESPACE"
  printf '+ Esperar al menos un pod Ready de cada Rollout; la promoción manual queda pausada.\n'
  kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
  kubectl kustomize --load-restrictor=LoadRestrictionsNone "$ROOT/k8s/demo" \
    | kubectl apply -n "$NAMESPACE" -f -
  wait_for_ready_pod radar
  wait_for_ready_pod radar-bluegreen
}

wait_for_url() {
  local url="$1"
  local description="$2"
  local attempt
  for ((attempt = 0; attempt < 30; attempt++)); do
    if curl --silent --fail "$url" >/dev/null; then
      return 0
    fi
    sleep 1
  done
  printf 'No respondió %s en %s después de 30 segundos.\n' "$description" "$url" >&2
  return 1
}

wait_for_ready_pod() {
  local app="$1"
  local attempt
  for ((attempt = 0; attempt < 300; attempt++)); do
    if kubectl get pods -n "$NAMESPACE" -l "app=$app" \
      -o jsonpath='{range .items[*]}{.status.containerStatuses[0].ready}{"\n"}{end}' \
      | grep -qx true; then
      return 0
    fi
    sleep 1
  done
  printf 'No hay ningún pod Ready para app=%s en el namespace %s.\n' "$app" "$NAMESPACE" >&2
  return 1
}

start_views() {
  local service port
  for service in radar radar-stable radar-canary-preview radar-bluegreen radar-bluegreen-preview; do
    case "$service" in
      radar) port=8000 ;;
      radar-stable) port=8001 ;;
      radar-canary-preview) port=8002 ;;
      radar-bluegreen) port=8003 ;;
      radar-bluegreen-preview) port=8004 ;;
    esac
    printf '+ kubectl port-forward -n %s svc/%s %s:80\n' "$NAMESPACE" "$service" "$port"
    kubectl port-forward -n "$NAMESPACE" "svc/$service" "$port:80" &
    PORT_FORWARD_PIDS+=("$!")
  done
  printf '+ kubectl argo rollouts dashboard -n %s --port 3100\n' "$NAMESPACE"
  kubectl argo rollouts dashboard -n "$NAMESPACE" --port 3100 &
  DASHBOARD_PID=$!

  for port in 8000 8001 8002 8003 8004; do
    wait_for_url "http://127.0.0.1:$port/healthz" "el Service en el puerto $port"
  done
  wait_for_url http://127.0.0.1:3100/ 'el Dashboard de Argo Rollouts'

  printf '\nPuerto | Qué muestra\n'
  printf '8000   | Panel con el estado de los cinco servicios y el tráfico Canary\n'
  printf '8001   | Servicio estable Canary\n'
  printf '8002   | Vista previa Canary\n'
  printf '8003   | Servicio activo Blue/Green\n'
  printf '8004   | Vista previa Blue/Green\n'
  printf '3100   | Dashboard oficial de Argo Rollouts: estado, pasos y pausas\n'
  printf 'Dashboard: http://localhost:3100/rollouts\n'
  printf 'En Codespaces, abre los puertos 8000–8004 y 3100 desde la pestaña Ports.\n'
}

patch_version() {
  local rollout="$1"
  local version="$2"
  kubectl patch rollout "$rollout" -n "$NAMESPACE" --type=json --patch="[
    {\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/image\",\"value\":\"docker.io/isaaid/radar-replicas:$version\"},
    {\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/env/0/value\",\"value\":\"$version\"}
  ]"
}

wait_for_service_version() {
  local port="$1"
  local expected_version="$2"
  local description="$3"
  local attempt
  for ((attempt = 0; attempt < 300; attempt++)); do
    if curl --silent --fail "http://127.0.0.1:$port/api/info" \
      | grep -Fq "\"version\":\"$expected_version\""; then
      return 0
    fi
    sleep 1
  done
  printf 'El servicio %s no mostró %s en el puerto %s después de 300 segundos.\n' \
    "$description" "$expected_version" "$port" >&2
  return 1
}

show_bluegreen_demo_status() {
  printf '\nBlue/Green activo (puerto 8003): '
  curl --fail --silent http://127.0.0.1:8003/api/info
  printf 'Blue/Green preview (puerto 8004): '
  curl --fail --silent http://127.0.0.1:8004/api/info
  kubectl argo rollouts get rollout radar-bluegreen -n "$NAMESPACE"
}

guided_bluegreen_demo() {
  local active_info
  if ! active_info="$(curl --fail --silent http://127.0.0.1:8003/api/info)"; then
    printf 'No se pudo consultar el servicio activo Blue/Green en el puerto 8003.\n' >&2
    return 1
  fi

  if ! grep -Fq '"version":"v1"' <<<"$active_info"; then
    pause_for_enter 'El activo no está en v1. Se restaurará v1 para iniciar la demostración desde la versión base.'
    patch_version radar-bluegreen v1
    wait_for_service_version 8004 v1 'el preview Blue/Green'
    kubectl argo rollouts promote radar-bluegreen -n "$NAMESPACE"
    wait_for_service_version 8003 v1 'el servicio activo Blue/Green'
  fi

  pause_for_enter 'Inicio: v1 está activa. Se desplegará v2 en preview; revisa después el puerto 8004.'
  patch_version radar-bluegreen v2
  wait_for_service_version 8004 v2 'el preview Blue/Green'
  printf '\nv1 sigue activa y v2 está lista en preview.\n'
  show_bluegreen_demo_status
  pause_for_enter 'Comprueba MediForo v2 en el puerto 8004. Al continuar, promoveremos v2 al servicio activo.'

  kubectl argo rollouts promote radar-bluegreen -n "$NAMESPACE"
  wait_for_service_version 8003 v2 'el servicio activo Blue/Green'
  printf '\nPromoción completada: v2 ahora está activa.\n'
  show_bluegreen_demo_status
  pause_for_enter 'Comprueba MediForo v2 en el puerto 8003. Al continuar, prepararemos el rollback a v1.'

  patch_version radar-bluegreen v1
  wait_for_service_version 8004 v1 'el preview Blue/Green para rollback'
  printf '\nv2 sigue activa mientras v1 se prepara en preview.\n'
  show_bluegreen_demo_status
  pause_for_enter 'Comprueba que v1 está en preview y v2 sigue activa. Al continuar, promoveremos v1 como rollback.'

  kubectl argo rollouts promote radar-bluegreen -n "$NAMESPACE"
  wait_for_service_version 8003 v1 'el servicio activo Blue/Green después del rollback'
  printf '\nRollback completado: v1 volvió a quedar activa.\n'
  show_bluegreen_demo_status
}

show_status() {
  kubectl argo rollouts get rollout radar -n "$NAMESPACE"
  kubectl argo rollouts get rollout radar-bluegreen -n "$NAMESPACE"
  kubectl get services,pods -n "$NAMESPACE" -o wide
}

show_menu() {
  printf '\n--- Demo Argo Rollouts (%s) ---\n' "$NAMESPACE"
  printf '1) Estado de ambos Rollouts, Services y Pods\n'
  printf '2) Canary: lanzar v2 en preview (8002; v1 estable en 8001)\n'
  printf '3) Canary: promover una etapa (repítelo para avanzar)\n'
  printf '4) Canary: promover todas las etapas (--full)\n'
  printf '5) Canary: abortar el lanzamiento\n'
  printf '6) Restaurar la plantilla Canary a v1\n'
  printf '7) Deshacer Canary a su revisión anterior (undo)\n'
  printf '8) Blue/Green: lanzar v2 a preview (8004; activo v1 en 8003)\n'
  printf '9) Blue/Green: promover preview al servicio activo\n'
  printf '10) Blue/Green: abortar el lanzamiento\n'
  printf '11) Restaurar la plantilla Blue/Green a v1\n'
  printf '12) Demo guiada Blue/Green: v1 -> v2 -> promover -> rollback a v1\n'
  printf 'Web: Canary tráfico 8000 | estable 8001 | preview 8002\n'
  printf 'Web: Blue/Green activo 8003 | preview 8004\n'
  printf '0) Salir y cerrar los port-forward\n'
}

main() {
  local choice
  require_command kubectl
  require_command minikube
  require_command docker
  require_command curl

  if ! docker info >/dev/null 2>&1; then
    printf 'Docker no está disponible. Inicia Docker y vuelve a ejecutar el script.\n' >&2
    exit 1
  fi

  if [[ "$(minikube status -p minikube --format='{{.Host}}' 2>/dev/null || true)" != "Running" ]]; then
    run_step 'Se iniciará el perfil Minikube predeterminado.' minikube start
  else
    printf 'Minikube ya está en ejecución.\n'
  fi

  run_step 'Instalar el controlador Argo Rollouts y esperar a que esté disponible.' install_rollouts
  run_step 'Instalar kubectl-argo-rollouts si aún no está instalado.' install_plugin
  run_step 'Construir en Minikube las etiquetas locales v1 y v2 desde app/.' build_demo_images
  run_step "Aplicar los Rollouts y Services en el namespace aislado $NAMESPACE." apply_demo_manifests
  run_step 'Abrir el panel de servicios y el Dashboard de Argo Rollouts.' start_views

  while true; do
    show_menu
    if ! read -r -p 'Selecciona una acción y pulsa Enter: ' choice; then
      break
    fi

    case "$choice" in
      1)
        printf '+ kubectl argo rollouts get rollout radar -n %s\n' "$NAMESPACE"
        show_status
        ;;
      2)
        printf '+ kubectl patch rollout radar (imagen y APP_VERSION v2)\n'
        patch_version radar v2
        ;;
      3)
        printf '+ kubectl argo rollouts promote radar -n %s\n' "$NAMESPACE"
        kubectl argo rollouts promote radar -n "$NAMESPACE"
        ;;
      4)
        printf '+ kubectl argo rollouts promote radar -n %s --full\n' "$NAMESPACE"
        kubectl argo rollouts promote radar -n "$NAMESPACE" --full
        ;;
      5)
        printf '+ kubectl argo rollouts abort radar -n %s\n' "$NAMESPACE"
        kubectl argo rollouts abort radar -n "$NAMESPACE"
        ;;
      6)
        printf '+ kubectl patch rollout radar (imagen y APP_VERSION v1)\n'
        patch_version radar v1
        ;;
      7)
        printf '+ kubectl argo rollouts undo radar -n %s\n' "$NAMESPACE"
        kubectl argo rollouts undo radar -n "$NAMESPACE"
        ;;
      8)
        printf '+ kubectl patch rollout radar-bluegreen (imagen y APP_VERSION v2)\n'
        patch_version radar-bluegreen v2
        ;;
      9)
        printf '+ kubectl argo rollouts promote radar-bluegreen -n %s\n' "$NAMESPACE"
        kubectl argo rollouts promote radar-bluegreen -n "$NAMESPACE"
        ;;
      10)
        printf '+ kubectl argo rollouts abort radar-bluegreen -n %s\n' "$NAMESPACE"
        kubectl argo rollouts abort radar-bluegreen -n "$NAMESPACE"
        ;;
      11)
        printf '+ kubectl patch rollout radar-bluegreen (imagen y APP_VERSION v1)\n'
        patch_version radar-bluegreen v1
        ;;
      12)
        guided_bluegreen_demo
        ;;
      0)
        break
        ;;
      *)
        printf 'Opción no válida.\n'
        ;;
    esac
  done
}

main "$@"
