# Minikube

Check out api-gateway, auth-service, user-service, order-service and payment-service
in the same parent directory. Use branches with Actuator probes enabled.
Start Docker Desktop with Linux containers. Run from api-gateway in PowerShell.

```powershell
.\k8s\deploy.ps1
kubectl --context=minikube -n shop get pods,svc,ingress
```

The script uses the minikube profile, enables the nginx ingress addon and builds
the images from local sources. Run it again after changing a service.
To inspect the manifests before deployment, run `kubectl kustomize k8s`.

PostgreSQL, MongoDB, Redis and Kafka use separate persistent volumes.
The first deployment creates the shop-secrets Secret. Keep it with the volumes
since the databases retain their original credentials.

## Ingress

Run `minikube -p minikube tunnel` in a separate terminal. On Windows, use
the Host header to test the gateway without editing the hosts file.

```powershell
curl.exe -i -H "Host: shop.test" http://127.0.0.1/api/v1/users
```

The gateway returns 401 without a token. If port 80 is busy, forward the
ingress controller and repeat the request on port 18080.

```powershell
kubectl --context=minikube -n ingress-nginx port-forward svc/ingress-nginx-controller 18080:80
```

## Health checks

Kustomize applies probes.yaml to all five application deployments.
Only /api is exposed through ingress. To check a pod directly, run

```powershell
kubectl --context=minikube -n shop port-forward svc/payment-service 18084:8084
```

In another terminal, both requests should return HTTP 200 with status UP.

```powershell
curl.exe http://127.0.0.1:18084/actuator/health/liveness
curl.exe http://127.0.0.1:18084/actuator/health/readiness
```

Stop the cluster with `minikube -p minikube stop`.
