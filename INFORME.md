# Informe: Radar de réplicas con Kubernetes, HPA y Argo CD

> Completa los campos entre corchetes después de ejecutar la práctica. Inserta
> las capturas indicadas y evita mostrar contraseñas, tokens u otros secretos.

## Introducción

Este trabajo despliega una aplicación web pequeña en un clúster local de
Kubernetes. La aplicación muestra el hostname del pod que atendió la solicitud
y la versión, lo que permite observar el balanceo entre réplicas. También
incluye un endpoint de consumo de CPU para demostrar el escalado automático.

**Estudiante:** [Nombre y apellido]  
**Curso:** [Curso]  
**Fecha:** [Fecha]

## Objetivo

Desplegar una aplicación en Kubernetes con `Deployment`, `Service` de tipo
`NodePort` y `HorizontalPodAutoscaler`; medir el escalado con Metrics Server e
integrar los manifiestos con Argo CD para demostrar sincronización GitOps y
`selfHeal`.

## Herramientas

| Herramienta | Uso |
|---|---|
| Windows 11, PowerShell y Git | Entorno de trabajo y control de versiones |
| Docker Desktop | Motor de contenedores |
| Minikube con driver Docker | Clúster local |
| `kubectl` | Administración del clúster |
| Docker Hub | Publicación de la imagen `radar-replicas:v1` |
| Metrics Server | Provisión de métricas de CPU al HPA |
| Argo CD | Sincronización GitOps desde GitHub |

**Versiones instaladas:** [Completar con las salidas de `--version`]

📸 **CAPTURA 1: PowerShell mostrando las versiones de Docker, kubectl y Minikube, y el nodo Minikube en estado Ready.**

## Arquitectura

El navegador accede al Service NodePort, que distribuye solicitudes entre los
pods. Metrics Server entrega métricas de CPU al HPA, que ajusta las réplicas del
Deployment. Argo CD observa la ruta `k8s` de la rama `main` y mantiene el clúster
alineado con Git.

```mermaid
flowchart LR
  Navegador -->|NodePort 30080| Service[Service radar]
  Service --> Pod1[Pod 1]
  Service --> Pod2[Pod 2]
  Metrics[Metrics Server] --> HPA[HPA CPU 50%]
  HPA --> Deployment[Deployment 2-5 réplicas]
  Deployment --> Pod1
  Deployment --> Pod2
  GitHub[GitHub: main/k8s] --> ArgoCD[Argo CD]
  ArgoCD -->|sync y self-heal| Deployment
```

## Desarrollo paso a paso

1. **Aplicación:** se implementó en Node.js/Express. La página muestra
   hostname y versión; `/healthz` sirve para las probes y `/stress` (o `/carga`)
   genera CPU durante un intervalo acotado.
2. **Imagen:** se construyó desde `app/Dockerfile` y se publicó en Docker Hub
   con la etiqueta versionada `v1`.
3. **Kubernetes:** el Deployment crea dos réplicas con requests/limits, puerto
   8080 y probes. El Service publica el puerto 30080. El HPA mantiene el
   objetivo de CPU en 50%, con un mínimo de dos y máximo de cinco pods.
4. **Metrics Server:** se habilitó el complemento de Minikube para que el HPA
   recibiera métricas.
5. **Argo CD:** se instaló en el namespace `argocd`. La `Application` lee
   `https://github.com/Isaaidk/ARGO-CD.git`, rama `main`, ruta `k8s`, con
   sincronización automática, poda y self-heal.

**Repositorio:** <https://github.com/Isaaidk/ARGO-CD>  
**Imagen publicada:** [URL de la imagen pública en Docker Hub]

📸 **CAPTURA 2: Página Radar de réplicas mostrando el hostname de un pod y la versión v1.**

📸 **CAPTURA 3: Salida de `kubectl get deployment,service,hpa,pods -n radar`, con dos pods Ready y el Service NodePort 30080.**

## Pruebas

### Acceso y balanceo

Se accedió a la aplicación mediante la URL que informó `minikube service
radar -n radar --url`. Al realizar varias solicitudes, el hostname permite
identificar cuál de las réplicas respondió.

**Resultado observado:** [Completar]

📸 **CAPTURA 4: Navegador mostrando hostname y versión; opcionalmente, otra respuesta con el hostname de la segunda réplica.**

### HPA

Se habilitó Metrics Server y se generó carga sostenida llamando a
`/stress?seconds=4` desde el pod `load-generator`. Se observaron las métricas y
el cambio de réplicas con `kubectl get hpa -n radar -w` y
`kubectl get pods -n radar -w`. Tras detener el generador, el HPA redujo las
réplicas sin bajar del mínimo configurado.

**Réplicas iniciales:** [Completar]  
**Máximo observado:** [Completar]  
**Réplicas después de retirar la carga:** [Completar]

📸 **CAPTURA 5: HPA mostrando uso de CPU por encima del objetivo y aumento del número de réplicas.**

📸 **CAPTURA 6: Pods reducidos al mínimo de dos después de detener el generador de carga.**

### Sincronización automática

Se cambió el valor de `APP_MESSAGE` en `k8s/deployment.yml` y se publicó el
commit en `main`. Argo CD detectó el cambio y pasó de `OutOfSync` a
`Synced`/`Healthy`; la página mostró el nuevo mensaje.

**Commit utilizado:** [Hash y mensaje del commit]  
**Resultado observado:** [Completar]

📸 **CAPTURA 7: Argo CD mostrando la aplicación sincronizada y saludable después del push, junto con el cambio visible en la app.**

### Self-heal

Se agregó una anotación manual al Deployment con `kubectl patch`. Argo CD
detectó la diferencia y la quitó para restaurar el estado definido en Git. La
configuración ignora únicamente `spec.replicas` para que el HPA pueda controlar
ese campo; la prueba de self-heal se hizo sobre una anotación administrada por
Git.

**Resultado observado:** [Completar]

📸 **CAPTURA 8: Argo CD detectando el cambio manual y volviendo a Synced; terminal que confirma que `manual-edit` ya no aparece en el Deployment.**

## Conclusiones

[Describe qué aprendiste sobre el balanceo, los recursos requeridos por el HPA,
Metrics Server, la sincronización GitOps y la diferencia entre la
autorrecuperación de Kubernetes y el self-heal de Argo CD.]

## Link del repositorio

<https://github.com/Isaaidk/ARGO-CD>
