# Taller: Argo Rollouts Canary y Blue/Green

Este repositorio extiende Radar de réplicas para practicar entregas
progresivas con Argo Rollouts. Incluye dos recursos `Rollout`: Canary, con
etapas de 20% y pausas para validación manual, y Blue/Green, con servicio de
vista previa y promoción manual.

Repositorio GitOps: <https://github.com/Isaaidk/ARGO-CD>

Imágenes públicas: <https://hub.docker.com/r/isaaid/radar-replicas>

## Arquitectura

```mermaid
flowchart LR
  GitHub[GitHub main/k8s] --> ArgoCD[Argo CD]
  ArgoCD --> Canary[Rollout radar Canary]
  ArgoCD --> BG[Rollout radar-bluegreen]
  Canary --> TrafficSvc[NodePort radar: weighted traffic]
  Canary --> StableSvc[Service radar-stable]
  Canary --> PreviewSvc[Service radar-canary-preview]
  BG --> ActiveSvc[Service radar-bluegreen activo]
  BG --> BGPreview[Service radar-bluegreen-preview]
  TrafficSvc --> Pods[Pods v1/v2]
  StableSvc --> Pods
  PreviewSvc --> Pods
  ActiveSvc --> BGPods[Pods Blue/Green]
  BGPreview --> BGPods
```

`setWeight` configura el porcentaje de Canary. Como esta práctica no instala
un router de tráfico (Ingress/service mesh), Argo Rollouts aproxima ese peso
con la proporción de réplicas; cinco réplicas permiten representar 20% por
pod. El NodePort `radar` selecciona pods de ambas versiones y balancea según
esa proporción. `radar-stable` y `radar-canary-preview` permiten probar cada
versión directamente. La distribución real de solicitudes puede variar
ligeramente por el balanceador de Kubernetes.

## Archivos

- `app/`: foro médico demostrativo construido con Express. Incluye debates de
  ejemplo, filtros por especialidad y un panel en vivo con el estado de los
  cinco Services Canary y Blue/Green. `/api/info` identifica la réplica y
  `/healthz` valida su disponibilidad. Los debates no se guardan y son solo
  contenido de muestra: no ingreses datos reales ni identificables de pacientes.
  `APP_VERSION=v1` muestra la experiencia base; `APP_VERSION=v2` activa un tema
  actualizado y la función de guardar debates durante la sesión. La página
  compara Canary (tráfico gradual) y Blue/Green (preview y promoción manual)
  con las versiones activas de sus Services.
- `scripts/demo-argo-rollouts.sh`: asistente interactivo para levantar la
  demostración en Minikube y ejecutar las promociones, pausas, abortos y
  reversiones desde la terminal.
- `k8s/rollout-canary.yml`: Rollout `radar`, cinco réplicas y pasos de 20%,
  con pausas temporizadas de un minuto seguidas de una pausa manual.
- `k8s/rollout-bluegreen.yml`: Rollout `radar-bluegreen`, que conserva el
  servicio activo en v1 hasta la promoción manual.
- `k8s/service.yml`: servicio de tráfico ponderado, servicios estables y de
  vista previa para ambas estrategias. El servicio Canary `radar` conserva
  NodePort 30080.
- `argocd/application.yml`: aplicación GitOps para la ruta `k8s` de `main`.
  Ignora únicamente el hash de ReplicaSet que el controlador añade a los
  selectores de los Services.
- `INFORME.md`: plantilla del informe de este taller y lista de evidencias.

## Demo guiada con Enter

Para una demostración local aislada, ejecuta desde la raíz del repositorio:

```bash
bash scripts/demo-argo-rollouts.sh
```

Requiere Docker en ejecución, Minikube, `kubectl` y `curl`. El asistente
pregunta antes de cada paso: inicia Minikube si hace falta, instala Argo
Rollouts y su complemento, construye las etiquetas locales `v1` y `v2`, y
aplica los manifiestos en el namespace `radar-demo` (personalizable con
`ROLLOUTS_NAMESPACE`). Las etiquetas locales se construyen desde el mismo
código; `APP_VERSION` selecciona la experiencia v1 o v2 para distinguir cada
revisión durante la demo. No publica
imágenes, no crea commits y no modifica la aplicación de Argo CD del namespace
`radar`.

El overlay de esta demo convierte `radar` en `ClusterIP` (evita el NodePort
30080 que ya usa el despliegue GitOps) y reduce las solicitudes de CPU de los
Rollouts para que las cinco réplicas Canary quepan en Minikube.

