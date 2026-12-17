# Calls the app every half second, prints the version (or FAILED) and appends it to loop.log.
# Needs: kubectl --context minikube port-forward -n ingress-nginx svc/ingress-nginx-controller 8080:80
$log = Join-Path $PSScriptRoot "loop.log"
while ($true) {
    try {
        $v = (Invoke-RestMethod http://localhost:8080/api/info -TimeoutSec 2).version
        $line = "$(Get-Date -Format HH:mm:ss)  $v"
    } catch {
        $line = "$(Get-Date -Format HH:mm:ss)  FAILED"
    }
    $line
    Add-Content -Path $log -Value $line
    Start-Sleep -Milliseconds 500
}
