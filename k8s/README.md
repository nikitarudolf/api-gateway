# Minikube

Run the commands from `api-gateway` in PowerShell with Docker Desktop in Linux
container mode. Install Minikube and kubectl. Check out `auth-service`,
`user-service`, `order-service` and `payment-service` alongside this repository.
All five services need the Actuator health endpoints.

## Start the cluster

```powershell
minikube -p minikube start --driver=docker
minikube -p minikube addons enable ingress
kubectl --context=minikube -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=5m
```

## First deployment only

Skip this section if `shop` already has the `shop-secrets` Secret.
Keep the original credentials when reusing database volumes.

```powershell
kubectl --context=minikube create namespace shop
Copy-Item k8s/.env.example k8s/.env
```

Fill in all three values in `k8s/.env` without quotes. This file is separate
from the Docker Compose `.env` in the repository root.

- `JWT_SECRET` is a shared Base64 signing key. Generate one with
  `[Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(48))`
  in PowerShell 7.2+.
- `DB_PASSWORD` is the PostgreSQL password for the three local databases.
- `ADMIN_PASSWORD` is the initial password for `admin@example.com`.

Choose distinct random passwords. Keep the filled file out of Git.
Create the Secret before starting the databases.

```powershell
kubectl --context=minikube -n shop create secret generic shop-secrets --from-env-file=k8s/.env
```

## Build and load images

```powershell
docker build -t api-gateway:minikube .
docker build -t auth-service:minikube ../auth-service
docker build -t user-service:minikube ../user-service
docker build -t order-service:minikube ../order-service
docker build -t payment-service:minikube ../payment-service

minikube -p minikube image load --daemon --overwrite api-gateway:minikube
minikube -p minikube image load --daemon --overwrite auth-service:minikube
minikube -p minikube image load --daemon --overwrite user-service:minikube
minikube -p minikube image load --daemon --overwrite order-service:minikube
minikube -p minikube image load --daemon --overwrite payment-service:minikube
```

The deployments use `imagePullPolicy: Never`. Load each image into Minikube
before deploying it.

## Deploy

Use the root Kustomization to include the probes from `probes.yaml`.
Each StatefulSet mounts one named PVC. Keep one replica per database, Redis
and Kafka. If upgrading from infrastructure Deployments, stop the old pods
before attaching their volumes to StatefulSets.

```powershell
kubectl --context=minikube apply -k k8s/infra
kubectl --context=minikube -n shop rollout status statefulset -l tier=infra --timeout=6m
kubectl --context=minikube apply -k k8s
kubectl --context=minikube -n shop rollout status deployment -l tier=api --timeout=8m
kubectl --context=minikube -n shop get pods,sts,svc,ingress,pvc
```

Expect five application pods and six infrastructure pods, each showing
`1/1 Running`. For startup errors, check `kubectl --context=minikube -n shop get events --sort-by=.lastTimestamp`.

## Check ingress and probes

Forward the ingress controller in a separate terminal.

```powershell
kubectl --context=minikube -n ingress-nginx port-forward svc/ingress-nginx-controller 18080:80
```

```powershell
curl.exe -i -H "Host: shop.test" http://127.0.0.1:18080/api/v1/users
```

Expect HTTP 401 without a token. Only `/api` is routed to the gateway.
For a direct health check, forward the payment service in another terminal.

```powershell
kubectl --context=minikube -n shop port-forward svc/payment-service 18084:8084
```

Both requests should return HTTP 200 with status `UP`.

```powershell
curl.exe -i http://127.0.0.1:18084/actuator/health/liveness
curl.exe -i http://127.0.0.1:18084/actuator/health/readiness
```

## Update a service

After changing code, repeat the build and load commands for that service.
The tag stays the same, so restart its deployment to pick up the new image.

```powershell
kubectl --context=minikube -n shop rollout restart deployment/payment-service
kubectl --context=minikube -n shop rollout status deployment/payment-service --timeout=6m
```

For manifest changes, repeat the deployment steps. Restart affected
applications after changing environment variables in `config.yaml`.

Use `minikube -p minikube stop` to stop the cluster and
`minikube -p minikube start` to resume it with its existing data.
