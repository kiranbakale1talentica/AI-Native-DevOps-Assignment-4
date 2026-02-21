# Secure API Platform using Kong on Kubernetes

A production-ready, self-managed API platform built with Kong Gateway, featuring JWT authentication, rate limiting, IP whitelisting, and DDoS protection using CrowdSec.

> **Note:** This project was developed with assistance from GitHub Copilot for code generation, debugging, and infrastructure design.

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│                         Internet/Client                      │
└────────────────────────┬────────────────────────────────────┘
                         │
                         ▼
          ┌──────────────────────────────────┐
          │       Kong API Gateway           │
          │       (Port 80/443)              │
          │                                  │
          │  Security Plugins:               │
          │  ├─ JWT Authentication           │
          │  ├─ Rate Limiting (10/min/IP)    │
          │  ├─ IP Restriction (Whitelist)   │
          │  ├─ CrowdSec Bouncer (DDoS)      │
          │  └─ Request Enricher (Lua)       │
          └────────────┬─────────────────────┘
                       │
                       ├───► CrowdSec LAPI ◄─── CrowdSec Agent
                       │     (Ban Decisions)       (Log Analysis)
                       │
                       ▼
          ┌──────────────────────────────────┐
          │      User Service (FastAPI)      │
          │      - Port 8080 (internal)      │
          │      - Non-root (UID 1001)       │
          │      - JWT validation            │
          └────────────┬─────────────────────┘
                       │
                       ▼
          ┌──────────────────────────────────┐
          │     SQLite Database (local)      │
          │     - User records               │
          │     - Password hashes (bcrypt)   │
          └──────────────────────────────────┘
```

**Key Components:**

- **Kong Gateway**: API Gateway handling all ingress traffic
- **User Service**: FastAPI microservice with SQLite backend
- **CrowdSec**: Open-source DDoS protection and threat intelligence
- **Terraform**: Infrastructure provisioning
- **Helm**: Application deployment and configuration

---

## API Request Flow

### Normal Request Flow

```
1. Client → Kong Proxy (port 80)
2. Kong → CrowdSec Bouncer Plugin
   ├─ Query CrowdSec LAPI: "Is client IP banned?"
   ├─ If YES → Return 403 Forbidden (request stops here)
   └─ If NO → Continue
3. Kong → IP Restriction Plugin
   ├─ Check if client IP in whitelist (127.0.0.0/8, 10.0.0.0/8, 192.168.0.0/16)
   ├─ If NO → Return 403 Forbidden
   └─ If YES → Continue
4. Kong → Rate Limiting Plugin
   ├─ Check request count for this IP
   ├─ If > 10 requests/minute → Return 429 Too Many Requests
   └─ If under limit → Continue
5. Kong → Request Enricher Plugin (custom Lua)
   └─ Inject headers: X-Served-By, X-Request-Enricher, X-Kong-Plugin-Version
6. Kong → JWT Plugin (unless bypassed route)
   ├─ Validate JWT token
   ├─ If invalid/missing → Return 401 Unauthorized
   └─ If valid → Continue
7. Kong → Forward to User Service (http://user-service:8080)
8. User Service → Process request → Query SQLite → Return response
9. Kong → Forward response to client
```

---

## JWT Authentication Flow

### Login Flow

```
1. Client → POST /login
   Body: { "username": "admin", "password": "admin123" }

2. Kong forwards to User Service (JWT bypass configured)

3. User Service:
   ├─ Query SQLite for user
   ├─ Verify password hash (bcrypt)
   ├─ Generate JWT token:
   │  {
   │    "sub": "username",
   │    "exp": now + 60 minutes,
   │    "iss": "user-service-api"
   │  }
   └─ Return: { "access_token": "eyJhbG..." }

4. Client stores token
```

### Protected Request Flow

```
1. Client → GET /users
   Header: Authorization: Bearer eyJhbG...

2. Kong → JWT Plugin validates token:
   ├─ Verify signature (using JWT_SECRET)
   ├─ Check expiration
   ├─ Verify issuer
   └─ If valid → forward to User Service

3. User Service → Return user list

4. Client ← 200 OK with data
```

---

## Authentication Bypass Strategy

**Public Endpoints (No JWT Required):**

- `GET /health` — Health check endpoint
- `GET /verify` — Token verification endpoint (works with or without token)

**Implementation:**

Kong's JWT plugin is configured at the **service level** but specific routes are excluded via configuration:

```yaml
# In kong-values.yaml (declarative config)
routes:
  - name: health-route
    paths: ["/health"]
    strip_path: false
    plugins:
      - name: jwt
        enabled: false  # Bypass JWT for this route

  - name: verify-route
    paths: ["/verify"]
    strip_path: false
    plugins:
      - name: jwt
        enabled: false  # Bypass JWT for this route
```

All other routes (`/login`, `/users`, etc.) require JWT validation.

---

## Testing Instructions

### Prerequisites

```bash
# Start port-forwards
kubectl port-forward svc/kong-kong-proxy 32080:80 -n kong &
kubectl port-forward svc/kong-kong-admin 18001:8001 -n kong &
sleep 5
```

---

### Test 1: Rate Limiting

**Objective:** Verify 10 requests/minute/IP limit is enforced

```bash
# Fire 12 rapid requests
for i in $(seq 1 12); do
  CODE=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:32080/health)
  echo "Request $i -> HTTP $CODE"
  [ "$CODE" = "429" ] && echo "✅ Rate limited at request $i" && break
