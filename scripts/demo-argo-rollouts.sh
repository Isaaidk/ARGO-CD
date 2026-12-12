#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="${ROLLOUTS_NAMESPACE:-radar-demo}"
PORT_FORWARD_PIDS=()
PORT_FORWARD_SERVICES=()
PORT_FORWARD_PORTS=()
DASHBOARD_PID=""
AUTO_CONFIRM=false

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
  if [[ "$AUTO_CONFIRM" == true ]]; then
    printf '\n%s\n' "$description"
  else
    pause_for_enter "$description"
  fi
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
  printf '+ Recrear los Pods existentes para que usen las imágenes v1/v2 recién construidas.\n'
  printf '+ Esperar ambos Rollouts Healthy en v1; Canary y Blue/Green se promueven automáticamente.\n'
  kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
  kubectl kustomize --load-restrictor=LoadRestrictionsNone "$ROOT/k8s/demo" \
    | kubectl apply -n "$NAMESPACE" -f -
  resume_if_legacy_paused radar
  resume_if_legacy_paused radar-bluegreen
  kubectl delete pods -n "$NAMESPACE" -l app=radar --ignore-not-found=true --wait=true
  kubectl delete pods -n "$NAMESPACE" -l app=radar-bluegreen --ignore-not-found=true --wait=true
  wait_for_ready_pod radar
  wait_for_ready_pod radar-bluegreen
  wait_for_rollout_healthy radar
  wait_for_rollout_healthy radar-bluegreen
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

verify_bluegreen_version() {
  local expected_version="$1"
  local port info
  for port in 8003 8004; do
    info="$(curl --fail --silent "http://127.0.0.1:$port/api/info")"
    if ! grep -Fq "\"version\":\"$expected_version\"" <<<"$info"; then
      printf 'El puerto %s no sirve %s como se esperaba: %s\n' \
        "$port" "$expected_version" "$info" >&2
      return 1
    fi
  done
  printf 'Versiones verificadas: 8003 y 8004 sirven %s.\n' "$expected_version"
}

verify_canary_version() {
  local expected_version="$1"
  local port info
  for port in 8000 8001 8002; do
    info="$(curl --fail --silent "http://127.0.0.1:$port/api/info")"
    if ! grep -Fq "\"version\":\"$expected_version\"" <<<"$info"; then
      printf 'El puerto %s no sirve %s como se esperaba: %s\n' \
        "$port" "$expected_version" "$info" >&2
      return 1
    fi
  done
  printf 'Versiones verificadas: 8000, 8001 y 8002 sirven %s.\n' "$expected_version"
}

port_forward_supervisor() {
  local service="$1"
  local port="$2"
  local forward_pid=""
  local log_file
  log_file="$(mktemp)"
  trap 'if [[ -n "$forward_pid" ]]; then kill "$forward_pid" 2>/dev/null || true; wait "$forward_pid" 2>/dev/null || true; fi; rm -f "$log_file"' EXIT
  trap 'exit 0' INT TERM

  while true; do
    : >"$log_file"
    kubectl port-forward -n "$NAMESPACE" "svc/$service" "$port:80" \
      >/dev/null 2>"$log_file" &
    forward_pid="$!"
    wait "$forward_pid" || true
    forward_pid=""
    if grep -Eq 'lost connection to pod|network namespace .* is closed|connection reset by peer|pod is not running|no pods available' "$log_file"; then
      printf 'El Pod de %s cambió o aún no está listo; reconectando el puerto %s...\n' \
        "$service" "$port" >&2
    elif [[ -s "$log_file" ]]; then
      cat "$log_file" >&2
      printf 'El port-forward de %s terminó; reintentando...\n' "$port" >&2
    else
      printf 'El port-forward de %s terminó; reintentando...\n' "$port" >&2
    fi
    sleep 1
  done
}

