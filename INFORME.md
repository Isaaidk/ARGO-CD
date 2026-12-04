# Informe: Despliegue progresivo con Argo Rollouts

> Informe enfocado exclusivamente en el Taller Argo Rollouts. Completa los
> datos personales e inserta capturas reales en cada marcador. No muestres
> contraseñas ni tokens.

**Estudiante:** [Nombre y apellido]

**Curso:** [Curso]

**Fecha:** [Fecha]

## Introducción

En este taller se implementó Radar de réplicas en Kubernetes utilizando Argo
Rollouts para liberar nuevas versiones con menor riesgo. Se configuraron dos
estrategias: Canary, con etapas de 20% y validación manual, y Blue/Green, que
mantiene una versión de vista previa separada del servicio activo hasta su
promoción.

## Objetivo

Configurar, ejecutar y validar recursos `Rollout` con imágenes diferenciadas
v1/v2, pausas, promoción manual y rollback ante una versión no aprobada.

## Herramientas

| Herramienta | Uso |
|---|---|
| Kubernetes / Minikube | Clúster local para ejecutar las versiones de la aplicación |
| Docker | Construcción de las imágenes v1 y v2 |
| Docker Hub | Registro público de las imágenes versionadas |
| `kubectl` y complemento Argo Rollouts | Observación, promoción y aborto de rollouts |
| Argo Rollouts | Control de estrategias Canary y Blue/Green |
| Argo CD y GitHub | Sincronización de los manifiestos desde Git |

**Versiones del entorno:** Docker 29.9.2, kubectl 1.37.2, Minikube 1.39.0 y
complemento Argo Rollouts 1.10.2.

📸 **CAPTURA 1: Versiones de herramientas, nodo Minikube Ready, controlador Argo Rollouts disponible y etiquetas v1/v2 visibles en Docker Hub.**

## Arquitectura

GitHub contiene los manifiestos que Argo CD sincroniza. El controlador Argo
Rollouts crea ReplicaSets y actualiza los selectores de servicios para
mantener activa la versión aprobada o exponer una vista previa.

```mermaid
flowchart LR
  Git[GitHub main/k8s] --> CD[Argo CD]
  CD --> RC[Rollout Canary]
  CD --> RG[Rollout Blue/Green]
  RC --> T[Service radar: peso Canary]
  RC --> S[Service radar-stable]
  RC --> C[Service Canary preview]
  RG --> A[Service activo]
  RG --> P[Service preview]
  T --> Pods[Pods v1/v2]
  S --> Pods
  C --> Pods
  A --> BGPods[Pods Blue/Green]
  P --> BGPods
```

La estrategia Canary usa `setWeight` en 20, 40, 60, 80 y 100. En esta práctica
no se instaló un router de tráfico; por ello Rollouts aproxima el peso usando
la proporción de pods y el servicio principal balancea entre esas réplicas.
Los servicios `radar-stable` y `radar-canary-preview` permiten probar cada
versión directamente. La distribución de solicitudes puede variar ligeramente
por el balanceador de Kubernetes. Blue/Green expone v2 por un servicio preview
y cambia el servicio activo solo al aprobar manualmente.

## Desarrollo

1. Se mantuvo la aplicación Radar, que muestra el hostname del pod, su versión
   y responde en `/api/info` y `/healthz`.
2. Se construyeron y publicaron imágenes diferenciadas
   `isaaid/radar-replicas:v1` y `isaaid/radar-replicas:v2`; el manifiesto
   asigna `APP_VERSION` para identificar la versión en pantalla.
3. Se reemplazó el Deployment por el recurso `Rollout` `radar`, con cinco
   réplicas para representar etapas del 20%. Cada etapa dispone de una pausa
   temporizada de un minuto y una pausa manual indefinida para validar antes
   de avanzar.
4. Se configuró el Rollout `radar-bluegreen`, con `activeService`,
   `previewService` y `autoPromotionEnabled: false`.
5. Se configuraron Services separados para estable/preview y activo/preview.
6. Argo CD sincroniza los manifiestos desde
   <https://github.com/Isaaidk/ARGO-CD>, rama `main`, ruta `k8s`.

