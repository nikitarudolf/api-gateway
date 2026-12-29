# api-gateway

Single entry point for the Innowise microservices. Checks the JWT, routes requests to auth, user, order and payment services and handles registration.

## Routes

| Path | Goes to | Token |
|---|---|---|
| `POST /api/v1/auth/register` | handled by the gateway | no |
| `POST /api/v1/auth/login`, `/refresh` | auth-service | no |
| `/api/v1/users/**`, `/api/v1/cards/**` | user-service | yes |
| `/api/v1/orders/**` | order-service | yes |
| `/api/v1/payments/**` | payment-service | yes |

Everything else needs a valid access token and returns 404 if there is no route.

Registration calls auth-service to create credentials and get tokens, then creates the profile in user-service. If the profile can't be created, the credentials are deleted again so the user can retry.

## Minikube

Follow the [Minikube setup](k8s/README.md) to build the five local images, create the Kubernetes Secret from [k8s/.env.example](k8s/.env.example) and deploy with Kustomize.

## Docker Compose

Compose pulls auth-service and user-service from GHCR. It builds the gateway, order-service and payment-service from sibling repositories. Set `ORDER_DB_PASSWORD` in `.env` before starting.

```
cp .env.example .env
docker compose up -d --build
```

Fill in `.env` before starting. `JWT_SECRET` is a Base64 key (at least 32 bytes) and must be the same for all services. The gateway is available on http://localhost:8082, other ports are not published.

Stop with `docker compose down`, add `-v` to also remove the databases.

## Running locally

The gateway reads `.env` from the project root. The default ports are 8081 for auth, 8080 for users, 8083 for orders and 8084 for payments. Override them with `AUTH_SERVICE_URL`, `USER_SERVICE_URL`, `ORDER_SERVICE_URL` and `PAYMENT_SERVICE_URL`.

## Tests

```
mvn verify
```