Al terminar la preparación, el menú permite iniciar y promover cada estrategia,
avanzar Canary paso a paso o con `--full`, abortar y restaurar revisiones.
Para presentar Blue/Green de principio a fin, elige la opción `12`: el script
deja v1 activa, despliega v2 en preview, espera a que responda, promueve v2 y
después vuelve a v1 mediante otra preview y promoción. Pulsa Enter en cada
pausa para que se puedan comparar las versiones en el navegador. Para Canary,
usa `2` para lanzar v2, abre el preview en 8002 y promueve una etapa con `3`
(o completa el despliegue con `4`); `5` aborta y `6` restaura v1.
Mantiene abiertos los cinco Services en los puertos 8000–8004, el panel web en
`http://localhost:8000` y el Dashboard oficial de Argo Rollouts en
`http://localhost:3100/rollouts`; pulsa `0` para cerrar los port-forward. En Codespaces,
abre los puertos 8000–8004 y 3100 en la pestaña **Ports**.

| Puerto | Qué muestra |
|---|---|
| `8000` | Panel con el estado de los cinco servicios y el tráfico Canary |
| `8001` | Servicio estable Canary |
| `8002` | Vista previa Canary |
| `8003` | Servicio activo Blue/Green |
| `8004` | Vista previa Blue/Green |
| `3100` | Dashboard oficial de Argo Rollouts: estado, pasos y pausas |

El panel web muestra la respuesta de cada servicio: `radar` (tráfico Canary),
`radar-stable`, `radar-canary-preview`, `radar-bluegreen` (activo) y
`radar-bluegreen-preview`. Cada tarjeta indica estrategia, función, versión,
pod y comando `port-forward`. El Dashboard de Rollouts expone además el estado
del rollout, los pasos, las pausas y las promociones.

La demo aplica los Rollouts directamente con `kubectl` en `radar-demo`. Si
Argo CD ya gestiona esos mismos recursos, no uses el mismo namespace: la
sincronización GitOps puede revertir cambios hechos por el menú. El flujo
GitOps documentado abajo continúa usando el namespace `radar`.

## Preparación en el entorno de trabajo

Los siguientes comandos son para la terminal Bash de VS Code/Codespaces, desde
la raíz del repositorio. Requieren Docker, `kubectl`, Minikube, Git, Argo CD
instalado en el taller anterior y acceso al repositorio Docker Hub
`isaaid/radar-replicas`.

### 1. Construir y publicar v2

La etiqueta v1 ya está publicada. v2 contiene un estilo visual diferente y
se sirve con `APP_VERSION=v2`; las dos etiquetas son imágenes distintas.

```bash
docker build --label org.opencontainers.image.version=2.0.0 \
  -t docker.io/isaaid/radar-replicas:v2 ./app
docker login --username isaaid
docker push docker.io/isaaid/radar-replicas:v2
docker manifest inspect docker.io/isaaid/radar-replicas:v2
```

No escribas contraseñas ni tokens en el repositorio. Si el push devuelve
`unauthorized`, inicia sesión en Docker Hub con una cuenta autorizada para
publicar en `isaaid/radar-replicas` y vuelve a ejecutar `docker push`.

### 2. Instalar Argo Rollouts

El controlador crea y mantiene los recursos `Rollout`; el complemento de
`kubectl` permite observar, promover y abortar rollouts desde la terminal.

```bash
kubectl create namespace argo-rollouts --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --server-side --force-conflicts -n argo-rollouts \
  -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
kubectl wait --for=condition=Established --timeout=180s crd/rollouts.argoproj.io
kubectl rollout status deployment/argo-rollouts -n argo-rollouts --timeout=300s
```

Instala el complemento en Linux x86_64:

```bash
mkdir -p "$HOME/.local/bin"
curl -fL https://github.com/argoproj/argo-rollouts/releases/latest/download/kubectl-argo-rollouts-linux-amd64 \
  -o "$HOME/.local/bin/kubectl-argo-rollouts"
chmod +x "$HOME/.local/bin/kubectl-argo-rollouts"
export PATH="$HOME/.local/bin:$PATH"
kubectl argo rollouts version
```

### 3. Crear los Rollouts y sincronizar GitOps

Publica primero los manifiestos y confirma que v2 se pueda descargar:

```bash
git add app/server.js k8s argocd/application.yml README.md INFORME.md
git diff --cached --check
git commit -m "Preparar taller de Argo Rollouts"
git push origin main
```

Actualiza la `Application` para que Argo CD ignore el hash de ReplicaSet que
Rollouts escribe en los selectores de los Services; este hash lo administra
el controlador, no Git:

```bash
kubectl apply -f argocd/application.yml
```

Argo CD sincroniza automáticamente `k8s/`. También puede forzarse la comparación:

```bash
kubectl annotate application radar -n argocd argocd.argoproj.io/refresh=hard --overwrite
kubectl -n argocd get application radar
kubectl get rollouts,services -n radar
```

El objetivo es que Argo CD figure `Synced` y el controlador `argo-rollouts`
esté `Available`.

### 4. Probar Canary: v1 a v2

Antes del cambio, consulta la versión estable y los servicios:

```bash
kubectl argo rollouts get rollout radar -n radar
kubectl get pods,services -n radar -o wide
kubectl port-forward -n radar svc/radar 8000:80
```

Deja el `port-forward` abierto. En VS Code abre **Ports → 8000** para observar
las solicitudes distribuidas según el peso Canary. En otras terminales, expón
los servicios de las versiones individuales:

```bash
kubectl port-forward -n radar svc/radar-stable 8001:80
kubectl port-forward -n radar svc/radar-canary-preview 8002:80
```

En Codespaces, abre cada puerto desde **VS Code → Ports → Open in Browser** y
usa la dirección reenviada que termina en `-8000.app.github.dev`,
`-8001.app.github.dev` o `-8002.app.github.dev`; no uses el `localhost` de tu
computadora para estos puertos remotos.

En `k8s/rollout-canary.yml`, cambia la imagen a
`docker.io/isaaid/radar-replicas:v2` y `APP_VERSION` a `"v2"`. Publica el cambio:

```bash
git add k8s/rollout-canary.yml
git commit -m "Iniciar liberación Canary v2"
git push origin main
```

Observa el avance:

```bash
kubectl argo rollouts get rollout radar -n radar --watch
```

En cada pausa manual, compara v1 en el puerto 8001 con v2 en el puerto 8002.
El peso progresa en 20, 40, 60, 80 y 100%; se habilita una ventana de un
minuto y luego queda esperando promoción manual. Después de validar cada
etapa, avanza solo un paso:

```bash
kubectl argo rollouts promote radar -n radar
```

Repite `promote` para cada pausa indefinida. No uses `--full` si necesitas
mostrar la aprobación manual de cada etapa. Al completar, el Service estable
`radar` servirá v2.

### 5. Simular un problema y hacer rollback Canary

Durante una pausa, trata la nueva versión como no aprobada (por ejemplo, si
falla la validación visual o de `/healthz`). Aborta la progresión y revierte
el commit que cambió el manifiesto. El rollback se hace en Git para que Argo CD
no deshaga una modificación manual del clúster:

```bash
kubectl argo rollouts abort radar -n radar
git revert <hash-del-commit-que-inicio-v2>
git push origin main
kubectl annotate application radar -n argocd argocd.argoproj.io/refresh=hard --overwrite
kubectl argo rollouts get rollout radar -n radar --watch
```

Confirma que el NodePort `radar` vuelva a mostrar v1 y que la revisión de Git
esté sincronizada.

### 6. Probar Blue/Green y la promoción manual

El Rollout `radar-bluegreen` usa dos servicios: `radar-bluegreen` (activo) y
`radar-bluegreen-preview` (vista previa). Abre ambos en terminales separadas:

```bash
kubectl port-forward -n radar svc/radar-bluegreen 8003:80
kubectl port-forward -n radar svc/radar-bluegreen-preview 8004:80
```

Cambia la imagen y la variable `APP_VERSION` a v2 en
`k8s/rollout-bluegreen.yml`, haz commit y push. El preview debe quedar en v2,
mientras el servicio activo conserva v1. Valida en el puerto 8004 y promueve
manualmente:

```bash
kubectl argo rollouts get rollout radar-bluegreen -n radar --watch
kubectl argo rollouts promote radar-bluegreen -n radar
```

Después de la promoción, valida v2 por el puerto 8003. Para volver a v1,
revierte en Git el commit de Blue/Green, espera que v1 aparezca en preview y
promuévelo manualmente; `autoPromotionEnabled: false` también aplica al
rollback:

```bash
git revert <hash-del-commit-que-inicio-bluegreen-v2>
git push origin main
kubectl argo rollouts promote radar-bluegreen -n radar
```

## Evidencias e informe

Completa los datos personales y agrega las capturas numeradas descritas en
`INFORME.md`. Antes de entregar, verifica:

```bash
git status --short
kubectl -n argocd get application radar
kubectl get rollouts,services,pods -n radar
```
