# 🌀 Gravity Poem Generator

A playful web app that turns any word, mood, or theme into a 4-line whimsical poem — powered by **Amazon Bedrock Nova** and deployed on **AWS free-tier** infrastructure.

---

## ✨ Features

| Feature | Details |
|---------|---------|
| Poem generation | Amazon Bedrock `amazon.nova-lite-v1:0` via Lambda |
| Antigravity UI | Floating emoji bursts + particle canvas animation |
| Spin Again | Regenerate a new poem for the same topic instantly |
| Copy & Share | Clipboard copy + Web Share API |
| Poem history | Last 6 poems stored in `localStorage` |
| Optional history DB | DynamoDB on-demand table (free tier) |
| Hosting | S3 + CloudFront (HTTPS, global CDN) |

---

## 🏗️ Architecture

```
Browser (S3 + CloudFront)
        │
        │  POST /poem  { topic: "sunset" }
        ▼
 API Gateway (REST)
        │
        ▼
 AWS Lambda (Python 3.12 / arm64)
        │
        ├──▶ Amazon Bedrock Nova Lite  (poem generation)
        │
        └──▶ DynamoDB (optional)       (poem history)
```

---

## 📁 Project Structure

```
gravity-poem-generator/
├── frontend/
│   ├── index.html        # App shell
│   ├── style.css         # Dark-space theme, animations
│   └── app.js            # Particle engine, API calls, history
│
├── backend/
│   ├── lambda_function.py  # Lambda handler → Bedrock Nova
│   └── requirements.txt
│
├── infra/
│   ├── template.yaml       # AWS SAM / CloudFormation
│   ├── samconfig.toml      # SAM deploy defaults
│   ├── deploy-backend.ps1  # One-click backend deploy (PowerShell)
│   └── deploy-frontend.ps1 # One-click frontend deploy (PowerShell)
│
└── README.md
```

---

## 🚀 Quick Start (Full Deployment)

### Prerequisites

| Tool | Install |
|------|---------|
| AWS CLI v2 | https://aws.amazon.com/cli/ |
| AWS SAM CLI | https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/install-sam-cli.html |
| Python 3.12 | https://python.org |
| PowerShell 7+ | Pre-installed on Windows; `brew install powershell` on Mac |

### 1 — Configure AWS credentials

```powershell
aws configure
# Enter: Access Key, Secret Key, Region (us-east-1), output (json)
```

### 2 — Enable Bedrock Nova model access

1. Open **AWS Console → Amazon Bedrock → Model access**
2. Select region **us-east-1** (Nova is available here)
3. Enable **Amazon Nova Lite** (free to request, usage billed per token)

### 3 — Deploy the backend (Lambda + API Gateway)

```powershell
cd infra
.\deploy-backend.ps1
```

At the end you'll see:
```
API Endpoint: https://abc123.execute-api.us-east-1.amazonaws.com/prod/poem
```
Copy that URL.

### 4 — Deploy the frontend (S3 + CloudFront)

```powershell
.\deploy-frontend.ps1 -ApiEndpoint "https://abc123.execute-api.us-east-1.amazonaws.com/prod/poem"
```

The script:
- Creates an S3 bucket
- Patches the API URL into `app.js`
- Uploads all frontend files
- Creates a CloudFront distribution with HTTPS

At the end you'll see your live URL:
```
CloudFront URL: https://d1234abcdef.cloudfront.net
```

### 5 — Lock down CORS (recommended)

Edit `infra/samconfig.toml`, change:
```toml
parameter_overrides = "... CorsOrigin=https://d1234abcdef.cloudfront.net"
```

Then redeploy the backend:
```powershell
cd infra
sam deploy --no-fail-on-empty-changeset
```

---

## 🛠️ Manual Deployment (Step by Step)

### Backend — SAM deploy

```powershell
cd infra

# Build Lambda package
sam build

# Deploy (interactive first time)
sam deploy --guided

# Accept defaults, set:
#   Stack name:    gravity-poem-generator
#   Region:        us-east-1
#   Stage:         prod
#   EnableDynamo:  true
```

### Frontend — Manual S3 upload

If you prefer the AWS Console:

1. **Create S3 bucket** — disable public access
2. **Upload** `frontend/` contents
3. **Create CloudFront distribution** pointing to the S3 bucket
4. **Edit `frontend/app.js`** — replace `YOUR_API_GATEWAY_URL_HERE` with your endpoint
5. **Re-upload `app.js`** after editing

---

## ⚙️ Environment Variables (Lambda)

| Variable | Default | Description |
|----------|---------|-------------|
| `BEDROCK_REGION` | `us-east-1` | Region where Bedrock is called |
| `MODEL_ID` | `amazon.nova-lite-v1:0` | Bedrock model ID |
| `DYNAMO_TABLE` | *(empty)* | DynamoDB table name (optional) |
| `CORS_ORIGIN` | `*` | Allowed CORS origin |

---

## 💰 AWS Free Tier Costs

| Service | Free Tier | Notes |
|---------|-----------|-------|
| Lambda | 1M requests/mo + 400K GB-s | Well within limits |
| API Gateway | 1M REST API calls/mo (12 mo) | Free for first year |
| S3 | 5 GB storage + 20K GET/2K PUT | Negligible for static site |
| CloudFront | 1 TB data + 10M requests/mo (12 mo) | Free for first year |
| DynamoDB | 25 GB + 25 WCU/25 RCU | Always free |
| Bedrock Nova | Pay-per-token (no free tier) | ~$0.06 per 1M input tokens |

> **Estimated cost for personal use:** essentially $0 (only Bedrock tokens, ~$0.001 per poem).

---

## 🔧 Local Development

You can test the Lambda function locally with SAM:

```powershell
cd infra

# Start local API
sam local start-api

# In another terminal — test it
Invoke-RestMethod -Uri "http://localhost:3000/poem" `
    -Method POST `
    -ContentType "application/json" `
    -Body '{"topic":"midnight rain"}'
```

To test the frontend locally, open `frontend/index.html` directly in a browser.  
Update `API_ENDPOINT` in `app.js` to `http://localhost:3000/poem` for local testing.

---

## 🐛 Troubleshooting

| Problem | Fix |
|---------|-----|
| `ValidationException` from Bedrock | Enable Nova Lite model access in AWS Console → Bedrock |
| CORS error in browser | Deploy backend with your CloudFront URL as `CorsOrigin` |
| `sam build` fails | Ensure Python 3.12 is installed and on PATH |
| CloudFront returns 403 | Wait ~5 min for distribution to deploy; check bucket policy |
| Poem not generating | Check Lambda logs: `aws logs tail /aws/lambda/gravity-poem-generator-prod --follow` |

---

## 📜 License

MIT — do whatever you want with it. Make it fly. ✨
