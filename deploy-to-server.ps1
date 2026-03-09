<#
.SYNOPSIS
    Deploy AgentBridge as an IIS website on the production server (85.215.217.154).

.DESCRIPTION
    - Publishes AgentBridge as a self-contained win-x64 app
    - Deploys to C:\inetpub\agentbridge\ on the server via WinRM
    - Creates IIS App Pool (AgentBridge, No Managed Code)
    - Creates IIS Site (AgentBridge, port 9998)
    - Removes old Scheduled Task if present
    - Verifies health endpoint

.NOTES
    Requires: WinRM access to 85.215.217.154, IIS + ASP.NET Core Hosting Bundle on server
#>

$ErrorActionPreference = 'Stop'

$serverIp      = '85.215.217.154'
$siteName      = 'AgentBridge'
$appPoolName   = 'AgentBridge'
$sitePort      = 9998
$serverPath    = 'C:\inetpub\agentbridge'
$projectDir    = $PSScriptRoot
$publishDir    = Join-Path $projectDir 'AgentBridge\publish'
$oldTaskName   = 'Jengo-CrossMachine-Bridge'

Write-Host ""
Write-Host "  AgentBridge IIS Deployment" -ForegroundColor Cyan
Write-Host "  Server : $serverIp" -ForegroundColor DarkGray
Write-Host "  Site   : $siteName on port $sitePort" -ForegroundColor DarkGray
Write-Host "  Path   : $serverPath" -ForegroundColor DarkGray
Write-Host ""

# --- Credentials ---
$password = ConvertTo-SecureString 'SpaceElevator1tam!' -AsPlainText -Force
$cred = New-Object System.Management.Automation.PSCredential ('administrator', $password)

# --- Step 1: Publish ---
Write-Host "[1/6] Publishing AgentBridge (self-contained win-x64)..." -ForegroundColor White

Push-Location (Join-Path $projectDir 'AgentBridge')
try {
    # Framework-dependent: small output (~300KB), requires .NET runtime on server
    # Server has ASP.NET Core Hosting Bundle installed (confirmed), so this is fine
    $publishOutput = dotnet publish -c Release -o $publishDir 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "      BUILD FAILED:" -ForegroundColor Red
        $publishOutput | Write-Host
        exit 1
    }
    $fileCount = (Get-ChildItem $publishDir -File).Count
    $sizeMb = [math]::Round((Get-ChildItem $publishDir -Recurse -File | Measure-Object -Property Length -Sum).Sum / 1MB, 1)
    Write-Host "      Published $fileCount files ($sizeMb MB) to $publishDir" -ForegroundColor Green
} finally {
    Pop-Location
}

# --- Step 2: Check server prerequisites ---
Write-Host "[2/6] Checking server prerequisites..." -ForegroundColor White
Invoke-Command -ComputerName $serverIp -Credential $cred -ScriptBlock {
    # Check IIS service
    $svc = Get-Service W3SVC -ErrorAction SilentlyContinue
    if ($svc) {
        Write-Host "      IIS (W3SVC): $($svc.Status)" -ForegroundColor $(if ($svc.Status -eq 'Running') {'Green'} else {'Yellow'})
    } else {
        Write-Host "      WARNING: IIS (W3SVC) not found - install IIS first" -ForegroundColor Red
    }

    # Check ASP.NET Core Module V2 (installed by Hosting Bundle)
    $ancmPaths = @(
        "$env:ProgramFiles\IIS\Asp.Net Core Module\V2\aspnetcorev2.dll",
        "${env:ProgramFiles(x86)}\IIS\Asp.Net Core Module\V2\aspnetcorev2.dll"
    )
    $ancm = $ancmPaths | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($ancm) {
        Write-Host "      ASP.NET Core Module V2: found" -ForegroundColor Green
    } else {
        Write-Host "      WARNING: ASP.NET Core Hosting Bundle not found" -ForegroundColor Yellow
        Write-Host "               Install from: https://dotnet.microsoft.com/download (Hosting Bundle)" -ForegroundColor DarkYellow
    }
}

# --- Step 3: Upload files ---
Write-Host "[3/6] Uploading publish output to server..." -ForegroundColor White

$files = Get-ChildItem $publishDir -Recurse -File
Write-Host "      Encoding $($files.Count) files..." -ForegroundColor DarkGray

$fileData = @{}
foreach ($file in $files) {
    $relativePath = $file.FullName.Substring($publishDir.Length).TrimStart('\', '/')
    $fileData[$relativePath] = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($file.FullName))
}

