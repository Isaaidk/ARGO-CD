# Radar de réplicas: Kubernetes, HPA y Argo CD

Aplicación web en Node.js/Express que muestra el hostname del pod que respondió,
la versión desplegada y un mensaje configurable. El endpoint `/stress` (también
disponible como `/carga`) consume CPU entre 1 y 10 segundos para probar el
escalado horizontal.

El repositorio contiene la aplicación, su Dockerfile, manifiestos de Kubernetes
y una `Application` de Argo CD. El repositorio GitHub configurado para GitOps es
<https://github.com/Isaaidk/ARGO-CD>.

> **Imagen Docker:** el manifiesto trae `docker.io/isaaidk/radar-replicas:v1`
> como referencia inicial, tomando el nombre del repositorio GitHub. Si tu
> usuario de Docker Hub es distinto, cambia `isaaidk` en
> `k8s/deployment.yml` por tu usuario antes de aplicar/publicar los manifiestos.
> La imagen debe ser pública y la etiqueta versionada; no uses `latest`.

## Arquitectura

```mermaid
flowchart LR
  Browser[ Navegador ] -->|HTTP :30080| Service[ NodePort radar ]
  Service --> Pod1[ Pod radar 1 ]
  Service --> Pod2[ Pod radar 2 ]
  HPA[ HPA CPU 50%, 2-5 ] --> Deployment[ Deployment radar ]
  Deployment --> Pod1
  Deployment --> Pod2
  Metrics[ Metrics Server ] --> HPA
  GitHub[ GitHub: main / k8s ] --> ArgoCD[ Argo CD ]
  ArgoCD -->|sync, prune, self-heal| Deployment
```

`Service` reparte las solicitudes entre las réplicas. `Metrics Server` entrega
al HPA el uso de CPU; el HPA ajusta el número de pods del `Deployment`. Argo CD
compara el clúster con los manifiestos de la rama `main` y sincroniza los
cambios del repositorio.

## Archivos

- `app/server.js`: página con hostname/versión, `/api/info`, comprobación
  `/healthz` y endpoints de carga `/stress` y `/carga`.
- `app/Dockerfile`: imagen Node.js con el servidor ejecutándose como usuario no
  root.
- `k8s/deployment.yml`: dos réplicas, imagen, puerto, variables, recursos y
  probes.
- `k8s/service.yml`: `NodePort` 30080 hacia el puerto HTTP 8080 de los pods.
- `k8s/hpa.yml`: objetivo de CPU 50%, con entre 2 y 5 réplicas.
- `argocd/application.yml`: sincronización automática, poda y self-heal desde
  `main/k8s`.
- `INFORME.md`: plantilla del informe con marcadores de capturas.

## Guía completa para Windows 11 / PowerShell

Ejecuta los comandos en orden. Los comandos de instalación se ejecutan en
PowerShell como administrador. Si un instalador solicita reiniciar, reinicia y
abre una nueva terminal. Los comandos que contienen `$DockerHubUser` requieren
que pongas tu nombre de usuario de Docker Hub.

### Fase 1 — Instalar herramientas y crear el clúster

Comprueba WSL. Si no está instalado o no utiliza WSL 2:

```powershell
wsl --status
wsl --install
```

Reinicia si Windows lo solicita. Instala Docker Desktop, `kubectl`, Minikube y
GitHub CLI:

```powershell
winget install --id Docker.DockerDesktop -e --accept-package-agreements --accept-source-agreements
winget install --id Kubernetes.kubectl -e --accept-package-agreements --accept-source-agreements
winget install --id Kubernetes.minikube -e --accept-package-agreements --accept-source-agreements
winget install --id GitHub.cli -e --accept-package-agreements --accept-source-agreements
```

Abre Docker Desktop y espera a que el motor esté en ejecución. Usa contenedores
Linux. Abre una nueva terminal y verifica:

```powershell
git --version
gh --version
docker --version
docker info --format '{{.OSType}}'
kubectl version --client=true
minikube version
```

`docker info` debe mostrar `linux`. Inicia Minikube con el driver Docker y
comprueba el nodo:

```powershell
minikube start --driver=docker
kubectl config current-context
kubectl get nodes -o wide
```

El contexto debe ser `minikube` y el nodo debe quedar `Ready`. Elegimos
Minikube sobre el Kubernetes integrado de Docker Desktop porque permite
administrar este clúster de forma aislada y habilitar Metrics Server con un
complemento de Minikube.

### Fase 2 — Construir y publicar la imagen

Estos comandos se ejecutan desde la raíz de este repositorio, donde está la
carpeta `app`. Inicia sesión en GitHub si aún no lo has hecho:

