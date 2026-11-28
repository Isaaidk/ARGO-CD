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

## Despliegue

1. Sube este repositorio a GitHub. Si aún no tienes un repositorio público,
   créalo desde GitHub y publica la rama `main`.
2. `argocd/application.yml` ya apunta a este repositorio. Si publicas una copia
   o lo renombras, actualiza en ese archivo la URL HTTPS del repositorio y la
   rama de destino si corresponde.
3. Aplica la Application desde un equipo con acceso al clúster:

   ```sh
   kubectl apply -f argocd/application.yml
   ```

   También se puede crear la aplicación desde la interfaz de Argo CD usando
   el repositorio, la revisión `main`, la ruta `k8s` y el namespace destino
   `foro`; activa `Automated Sync`, `Prune` y `Self Heal`.
4. Comprueba el estado y accede al foro desde `http://<IP-de-un-nodo>:30080`:

   ```sh
   kubectl -n argocd get application foro
   kubectl -n foro get deployment,service,hpa,pods
   kubectl top pods -n foro
   ```

   El estado de métricas debe aparecer en el HPA; si aparece `<unknown>`,
   revisa Metrics Server y que sus métricas estén disponibles con `kubectl top`.
5. Para evidenciar GitOps, modifica y publica un cambio en el repositorio.
   Verifica que Argo CD sincronice la aplicación y que el estado quede
   `Healthy` y `Synced`. Genera capturas de la aplicación en Argo CD (incluido
   el historial de sincronización), los recursos en Kubernetes y el foro
   abierto en el navegador para adjuntarlas al informe.

El HPA escalará ante uso de CPU; esta página estática consume muy poca CPU en
condiciones normales, así que una prueba de escalado requiere generar carga en
un entorno de laboratorio.