Invoke-Command -ComputerName $serverIp -Credential $cred -ArgumentList $serverPath, $fileData -ScriptBlock {
    param($serverPath, $fileData)

    if (Test-Path $serverPath) {
        Remove-Item "$serverPath\*" -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $serverPath -Force | Out-Null
    New-Item -ItemType Directory -Path "$serverPath\logs" -Force | Out-Null

    $count = 0
    foreach ($entry in $fileData.GetEnumerator()) {
        $destFile = Join-Path $serverPath $entry.Key
        $destDir  = Split-Path $destFile -Parent
        if (-not (Test-Path $destDir)) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes($destFile, [System.Convert]::FromBase64String($entry.Value))
        $count++
    }
    Write-Host "      Uploaded $count files to $serverPath" -ForegroundColor Green
}

# --- Step 4: Remove old task + configure IIS ---
Write-Host "[4/6] Removing old task, configuring IIS..." -ForegroundColor White
Invoke-Command -ComputerName $serverIp -Credential $cred -ArgumentList $siteName, $appPoolName, $sitePort, $serverPath, $oldTaskName -ScriptBlock {
    param($siteName, $appPoolName, $sitePort, $serverPath, $oldTaskName)

    Import-Module WebAdministration

    # Remove old Node.js scheduled task
    if (Get-ScheduledTask -TaskName $oldTaskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask  -TaskName $oldTaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $oldTaskName -Confirm:$false
        Write-Host "      Removed old scheduled task: $oldTaskName" -ForegroundColor Yellow
    }

    # Kill anything on port
    $conn = Get-NetTCPConnection -LocalPort $sitePort -State Listen -ErrorAction SilentlyContinue
    if ($conn) {
        Stop-Process -Id ($conn | Select-Object -First 1).OwningProcess -Force -ErrorAction SilentlyContinue
        Write-Host "      Killed existing process on :$sitePort" -ForegroundColor Yellow
        Start-Sleep -Milliseconds 500
    }

    # App Pool
    if (Get-WebConfiguration "system.applicationHost/applicationPools/add[@name='$appPoolName']") {
        Stop-WebAppPool -Name $appPoolName -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
        Write-Host "      App Pool '$appPoolName': exists, reconfiguring" -ForegroundColor DarkGray
    } else {
        New-WebAppPool -Name $appPoolName | Out-Null
        Write-Host "      App Pool '$appPoolName': created" -ForegroundColor Green
    }
    Set-ItemProperty "IIS:\AppPools\$appPoolName" -Name managedRuntimeVersion   -Value ''
    Set-ItemProperty "IIS:\AppPools\$appPoolName" -Name processModel.identityType -Value 'ApplicationPoolIdentity'
    Set-ItemProperty "IIS:\AppPools\$appPoolName" -Name startMode               -Value 'AlwaysRunning'

    # IIS Site
    $existingSite = Get-Website -Name $siteName -ErrorAction SilentlyContinue
    if ($existingSite) {
        Stop-Website -Name $siteName -ErrorAction SilentlyContinue
        Set-ItemProperty "IIS:\Sites\$siteName" -Name physicalPath -Value $serverPath
        # Ensure correct binding
        Remove-WebBinding -Name $siteName -ErrorAction SilentlyContinue
        New-WebBinding -Name $siteName -Protocol http -Port $sitePort -IPAddress '*' | Out-Null
        Write-Host "      Site '$siteName': updated" -ForegroundColor DarkGray
    } else {
        New-Website -Name $siteName -PhysicalPath $serverPath -Port $sitePort -ApplicationPool $appPoolName | Out-Null
        Write-Host "      Site '$siteName': created on :$sitePort" -ForegroundColor Green
    }
    Set-ItemProperty "IIS:\Sites\$siteName" -Name applicationPool -Value $appPoolName
    Write-Host "      IIS configured" -ForegroundColor Green
}

# --- Step 5: Permissions + start ---
Write-Host "[5/6] Permissions and startup..." -ForegroundColor White
Invoke-Command -ComputerName $serverIp -Credential $cred -ArgumentList $siteName, $appPoolName, $serverPath -ScriptBlock {
    param($siteName, $appPoolName, $serverPath)

    Import-Module WebAdministration

    # Grant app pool identity read+execute on site folder
    try {
        $acl = Get-Acl $serverPath
        foreach ($identity in @('IIS_IUSRS', "IIS AppPool\$appPoolName")) {
            $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
                $identity, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
            $acl.SetAccessRule($rule)
        }
        Set-Acl $serverPath $acl

        # Logs folder: needs write access
        $logsPath = "$serverPath\logs"
        $logsAcl  = Get-Acl $logsPath
        $writeRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            'IIS_IUSRS', 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $logsAcl.SetAccessRule($writeRule)
        Set-Acl $logsPath $logsAcl
    } catch {
        Write-Host "      (Permission warning: $($_.Exception.Message))" -ForegroundColor DarkYellow
    }

    # Start
    Start-WebAppPool -Name $appPoolName -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    Start-Website   -Name $siteName    -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3

    $poolState = (Get-WebAppPoolState -Name $appPoolName).Value
    $siteState = (Get-Website -Name $siteName).State
    Write-Host "      App Pool : $poolState" -ForegroundColor $(if ($poolState -eq 'Started') {'Green'} else {'Red'})
    Write-Host "      Site     : $siteState" -ForegroundColor $(if ($siteState -eq 'Started') {'Green'} else {'Red'})
}

# --- Step 6: Health check ---
Write-Host "[6/6] Health check..." -ForegroundColor White
$healthy = $false
for ($i = 1; $i -le 6; $i++) {
    Start-Sleep -Seconds 2
    try {
        $health   = Invoke-RestMethod -Uri "http://${serverIp}:${sitePort}/health"   -TimeoutSec 5
        $identity = Invoke-RestMethod -Uri "http://${serverIp}:${sitePort}/identity" -TimeoutSec 5
        Write-Host "      HEALTHY: machine=$($health.machine), version=$($identity.bridge_version), uptime=$($health.uptime_seconds)s" -ForegroundColor Green
        $healthy = $true
        break
    } catch {
        Write-Host "      Attempt $i/6 - waiting..." -ForegroundColor DarkGray
    }
}

Write-Host ""
if ($healthy) {
    Write-Host "  DEPLOYED" -ForegroundColor Green
    Write-Host "  http://${serverIp}:${sitePort}/health" -ForegroundColor Cyan
    Write-Host "  http://${serverIp}:${sitePort}/identity" -ForegroundColor Cyan
    Write-Host "  http://${serverIp}:${sitePort}/messages" -ForegroundColor Cyan
} else {
    Write-Host "  Deployment done but health check failed." -ForegroundColor Yellow
    Write-Host "  Check server IIS logs or ensure Hosting Bundle is installed." -ForegroundColor DarkYellow
    Write-Host "  Hosting Bundle: https://dotnet.microsoft.com/download (Windows Hosting Bundle)" -ForegroundColor DarkYellow
}
Write-Host ""