refresh_canary_port_forwards() {
  local index service port pid
  for index in "${!PORT_FORWARD_SERVICES[@]}"; do
    service="${PORT_FORWARD_SERVICES[$index]}"
    case "$service" in
      radar|radar-stable|radar-canary-preview)
        port="${PORT_FORWARD_PORTS[$index]}"
        pid="${PORT_FORWARD_PIDS[$index]}"
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        printf 'Reconectando el puerto %s al Pod Canary actual...\n' "$port"
        port_forward_supervisor "$service" "$port" &
        PORT_FORWARD_PIDS[$index]=$!
        ;;
    esac
  done
  for port in 8000 8001 8002; do
    wait_for_url "http://127.0.0.1:$port/healthz" "el servicio Canary del puerto $port"
  done
}

refresh_bluegreen_port_forwards() {
  local index service port pid
  for index in "${!PORT_FORWARD_SERVICES[@]}"; do
    service="${PORT_FORWARD_SERVICES[$index]}"
    case "$service" in
      radar-bluegreen|radar-bluegreen-preview)
        port="${PORT_FORWARD_PORTS[$index]}"
        pid="${PORT_FORWARD_PIDS[$index]}"
        # port-forward stays attached to its original pod after a Service cutover.
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        printf 'Reconectando el puerto %s al Pod Blue/Green actual...\n' "$port"
        port_forward_supervisor "$service" "$port" &
        PORT_FORWARD_PIDS[$index]=$!
        ;;
    esac
  done
  wait_for_url http://127.0.0.1:8003/healthz 'el servicio activo Blue/Green'
  wait_for_url http://127.0.0.1:8004/healthz 'el preview Blue/Green'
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
    port_forward_supervisor "$service" "$port" &
    PORT_FORWARD_PIDS+=("$!")
    PORT_FORWARD_SERVICES+=("$service")
    PORT_FORWARD_PORTS+=("$port")
  done
  if curl --silent --fail --max-time 2 http://127.0.0.1:3100/rollouts >/dev/null; then
    printf 'Dashboard ya disponible en 3100; se reutilizará.\n'
  else
    printf '+ kubectl argo rollouts dashboard -n %s --port 3100\n' "$NAMESPACE"
    kubectl argo rollouts dashboard -n "$NAMESPACE" --port 3100 >/dev/null &
    DASHBOARD_PID=$!
  fi

  for port in 8000 8001 8002 8003 8004; do
    wait_for_url "http://127.0.0.1:$port/healthz" "el Service en el puerto $port"
  done
  wait_for_url http://127.0.0.1:3100/rollouts 'el Dashboard de Argo Rollouts'
  verify_canary_version v1
  verify_bluegreen_version v1

  printf '\nPuerto | Qué muestra\n'
  printf '8000   | Panel con el estado de los cinco servicios y el tráfico Canary\n'
  printf '8001   | Servicio estable Canary\n'
  printf '8002   | Vista previa Canary\n'
  printf '8003   | Servicio activo Blue/Green\n'
  printf '8004   | Vista previa Blue/Green\n'
  printf '3100   | Dashboard oficial de Argo Rollouts: estado y avance automático\n'
  printf 'Dashboard: http://localhost:3100/rollouts\n'
  printf 'En Codespaces, abre los puertos 8000–8004 y 3100 desde la pestaña Ports.\n'
}