```powershell
gh auth login --hostname github.com --git-protocol https --web
gh repo view Isaaidk/ARGO-CD --json url,isPrivate
git remote -v
```

El repositorio de este proyecto ya existe y es público. Para Docker Hub,
reemplaza el valor de `$DockerHubUser` por tu nombre de usuario. `docker login`
te pedirá autenticarte; nunca guardes contraseñas ni tokens en los archivos:

```powershell
$DockerHubUser = "TU_USUARIO_DOCKERHUB"
$Image = "${DockerHubUser}/radar-replicas:v1"
docker login --username $DockerHubUser
docker build --tag $Image ./app
docker push $Image
```

Verifica la imagen en Docker Hub y que el repositorio de la imagen sea público.
Si el usuario no es `isaaidk`, actualiza la línea `image` en
`k8s/deployment.yml` antes de continuar.

Para probar la imagen localmente:

```powershell
docker run --rm -p 8080:8080 -e APP_VERSION=v1 $Image
```

Abre <http://localhost:8080> y, en otra terminal, prueba la carga:

```powershell
Invoke-RestMethod "http://localhost:8080/stress?seconds=2"
```

Detén el contenedor con `Ctrl+C`.

### Fase 3 — Desplegar los manifiestos

Desde la raíz del repositorio:

```powershell
kubectl create namespace radar --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f .\k8s\ -n radar
kubectl -n radar rollout status deployment/radar
kubectl -n radar get deployment,service,hpa,pods
kubectl describe service radar -n radar
```

Para acceder, ejecuta esto en una terminal separada y déjala abierta:

```powershell
minikube service radar -n radar --url
```

Abre en el navegador la URL que imprime Minikube. Según el driver, también
puede estar disponible en <http://localhost:30080>. Repite la carga desde el
navegador o con `Invoke-RestMethod` para observar que el hostname puede cambiar
entre solicitudes.

#### Qué hace cada manifiesto

- **Deployment:** mantiene dos pods; el selector y las etiquetas `app: radar`
  coinciden. `requests` y `limits` reservan y acotan CPU/memoria, condición
  necesaria para que el HPA calcule la utilización. `containerPort` declara el
  puerto 8080. Readiness controla cuándo enviar tráfico; liveness reinicia un
  contenedor que no responde.
- **Service:** `NodePort` publica el puerto 30080; `port: 80` es el puerto del
  servicio y `targetPort: http` apunta al puerto nombrado del contenedor. Su
  selector dirige tráfico solo a los pods `app: radar`.
- **HPA:** `autoscaling/v2` observa el Deployment `radar` y busca mantener CPU
  media en 50% de `requests.cpu`; escala entre 2 y 5 pods.

### Fase 4 — Metrics Server y demostración del HPA

En Minikube habilita el complemento y espera a que aparezcan métricas:

```powershell
minikube addons enable metrics-server
kubectl -n kube-system get deployment metrics-server
kubectl top nodes
kubectl top pods -n radar
kubectl get hpa -n radar
```

La primera muestra de métricas puede tardar uno o dos minutos. Para generar
carga sostenida desde un pod BusyBox:

```powershell
kubectl run load-generator -n radar --image=busybox:1.36 --restart=Never -- /bin/sh -c 'while true; do wget -q -O- "http://radar:80/stress?seconds=4" >/dev/null; done'
```

En terminales separadas observa el HPA y los pods:

```powershell
kubectl get hpa -n radar -w
kubectl get pods -n radar -w
```

Espera a que la métrica de CPU supere el 50% y observa el aumento hasta un
máximo de cinco réplicas. Finaliza la carga y espera que el HPA reduzca el
número de pods, sin bajar de dos:

```powershell
kubectl delete pod load-generator -n radar
kubectl get hpa -n radar -w
kubectl get pods -n radar -w
```

### Fase 5 — Instalar Argo CD

Instala Argo CD en el clúster con el manifiesto oficial:

```powershell
kubectl create namespace argocd
kubectl apply --server-side --force-conflicts -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Established --timeout=120s crd/applications.argoproj.io
kubectl wait --for=condition=Available --timeout=300s deployment --all -n argocd
kubectl rollout status statefulset/argocd-application-controller -n argocd --timeout=300s
kubectl get pods -n argocd
```

Obtén la contraseña inicial de `admin` decodificando base64 en PowerShell:

```powershell
$EncodedPassword = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}"
[System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($EncodedPassword))
```

Abre un túnel (déjalo ejecutándose) y visita <https://localhost:8080>. Acepta
la advertencia del certificado local; inicia sesión como `admin` con la
contraseña obtenida:

```powershell
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Antes de crear la aplicación, asegúrate de que los archivos del repositorio
estén publicados en la rama `main`. Desde la raíz del repo, si hay cambios sin
publicar:

```powershell
git status
git add app k8s argocd README.md INFORME.md
git commit -m "Añadir radar de réplicas con HPA y Argo CD"
git push origin main
```

Desde PowerShell, aplica la `Application` declarativa:

```powershell
kubectl apply -f .\argocd\application.yml
kubectl -n argocd get application radar -w
```

La política automatizada incluye `prune: true` para quitar recursos que ya no
están en Git y `selfHeal: true` para corregir cambios manuales en recursos
gestionados. La excepción `ignoreDifferences` de `spec.replicas` evita que Argo
CD compita con el HPA por el número de pods; por eso la prueba de self-heal de
abajo modifica una anotación gestionada, no el número de réplicas.

#### Crear la misma aplicación desde la UI

En la UI de Argo CD selecciona **+ NEW APP** y usa:

- **Application Name:** `radar`; **Project:** `default`.
- **Sync Policy:** `Automatic`; habilita **Prune Resources** y **Self Heal**.
- **Repository URL:** `https://github.com/Isaaidk/ARGO-CD.git`.
- **Revision:** `main`; **Path:** `k8s`.
- **Cluster URL:** `https://kubernetes.default.svc`; **Namespace:** `radar`.
- En opciones de sincronización, agrega `CreateNamespace=true`.

Para que el HPA controle réplicas sin conflicto, edita la aplicación como YAML
en la UI y agrega el bloque `ignoreDifferences` y la opción
`RespectIgnoreDifferences=true` tal como aparecen en
`argocd/application.yml`. Usa la opción CLI o la UI para crear la aplicación,
no ambas a la vez con nombres distintos.

### Fase 6 — Demostración GitOps y self-heal

La `Application` revisa `main/k8s`. Para demostrar sincronización automática,
edita en `k8s/deployment.yml` el valor de `APP_MESSAGE`, por ejemplo cambia
el mensaje actual por `Cambio GitOps: Argo CD sincronizó este mensaje.` Luego
publica el cambio:

```powershell
git add .\k8s\deployment.yml
git commit -m "Actualizar mensaje del radar"
git push origin main
kubectl -n argocd get application radar -w
```

En la UI observa el cambio a `OutOfSync` y después `Synced`/`Healthy`. Argo CD
consulta Git periódicamente, así que el cambio puede tardar unos minutos en
aparecer. Comprueba el nuevo mensaje en el navegador; el cambio en la plantilla
del Deployment provoca una actualización de los pods. Si no detecta el nuevo
commit después de esperar, solicita una actualización de la comparación (esto
no ejecuta el sync manualmente):

```powershell
kubectl annotate application radar -n argocd argocd.argoproj.io/refresh=hard --overwrite
```

Para demostrar **self-heal**, modifica en vivo un campo administrado por Git:

```powershell
kubectl set env deployment/radar -n radar APP_MESSAGE="Cambio manual que no está en Git."
kubectl -n argocd get application radar -w
kubectl -n radar rollout status deployment/radar
```

Argo CD debe detectar la diferencia y restaurar el valor que está en Git. Si la
detección tarda, usa la anotación de refresh del bloque anterior; `selfHeal`
seguirá aplicando automáticamente el estado deseado. Verifica el estado y el
valor restaurado:

```powershell
kubectl -n argocd get application radar
kubectl get deployment radar -n radar -o jsonpath="{.spec.template.spec.containers[0].env[1].value}"
```

El valor debe volver al mensaje declarado en Git. Borrar un pod también hace
que el Deployment/ReplicaSet lo reponga, pero eso por sí solo demuestra la
autorreparación de Kubernetes, no el `selfHeal` de Argo CD. No escales
manualmente el Deployment como prueba: el HPA es propietario del número de
réplicas y Argo CD está configurado para ignorar ese campo.

### Solución de problemas

- Si `kubectl top` falla, espera uno o dos minutos y revisa
  `kubectl -n kube-system get pods` y el estado del Deployment `metrics-server`.
- Si el pod queda en `ImagePullBackOff`, verifica que el repositorio Docker Hub
  sea público y que `image` en `k8s/deployment.yml` coincida exactamente con la
  imagen publicada.
- Si el HPA muestra CPU `<unknown>`, confirma que Metrics Server esté listo y
  que el Deployment tenga `resources.requests.cpu`.
- Si Argo CD no puede leer GitHub, verifica que `repoURL` sea público, que
  `targetRevision` sea `main` y que `path` sea `k8s`.

## Seguridad y credenciales

No guardes contraseñas ni tokens en el repositorio. Usa `docker login` y el
flujo de autenticación de `gh` en tu máquina. La UI de Argo CD se expone
únicamente mediante `port-forward` para esta demostración local.