done
```

**Expected Result:**
- Requests 1-10: HTTP 200
- Request 11: HTTP 429 (Too Many Requests)
- Headers show X-RateLimit-Limit-Minute: 10

---

### Test 2: IP Whitelisting

**Objective:** Verify only configured CIDR ranges are allowed

**View Configuration:**
```bash
curl -s http://localhost:18001/plugins | \
  python3 -c "import sys,json; [print(p['config']['allow']) for p in json.load(sys.stdin)['data'] if p['name']=='ip-restriction']"
```

**Expected Output:**
```
['127.0.0.0/8', '10.0.0.0/8', '192.168.0.0/16']
```

**Test Access:**
```bash
# From localhost (127.0.0.1) - should work
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/health
# Expected: HTTP 200
```

**Note:** IPs outside the whitelist would receive HTTP 403. Since we're testing locally via port-forward, all requests appear as 127.0.0.1 (allowed).

---

### Test 3: DDoS Protection (CrowdSec)

**Objective:** Demonstrate CrowdSec blocking malicious IPs at the Kong layer

#### Step 1: Verify CrowdSec is Running

```bash
kubectl get pods -n ddos-protection
kubectl exec -n ddos-protection deployment/crowdsec-lapi -- cscli bouncers list
```

**Expected:** Kong bouncer is registered and active

#### Step 2: Confirm Clean Access

```bash
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/health
# Expected: HTTP 200
```

#### Step 3: Ban an IP

```bash
# Ban localhost IP (simulating an attacker)
kubectl exec -n ddos-protection deployment/crowdsec-lapi -- \
  cscli decisions add --ip 127.0.0.1 --reason "test-ban" --duration 5m

# Verify ban is recorded
kubectl exec -n ddos-protection deployment/crowdsec-lapi -- cscli decisions list
```

**Expected Output:**
```
+----+------+-------------+---------+--------+--------+
| ID | Source | IP        | Reason  | Action | ...    |
+----+------+-------------+---------+--------+--------+
| 1  | cscli | 127.0.0.1 | test-ban| ban    | ...    |
+----+------+-------------+---------+--------+--------+
```

#### Step 4: Wait for Bouncer Cache to Refresh

```bash
echo "Waiting 35s for Kong bouncer cache to update..."
sleep 35
```

**Why?** The crowdsec-bouncer plugin caches negative results (non-banned IPs) for 30 seconds to reduce LAPI calls.

#### Step 5: Verify Block

```bash
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/health
# Expected: HTTP 403 (Forbidden)
```

**Verify in Kong Logs:**
```bash
kubectl logs -n kong deployment/kong-kong --tail=20 | grep 403
```

#### Step 6: Remove Ban and Restore Access

```bash
# Remove ban
kubectl exec -n ddos-protection deployment/crowdsec-lapi -- \
  cscli decisions delete --ip 127.0.0.1

# Wait for cache to clear
sleep 35

# Test access
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/health
# Expected: HTTP 200 (access restored)
```

**✅ Test Result:** CrowdSec successfully blocked the IP at the Kong gateway level. No request reached the backend service during the ban.

---

### Test 4: Authentication Bypass

**Objective:** Verify `/health` and `/verify` work without JWT

```bash
# /health without token
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/health
# Expected: HTTP 200

# /verify without token
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/verify
# Expected: HTTP 200
```

---

### Test 5: JWT Authentication

**Objective:** Verify protected endpoints require valid JWT

#### Attempt without token:
```bash
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:32080/users
# Expected: HTTP 401 (Unauthorized)
```

#### Login and get token:
```bash
TOKEN=$(curl -s -X POST http://localhost:32080/login \
  -H "Content-Type: application/json" \
  -d '{"username":"admin","password":"admin123"}' \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['access_token'])")

echo "Token: $TOKEN"
```

#### Access with valid token:
```bash
curl -s http://localhost:32080/users \
  -H "Authorization: Bearer $TOKEN" | python3 -m json.tool