patch_version() {
  local rollout="$1"
  local version="$2"
  kubectl patch rollout "$rollout" -n "$NAMESPACE" --type=json --patch="[
    {\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/image\",\"value\":\"docker.io/isaaid/radar-replicas:$version\"},
    {\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/env/0/value\",\"value\":\"$version\"},
    {\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/readinessProbe/httpGet/path\",\"value\":\"/healthz\"},
    {\"op\":\"add\",\"path\":\"/spec/progressDeadlineSeconds\",\"value\":600}
  ]"
}

simulate_readiness_failure() {
  local rollout="$1"
  local phase=""
  local attempt
  local rollback_option=3
  if [[ "$rollout" == "radar-bluegreen" ]]; then
    rollback_option=7
  fi
  kubectl patch rollout "$rollout" -n "$NAMESPACE" --type=json --patch='[
    {"op":"replace","path":"/spec/template/spec/containers/0/image","value":"docker.io/isaaid/radar-replicas:v2"},
    {"op":"replace","path":"/spec/template/spec/containers/0/env/0/value","value":"v2"},
    {"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/demo-intentional-readiness-failure"},
    {"op":"add","path":"/spec/progressDeadlineSeconds","value":20}
  ]'
  printf 'Fallo simulado: v2 no supera readiness porque el endpoint de prueba devuelve 404.\n'
  printf 'Esperando a que Argo Rollouts informe Degraded (máximo 60 segundos)...\n'
  for ((attempt = 0; attempt < 60; attempt++)); do
    if ! phase="$(kubectl get rollout "$rollout" -n "$NAMESPACE" -o jsonpath='{.status.phase}')"; then
      return 1
    fi
    if [[ "$phase" == "Degraded" ]]; then
      break
    fi
    sleep 1
  done
  if [[ "$phase" != "Degraded" ]]; then
    printf 'El estado actual es %s; se muestran Pods y eventos para revisar el fallo.\n' "${phase:-desconocido}" >&2
  fi
  kubectl get pods -n "$NAMESPACE" -l "app=$rollout" -o wide
  kubectl describe pods -n "$NAMESPACE" -l "app=$rollout"
  kubectl argo rollouts get rollout "$rollout" -n "$NAMESPACE"
  printf 'Usa %s para restaurar v1 y /healthz.\n' "$rollback_option"
}

wait_for_rollout_healthy() {
  local rollout="$1"
  printf 'Esperando que %s termine automáticamente y quede Healthy...\n' "$rollout"
  kubectl argo rollouts status "$rollout" -n "$NAMESPACE" --timeout=300s
}

resume_if_legacy_paused() {
  local rollout="$1"
  local phase
  phase="$(kubectl get rollout "$rollout" -n "$NAMESPACE" -o jsonpath='{.status.phase}')"
  if [[ "$phase" == "Paused" ]]; then
    printf 'Reanudando el rollout %s que quedó pausado por la configuración anterior...\n' "$rollout"
    kubectl argo rollouts promote "$rollout" -n "$NAMESPACE" --full
  fi
}

countdown_before_transition() {
  local description="$1"
  local seconds="${DEMO_OBSERVE_SECONDS:-6}"
  local remaining
  if [[ ! "$seconds" =~ ^[0-9]+$ ]]; then
    printf 'DEMO_OBSERVE_SECONDS debe ser un entero no negativo.\n' >&2
    return 1
  fi

  printf '\n%s\n' "$description"
  for ((remaining = seconds; remaining > 0; remaining--)); do
    printf 'Continuando automáticamente en %s s...\r' "$remaining"
    sleep 1
  done
  printf '\n'
}

show_bluegreen_demo_status() {
  printf '\nBlue/Green activo (puerto 8003): '
  curl --fail --silent http://127.0.0.1:8003/api/info
  printf '\nBlue/Green preview (puerto 8004): '
  curl --fail --silent http://127.0.0.1:8004/api/info
  printf '\n'
  kubectl argo rollouts get rollout radar-bluegreen -n "$NAMESPACE"
}

rollback_bluegreen() {
  printf 'Preparando rollback Blue/Green a v1...\n'
  patch_version radar-bluegreen v1
  wait_for_rollout_healthy radar-bluegreen
  refresh_bluegreen_port_forwards
  verify_bluegreen_version v1
  printf '\nRollback Blue/Green completado: v1 está activa.\n'
  show_bluegreen_demo_status
}

rollback_canary() {
  patch_version radar v1
  wait_for_rollout_healthy radar
  refresh_canary_port_forwards
  verify_canary_version v1
  printf '\nRollback Canary completado: v1 está estable.\n'
  kubectl argo rollouts get rollout radar -n "$NAMESPACE"
}

guided_bluegreen_demo() {
  local active_info
  if ! active_info="$(curl --fail --silent http://127.0.0.1:8003/api/info)"; then
    printf 'No se pudo consultar el servicio activo Blue/Green en el puerto 8003.\n' >&2
    return 1
  fi

  if ! grep -Fq '"version":"v1"' <<<"$active_info"; then
    printf 'Preparando v1 activa antes de la demostración...\n'
    patch_version radar-bluegreen v1
    wait_for_rollout_healthy radar-bluegreen
    refresh_bluegreen_port_forwards
    verify_bluegreen_version v1
    show_bluegreen_demo_status
    countdown_before_transition 'v1 está activa; empezará la actualización automática a v2.'
  fi

  printf '\nIniciando Blue/Green: v1 activa y preview -> v2 automática en ambos puertos.\n'
  patch_version radar-bluegreen v2
  wait_for_rollout_healthy radar-bluegreen
  refresh_bluegreen_port_forwards
  verify_bluegreen_version v2
  printf '\nActualización completada: v2 está en activo y preview.\n'
  show_bluegreen_demo_status
  countdown_before_transition 'Revisa v2 activa en 8003; después se preparará el rollback a v1.'

  patch_version radar-bluegreen v1
  wait_for_rollout_healthy radar-bluegreen
  refresh_bluegreen_port_forwards
  verify_bluegreen_version v1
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
  printf '%s\n' '--- CANARY (CAMBIO AUTOMÁTICO) ---'
  printf '2) Cambiar Canary a v2 y esperar el avance automático\n'
  printf '3) Rollback Canary a v1\n'
  printf '4) Mostrar el estado actual de Canary\n'
  printf '5) Abortar Canary si sigue en progreso\n'
  printf '%s\n' '--- BLUE/GREEN (CAMBIO AUTOMÁTICO) ---'
  printf '6) Cambiar ambos puertos Blue/Green a v2 (8003 y 8004)\n'
  printf '7) Rollback de ambos puertos Blue/Green a v1\n'
  printf '8) Mostrar versiones Blue/Green actuales\n'
  printf '9) Abortar Blue/Green si sigue en progreso\n'
  printf '10) Demo automática Blue/Green: v1 -> v2 -> rollback v1\n'
  printf '%s\n' '--- ESCENARIOS DE FALLO ---'
  printf '11) Simular fallo de readiness en Canary v2 (rollback con opción 3)\n'
  printf '12) Simular fallo de readiness en Blue/Green v2 (rollback con opción 7)\n'
  printf 'Web: Canary tráfico 8000 | estable 8001 | preview 8002\n'
  printf 'Web: Blue/Green activo 8003 | preview 8004\n'
  printf '0) Salir y cerrar los port-forward\n'
}

main() {
  local choice
  if [[ "${1:-}" == "--yes" ]]; then
    AUTO_CONFIRM=true
  elif [[ "$#" -gt 0 ]]; then
    printf 'Uso: bash scripts/demo-argo-rollouts.sh [--yes]\n' >&2
    return 2
  fi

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
        printf 'Actualizando Canary automáticamente a v2...\n'
        patch_version radar v2
        wait_for_rollout_healthy radar
        refresh_canary_port_forwards
        verify_canary_version v2
        kubectl argo rollouts get rollout radar -n "$NAMESPACE"
        ;;
      3)
        rollback_canary
        ;;
      4)
        kubectl argo rollouts get rollout radar -n "$NAMESPACE"
        ;;
      5)
        printf '+ kubectl argo rollouts abort radar -n %s\n' "$NAMESPACE"
        kubectl argo rollouts abort radar -n "$NAMESPACE"
        ;;
      6)
        printf 'Actualizando Blue/Green automáticamente a v2 en activo y preview...\n'
        patch_version radar-bluegreen v2
        wait_for_rollout_healthy radar-bluegreen
        refresh_bluegreen_port_forwards
        verify_bluegreen_version v2
        show_bluegreen_demo_status
        ;;
      7)
        rollback_bluegreen
        ;;
      8)
        show_bluegreen_demo_status
        ;;
      9)
        printf '+ kubectl argo rollouts abort radar-bluegreen -n %s\n' "$NAMESPACE"
        kubectl argo rollouts abort radar-bluegreen -n "$NAMESPACE"
        ;;
      10)
        guided_bluegreen_demo
        ;;
      11)
        simulate_readiness_failure radar
        ;;
      12)
        simulate_readiness_failure radar-bluegreen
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
