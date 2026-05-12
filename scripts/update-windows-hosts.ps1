# =============================================================================
# update-windows-hosts.ps1 — Atualiza o hosts do Windows com o IP atual do WSL
# =============================================================================
# Execute como Administrador no PowerShell do Windows:
#   .\update-windows-hosts.ps1
#
# Ou adicione ao Task Scheduler para rodar no login.
# =============================================================================

# Requer privilégios de administrador
if (-NOT ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "❌ Execute este script como Administrador!" -ForegroundColor Red
    Write-Host "   Clique direito no PowerShell → 'Executar como administrador'" -ForegroundColor Yellow
    exit 1
}

# Obtém o IP atual do WSL
$wslIp = (wsl hostname -I).Trim().Split(" ")[0]

if (-not $wslIp) {
    Write-Host "❌ Não foi possível obter o IP do WSL. Verifique se o WSL está rodando." -ForegroundColor Red
    exit 1
}

Write-Host "🔍 IP do WSL detectado: $wslIp" -ForegroundColor Cyan

# Domínios do lab
$domains = @(
    "grafana.lab.local",
    "prometheus.lab.local",
    "alertmanager.lab.local",
    "jaeger.lab.local",
    "argocd.lab.local",
    "rabbitmq.lab.local",
    "minio.lab.local",
    "api.lab.local"
)

$hostsFile = "C:\Windows\System32\drivers\etc\hosts"
$content = Get-Content $hostsFile -Raw

# Remove entradas antigas do lab
$content = $content -replace "(?s)# kind-lab-start.*?# kind-lab-end\r?\n?", ""

# Monta o bloco novo
$newBlock = "# kind-lab-start`r`n"
foreach ($domain in $domains) {
    $newBlock += "$wslIp $domain`r`n"
}
$newBlock += "# kind-lab-end`r`n"

# Adiciona ao final
$content = $content.TrimEnd() + "`r`n" + $newBlock

# Salva
Set-Content -Path $hostsFile -Value $content -Encoding ASCII -NoNewline

Write-Host "✅ hosts atualizado com IP $wslIp" -ForegroundColor Green
Write-Host ""
Write-Host "Acesse no browser:" -ForegroundColor Cyan
foreach ($domain in $domains) {
    Write-Host "  http://$domain" -ForegroundColor White
}
