#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Builds and deploys the Lambda + API Gateway backend using AWS SAM.

.DESCRIPTION
    Runs sam build then sam deploy using samconfig.toml defaults.
    Prints the API Gateway endpoint on success.

.PARAMETER Stage
    Deployment stage (dev or prod). Default: prod

.PARAMETER Region
    AWS region. Default: us-east-1

.PARAMETER EnableDynamo
    Create DynamoDB table for poem history. Default: true
#>

param(
    [string]$Stage        = "prod",
    [string]$Region       = "us-east-1",
    [string]$EnableDynamo = "true"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$InfraDir = $PSScriptRoot

Write-Host "`n🚀 Gravity Poem Generator — Backend Deployment`n" -ForegroundColor Cyan

# ── 0. Check prerequisites ───────────────────────────────
foreach ($tool in @("sam", "aws", "python")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Write-Error "❌ '$tool' not found. Install it and try again."
        exit 1
    }
}
Write-Host "✅ Prerequisites verified (aws, sam, python)." -ForegroundColor Green

# ── 1. Verify AWS credentials ────────────────────────────
try {
    $identity = aws sts get-caller-identity | ConvertFrom-Json
    Write-Host "✅ Logged in as: $($identity.Arn)" -ForegroundColor Green
} catch {
    Write-Error "❌ AWS credentials not configured. Run 'aws configure'."
    exit 1
}

# ── 2. Verify Bedrock Nova access ────────────────────────
Write-Host "`n🔍 Checking Bedrock Nova model access in $Region..." -ForegroundColor Yellow
try {
    $models = aws bedrock list-foundation-models --region $Region --query "modelSummaries[?contains(modelId,'nova')]" | ConvertFrom-Json
    if ($models.Count -gt 0) {
        Write-Host "✅ Nova models available." -ForegroundColor Green
    } else {
        Write-Warning "⚠️  No Nova models listed. Ensure Bedrock model access is enabled in $Region."
    }
} catch {
    Write-Warning "⚠️  Could not query Bedrock models. Proceeding anyway."
}

# ── 3. SAM build ─────────────────────────────────────────
Write-Host "`n🔨 Running sam build..." -ForegroundColor Yellow
Push-Location $InfraDir
try {
    sam build --cached --parallel
    if ($LASTEXITCODE -ne 0) { throw "sam build failed." }
    Write-Host "✅ Build complete." -ForegroundColor Green

    # ── 4. SAM deploy ─────────────────────────────────────
    Write-Host "`n📦 Running sam deploy..." -ForegroundColor Yellow
    sam deploy `
        --region $Region `
        --parameter-overrides "Stage=$Stage BedrockRegion=$Region EnableDynamoDB=$EnableDynamo" `
        --no-fail-on-empty-changeset

    if ($LASTEXITCODE -ne 0) { throw "sam deploy failed." }
    Write-Host "✅ Deploy complete." -ForegroundColor Green

    # ── 5. Get API endpoint from stack outputs ─────────────
    Write-Host "`n📋 Fetching API endpoint..." -ForegroundColor Yellow
    $stackName = "gravity-poem-generator"
    $outputs   = aws cloudformation describe-stacks `
                    --stack-name $stackName `
                    --region $Region `
                    --query "Stacks[0].Outputs" | ConvertFrom-Json

    $apiOutput = $outputs | Where-Object { $_.OutputKey -eq "ApiEndpoint" }

    if ($apiOutput) {
        $apiUrl = $apiOutput.OutputValue
        Write-Host "`n" + "="*60 -ForegroundColor Cyan
        Write-Host "  🎉 BACKEND DEPLOYED SUCCESSFULLY" -ForegroundColor Green
        Write-Host "="*60 -ForegroundColor Cyan
        Write-Host "  API Endpoint: $apiUrl"
        Write-Host ""
        Write-Host "  📝 NEXT STEP:" -ForegroundColor Cyan
        Write-Host "  Run the frontend deploy script with this endpoint:"
        Write-Host "  .\deploy-frontend.ps1 -ApiEndpoint `"$apiUrl`""
        Write-Host "="*60 -ForegroundColor Cyan
    } else {
        Write-Warning "Could not retrieve API endpoint from stack outputs. Check the AWS Console."
    }
} finally {
    Pop-Location
}