**Commit base de los manifiestos:** `dc4bc95` — Implementar taller de Argo Rollouts.

**Imágenes utilizadas:** [v1](https://hub.docker.com/r/isaaid/radar-replicas/tags?name=v1)
y [v2](https://hub.docker.com/r/isaaid/radar-replicas/tags?name=v2).
Digest de v2: `sha256:85ba334cf4d6bbf60f8dae1aeb2df24029d642c6c17454879c4a17f0923426ba`.

📸 **CAPTURA 2: Repositorio Docker Hub mostrando las etiquetas públicas v1 y v2 y manifiestos con recursos Rollout, no Deployment.**

## Pruebas y resultados

### Canary y validación de etapas

Se inició el Rollout con v1 estable y luego se cambió la imagen a v2. Se
observaron los pesos configurados y se validó v2 desde `radar-canary-preview`.
La promoción se ejecutó manualmente con `kubectl argo rollouts promote radar
-n radar`, avanzando una etapa cada vez.

**Etapas observadas:** 20%, 40%, 60%, 80% y 100%.

**Versión estable inicial:** v1.

**Resultado de las validaciones:** el preview respondió v2; el servicio
ponderado mostró ambas versiones (3 respuestas v2 de 20 solicitudes en una
muestra al 20%). Rollouts mostró 1/5, 2/5, 3/5, 4/5 y 5/5 pods Canary.

📸 **CAPTURA 3: Rollout Canary en pausa al 20%, terminal mostrando el peso/pausa y preview respondiendo APP_VERSION v2.**

📸 **CAPTURA 4: Avance manual Canary en etapas posteriores (40%, 60%, 80%); debe verse el comando promote y la revisión de la aplicación.**

📸 **CAPTURA 5: Canary completado al 100%, servicio estable mostrando v2 y Rollout Healthy.**

### Rollback Canary

Se simuló un problema al no aprobar la validación de la versión nueva. Se
abortó la progresión y se revirtió en Git el commit que introdujo v2. Argo CD
sincronizó la versión anterior; el rollback se hizo desde Git para mantener
el repositorio como fuente de verdad.

**Problema simulado:** se rechazó la versión v2 en la pausa manual al 100%,
antes de completar su promoción.

**Commit que inició v2:** `01633b8`. Se abortó el Rollout y el commit
`dfad900` restauró v1 en Git.

**Versión después del rollback:** v1; Argo CD quedó `Synced/Healthy` y las
cinco réplicas Canary volvieron a v1.

📸 **CAPTURA 6: Aborto del Canary y rollback de Git; Argo CD Synced/Healthy y servicio estable respondiendo v1.**

### Blue/Green y promoción manual

Se actualizó el Rollout Blue/Green a v2. La versión v1 siguió disponible por
el servicio activo mientras v2 se validaba en el servicio preview. Después de
la aprobación, `kubectl argo rollouts promote radar-bluegreen -n radar`
cambió el tráfico del servicio activo a v2.

**Versión en preview antes de promover:** v2; el servicio activo conservó v1.

**Versión activa después de promover:** v2. La demostración se inició en el
commit `156f43e`; después, el commit `45e49ed` restableció el estado v1 para
dejar el taller listo para repetirse.

📸 **CAPTURA 7: Antes de promover: v1 en servicio activo y v2 en preview; Rollout pausado por autoPromotionEnabled=false.**

📸 **CAPTURA 8: Promoción manual ejecutada y servicio activo mostrando v2.**

## Conclusiones

Canary permitió exponer gradualmente la versión nueva, observar su estado en
pausas temporizadas y decidir manualmente si avanzar. Blue/Green mantuvo v1
activa mientras v2 se validaba en preview y cambió el servicio activo solo
después de la aprobación. Las imágenes versionadas hicieron visible qué
revisión atendía cada solicitud. El aborto y la reversión del manifiesto en
Git devolvieron la aplicación a v1 y conservaron a Git como fuente de verdad
para Argo CD.

## Enlace del repositorio

<https://github.com/Isaaidk/ARGO-CD>
