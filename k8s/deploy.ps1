param([switch]$MigrateInfrastructure)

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

$ctx = @('--context=minikube')
$shop = $ctx + @('--namespace=shop')
if ($MigrateInfrastructure) {
    Invoke-Checked kubectl @shop get secret shop-secrets -o name
} else {
    foreach ($app in $apps) {
        if (!(Test-Path "$root/$app/Dockerfile")) { throw "Missing $root/$app/Dockerfile" }
    }

    Invoke-Checked docker info --format '{{.OSType}}'
    Invoke-Checked minikube -p minikube start --driver=docker
    Invoke-Checked minikube -p minikube addons enable ingress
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
}

$infra = "$PSScriptRoot/infra"
$legacy = @(Invoke-Checked kubectl @shop get deployment -l tier=infra -o name)
if ($legacy.Count -gt 0) {
    if (!$MigrateInfrastructure) {
        throw 'Existing infrastructure deployments found. Run with -MigrateInfrastructure to reuse their volumes.'
    }
    Invoke-Checked kubectl @shop apply -k $infra --dry-run=server
    foreach ($deployment in $legacy) {
        $name = $deployment.Split('/')[-1]
        if ($name -notin 'auth-db','user-db','order-db','redis','payment-mongo','kafka') {
            throw "Unexpected infrastructure deployment: $name"
        }
    }
    foreach ($deployment in $legacy) {
        $name = $deployment.Split('/')[-1]
        Invoke-Checked kubectl @shop scale $deployment --replicas=0
        Invoke-Checked kubectl @shop wait --for=delete pod -l "app=$name,pod-template-hash" --timeout=2m
    }
}
Invoke-Checked kubectl @shop apply -k $infra
Invoke-Checked kubectl @shop rollout status statefulset -l tier=infra --timeout=6m
foreach ($deployment in $legacy) {
    Invoke-Checked kubectl @shop delete $deployment
}
if ($MigrateInfrastructure) { return }
foreach ($app in $apps) {
    $image = "$($app):minikube"
    Invoke-Checked docker build -t $image "$root/$app"
    Invoke-Checked minikube -p minikube image load --daemon --overwrite $image
}
Invoke-Checked kubectl @ctx -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=5m
$existing = @(Invoke-Checked kubectl @shop get deployment -l tier=api -o name)
Invoke-Checked kubectl @shop apply -k $PSScriptRoot
foreach ($deployment in $existing) {
    Invoke-Checked kubectl @shop rollout restart $deployment
}
Invoke-Checked kubectl @shop rollout status deployment -l tier=api --timeout=8m
Invoke-Checked kubectl @shop get pods,sts,svc,ingress
