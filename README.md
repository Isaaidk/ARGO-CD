# Foro Abierto en Kubernetes con Argo CD

Aplicación web sencilla de foro, desplegada en Kubernetes con GitOps. Los temas
se guardan en el almacenamiento local del navegador (localStorage); no hay
backend ni persistencia compartida entre dispositivos.

## Recursos incluidos

- `k8s/deployment.yml`: ConfigMap con la página del foro y Deployment con 2
  réplicas, probes y recursos CPU/memoria.
- `k8s/service.yml`: Service `NodePort` en el puerto `30080`.
- `k8s/hpa.yml`: HPA de CPU al 50%, entre 2 y 5 réplicas.
- `argocd/application.yml`: Application con sincronización automática, poda y
  autocorrección.

## Requisitos

- Clúster Kubernetes con soporte para `NodePort`.
- Metrics Server instalado y operativo para que funcione el HPA.
- Argo CD instalado en el clúster.
- Acceso de red desde los nodos a `nginx:1.27-alpine`.

## Preparar el clúster de demostración

Ejemplo local con Minikube. Se necesitan `kubectl`, `minikube` y conexión a
Internet para descargar las imágenes:

```sh
minikube start --cpus=4 --memory=6g
minikube addons enable metrics-server
kubectl create namespace argocd
kubectl apply -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Established --timeout=120s \
  crd/applications.argoproj.io
kubectl wait --for=condition=Available --timeout=300s \
  deployment --all -n argocd
```

## Despliegue

1. Sube este repositorio a GitHub. Si aún no tienes un repositorio público,
   créalo desde GitHub y publica la rama `main`.
2. `argocd/application.yml` ya apunta a este repositorio. Si publicas una copia
   o lo renombras, actualiza en ese archivo la URL HTTPS del repositorio y la
   rama de destino si corresponde.
3. Aplica la Application desde un equipo con acceso al clúster:

   ```sh
   kubectl apply -f argocd/application.yml
   kubectl -n argocd get application foro -w
   ```

   La configuración declara `Automated Sync`, `Prune` y `Self Heal`. También
   se puede crear desde la interfaz de Argo CD usando el repositorio, rama
   `main`, ruta `k8s` y namespace destino `foro`.
4. Comprueba los recursos:

   ```sh
   kubectl -n argocd get application foro
   kubectl -n foro get deployment,service,hpa,pods
   kubectl top pods -n foro
   ```

   El estado de métricas debe aparecer en el HPA; si aparece `<unknown>`,
   espera un par de minutos y comprueba que Metrics Server esté listo:

   ```sh
   kubectl -n kube-system get deployment metrics-server
   kubectl top nodes
   ```

## Acceder durante la exposición

Deja estos túneles abiertos en terminales separadas:

```sh
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

```sh
kubectl -n foro port-forward svc/foro 8081:80
```

Abre Argo CD en <https://localhost:8080> y el foro en
<http://localhost:8081>. El usuario inicial de Argo CD es `admin`; obtén su
contraseña inicial con:

```sh
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d
echo
```

Para cambiar la aplicación y mostrar GitOps, edita y publica un cambio en
`k8s/deployment.yml` (por ejemplo, el texto de bienvenida dentro del HTML):

```sh
git add k8s/deployment.yml
git commit -m "Actualizar bienvenida del foro"
git push origin main
```

Argo CD consulta el repositorio y sincroniza los cambios automáticamente.
Confirma en la interfaz que la aplicación vuelva a `Synced` y `Healthy`, y
actualiza el foro. El montaje del ConfigMap propaga el HTML actualizado a los
Pods sin `subPath`. Argo CD ignora `Deployment/foro.spec.replicas` para que su
autocorrección no compita con el HPA.

Para mostrar los recursos y métricas en vivo:

```sh
kubectl -n foro get deployment,service,hpa,pods -w
kubectl -n foro describe hpa foro
kubectl top pods -n foro
```

El HPA escalará ante uso de CPU; esta página estática consume muy poca CPU en
condiciones normales. El HPA está configurado entre 2 y 5 réplicas, pero no se
debe esperar que escale al publicar un cambio o abrir el foro: necesita que el
uso de CPU de los Pods supere el 50% de su `request` durante un período. Para
la evidencia de autoescalado, usa una herramienta de carga autorizada en el
clúster y observa `kubectl get hpa -n foro -w`. No expongas el servidor de
Argo CD directamente a Internet para una presentación local; usa el túnel
local o una red privada.