# Expected: HTTP 200 with user list
```

---

### Test 6: Custom Lua Plugin (Request Enricher)

**Objective:** Verify custom headers injected by Lua plugin

```bash
curl -I http://localhost:32080/health | grep -i "x-served-by\|x-request-enricher\|x-kong-plugin-version"
```

**Expected Headers:**
```
x-served-by: kong-platform
x-request-enricher: active
x-kong-plugin-version: 1.0.0
```

**View Lua Source:**
```bash
cat kong-plugins/request-enricher/handler.lua
```

---

## Deployment

### Prerequisites

- Kubernetes cluster (minikube, kind, or any K8s cluster)
- kubectl configured
- Terraform >= 1.0
- Helm >= 3.0

### Deploy Infrastructure

```bash
cd terraform
terraform init
terraform plan
terraform apply -auto-approve
```

**What gets deployed:**
- 3 namespaces: `kong`, `user-service`, `ddos-protection`
- Kong Gateway (Helm chart)
- CrowdSec (Helm chart)
- User Service (Helm chart)
- All Kong plugins (JWT, rate-limiting, IP restriction, custom Lua plugins)

### Verify Deployment

```bash
# Check all pods are running
kubectl get pods -n kong
kubectl get pods -n user-service
kubectl get pods -n ddos-protection

# Check Helm releases
helm list -A
```

---

## API Endpoints

| Endpoint | Method | Auth Required | Description |
|----------|--------|---------------|-------------|
| `/health` | GET | No | Health check |
| `/verify` | GET | No | Token verification (optional) |
| `/login` | POST | No | Login, returns JWT token |
| `/users` | GET | Yes (JWT) | List all users (protected) |

---

## Security Features

### 1. JWT Authentication
- Algorithm: HS256
- Expiry: 60 minutes
- Secret stored in Kubernetes Secret

### 2. Rate Limiting
- Policy: 10 requests per minute per IP
- Enforced at Kong layer

### 3. IP Whitelisting
- Allowed CIDRs: `127.0.0.0/8`, `10.0.0.0/8`, `192.168.0.0/16`
- All other IPs blocked with 403

### 4. DDoS Protection (CrowdSec)
- **Why CrowdSec:** Open-source, Kubernetes-native, crowd-sourced threat intelligence
- **Integration:** Kong bouncer plugin queries CrowdSec LAPI for ban decisions
- **Behavior:** Detects brute force, scanning, rate abuse patterns
- **Action:** Bans malicious IPs at gateway level (Kong), preventing backend access

### 5. Custom Lua Logic
- Plugin: `request-enricher`
- Function: Injects custom headers (X-Served-By, X-Request-Enricher, etc.)
- Deployment: ConfigMap → Kong pod mount

### 6. Container Security
- Non-root user (UID 1001)
- Security context: `runAsNonRoot: true`
- Resource limits enforced

---

## Repository Structure

```
.
├── helm/
│   └── user-service/
│       ├── Chart.yaml
│       ├── values.yaml
│       └── templates/
│           ├── deployment.yaml
│           ├── service.yaml
│           └── _helpers.tpl
├── kong-plugins/
│   ├── crowdsec-bouncer/
│   │   ├── handler.lua
│   │   └── schema.lua
│   └── request-enricher/
│       ├── handler.lua
│       └── schema.lua
├── terraform/
│   ├── main.tf
│   ├── providers.tf
│   ├── versions.tf
│   ├── variables.tf
│   ├── outputs.tf
│   ├── user-service.tf
│   ├── plugins.tf
│   ├── crowdsec.tf
│   ├── kong-values.yaml
│   └── crowdsec-values.yaml
├── user-service/
│   ├── Dockerfile
│   ├── requirements.txt
│   └── app/
│       ├── main.py
│       ├── auth.py
│       ├── database.py
│       └── routers/
│           ├── auth.py
│           └── users.py
├── e2e-validation.ps1
└── README.md
```

---

## Automated Testing

Run the full end-to-end test suite:

```bash
# Ensure port-forwards are active
kubectl port-forward svc/kong-kong-proxy 32080:80 -n kong &
kubectl port-forward svc/kong-kong-admin 18001:8001 -n kong &

# Run tests (PowerShell)
.\e2e-validation.ps1
```

**Test Coverage:**
- Infrastructure health checks
- Plugin registration verification
- Public endpoint auth bypass
- JWT authentication flow
- Rate limiting enforcement
- IP restriction validation
- CrowdSec ban/unban cycle
- Custom Lua plugin headers
- Security response headers

**Expected Result:** 45/45 tests PASS

---

## Tech Stack

- **Infrastructure:** Terraform, Kubernetes, Helm
- **API Gateway:** Kong Gateway (OSS)
- **DDoS Protection:** CrowdSec
- **Backend:** FastAPI (Python)
- **Database:** SQLite
- **Authentication:** JWT (HS256)
- **Custom Logic:** Lua (Kong plugins)

---

## Development Approach

This project was developed using AI-assisted development practices:
- **GitHub Copilot** was extensively used for code generation, debugging, and infrastructure design
- All Terraform configurations, Helm charts, and Lua plugins were developed with AI assistance
- The architecture and security implementations were designed collaboratively with AI tools

---

## License

This project is for educational purposes as part of the AI-Native DevOps Assignment 4.
