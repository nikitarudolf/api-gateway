$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$apps = 'auth-service', 'user-service', 'order-service', 'payment-service', 'api-gateway'

function Invoke-Checked {
    $Tool = $args[0]
    $arguments = $args[1..($args.Length - 1)]
    & $Tool @arguments
    if ($LASTEXITCODE -ne 0) { throw "$Tool failed ($LASTEXITCODE)" }
}

function New-RandomValue {
    $bytes = New-Object byte[] 48
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    [Convert]::ToBase64String($bytes)
}

foreach ($app in $apps) {
    if (!(Test-Path "$root/$app/Dockerfile")) { throw "Missing $root/$app/Dockerfile" }
}

Invoke-Checked docker info --format '{{.OSType}}'
Invoke-Checked minikube -p minikube start --driver=docker
Invoke-Checked minikube -p minikube addons enable ingress
$ctx = @('--context=minikube')
$shop = $ctx + @('--namespace=shop')
if (!(Invoke-Checked kubectl @ctx get namespace shop --ignore-not-found -o name)) {
    Invoke-Checked kubectl @ctx create namespace shop
}
if (!(Invoke-Checked kubectl @shop get secret shop-secrets --ignore-not-found -o name)) {
    @{
        apiVersion = 'v1'
        kind = 'Secret'
        metadata = @{name = 'shop-secrets'}
        stringData = @{
            JWT_SECRET = New-RandomValue
            DB_PASSWORD = New-RandomValue
            ADMIN_PASSWORD = New-RandomValue
        }
    } | ConvertTo-Json -Depth 4 | kubectl @shop create -f -
    if ($LASTEXITCODE -ne 0) { throw 'Could not create shop-secrets' }
}

Invoke-Checked kubectl @shop apply -f "$PSScriptRoot/infra.yaml"
foreach ($app in $apps) {
    $image = "$($app):minikube"
    Invoke-Checked docker build -t $image "$root/$app"
    Invoke-Checked minikube -p minikube image load --daemon --overwrite $image
}
Invoke-Checked kubectl @shop rollout status deployment -l tier=infra --timeout=6m
Invoke-Checked kubectl @ctx -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=5m
$existing = @(Invoke-Checked kubectl @shop get deployment -l tier=api -o name)
Invoke-Checked kubectl @shop apply -k $PSScriptRoot
foreach ($deployment in $existing) {
    Invoke-Checked kubectl @shop rollout restart $deployment
}
Invoke-Checked kubectl @shop rollout status deployment -l tier=api --timeout=8m
Invoke-Checked kubectl @shop get pods,svc,ingress
