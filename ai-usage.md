# AI Usage Documentation

## AI tools used

- GitHub Copilot (VS Code)
- Chat assistant (GPT-5.2-Codex)
- Claude Sonnet

## Prompt interaction and history

### Phase 1: Initial Setup
**Prompt:** "Begin with PHASE 1 only. Do not skip steps. Wait for confirmation before proceeding"
- Verified Minikube installation and cluster status
- Checked kubectl, Helm, Terraform versions
- Created three namespaces: kong, user-service, ddos-protection
**Outcome:** Local Kubernetes cluster ready with baseline infrastructure.

### Phase 2-3: Kong Deployment
**Prompt:** "identify Why helm release is taking that amount of time, If any issue resolve it, continue to next phases"
- Deployed Kong Gateway 3.6.1 in DB-less mode
- Configured NodePort service on port 32080
- Set up Admin API on ClusterIP port 8001
**Outcome:** Kong running successfully, accessible via port-forward.

### Phase 4-6: User Service
**Prompts:** Build FastAPI microservice with SQLite database, JWT support, and bcrypt password hashing. Containerize and deploy to Kubernetes.
- Created FastAPI app with /health, /login, /verify, /users endpoints
- Implemented SQLite auto-initialization with bcrypt hashes
- Built Docker image and deployed via Helm chart
**Outcome:** user-service:1.0.0 deployed and accessible through Kong routes.

### Phase 7-9: Kong Routes and JWT Auth
**Prompts:** Configure Kong routes for all endpoints. Enable JWT authentication globally but bypass /health, /login, and /verify routes.
- Created declarative Kong routes and services
- Configured JWT plugin with HS256 algorithm
- Set up auth bypass rules for public endpoints
**Outcome:** JWT required for /users, public access for /health, /login, /verify.

### Phase 10: Rate Limiting
**Prompt:** Implement IP-based rate limiting at 10 requests per minute.
- Configured Kong rate-limiting plugin (local policy)
- Set limit_by: ip, minute: 10
**Outcome:** HTTP 429 returned after 10 requests per minute per IP.

### Phase 11: IP Whitelisting
**Prompt:** Configure IP restriction to allow only specific CIDR ranges.
- Enabled ip-restriction plugin with allowlist
- Added CIDRs: 127.0.0.0/8, 10.0.0.0/8, 192.168.0.0/16, 172.16.0.0/12
**Outcome:** All traffic outside allowlist blocked at gateway level.

### Phase 12: Custom Lua Plugin
**Prompt:** Create a custom Kong Lua plugin to inject headers and add structured logging.
- Developed request-enricher plugin (handler.lua, schema.lua)
- Injected headers: X-Served-By, X-Request-Enricher, X-Kong-Plugin-Version
- Added structured JSON logging with timestamp and request metadata
**Outcome:** Custom plugin deployed via ConfigMap and working in Kong 3.6.1.

### Phase 13: CrowdSec DDoS Protection
**Prompts:** Integrate a self-managed DDoS protection solution. Choose CrowdSec and implement Kong bouncer plugin.
- Deployed CrowdSec LAPI and Agent via Helm chart 0.22.0
- Created custom Kong bouncer plugin (Lua) to query CrowdSec decisions
- Configured fail-open design with 30s cache TTL
**Outcome:** CrowdSec blocking banned IPs at Kong gateway, returning HTTP 403.

**Issue encountered:** Kong pod crashed with error about base_plugin
**Prompt:** (implied debugging) Check Kong logs and fix plugin compatibility.
**Fix:** Removed `require "kong.plugins.base_plugin"` (deprecated in Kong 3.x), rewrote to plain Lua table pattern.

**Issue encountered:** CrowdSec agent pod in CrashLoopBackOff
**Prompt:** "One of the pods is crashing take a look and fix it"
**Fix:** Updated crowdsec-values.yaml parser config - changed `meta:` node to `statics:` format (proper syntax for CrowdSec v1.7.6).

**Issue encountered:** Kong bouncer returning 500 errors
**Prompt:** (implied debugging) Investigate why bouncer plugin fails on clean IPs.
**Fix:** Added guard for `cjson.null` userdata returned when LAPI has no decisions for an IP.

**Issue encountered:** CrowdSec LAPI returning 403 to bouncer
**Prompt:** (implied debugging) Check why bouncer can't query LAPI.
**Fix:** Re-enrolled bouncer with `cscli bouncers add kong-bouncer`, updated API key in kong-values.yaml.

### Phase 14: E2E Validation
**Prompt:** Create comprehensive E2E validation script that tests all requirements.
- Developed PowerShell test suite with 45 tests across 9 sections
- Implemented port-forward management, rate-limit timing, cache TTL waits
- Added cleanup of stale CrowdSec decisions before each run
**Outcome:** e2e-validation.ps1 script with 100% pass rate (45/45 tests).

**Issue encountered:** Test script had PowerShell 5.1 syntax errors
**Prompt:** (implied debugging) Fix script compatibility issues.
**Fixes:** Changed `$Header:` to `${Header}:`, removed em-dashes, added timing waits for rate limits.
