#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Deploys the Gravity Poem Generator frontend to S3 + CloudFront.

.DESCRIPTION
    1. Creates an S3 bucket configured for static website hosting.
    2. Uploads the frontend/ files.
    3. Creates a CloudFront distribution pointing to the S3 bucket.
    4. Prints the final CloudFront URL.

.PARAMETER BucketName
    Globally unique S3 bucket name (lowercase, 3-63 chars).
    Default: gravity-poem-generator-frontend-<random>

.PARAMETER Region
    AWS region for the S3 bucket. Default: us-east-1

.PARAMETER ApiEndpoint
    The API Gateway endpoint from `sam deploy` output.
    Automatically patched into app.js before upload.

.EXAMPLE
    .\deploy-frontend.ps1 -ApiEndpoint "https://abc123.execute-api.us-east-1.amazonaws.com/prod/poem"
#>

param(
    [string]$BucketName  = "gravity-poem-generator-$(Get-Random -Minimum 10000 -Maximum 99999)",
    [string]$Region      = "us-east-1",
    [string]$ApiEndpoint = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$FrontendDir = Join-Path $PSScriptRoot "..\frontend"

Write-Host "`n🚀 Gravity Poem Generator — Frontend Deployment`n" -ForegroundColor Cyan

# ── 0. Validate AWS CLI ─────────────────────────────────
try {
    aws sts get-caller-identity | Out-Null
    Write-Host "✅ AWS credentials verified." -ForegroundColor Green
} catch {
    Write-Error "❌ AWS CLI not configured. Run 'aws configure' first."
    exit 1
}

# ── 1. Patch API endpoint into app.js ───────────────────
if ($ApiEndpoint -ne "") {
    Write-Host "🔧 Patching API endpoint into app.js..." -ForegroundColor Yellow
    $appJsPath = Join-Path $FrontendDir "app.js"
    $content   = Get-Content $appJsPath -Raw
    $patched   = $content -replace "YOUR_API_GATEWAY_URL_HERE", $ApiEndpoint
    Set-Content -Path $appJsPath -Value $patched -Encoding UTF8
    Write-Host "   Endpoint set to: $ApiEndpoint" -ForegroundColor Gray
} else {
    Write-Warning "⚠️  No -ApiEndpoint provided. app.js still contains placeholder. Patch it manually before upload."
}

# ── 2. Create S3 bucket ──────────────────────────────────
Write-Host "`n📦 Creating S3 bucket: $BucketName in $Region..." -ForegroundColor Yellow

if ($Region -eq "us-east-1") {
    aws s3api create-bucket --bucket $BucketName --region $Region | Out-Null
} else {
    aws s3api create-bucket `
        --bucket $BucketName `
        --region $Region `
        --create-bucket-configuration LocationConstraint=$Region | Out-Null
}

# Block public access at bucket level (CloudFront will serve via OAC)
aws s3api put-public-access-block `
    --bucket $BucketName `
    --public-access-block-configuration `
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" | Out-Null

Write-Host "✅ Bucket created." -ForegroundColor Green

# ── 3. Upload frontend files ─────────────────────────────
Write-Host "`n📤 Uploading frontend files..." -ForegroundColor Yellow
aws s3 sync $FrontendDir "s3://$BucketName/" `
    --delete `
    --cache-control "max-age=300" `
    --exclude "*.DS_Store" `
    --exclude "*.map"

# HTML files should not be cached aggressively
aws s3 cp (Join-Path $FrontendDir "index.html") "s3://$BucketName/index.html" `
    --content-type "text/html" `
    --cache-control "no-cache, no-store, must-revalidate"

Write-Host "✅ Files uploaded." -ForegroundColor Green

# ── 4. Create Origin Access Control ─────────────────────
Write-Host "`n🔐 Creating CloudFront Origin Access Control..." -ForegroundColor Yellow

$oacConfig = @{
    Name                          = "gravity-poem-oac-$(Get-Random)"
    Description                   = "OAC for Gravity Poem Generator"
    SigningProtocol               = "sigv4"
    SigningBehavior               = "always"
    OriginAccessControlOriginType = "s3"
} | ConvertTo-Json -Compress

$oacResult = aws cloudfront create-origin-access-control `
    --origin-access-control-config $oacConfig | ConvertFrom-Json

$OacId = $oacResult.OriginAccessControl.Id
Write-Host "   OAC ID: $OacId" -ForegroundColor Gray

# ── 5. Get bucket region domain ──────────────────────────
$BucketDomain = "$BucketName.s3.$Region.amazonaws.com"

# ── 6. Create CloudFront distribution ───────────────────
Write-Host "`n🌐 Creating CloudFront distribution (this takes ~5 min to deploy)..." -ForegroundColor Yellow

$cfConfig = @{
    CallerReference = [System.Guid]::NewGuid().ToString()
    Comment         = "Gravity Poem Generator Frontend"
    DefaultRootObject = "index.html"
    Origins = @{
        Quantity = 1
        Items    = @(@{
            Id             = "S3Origin"
            DomainName     = $BucketDomain
            OriginAccessControlId = $OacId
            S3OriginConfig = @{ OriginAccessIdentity = "" }
        })
    }
    DefaultCacheBehavior = @{
        TargetOriginId       = "S3Origin"
        ViewerProtocolPolicy = "redirect-to-https"
        CachePolicyId        = "658327ea-f89d-4fab-a63d-7e88639e58f6"  # CachingOptimized
        AllowedMethods       = @{
            Quantity = 2
            Items    = @("GET", "HEAD")
            CachedMethods = @{ Quantity = 2; Items = @("GET", "HEAD") }
        }
        Compress = $true
    }
    CustomErrorResponses = @{
        Quantity = 1
        Items = @(@{
            ErrorCode             = 404
            ResponseCode          = "200"
            ResponsePagePath      = "/index.html"
            ErrorCachingMinTTL    = 10
        })
    }
    Enabled = $true
    HttpVersion = "http2and3"
    PriceClass  = "PriceClass_100"   # US/Europe only — cheapest
} | ConvertTo-Json -Depth 10 -Compress

$cfResult = aws cloudfront create-distribution `
    --distribution-config $cfConfig | ConvertFrom-Json

$CfDomainName = $cfResult.Distribution.DomainName
$CfId         = $cfResult.Distribution.Id

# ── 7. Attach bucket policy for CloudFront OAC ──────────
Write-Host "`n📋 Attaching S3 bucket policy for CloudFront OAC..." -ForegroundColor Yellow

$accountId = (aws sts get-caller-identity | ConvertFrom-Json).Account
$policy = @{
    Version   = "2012-10-17"
    Statement = @(@{
        Sid       = "AllowCloudFrontServicePrincipal"
        Effect    = "Allow"
        Principal = @{ Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "arn:aws:s3:::${BucketName}/*"
        Condition = @{
            StringEquals = @{
                "AWS:SourceArn" = "arn:aws:cloudfront::${accountId}:distribution/$CfId"
            }
        }
    })
} | ConvertTo-Json -Depth 10 -Compress

aws s3api put-bucket-policy --bucket $BucketName --policy $policy | Out-Null
Write-Host "✅ Bucket policy applied." -ForegroundColor Green

# ── 8. Summary ───────────────────────────────────────────
Write-Host "`n" + "="*60 -ForegroundColor Cyan
Write-Host "  🎉 DEPLOYMENT COMPLETE" -ForegroundColor Green
Write-Host "="*60 -ForegroundColor Cyan
Write-Host "  S3 Bucket        : $BucketName"
Write-Host "  CloudFront ID    : $CfId"
Write-Host "  CloudFront URL   : https://$CfDomainName"
Write-Host ""
Write-Host "  ⏳ CloudFront is deploying (~5 min). Check status with:" -ForegroundColor Yellow
Write-Host "     aws cloudfront get-distribution --id $CfId --query 'Distribution.Status'"
Write-Host ""
Write-Host "  📝 NEXT STEPS:" -ForegroundColor Cyan
Write-Host "  1. Update CORS in SAM: CorsOrigin=https://$CfDomainName"
Write-Host "  2. Redeploy backend:   sam deploy (from infra/ folder)"
Write-Host "="*60 -ForegroundColor Cyan
